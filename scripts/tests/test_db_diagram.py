"""test_db_diagram

Checks the database diagram against the Swift schema.
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))
import db_diagram


class DatabaseDiagramTest(unittest.TestCase):
    def test_diagram_matches_the_swift_schema(self):
        self.assertEqual(db_diagram.DIAGRAM.read_text(), db_diagram.render(), "Run just db-diagram.")

    def test_every_table_has_a_uid(self):
        db = db_diagram.database()
        for table in db_diagram.TABLES:
            self.assertIn("uid", [row[0] for row in db_diagram.columns(db, table)], table)


if __name__ == "__main__":
    unittest.main()
