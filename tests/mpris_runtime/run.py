"""Use a private D-Bus session to test real Quickshell MPRIS transport.

Runs `player.py` and `shell.qml` inside `dbus-run-session` and asserts that
MusicView controls emit the expected MPRIS method and property sequence.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent


def inner(directory):
    """Stage MusicView QML, start the mock MPRIS service, and assert logged D-Bus calls."""
    # Copy MusicView and mock Commons imports into an offscreen Quickshell tree.
    root = HERE.parents[1]
    config = Path(directory) / "config"
    config.mkdir()
    for path in (HERE / "shell.qml", root / "src/music/MusicView.qml", root / "src/music/MusicModel.js", root / "src/shell/IslandButton.qml"):
        shutil.copy2(path, config)
    imports = config / "imports/qs/Commons"
    imports.parent.mkdir(parents=True)
    shutil.copytree(root / "tests/music/imports/qs/Commons", imports)
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_RUNTIME_DIR=directory,
               QML_IMPORT_PATH=str(config / "imports"), ISLAND_MPRIS_LOG=str(Path(directory) / "events"))
    env.pop("QT_QPA_PLATFORMTHEME", None)
    # Start the private MPRIS player, run the QML driver, and verify the logged
    # D-Bus event sequence before terminating the background service.
    service = subprocess.Popen([sys.executable, str(HERE / "player.py")], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        time.sleep(.4)
        if service.poll() is not None:
            raise RuntimeError(service.stderr.read().decode())
        result = subprocess.run(["quickshell", "-p", str(config / "shell.qml"), "--no-color"], env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=12)
        if result.returncode or "MPRIS_RUNTIME_PASS" not in result.stdout:
            raise AssertionError(result.stdout)
        deadline = time.monotonic() + 3
        path = Path(env["ISLAND_MPRIS_LOG"])
        # Absolute jumps include the track ID and precede the existing transport checks.
        expected = ["SetPosition:/test/track:20000000", "SetPosition:/test/track:30000000",
                    "Play", "Pause", "Next", "Previous", "Seek:5000000", "Shuffle:1", "LoopStatus:Playlist"]
        while time.monotonic() < deadline:
            lines = path.read_text().splitlines() if path.exists() else []
            if len(lines) >= len(expected):
                break
            time.sleep(.05)
        assert lines == expected, lines
        print("PASS: Music view handlers send transport, seek, shuffle and repeat to an isolated MPRIS player")
    finally:
        service.terminate()
        service.wait(timeout=3)


if __name__ == "__main__":
    # Outer invocation allocates a private runtime dir and re-executes inside
    # dbus-run-session; inner invocation runs the test inside that bus.
    if len(sys.argv) > 1:
        inner(sys.argv[1])
    else:
        with tempfile.TemporaryDirectory(prefix="island-mpris-") as temporary:
            os.chmod(temporary, 0o700)
            subprocess.run(["dbus-run-session", "--", sys.executable, __file__, temporary], check=True)
