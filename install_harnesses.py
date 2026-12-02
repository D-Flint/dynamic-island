"""Install local status adapters with backups; preserve other harness settings.

Deploys Dynamic Island agent status scripts, OpenCode/CommandCode plugin shims,
and Antigravity observer hooks/status-line wrappers while backing up modified files.
"""
import argparse
from datetime import datetime
import json
from pathlib import Path
import shlex
import shutil

from tools.layout import AGENTS_SOURCE, ROOT


def install(home, opencode_version=2):
    """Install agent status adapters under home with backup and rollback on failure."""
    # Set up timestamped backup directory and tracked-write helper for rollback.
    backup = ROOT / "backups" / ("harnesses-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    backup.mkdir(parents=True)
    shared = home / ".local/share/dynamic-island"
    changes = []

    def write(path, text):
        if path.is_symlink():
            raise ValueError("Refusing symlink: " + str(path))
        if path.exists():
            saved = backup / path.relative_to(home)
            saved.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, saved)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        changes.append(str(path.relative_to(home)))

    # Read existing Antigravity hooks before writing adapters so malformed configs fail early.
    hooks_path = home / ".gemini/config/hooks.json"
    hooks = json.loads(hooks_path.read_text()) if hooks_path.exists() else {}
    if not isinstance(hooks, dict):
        raise ValueError("Antigravity hooks must be an object")
    try:
        # Install shared Python/JS status reporters and thin OpenCode/CommandCode entrypoints.
        for name in ("AgentStatus.py", "CodexStatus.py", "AntigravityStatus.py", "Reporter.mjs"):
            write(shared / name, (AGENTS_SOURCE / name).read_text())
        # AgentStatus can also be run from the standalone bridge directory.
        write(shared / "HermesStatus.py", (AGENTS_SOURCE / "HermesStatus.py").read_text())
        for name in ("opencode", "commandcode"):
            write(shared / "harnesses" / (name + ".mjs"), (AGENTS_SOURCE / "harnesses" / (name + ".mjs")).read_text())
        # Thin entry points keep the common reporter outside auto-discovery.
        opencode_import = (shared / "harnesses/opencode.mjs").as_uri()
        if opencode_version == 1:
            entry = "export { legacyPlugin as default } from " + json.dumps(opencode_import) + "\n"
        else:
            entry = ('import { Plugin } from "@opencode/plugin"\n' +
                     "import { setup } from " + json.dumps(opencode_import) + "\n" +
                     'export default Plugin.define({ id: "dynamic-island", setup })\n')
        write(home / ".config/opencode/plugins/dynamic-island.js", entry)
        write(home / ".commandcode/mods/dynamic-island.ts",
              "export { default } from " + json.dumps(str(shared / "harnesses/commandcode.mjs")) + ";\n")
        # Register Antigravity observer hooks for session and tool lifecycle events.
        command = "python3 " + shlex.quote(str(shared / "AgentStatus.py")) + " hook --provider antigravity --event "
        observer = {}
        # Never register PreToolUse: it participates in approval decisions.
        for event in ("SessionStart", "PreInvocation", "PostToolUse", "Stop"):
            handler = {"type": "command", "command": command + event, "timeout": 2}
            observer[event] = ([{"matcher": "*", "hooks": [handler]}] if event in
                               ("PostToolUse",) else [handler])
        # Chain an existing status line rather than replacing its output.  The
        # built-in line remains visible when no custom command was configured.
        settings_path = home / ".gemini/antigravity-cli/settings.json"
        settings = json.loads(settings_path.read_text()) if settings_path.exists() else {}
        if not isinstance(settings, dict):
            raise ValueError("Antigravity CLI settings must be an object")
        existing = settings.get("statusLine")
        existing = existing.copy() if isinstance(existing, dict) else {}
        old_command = existing.get("command", "")
        if not isinstance(old_command, str):
            raise ValueError("Invalid Antigravity status-line command")
        wrapper = "python3 " + shlex.quote(str(shared / "AntigravityStatus.py"))
        if "AntigravityStatus.py" not in old_command:
            existing["command"] = wrapper + (" --delegate " + shlex.quote(old_command) if old_command else "")
            if not old_command:
                existing["stack_with_default"] = True
        existing["type"] = "command"
        existing["enabled"] = True
        settings["statusLine"] = existing
        # Persist updated Antigravity settings, hooks, and backup manifest.
        write(settings_path, json.dumps(settings, indent=2) + "\n")
        hooks["dynamic-island"] = observer
        write(hooks_path, json.dumps(hooks, indent=2) + "\n")
        (backup / "manifest.json").write_text(json.dumps({"home": str(home), "files": changes}, indent=2) + "\n")
    except Exception:
        # Restore every touched file in reverse write order if any step fails.
        for name in reversed(changes):
            target, saved = home / name, backup / name
            if saved.exists():
                shutil.copy2(saved, target)
            else:
                target.unlink(missing_ok=True)
        raise
    return backup


def main():
    """Parse CLI options and install agent harness adapters for the target home directory."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home", type=Path, default=Path.home())
    parser.add_argument("--opencode-version", type=int, choices=(1, 2), default=2)
    args = parser.parse_args()
    print("Installed harness adapters; backup:", install(args.home, args.opencode_version))


if __name__ == "__main__":
    main()
