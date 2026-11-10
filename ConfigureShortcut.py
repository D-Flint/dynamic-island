"""Set only the island's own keyboard binding, refusing existing shortcuts."""
from datetime import datetime
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

COMMAND = "omarchy-shell island keyboard"
BINDING = re.compile(r'^o\.bind\("[A-Z +]+", "Dynamic Island keyboard controls", "omarchy-shell island keyboard"\)[ \t]*$', re.M)
CHOICES = {"off": None, "SUPER + ALT + I": (72, "I"), "SUPER + CTRL + I": (68, "I")}


def updated_text(text, shortcut, bindings):
    if shortcut not in CHOICES:
        raise ValueError("Choose Super+Alt+I, Super+Ctrl+I, or off.")
    target = CHOICES[shortcut]
    if target:
        for binding in bindings:
            if (binding.get("modmask"), str(binding.get("key", "")).upper()) == target:
                if binding.get("arg") != COMMAND:
                    raise ValueError("Shortcut is already in use; existing binding was preserved.")
    # Refuse to append over an unrecognized manually customized island binding.
    matches = list(BINDING.finditer(text))
    if COMMAND in BINDING.sub("", text):
        raise ValueError("An island binding was customized manually; edit bindings.lua to change it.")
    line = "" if shortcut == "off" else f'o.bind("{shortcut}", "Dynamic Island keyboard controls", "{COMMAND}")'
    if matches:
        return BINDING.sub(lambda match: line, text, count=1)
    return text.rstrip() + ("\n\n" + line if line else "") + "\n"


def configure(shortcut):
    path = Path.home() / ".config/hypr/bindings.lua"
    original = path.read_text()
    bindings = json.loads(subprocess.check_output(["hyprctl", "binds", "-j"], text=True))
    result = updated_text(original, shortcut, bindings)
    if original != result:
        backup = path.with_name("bindings.lua.island-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
        shutil.copy2(path, backup)
        try:
            path.write_text(result)
            subprocess.run(["hyprctl", "reload"], check=True, capture_output=True)
            errors = subprocess.check_output(["hyprctl", "configerrors"], text=True).strip()
            if errors:
                raise ValueError("Hyprland rejected the shortcut.")
        except Exception:
            path.write_text(original)
            subprocess.run(["hyprctl", "reload"], check=True, capture_output=True)
            raise
    return {"ok": True, "shortcut": shortcut, "message": "Shortcut disabled." if shortcut == "off" else "Shortcut saved."}


if __name__ == "__main__":
    try:
        print(json.dumps(configure(sys.argv[1])))
    except Exception as error:
        print(json.dumps({"ok": False, "message": str(error)[:240]}))
        sys.exit(1)
