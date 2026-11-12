"""Ensure the plugin installer includes JavaScript imported by installed QML."""
import ast
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parent


class InstallerManifestTests(unittest.TestCase):
    def test_local_javascript_imports_are_installed(self):
        tree = ast.parse((ROOT / "install.py").read_text())
        manifest = next(ast.literal_eval(node.value) for node in tree.body
                        if isinstance(node, ast.Assign)
                        and any(isinstance(target, ast.Name) and target.id == "files" for target in node.targets))
        for name in manifest:
            if not name.endswith(".qml"):
                continue
            for imported in re.findall(r'^import "([^"/]+\.js)"', (ROOT / name).read_text(), re.MULTILINE):
                with self.subTest(qml=name, imported=imported):
                    self.assertIn(imported, manifest)


if __name__ == "__main__":
    unittest.main()
