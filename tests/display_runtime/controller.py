"""Check the real Lua hook and controller on a private nested Hyprland instance.

Exercises temporary-output fallback recovery, monitor reconnection, pending
preview cancellation on topology changes, and fresh-session restoration.
"""

from contextlib import contextmanager
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


DISPLAY = Path(__file__).resolve().parents[2] / "src/display"


def wait_for(read, predicate):
    """Poll `read()` until `predicate(value)` holds or a 10s deadline expires."""
    deadline = time.monotonic() + 10
    value = None
    while time.monotonic() < deadline:
        value = read()
        if predicate(value):
            return value
        time.sleep(.1)
    raise AssertionError(value)


@contextmanager
def session(directory, config, base_env):
    """Run an isolated nested Hyprland session and yield `(command, request)` helpers."""
    # Give the compositor its own Wayland socket, IPC and user state. The
    # short directory keeps the Hyprland IPC paths within Unix socket limits.
    directory.mkdir(mode=0o700)
    env = dict(base_env, XDG_RUNTIME_DIR=str(directory))
    with (directory / "hyprland.log").open("w+") as log:
        process = subprocess.Popen(["Hyprland", "-c", str(config)], env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            wait_for(lambda: list(directory.glob("hypr/*/.socket.sock")), bool)
            env["HYPRLAND_INSTANCE_SIGNATURE"] = next(directory.glob("hypr/*/.socket.sock")).parent.name

            def command(*args):
                return subprocess.check_output(args, env=env, text=True, timeout=16).strip()

            def request(action="inventory", **fields):
                args = (sys.executable, str(DISPLAY / "DisplayController.py"), "request")
                return json.loads(command(*args, json.dumps(dict(action=action, **fields))))

            wait_for(request, lambda state: state.get("displays") and not state["error"])
            assert not command("hyprctl", "configerrors")
            yield command, request
        except Exception:
            log.seek(0)
            print(log.read()[-4000:], file=sys.stderr)
            raise
        finally:
            process.terminate()
            process.wait(timeout=5)


def enabled(state):
    """Return the names of currently enabled displays from a controller snapshot."""
    return [row["name"] for row in state.get("displays", []) if row["enabled"]]


def main():
    """Run two nested Hyprland sessions covering display recovery and persistence."""
    env = os.environ.copy()
    env["WAYLAND_DISPLAY"] = str(Path(env["XDG_RUNTIME_DIR"]) / env["WAYLAND_DISPLAY"])
    env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
    with tempfile.TemporaryDirectory(prefix="d", dir="/tmp") as temporary:
        # Prepare isolated controller state and a Hyprland Lua config hooking
        # DisplayRules.lua and DisplayController.py with headless test outputs.
        root = Path(temporary)
        env["XDG_STATE_HOME"] = str(root / "state")
        config = root / "hyprland.lua"
        config.write_text(f'''
local finish = dofile("{DISPLAY}/DisplayRules.lua")
hl.monitor({{output = "", mode = "preferred", position = "auto", scale = 1}})
hl.monitor({{output = "eDP-test", mode = "1600x1000@60", position = "0x1440", scale = 1.25}})
hl.monitor({{output = "DP-test", mode = "1600x1000@60", position = "1920x1440", scale = 1}})
hl.monitor({{output = "DP-test", transform = 1}})
finish("{DISPLAY}/DisplayController.py")
''')

        # Helpers for driving headless compositor outputs and preview transactions.
        def add(command, name):
            assert command("hyprctl", "output", "create", "headless", name) == "ok"

        def remove(command, name):
            assert command("hyprctl", "output", "remove", name) == "ok"

        def preview(request, edits):
            state = request()
            state = request("preview", generation=state["generation"], edits=edits)
            assert state["pending"] and not state["error"], state
            return state

        with session(root / "a", config, env) as (command, request):
            # Session A: switch exclusively to DP-test, verify fallback to eDP-test
            # on disconnect, verify rule re-application on reconnect, and confirm
            # an unconfirmed preview cancels when another output connects.
            add(command, "eDP-test")
            add(command, "DP-test")
            initial = wait_for(request, lambda state: len(enabled(state)) >= 3)
            edits = {name: {"enabled": False} for name in enabled(initial) if name != "DP-test"}
            state = preview(request, edits)
            assert enabled(state) == ["DP-test"], state
            assert len(state["displays"]) == len(initial["displays"]), state
            token = state["pending"]["token"]
            state = request("confirm", token=token)
            assert not state["error"] and state["pending"] is None, state
            remove(command, "DP-test")
            recovered = wait_for(request, lambda state: state.get("fallback") == "eDP-test")
            assert enabled(recovered) == ["eDP-test"], recovered
            panel = next(row for row in recovered["displays"] if row["name"] == "eDP-test")
            assert (panel["width"], panel["height"], panel["scale"]) == (1600, 1000, 1.25), panel
            add(command, "DP-test")
            restored = wait_for(request, lambda state: enabled(state) == ["DP-test"])
            portrait = next(row for row in restored["displays"] if row["name"] == "DP-test")
            assert (portrait["width"], portrait["height"], portrait["transform"]) == (1600, 1000, 1), portrait

            preview(request, {"DP-test": {"transform": 3}})
            add(command, "DP-extra")
            canceled = wait_for(request, lambda state: state.get("pending") is None)
            portrait = next(row for row in canceled["displays"] if row["name"] == "DP-test")
            assert portrait["transform"] == 1, canceled

        with session(root / "b", config, env) as (command, request):
            # Session B: verify a fresh compositor restores saved state across
            # incremental headless output connections.
            # A fresh compositor starts without the saved external display.
            assert request()["fallback"]
            add(command, "eDP-test")
            wait_for(request, lambda state: state.get("fallback") == "eDP-test")
            add(command, "DP-test")
            wait_for(request, lambda state: enabled(state) == ["DP-test"])
        print("Passed temporary-output recovery, reconnection, preview cancellation, and fresh-session restoration.")


if __name__ == "__main__":
    main()
