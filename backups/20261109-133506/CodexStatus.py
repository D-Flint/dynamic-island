"""Follow one existing Codex CLI session's lifecycle; emit status JSON for QML.

Read-only, local, and stdlib-only. Never starts/resumes a thread or reads auth.
The binding pins a session ID and rollout path, rather than guessing from mtimes.
"""
import argparse
import json
from pathlib import Path
import time


class SessionFollower:
    def __init__(self, thread_id, path):
        self.thread_id = thread_id
        self.path = Path(path)
        self.identity = None
        self.offset = 0
        self.phase = "inactive"
        self.turn_id = None
        self.waiting = set()
        self.five_hour = None

    def apply(self, event):
        payload = event.get("payload") or {}
        kind = payload.get("type")
        if event.get("type") == "event_msg":
            if kind == "token_count":
                limits = payload.get("rate_limits") or {}
                primary = limits.get("primary") or {}
                used = primary.get("used_percent")
                reset = primary.get("resets_at")
                if (primary.get("window_minutes") == 300 and isinstance(used, (int, float))
                        and not isinstance(used, bool) and 0 <= used <= 100
                        and isinstance(reset, (int, float)) and reset > 0):
                    self.five_hour = {"remaining": round(100 - used), "resetsAt": reset}
            if kind == "task_started":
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
            self.five_hour = None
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
        except (OSError, ValueError, KeyError, TypeError):
            follower = None
            phase = "offline"
        limit = follower.five_hour if follower else None
        if limit and limit["resetsAt"] <= time.time():
            limit = None  # Wait for a fresh server-reported window.
        snapshot = {"threadId": thread_id, "phase": phase, "title": title, "fiveHour": limit}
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
