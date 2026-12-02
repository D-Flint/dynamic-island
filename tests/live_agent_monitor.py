"""Check the desktop agent monitor across the Island toggle and retry delay.

Exercises the live `omarchy-shell` toggle and installed `AgentStatus.py`
follower process, verifying automatic restart after SIGTERM, retry
cancellation when disabled, and restoration of the original enabled state.
"""

import json
import os
from pathlib import Path
import re
import signal
import subprocess
import time


FOLLOWER = Path.home() / ".config/omarchy/plugins/d-flint.osd/AgentStatus.py"


def island(action):
    """Send an `omarchy-shell island` IPC action and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", "island", action], text=True).strip()


def enabled():
    """Return whether the live island is currently enabled."""
    return json.loads(island("state"))["islandEnabled"]


def monitor_pids():
    """Return PIDs of running `AgentStatus.py follow --snapshots` user processes."""
    pattern = rf"^(/usr/bin/)?python3 -u {re.escape(str(FOLLOWER))} follow --snapshots$"
    result = subprocess.run(["pgrep", "-u", str(os.getuid()), "-f", pattern], capture_output=True, text=True)
    if result.returncode != 1:
        result.check_returncode()
    return [int(pid) for pid in result.stdout.split()]


def wait_for_monitor(expected):
    """Poll until the running monitor process count matches `expected` (0 or 1)."""
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        pids = monitor_pids()
        if len(pids) == int(expected):
            return pids
        time.sleep(0.1)
    raise AssertionError(f"Expected {int(expected)} agent monitor process, found {pids}")


def main():
    """Verify agent monitor start/stop, crash retry, and pending retry cancellation."""
    original = enabled()
    try:
        # Confirm initial monitor state matches the toggle, then cycle to enabled.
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

        # Kill again and immediately disable the island so any queued restart
        # timer must be canceled rather than reviving the poller while disabled.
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
        # Restore the user's original island toggle state and verify monitor count.
        if enabled() != original:
            island("keyboard")
        wait_for_monitor(original)
    print("PASS: agent monitor toggle, retry, retry cancellation, and original state restored")


if __name__ == "__main__":
    main()
