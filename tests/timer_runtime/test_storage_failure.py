"""Exercise real FileView save failure in an isolated temporary home.

Blocks `.local` with a regular file so TimerState.qml cannot create its state
directory and verifies that `storageFailed` is reported without writing state.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix="island-timer-failure-") as temporary:
    # Create isolated HOME/runtime directories and plant a file at .local so
    # FileView directory creation fails deterministically.
    home = Path(temporary)
    config, runtime = home / "config", home / "runtime"
    config.mkdir()
    runtime.mkdir(mode=0o700)
    # Block creation of the state directory even if FileView makes parents.
    (home / ".local").write_text("not a directory")
    shutil.copy2(ROOT / "src/timer/TimerState.qml", config)
    shutil.copy2(ROOT / "tests/timer_runtime/shell.qml", config)
    env = dict(os.environ, HOME=temporary, XDG_RUNTIME_DIR=str(runtime),
               QT_QPA_PLATFORM="offscreen", ISLAND_TIMER_TEST_STAGE="storage_failure")
    env.pop("QT_QPA_PLATFORMTHEME", None)
    # Run the offscreen storage_failure stage and assert failure is surfaced
    # without creating island-timer.json.
    result = subprocess.run(["quickshell", "-p", str(config / "shell.qml"), "--no-color"], env=env,
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=10)
    if result.returncode or "TIMER_RUNTIME_PASS storage_failure" not in result.stdout:
        raise AssertionError(result.stdout)
    assert not (home / ".local/state/omarchy/island-timer.json").exists()
print("PASS: real timer storage failure is reported")
