import unittest
from ConfigureShortcut import COMMAND, updated_text


class ShortcutTests(unittest.TestCase):
    original = 'o.bind("F6", "Screenshot", "capture")\n\no.bind("SUPER + ALT + I", "Dynamic Island keyboard controls", "omarchy-shell island keyboard")\n'

    def test_changes_only_island(self):
        text = updated_text(self.original, "SUPER + CTRL + I", [])
        self.assertIn('o.bind("F6", "Screenshot", "capture")', text)
        self.assertIn('"SUPER + CTRL + I"', text)
        self.assertNotIn('"SUPER + ALT + I"', text)
        self.assertEqual(updated_text(text, "SUPER + CTRL + I", []), text)

    def test_refuses_collision_and_unrecognized_binding(self):
        with self.assertRaises(ValueError):
            updated_text(self.original, "SUPER + CTRL + I", [{"modmask": 68, "key": "I", "arg": "editor"}])
        with self.assertRaises(ValueError):
            updated_text(self.original.replace("Dynamic Island keyboard controls", "My shortcut"), "off", [])
        with self.assertRaises(ValueError):
            updated_text(self.original, 'SUPER + ALT + I"); os.execute("x")', [])

    def test_disable_and_reenable(self):
        text = updated_text(self.original, "off", [])
        self.assertNotIn(COMMAND, text)
        self.assertIn(COMMAND, updated_text(text, "SUPER + ALT + I", []))
        self.assertEqual(updated_text(self.original, "SUPER + ALT + I", [{"modmask": 72, "key": "I", "arg": COMMAND}]), self.original)

    def test_own_lua_binding_is_not_a_collision(self):
        own = {"modmask": 72, "key": "I", "dispatcher": "__lua", "arg": "276",
               "description": "Dynamic Island keyboard controls"}
        self.assertEqual(updated_text(self.original, "SUPER + ALT + I", [own]), self.original)
        with self.assertRaises(ValueError):
            updated_text(self.original, "SUPER + ALT + I", [own, dict(own)])
        with self.assertRaises(ValueError):
            updated_text(self.original.replace('"SUPER + ALT + I"', '"SUPER + CTRL + I"'), "SUPER + ALT + I", [own])
