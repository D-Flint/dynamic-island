"""Observe Antigravity CLI's status-line JSON without retaining private input."""
import argparse
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import subprocess
import sys

from AgentStatus import publish, state_directory


def cli_owner():
    pid = os.getppid()
    for _ in range(8):
        try:
            stat = Path(f"/proc/{pid}/stat").read_text()
            name = stat[stat.index('(') + 1:stat.rindex(')')]
            parent = int(stat[stat.rindex(')') + 2:].split()[1])
            if name in ("antigravity", "agy"):
                return pid
            if parent <= 1 or parent == pid:
                break
            pid = parent
        except (OSError, ValueError, IndexError):
            break
    return None


def translate(payload, now=None):
    if not isinstance(payload, dict):
        raise ValueError("Invalid status-line input")
    session = payload.get("conversation_id") or payload.get("session_id")
    if not isinstance(session, str) or not session:
        return None
    state = payload.get("agent_state")
    phase = {"idle": "ready", "working": "working", "tool_use": "working",
             "reviewing": "working", "authenticating": "inactive",
             "initializing": "inactive", "error": "error"}.get(state, "inactive")
    if payload.get("tool_confirmation_pending") is True:
        phase = "waiting"
    model = payload.get("model")
    display = {"model": model.get("display_name") or model.get("id", "")} if isinstance(model, dict) else {}
    observed = datetime.fromtimestamp(now, timezone.utc) if now is not None else datetime.now(timezone.utc)
    limits = []
    quota = payload.get("quota")
    if isinstance(quota, dict):
        for bucket, row in list(quota.items())[:16]:
            if not isinstance(bucket, str) or not isinstance(row, dict) or row.get("disabled") is True:
                continue
            fraction = row.get("remaining_fraction")
            amount = row.get("remaining_amount")
            limit = {"window": bucket, "source": "Antigravity CLI status line", "observedAt": observed.isoformat(),
                     "resetAt": row.get("reset_time", "")}
            if type(fraction) in (int, float) and math.isfinite(fraction) and 0 <= fraction <= 1:
                limit["remainingPercent"] = fraction * 100
            elif type(amount) in (int, float) and math.isfinite(amount) and amount >= 0:
                limit["remainingAllowance"] = str(amount)
            else:
                continue
            limits.append(limit)
    display["limits"] = limits
    return session, phase, display


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--delegate", default="")
    args = parser.parse_args()
    raw = sys.stdin.buffer.read(1048577)
    if len(raw) <= 1048576:
        try:
            result = translate(json.loads(raw))
            if result:
                session, phase, display = result
                owner = cli_owner()
                publish(state_directory(), "antigravity", session, phase, owner_pid=owner,
                        ttl=86400 if owner else 120, display=display)
        except (ValueError, TypeError, OSError, OverflowError):
            pass
    if args.delegate:
        try:
            completed = subprocess.run(args.delegate, shell=True, input=raw, stdout=subprocess.PIPE, timeout=4)
            sys.stdout.buffer.write(completed.stdout)
        except (OSError, subprocess.TimeoutExpired):
            pass


if __name__ == "__main__":
    main()
