import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import config


class ProductConfigTests(unittest.TestCase):
    def setUp(self):
        self.product = config.load_config()

    def test_tracked_metadata_is_current(self):
        for path, content in config.generated_files(self.product).items():
            self.assertEqual(content, path.read_text(), f"Run just sync-config for {path.name}")

    def test_app_and_site_use_the_same_copy(self):
        self.product.update(name="A & B", description='Mix. Record "live" & share.')
        app = config.app_metadata(self.product)
        self.assertEqual(app["CFBundleDisplayName"], self.product["name"])
        self.assertEqual(app["ModulrDescription"], 'Mix.\nRecord "live" & share.')
        self.assertEqual(app["SUFeedURL"], app["ModulrLinks"]["feed"])
        self.assertTrue(app["ModulrLinks"]["guide"].endswith(self.product["urls"]["guide"]))
        template = (config.ROOT / "assets/web/index.html").read_text()
        html = config.render_html(self.product, template)
        self.assertIn("<h1>A &amp; B</h1>", html)
        self.assertIn('content="Mix. Record &quot;live&quot; &amp; share."', html)
        self.assertIn("<p>Mix.<br>Record &quot;live&quot; &amp; share.</p>", html)

    def test_new_release_updates_copy_and_keeps_cask_interpolation(self):
        self.product.update(name="Example", description="New summary. More.", shortDescription='DJ "sets" #{test}')
        files = {path.name: text for path, text in config.generated_files(self.product, "v2.3.4").items()}
        self.assertTrue(files["README.md"].startswith("# Example\n\nNew summary.\\\nMore.\n\n"))
        self.assertTrue(files["user-guide.md"].startswith("# Example User Guide\n\nNew summary.\\\nMore.\n\n"))
        self.assertIn("[Example 2.3.4](" + self.product["urls"]["releaseNotes"] + "v2.3.4)", files["README.md"])
        self.assertIn(r'desc "DJ \"sets\" \#{test}"', files["modulr.rb"])
        self.assertIn('/download/v#{version}/Modulr-#{version}.dmg"', files["modulr.rb"])

    def test_public_copy_contains_only_display_fields(self):
        public = subprocess.check_output([sys.executable, config.__file__, "public"])
        fields = ("name", "description", "shortDescription")
        self.assertEqual(json.loads(public), {field: self.product[field] for field in fields})

    def test_invalid_config_fails_before_generation(self):
        for change in ({"shortDescription": "x" * 81}, {"name": ""}, {"description": "Two\nlines"}):
            with (
                self.subTest(change=change),
                patch.object(Path, "read_text", return_value=json.dumps(self.product | change)),
                self.assertRaises(SystemExit),
            ):
                config.load_config()
