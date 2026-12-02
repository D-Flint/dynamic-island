"""Exercise real Quickshell file and process APIs in an isolated temporary home.

Runs TimerState.qml across three offscreen Quickshell invocations (create,
resume, verify), confirms single completion notification dispatch via a
notify-send wrapper, and verifies arrival in the live island notification list.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
title = "Island timer test " + uuid.uuid4().hex


def ipc(*args):
    """Invoke `omarchy-shell` IPC and return its stripped stdout."""
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


# Require an idle, collapsed live island with DND off so the completion notice
# reaches the real daemon cleanly without unrelated interference.
original = json.loads(ipc("island", "state"))
if original["expanded"] or original["hovered"] or original["transientNotification"] or ipc("notifications", "isDnd") != "off":
    raise SystemExit("Island must be collapsed, unhovered and idle, with DND off")
try:
    with tempfile.TemporaryDirectory(prefix="island-timer-") as tmp:
        # Stage an isolated HOME/XDG_RUNTIME_DIR with TimerState.qml, shell.qml,
        # and a notify-send shim that logs calls and marks alerts --transient.
        home = Path(tmp)
        config = home / "config"
        runtime = home / "runtime"
        binary = home / "bin"
        for directory in (config, runtime, binary, home / ".local/state/omarchy"):
            directory.mkdir(parents=True)
        runtime.chmod(0o700)
        shutil.copy2(ROOT / "src/timer/TimerState.qml", config)
        shutil.copy2(ROOT / "tests/timer_runtime/shell.qml", config)
        wrapper = binary / "notify-send"
        wrapper.write_text('#!/bin/sh\nprintf "sent\\n" >> "$ISLAND_TIMER_TEST_LOG"\nexec /usr/bin/notify-send --transient "$@"\n')
        wrapper.chmod(0o755)
        env = dict(os.environ, HOME=tmp, XDG_RUNTIME_DIR=str(runtime), QT_QPA_PLATFORM="offscreen",
                   PATH=str(binary) + os.pathsep + os.environ["PATH"], ISLAND_TIMER_TEST_TITLE=title,
                   ISLAND_TIMER_TEST_LOG=str(home / "sent.log"))
        env.pop("QT_QPA_PLATFORMTHEME", None)
        timer_file = home / ".local/state/omarchy/island-timer.json"
        # Step through create -> resume -> verify restarts, checking persisted
        # timer phases, single notify-send dispatch, and live island delivery.
        for stage in ("create", "resume", "verify"):
            env["ISLAND_TIMER_TEST_STAGE"] = stage
            result = subprocess.run(["quickshell", "-p", str(config / "shell.qml"), "--no-color"],
                                    env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=12)
            if result.returncode or f"TIMER_RUNTIME_PASS {stage}" not in result.stdout:
                raise AssertionError(result.stdout)
            saved = json.loads(timer_file.read_text())
            assert saved["phase"] == ("paused" if stage == "create" else "completed"), saved
        assert (home / "sent.log").read_text().splitlines() == ["sent"], "Completion should dispatch exactly once"
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            snapshot = json.loads(ipc("island", "state"))
            if any(row["summary"] == title for row in snapshot["notificationItems"]):
                break
            time.sleep(.05)
        else:
            raise AssertionError("Timer completion did not reach the real notification daemon and island")
        print("PASS: real timer file persistence, restart restoration, completion delivery and no duplicate dispatch")
finally:
    # Dismiss the synthetic completion notification from the live daemon.
    ipc("notifications", "dismiss", title)
