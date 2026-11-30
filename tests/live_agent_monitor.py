"""Check the desktop agent monitor across the Island toggle and retry delay."""

import json
import os
from pathlib import Path
import re
import signal
import subprocess
import time


FOLLOWER = Path.home() / ".config/omarchy/plugins/d-flint.osd/AgentStatus.py"


def island(action):
    return subprocess.check_output(["omarchy-shell", "island", action], text=True).strip()


def enabled():
    return json.loads(island("state"))["islandEnabled"]


def monitor_pids():
    pattern = rf"^(/usr/bin/)?python3 -u {re.escape(str(FOLLOWER))} follow --snapshots$"
    result = subprocess.run(["pgrep", "-u", str(os.getuid()), "-f", pattern], capture_output=True, text=True)
    if result.returncode != 1:
        result.check_returncode()
    return [int(pid) for pid in result.stdout.split()]


def wait_for_monitor(expected):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        pids = monitor_pids()
        if len(pids) == int(expected):
            return pids
        time.sleep(0.1)
    raise AssertionError(f"Expected {int(expected)} agent monitor process, found {pids}")


def main():
    original = enabled()
    try:
        wait_for_monitor(original)
        if original:
            island("keyboard")
            wait_for_monitor(False)
        island("keyboard")
        (first_pid,) = wait_for_monitor(True)

        # Terminate only the installed plugin's poller to verify its normal retry.
        os.kill(first_pid, signal.SIGTERM)
        wait_for_monitor(False)
        (second_pid,) = wait_for_monitor(True)
        assert second_pid != first_pid

        os.kill(second_pid, signal.SIGTERM)
        wait_for_monitor(False)
        island("keyboard")
        assert not enabled()
        # A retry queued before the toggle must stay canceled after five seconds.
        time.sleep(5.5)
        assert not monitor_pids(), "Agent monitor restarted while the island was disabled"

        island("keyboard")
        wait_for_monitor(True)
        island("keyboard")
        wait_for_monitor(False)
    finally:
        if enabled() != original:
            island("keyboard")
        wait_for_monitor(original)
    print("PASS: agent monitor toggle, retry, retry cancellation, and original state restored")


if __name__ == "__main__":
    main()
