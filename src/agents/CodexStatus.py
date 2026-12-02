"""Follow local Codex CLI sessions from bindings and open logs; emit status data.

Read-only, local, and stdlib-only. Never starts/resumes a thread or reads auth.
The optional binding pins a session ID and rollout path, while live discovery
finds currently open rollout logs from local Codex process descriptors.
"""
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import re


def _plain(value, limit=180):
    """Single-line, bounded display text for bound Codex titles."""
    if not isinstance(value, str):
        return ""
    return " ".join(re.sub(r"[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]", " ", value).split())[:limit]


def _read_binding(path):
    """Read a bounded JSON object from a local Codex session binding file."""
    with path.open("rb") as stream:
        raw = stream.read(16385)
    if len(raw) > 16384:
        raise ValueError("Binding too large")
    result = json.loads(raw)
    if not isinstance(result, dict):
        raise ValueError("Expected object")
    return result


def _valid_session_id(value):
    """Return True if value is a non-empty, bounded session identifier without NUL bytes."""
    return isinstance(value, str) and 0 < len(value) <= 256 and "\0" not in value


def scan_codex_sessions(bound_path=None, *, discover=True, proc_root=Path("/proc"), home=None):
    """Read bound liveness and discoverable rollout paths in one process traversal."""
    # Resolve the discoverable rollout root and optional bound rollout stat before scanning /proc.
    sessions = ((Path(home) if home is not None else Path.home()) / ".codex" / "sessions").resolve() if discover else None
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
    # Inspect open file descriptors across running Codex processes for bound liveness and live logs.
    for process in processes:
        if not process.name.isdecimal():
            continue
        try:
            if Path(os.readlink(process / "exe")).name != "codex":
                continue
            for descriptor in (process / "fd").iterdir():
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
                            and path.name.startswith("rollout-") and path.suffix == ".jsonl"):
                        found.add(str(path))
        except OSError:
            continue  # Processes and descriptors can disappear during the scan.
    return bound_open, found


class SessionFollower:
    """Incrementally tail a Codex rollout JSONL file and track its phase and rate limits."""

    def __init__(self, thread_id, path):
        """Initialize incremental file identity, byte offset, phase, and limit state."""
        self.thread_id = thread_id
        self.path = Path(path)
        self.identity = None
        self.offset = 0
        self.phase = "inactive"
        self.turn_id = None
        self.waiting = set()
        self.limits = []

    def apply(self, event):
        """Apply a single parsed Codex rollout event to the follower's phase and limits."""
        payload = event.get("payload") or {}
        kind = payload.get("type")
        if event.get("type") == "event_msg":
            # Parse rate-limit snapshots and turn lifecycle transitions from event messages.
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
                    # Emit the full normalized limit schema expected by AgentStatus consumers.
                    limit = {
                        "window": window,
                        "source": "Codex session rate limits",
                        "usedPercent": used,
                        "remainingPercent": None,
                        "remainingAllowance": "",
                        "resetAt": "",
                    }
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
        """Tail newly appended complete lines from the rollout log and return the current phase."""
        stat = self.path.stat()
        identity = (stat.st_dev, stat.st_ino)
        if identity == self.identity and stat.st_size == self.offset:
            return "waiting" if self.waiting and self.phase == "working" else self.phase
        # Reset tracked state when the rollout file is rotated or truncated.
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


class CodexFollower:
    """Track an optional bound Codex session and live open Codex rollout logs."""

    def __init__(self, binding, proc_root=Path("/proc"), home=None):
        """Configure the optional session binding file, /proc root, and follower caches."""
        self.binding = Path(binding) if binding is not None else None
        self.proc_root = Path(proc_root)
        self.home = Path(home) if home is not None else None
        self.bound = None
        self.bound_status = None
        self.bound_changed = 0
        self.live = {}

    def snapshots(self, now, limit):
        """Return normalized snapshots for the bound session and live open Codex logs."""
        # Poll the optional bound Codex session binding if present and valid.
        session_id = ""
        title = ""
        bound_path = None
        bound_phase = "offline"
        if self.binding is not None:
            try:
                binding = _read_binding(self.binding)
                candidate_id = binding["threadId"]
                path = binding["rolloutPath"]
                if not _valid_session_id(candidate_id) or not isinstance(path, str) or not path:
                    raise ValueError("Invalid session binding")
                # Assign identity only after validation so invalid IDs never emit offline rows.
                session_id = candidate_id
                title = _plain(binding.get("title"))
                if self.bound is None or (self.bound.thread_id, str(self.bound.path)) != (session_id, path):
                    self.bound = SessionFollower(session_id, path)
                    self.bound_status = None
                bound_phase = self.bound.poll()
                bound_path = path
            except (OSError, ValueError, KeyError, TypeError, AttributeError):
                self.bound = None
                self.bound_status = None
                bound_phase = "offline"
                bound_path = None

        # Share one /proc traversal for both exact-inode bound liveness and live discovery.
        bound_open, open_logs = scan_codex_sessions(
            bound_path, discover=True, proc_root=self.proc_root, home=self.home
        )

        # Build the bound session snapshot when a bound thread ID is configured.
        bound_snapshot = None
        if session_id:
            if self.bound is not None:
                if not bound_open:
                    bound_phase = "offline"
                status = (session_id, bound_phase)
                if status != self.bound_status:
                    if self.bound_status is None:
                        try:
                            changed = self.bound.path.stat().st_mtime
                        except OSError:
                            changed = now
                    else:
                        changed = now
                    self.bound_changed = changed
                    self.bound_status = status
                limits = [dict(row) for row in self.bound.limits] if bound_phase != "offline" else []
                disconnected = "session-closed" if bound_phase == "offline" else ""
            else:
                bound_phase = "offline"
                limits = []
                disconnected = "source-unavailable"
            # Keep reset evidence; the UI marks expired readings as awaiting update.
            bound_snapshot = dict(
                provider="codex",
                providerLabel="Codex",
                sessionId=session_id,
                threadId=session_id,
                phase=bound_phase,
                title=title,
                changedAt=self.bound_changed,
                metadata={"limits": limits} if limits else {},
                source="Bound Codex lifecycle",
                disconnected=disconnected,
            )

        # Poll discovered live rollout logs, skipping guardian subagents, idle subagents, and bound duplicates.
        live = {}
        rows = []
        for path in sorted(open_logs)[:max(0, limit)]:
            try:
                entry = self.live.get(path)
                if entry is None:
                    with open(path, "rb") as stream:
                        first = stream.readline(65537)
                    if len(first) > 65536 or not first.endswith(b"\n"):
                        continue
                    header = json.loads(first)
                    payload = header.get("payload")
                    if header.get("type") != "session_meta" or not isinstance(payload, dict):
                        continue
                    source = payload.get("source")
                    subagent = source.get("subagent") if isinstance(source, dict) else None
                    if isinstance(subagent, dict) and subagent.get("other") == "guardian":
                        continue
                    live_id = payload.get("id")
                    if not _valid_session_id(live_id):
                        continue
                    entry = {
                        "follower": SessionFollower(live_id, path),
                        "phase": None,
                        "changed": 0,
                        "subagent": subagent is not None,
                    }
                follower = entry["follower"]
                phase = follower.poll()
                if phase != entry["phase"]:
                    entry["changed"] = now if entry["phase"] is not None else follower.path.stat().st_mtime
                    entry["phase"] = phase
                live[path] = entry
                if entry["subagent"] and phase not in ("working", "waiting", "error"):
                    continue
                if bound_snapshot is not None and follower.thread_id == bound_snapshot["sessionId"]:
                    continue
                limits = [dict(row) for row in follower.limits]
                rows.append(dict(
                    provider="codex",
                    providerLabel="Codex",
                    sessionId=follower.thread_id,
                    threadId=follower.thread_id,
                    phase=phase,
                    title="",
                    changedAt=entry["changed"],
                    metadata={"limits": limits} if limits else {},
                    source="Live Codex lifecycle",
                    disconnected="",
                ))
            except (OSError, ValueError, KeyError, TypeError, AttributeError):
                continue
        self.live = live
        if bound_snapshot is not None:
            rows.append(bound_snapshot)
        return rows
