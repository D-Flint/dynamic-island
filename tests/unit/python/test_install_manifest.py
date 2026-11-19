"""Check that feature sources map to a self-contained installed QML bundle."""

from pathlib import Path
import re
import tempfile
import unittest

from tools.layout import PLUGIN_FILES, copy_plugin


class InstallerManifestTests(unittest.TestCase):
    def test_installed_qml_dependencies_are_present(self):
        with tempfile.TemporaryDirectory() as temporary:
            destination = Path(temporary)
            copy_plugin(destination)
            # Also cover Python helpers and translation URLs resolved from QML.
            for qml in destination.rglob("*.qml"):
                text = qml.read_text()
                imports = re.findall(r'^import "([^"]+)"', text, re.MULTILINE)
                urls = re.findall(r'Qt\.resolvedUrl\("([^"]+)"\)', text)
                for dependency in imports + urls:
                    with self.subTest(qml=qml.name, dependency=dependency):
                        self.assertTrue((qml.parent / dependency).exists())

    def test_package_copies_sources_without_changing_their_bytes(self):
        with tempfile.TemporaryDirectory() as temporary:
            destination = Path(temporary)
            copy_plugin(destination)
            for name, source in PLUGIN_FILES.items():
                with self.subTest(name=name):
                    self.assertEqual((destination / name).read_bytes(), source.read_bytes())


if __name__ == "__main__":
    unittest.main()
