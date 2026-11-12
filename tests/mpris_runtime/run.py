"""Use a private D-Bus session to test real Quickshell MPRIS transport."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent


def inner(directory):
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_RUNTIME_DIR=directory,
               ISLAND_MPRIS_LOG=str(Path(directory) / "events"))
    env.pop("QT_QPA_PLATFORMTHEME", None)
    service = subprocess.Popen([sys.executable, str(HERE / "player.py")], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        time.sleep(.4)
        if service.poll() is not None:
            raise RuntimeError(service.stderr.read().decode())
        result = subprocess.run(["quickshell", "-p", str(HERE / "shell.qml"), "--no-color"], env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=12)
        if result.returncode or "MPRIS_RUNTIME_PASS" not in result.stdout:
            raise AssertionError(result.stdout)
        deadline = time.monotonic() + 3
        path = Path(env["ISLAND_MPRIS_LOG"])
        while time.monotonic() < deadline:
            lines = path.read_text().splitlines() if path.exists() else []
            if len(lines) >= 5:
                break
            time.sleep(.05)
        assert lines == ["Play", "Pause", "Next", "Previous", "Seek:5000000"], lines
        print("PASS: isolated MPRIS player receives play, pause, next, previous and seek")
    finally:
        service.terminate()
        service.wait(timeout=3)


if __name__ == "__main__":
    if len(sys.argv) > 1:
        inner(sys.argv[1])
    else:
        with tempfile.TemporaryDirectory(prefix="island-mpris-") as temporary:
            os.chmod(temporary, 0o700)
            subprocess.run(["dbus-run-session", "--", sys.executable, __file__, temporary], check=True)
