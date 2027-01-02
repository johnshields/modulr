import sqlite3
import subprocess
import sys
import tempfile
import unittest
from contextlib import closing
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "api/src/__tests__/fixtures/library_1_0_28.sql"


@unittest.skipUnless(sys.platform == "darwin", "Requires the Mac Swift toolchain")
class LibraryUpgradeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = ROOT / "temp"
        temp.mkdir(exist_ok=True)
        folder = Path(cls.enterClassContext(tempfile.TemporaryDirectory(dir=temp)))
        (folder / "api").symlink_to(ROOT / "api")
        main = folder / "main.swift"
        main.write_text("""
import Foundation
let db = Database(path: URL(fileURLWithPath: CommandLine.arguments[1]),
                  backup: URL(fileURLWithPath: CommandLine.arguments[2]))
if !db.isReady {
    if db.exec(GridQueries.delete, [.text("/music/a.mp3")]) { exit(2) }
    exit(1)
}
""")
        cls.binary = folder / "upgrade"
        sdk = subprocess.check_output(["bash", "scripts/sdk.sh"], cwd=ROOT, text=True).strip()
        subprocess.run([
            "swiftc", "-sdk", sdk, "app/Utils/AppSupport.swift", "app/Data/Database.swift",
            "app/Data/Migrations.swift", "app/Data/SchemaFiles.swift", "app/Data/GridQueries.swift",
            main, "-o", cls.binary,
        ], cwd=ROOT, check=True)

    def setUp(self):
        folder = Path(self.enterContext(tempfile.TemporaryDirectory(dir=self.binary.parent)))
        self.library = folder / "library.sqlite"
        self.backup = folder / "backup.sqlite"
        with closing(sqlite3.connect(self.library)) as db:
            db.executescript(FIXTURE.read_text())

    def assert_original(self, path):
        with closing(sqlite3.connect(path)) as db:
            self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (0,))
            self.assertEqual(db.execute("SELECT count(*) FROM favourites").fetchone(), (3,))
            self.assertEqual(db.execute("SELECT colour FROM cues WHERE uid='CUE_1'").fetchone(), (42,))
            self.assertEqual(db.execute("SELECT runs FROM grids ORDER BY id").fetchall(), [("[1]",), ("[3]",)])

    def assert_blocked(self, backup):
        result = subprocess.run([self.binary, self.library, backup], check=False)
        self.assertEqual(result.returncode, 1)
        self.assert_original(self.library)

    def test_failed_backup_blocks_grid_deletion_and_allows_retry(self):
        bad_path = self.library / "backup.sqlite"
        self.assert_blocked(bad_path)
        subprocess.run([self.binary, self.library, self.backup], check=True)
        self.assert_original(self.backup)
        subprocess.run([self.binary, self.library, bad_path], check=True)
        with closing(sqlite3.connect(self.library)) as db:
            self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (1,))
            self.assertEqual(db.execute("SELECT count(uid) FROM grids").fetchone(), (2,))

    def test_failed_grid_rebuild_rolls_back_cues_and_favorites(self):
        with closing(sqlite3.connect(self.library)) as db:
            db.execute("CREATE TABLE grids_old (id INTEGER)")
        self.assert_blocked(self.backup)
        self.assert_original(self.backup)

    def test_new_library_opens_with_the_current_schema(self):
        fresh = self.library.with_name("new.sqlite")
        subprocess.run([self.binary, fresh, self.backup], check=True)
        with closing(sqlite3.connect(fresh)) as db:
            self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (1,))
            self.assertEqual(db.execute("SELECT uid FROM grids").fetchall(), [])
