"""Tests ConfigureShortcut binding rewriting, collision rejection, Lua injection safety, and disable/re-enable."""

import unittest
from ConfigureShortcut import COMMAND, updated_text


class ShortcutTests(unittest.TestCase):
    """Unit tests for ConfigureShortcut.updated_text() against sample Hyprland Lua bindings."""

    original = 'o.bind("F6", "Screenshot", "capture")\n\no.bind("SUPER + ALT + I", "Dynamic Island keyboard controls", "omarchy-shell island keyboard")\n'

    def test_changes_only_island(self):
        """Verify updating the island shortcut preserves unrelated bindings and is idempotent."""
        text = updated_text(self.original, "SUPER + CTRL + I", [])
        self.assertIn('o.bind("F6", "Screenshot", "capture")', text)
        self.assertIn('"SUPER + CTRL + I"', text)
        self.assertNotIn('"SUPER + ALT + I"', text)
        self.assertEqual(updated_text(text, "SUPER + CTRL + I", []), text)

    def test_refuses_collision_and_unrecognized_binding(self):
        """Verify colliding active binds, unrecognized descriptions, and Lua injection payloads raise ValueError."""
        with self.assertRaises(ValueError):
            updated_text(self.original, "SUPER + CTRL + I", [{"modmask": 68, "key": "I", "arg": "editor"}])
        with self.assertRaises(ValueError):
            updated_text(self.original.replace("Dynamic Island keyboard controls", "My shortcut"), "off", [])
        with self.assertRaises(ValueError):
            updated_text(self.original, 'SUPER + ALT + I"); os.execute("x")', [])

    def test_disable_and_reenable(self):
        """Verify setting shortcut to off removes the island bind and a subsequent combo restores it."""
        text = updated_text(self.original, "off", [])
        self.assertNotIn(COMMAND, text)
        self.assertIn(COMMAND, updated_text(text, "SUPER + ALT + I", []))
        self.assertEqual(updated_text(self.original, "SUPER + ALT + I", [{"modmask": 72, "key": "I", "arg": COMMAND}]), self.original)

    def test_own_lua_binding_is_not_a_collision(self):
        """Verify legacy and Hyprland 0.57+ Lua bind dispatchers are exempted while duplicates, mismatches, and other dispatchers fail."""
        for dispatcher in ("__lua", "HL.Dispatcher(exec_cmd)"):
            own = {"modmask": 72, "key": "I", "dispatcher": dispatcher, "arg": "276",
                   "description": "Dynamic Island keyboard controls"}
            self.assertEqual(updated_text(self.original, "SUPER + ALT + I", [own]), self.original)
            with self.assertRaises(ValueError):
                updated_text(self.original, "SUPER + ALT + I", [own, dict(own)])
            with self.assertRaises(ValueError):
                updated_text(self.original.replace('"SUPER + ALT + I"', '"SUPER + CTRL + I"'), "SUPER + ALT + I", [own])

        unrelated = {"modmask": 72, "key": "I", "dispatcher": "HL.Dispatcher(focus)", "arg": "276",
                     "description": "Dynamic Island keyboard controls"}
        with self.assertRaises(ValueError):
            updated_text(self.original, "SUPER + ALT + I", [unrelated])
