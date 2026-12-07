"""Every name analyze.py dispatches to must exist; a missing import only shows at run time.
Run from project root:  python3 -m unittest scripts.tests.test_analyze_cli
"""
import ast
import builtins
import importlib.util
import os
import unittest

SCRIPT = os.path.join(os.path.dirname(__file__), os.pardir, "analyze.py")


class DispatchNameTests(unittest.TestCase):
    def test_every_called_name_is_defined_or_imported(self):
        with open(SCRIPT, encoding="utf-8") as f:
            tree = ast.parse(f.read())
        known = set(dir(builtins))
        for node in ast.walk(tree):
            if isinstance(node, (ast.Import, ast.ImportFrom)):
                known.update((a.asname or a.name).split(".")[0] for a in node.names)
            elif isinstance(node, (ast.FunctionDef, ast.ClassDef)):
                known.add(node.name)
            elif isinstance(node, ast.Name) and isinstance(node.ctx, ast.Store):
                known.add(node.id)
            elif isinstance(node, ast.arg):
                known.add(node.arg)
        called = {n.func.id for n in ast.walk(tree) if isinstance(n, ast.Call) and isinstance(n.func, ast.Name)}
        self.assertEqual(called - known, set())


class ActionTableTests(unittest.TestCase):
    def test_every_action_flag_exists_in_the_parser(self):
        spec = importlib.util.spec_from_file_location("analyze_cli", SCRIPT)
        cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cli)
        dests = vars(cli._build_parser().parse_args([]))
        self.assertEqual([flag for flag, _ in cli.ACTIONS if flag not in dests], [])


if __name__ == "__main__":
    unittest.main()
