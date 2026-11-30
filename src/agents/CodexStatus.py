"""Follow one existing Codex CLI session's lifecycle; emit status JSON for QML.

Read-only, local, and stdlib-only. Never starts/resumes a thread or reads auth.
The binding pins a session ID and rollout path, rather than guessing from mtimes.
"""
import argparse
import json
import math
import os
from datetime import datetime, timezone
from pathlib import Path
import time


def scan_codex_sessions(bound_path=None, *, discover=True, proc_root=Path('/proc')):
    """Read bound liveness and discoverable rollout paths in one process traversal."""
    sessions = (Path.home() / '.codex' / 'sessions').resolve() if discover else None
    target = None
    if bound_path is not None:
        try:
            target = os.stat(bound_path)
        except OSError:
            pass  # A missing binding does not stop automatic discovery.
    found = set()
    bound_open = False
    if target is None and not discover:
        return bound_open, found
    try:
        processes = list(proc_root.iterdir())
    except OSError:
        return bound_open, found
    for process in processes:
        if not process.name.isdecimal():
            continue
        try:
            if Path(os.readlink(process / 'exe')).name != 'codex':
                continue
            for descriptor in (process / 'fd').iterdir():
                # The bound inode may be held through an alternate path outside
                # the discoverable tree, so the two descriptor checks are independent.
                if target is not None and not bound_open:
                    try:
                        opened = descriptor.stat()
                        bound_open = (opened.st_dev, opened.st_ino) == (target.st_dev, target.st_ino)
                        if bound_open and not discover:
                            return bound_open, found
                    except OSError:
                        pass
                if discover:
                    try:
                        path = Path(os.readlink(descriptor))
                    except OSError:
                        continue
                    if (path.is_absolute() and path.is_relative_to(sessions)
                            and path.name.startswith('rollout-') and path.suffix == '.jsonl'):
                        found.add(str(path))
        except OSError:
            continue  # Processes and descriptors can disappear during the scan.
    return bound_open, found


def codex_open_logs(proc_root=Path('/proc')):
    """Find session logs held open by local Codex processes, without scanning history."""
    return scan_codex_sessions(proc_root=proc_root)[1]


def session_is_open(path, proc_root=Path('/proc')):
    """A bound log is live only while a Codex process holds that exact inode."""
    return scan_codex_sessions(path, discover=False, proc_root=proc_root)[0]


class SessionFollower:
    def __init__(self, thread_id, path):
        self.thread_id = thread_id
        self.path = Path(path)
        self.identity = None
        self.offset = 0
        self.phase = "inactive"
        self.turn_id = None
        self.waiting = set()
        self.limits = []

    def apply(self, event):
        payload = event.get("payload") or {}
        kind = payload.get("type")
        if event.get("type") == "event_msg":
            if kind == "token_count" and isinstance(payload.get("rate_limits"), dict):
                limits = []
                for key in ("primary", "secondary"):
                    row = payload["rate_limits"].get(key)
                    if not isinstance(row, dict):
                        continue
                    used, minutes = row.get("used_percent"), row.get("window_minutes")
                    if type(used) not in (int, float) or not math.isfinite(used) or not 0 <= used <= 100:
                        continue
                    window = {300: "5h", 10080: "weekly"}.get(minutes, "unknown") if type(minutes) in (int, float) else "unknown"
                    limit = {"window": window, "source": "Codex session rate limits", "usedPercent": used}
                    try:
                        observed = datetime.fromisoformat(event.get("timestamp", "").replace("Z", "+00:00"))
                        if observed.tzinfo is not None:
                            limit["observedAt"] = observed.astimezone(timezone.utc).isoformat()
                    except (ValueError, TypeError, AttributeError, OverflowError):
                        pass
                    reset = row.get("resets_at")
                    if type(reset) in (int, float) and math.isfinite(reset):
                        try:
                            limit["resetAt"] = datetime.fromtimestamp(reset, timezone.utc).isoformat()
                        except (ValueError, OverflowError, OSError):
                            pass
                    limits.append(limit)
                self.limits = limits
            elif kind == "task_started":
                self.phase = "working"
                self.turn_id = payload.get("turn_id")
                self.waiting.clear()
            elif kind in ("task_complete", "turn_aborted", "task_failed"):
                # A late completion from an older turn must not clear live work.
                if payload.get("turn_id") and self.turn_id and payload["turn_id"] != self.turn_id:
                    return
                self.phase = {"task_complete": "ready", "turn_aborted": "interrupted",
                              "task_failed": "error"}[kind]
                self.waiting.clear()
        elif event.get("type") == "response_item":
            # Blocking questions only. Async questions can coexist with work.
            if kind in ("function_call", "custom_tool_call") and payload.get("name") in (
                    "request_user_input", "functions.request_user_input"):
                self.waiting.add(payload.get("call_id"))
            elif kind in ("function_call_output", "custom_tool_call_output"):
                self.waiting.discard(payload.get("call_id"))

    def poll(self):
        stat = self.path.stat()
        identity = (stat.st_dev, stat.st_ino)
        if identity == self.identity and stat.st_size == self.offset:
            return "waiting" if self.waiting and self.phase == "working" else self.phase
        if identity != self.identity or stat.st_size < self.offset:
            self.offset = 0
            self.phase = "inactive"
            self.turn_id = None
            self.waiting.clear()
            self.limits = []
        with self.path.open("rb") as stream:
            # Verify identity before reading any other session events.
            metadata = json.loads(stream.readline())
            if metadata.get("type") != "session_meta" or metadata["payload"].get("id") != self.thread_id:
                raise ValueError("Session identity mismatch")
            self.identity = identity
            stream.seek(self.offset or stream.tell())
            while True:
                start = stream.tell()
                line = stream.readline()
                if not line:
                    break
                if not line.endswith(b"\n"):
                    stream.seek(start)  # App-server may still be writing this line.
                    break
                try:
                    self.apply(json.loads(line))
                except (ValueError, TypeError, AttributeError):
                    pass  # One malformed record must not hide later lifecycle events.
                self.offset = stream.tell()
        return "waiting" if self.waiting and self.phase == "working" else self.phase


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binding", type=Path, default=Path(__file__).with_name("codex-session.json"))
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args()
    follower = None
    previous = None
    while True:
        thread_id = ""
        title = ""
        try:
            binding = json.loads(args.binding.read_text())
            if not isinstance(binding, dict):
                raise ValueError("Invalid session binding")
            thread_id = binding["threadId"]
            path = binding["rolloutPath"]
            title = str(binding.get("title") or "")[:180]
            if not isinstance(thread_id, str) or not thread_id or len(thread_id) > 128:
                raise ValueError("Invalid thread ID")
            if follower is None or (follower.thread_id, str(follower.path)) != (thread_id, path):
                follower = SessionFollower(thread_id, path)
            phase = follower.poll()
            if not session_is_open(path):
                phase = "offline"
        except (OSError, ValueError, KeyError, TypeError):
            follower = None
            phase = "offline"
        snapshot = {"threadId": thread_id, "phase": phase, "title": title}
        if snapshot != previous:
            print(json.dumps(snapshot), flush=True)
            previous = snapshot
        if args.once:
            return
        time.sleep(.5)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
