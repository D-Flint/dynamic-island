"""Local harness status bridge and follower for Dynamic Island.

Publishes per-session status records from hooks and CLI reporters, discovers
native local sessions (Codex and Hermes), and exposes bounded snapshots and
active-session selection without model calls or transcript discovery.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import re
import tempfile
import time

from CodexStatus import CodexFollower
from HermesStatus import HermesFollower


# Bridge schema bounds, provider display labels, and Antigravity fallback TTL.
PHASES = {"working", "waiting", "ready", "interrupted", "error", "inactive", "offline"}
LABELS = {"codex": "Codex", "opencode": "OpenCode", "commandcode": "Command Code",
          "antigravity": "Antigravity", "claude": "Claude Code", "gemini": "Gemini CLI", "hermes": "Hermes"}
MAX_SESSIONS = 128
# Antigravity hooks do not provide a heartbeat or reliable session-end event.
# A finished turn alone cannot establish that its conversation is still open.
ANTIGRAVITY_TERMINAL_TTL = 120


def plain(value, limit=180):
    """Single-line, bounded display metadata. Never stringify nested payloads."""
    if not isinstance(value, str):
        return ""
    return " ".join(re.sub(r"[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]", " ", value).split())[:limit]


def percent(value):
    """Return a finite percentage in [0, 100], or None for invalid values."""
    return value if type(value) in (int, float) and math.isfinite(value) and 0 <= value <= 100 else None


def metadata(value):
    """Only explicitly supplied, opt-in display fields cross the bridge.

    There are deliberately no commands, URLs, paths to open, prompts or outputs.
    Project/context are display labels; reporters must redact them before opt-in.
    """
    if not isinstance(value, dict):
        return {}
    # Extract bounded opt-in display labels and optional activity state.
    result = {k: plain(value.get(k), limit) for k, limit in
              (("name", 60), ("model", 80), ("project", 100), ("action", 160),
               ("tool", 60), ("context", 160)) if plain(value.get(k), limit)}
    if value.get("activity") in ("thinking", "executing"):
        result["activity"] = value["activity"]
    # Normalize attributed quota/rate-limit entries and UTC timestamps.
    limits = []
    rows = value.get("limits", [])
    for row in rows[:16] if isinstance(rows, list) else []:
        if not isinstance(row, dict):
            continue
        source = plain(row.get("source"), 80)
        if not source:
            continue  # Unattributed usage is not provider telemetry.
        limit = dict(window=plain(row.get("window"), 40) or "unknown", source=source,
                     usedPercent=percent(row.get("usedPercent")),
                     remainingPercent=percent(row.get("remainingPercent")))
        limit["remainingAllowance"] = plain(row.get("remainingAllowance"), 60)
        limit["resetAt"] = ""
        try:
            reset = datetime.fromisoformat(row.get("resetAt", "").replace("Z", "+00:00"))
            if reset.tzinfo is not None:
                limit["resetAt"] = reset.astimezone(timezone.utc).isoformat()
        except (ValueError, TypeError, AttributeError, OverflowError):
            pass
        # Optional ISO timestamp belongs to the quota observation, never publish().
        try:
            observed = datetime.fromisoformat(row.get("observedAt", "").replace("Z", "+00:00"))
            if observed.tzinfo is not None:
                limit["observedAt"] = observed.astimezone(timezone.utc).isoformat()
        except (ValueError, TypeError, AttributeError, OverflowError):
            pass
        if (limit["usedPercent"] is not None or limit["remainingPercent"] is not None
                or limit["resetAt"] or limit["remainingAllowance"]):
            limits.append(limit)
    if limits:
        result["limits"] = limits
    return result


def state_directory():
    """Return the XDG state directory holding per-session agent status files."""
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "omarchy/island-agents"


def validate_identity(provider, session_id):
    """Validate provider slug format and bounded session identifier length."""
    if not isinstance(provider, str) or not re.fullmatch(r"[a-z][a-z0-9-]{0,39}", provider):
        raise ValueError("Invalid provider")
    if not isinstance(session_id, str) or not 0 < len(session_id) <= 256:
        raise ValueError("Invalid session ID")


def record_path(directory, provider, session_id):
    """Compute the deterministic hashed snapshot path for a provider session."""
    validate_identity(provider, session_id)
    key = hashlib.sha256((provider + "\0" + session_id).encode()).hexdigest()
    return directory / (key + ".json")


def read_json(path):
    """Read and parse a size-bounded JSON object from a local status file."""
    with path.open("rb") as stream:
        raw = stream.read(16385)
    if len(raw) > 16384:
        raise ValueError("Status too large")
    result = json.loads(raw)
    if not isinstance(result, dict):
        raise ValueError("Expected object")
    return result


def publish(directory, provider, session_id, phase, title="", owner_pid=None, ttl=90, display=None):
    """Validate status inputs and atomically write a session snapshot to disk."""
    target = record_path(directory, provider, session_id)
    if phase not in PHASES:
        raise ValueError("Invalid phase")
    now = time.time()
    if type(ttl) not in (int, float) or not math.isfinite(ttl) or not 1 <= ttl <= 86400:
        raise ValueError("Invalid TTL")
    if owner_pid is not None and (type(owner_pid) is not int or owner_pid <= 0):
        raise ValueError("Invalid process")
    clean = metadata(display)
    # Preserve changedAt when re-reporting or heartbeating the same phase.
    changed = now
    try:
        previous = read_json(target)
        if previous.get("phase") == phase:
            changed = normalize(previous, now)["changedAt"]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    record = dict(provider=provider, sessionId=session_id, phase=phase, title=plain(title),
                  updatedAt=now, changedAt=changed, ttl=ttl, ownerPid=owner_pid, metadata=clean)
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    # Each session has its own atomic snapshot: partial writes and other providers
    # cannot corrupt or complete this session's work.
    fd, name = tempfile.mkstemp(dir=directory, prefix=".status-")
    try:
        with os.fdopen(fd, "w") as out:
            json.dump(record, out)
        os.replace(name, target)
    finally:
        Path(name).unlink(missing_ok=True)


def normalize(record, now):
    """Validate snapshot timestamps/PID liveness and build a normalized status row."""
    provider, session_id = record["provider"], record["sessionId"]
    validate_identity(provider, session_id)
    phase = record["phase"]
    if phase not in PHASES:
        raise ValueError("Invalid phase")
    updated, changed, ttl = (record[k] for k in ("updatedAt", "changedAt", "ttl"))
    if any(isinstance(n, bool) or not isinstance(n, (float, int)) or not math.isfinite(n)
           for n in (updated, changed, ttl)) or not 1 <= ttl <= 86400:
        raise ValueError("Invalid timestamps")
    if min(updated, changed) < 0 or updated > now + 5 or changed > updated + 5:
        raise ValueError("Future status")
    # Verify optional owner process liveness and apply TTL expiration rules.
    pid = record.get("ownerPid")
    dead = False
    if pid is not None:
        if type(pid) is not int or pid <= 0:
            raise ValueError("Invalid process")
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            dead = True
        except PermissionError:
            pass
    if provider == "antigravity" and pid is None and phase in ("ready", "interrupted", "error", "inactive"):
        ttl = min(ttl, ANTIGRAVITY_TERMINAL_TTL)
    disconnected = "process-exited" if dead else "expired" if now - updated > ttl else "reported" if phase == "offline" else ""
    if disconnected:
        phase = "offline"
    return dict(provider=provider, providerLabel=LABELS.get(provider, provider), sessionId=session_id,
                threadId=session_id, phase=phase, title=plain(record.get("title")),
                changedAt=changed, updatedAt=updated, disconnected=disconnected,
                metadata=metadata(record.get("metadata")) if phase != "offline" else {},
                source="Local bridge · " + LABELS.get(provider, provider))


class AgentFollower:
    """Aggregate bridge files and native providers into deduplicated session snapshots."""

    def __init__(self, directory, binding, selection, *, providers=None):
        """Initialize state paths, provider followers, and per-session timeline cache."""
        self.directory, self.binding, self.selection = directory, binding, selection
        # Allow tests to inject isolated provider readers while defaulting to local discovery.
        self.providers = tuple(providers) if providers is not None else (HermesFollower(), CodexFollower(binding))
        self.observed = {}

    def snapshots(self, now=None):
        """Collect normalized bridge and native snapshots and append recent timeline transitions."""
        now = time.time() if now is None else now
        snapshots = []
        # Bound local scanning and output independently of malformed reporters.
        for path in sorted(self.directory.glob("*.json"))[:MAX_SESSIONS]:
            try:
                record = read_json(path)
                if record_path(self.directory, record["provider"], record["sessionId"]) != path:
                    continue
                snapshots.append(normalize(record, now))
            except (OSError, ValueError, KeyError, TypeError):
                continue
        # Native providers run after bridge records so bound Codex snapshots take precedence over duplicates.
        for provider in self.providers:
            snapshots.extend(provider.snapshots(now, MAX_SESSIONS))
        # One identity per session across bridge records and native providers.
        unique = {(s["provider"], s["sessionId"]): s for s in snapshots if s.get("sessionId")}
        rows = list(unique.values())
        # Record up to 12 observed phase/action/tool transitions per live session.
        for row in rows:
            key = (row["provider"], row["sessionId"])
            signature = (row["phase"], row.get("metadata", {}).get("action", ""), row.get("metadata", {}).get("tool", ""))
            previous = self.observed.get(key)
            timeline = previous[1][:] if previous else []
            if not previous or signature != previous[0]:
                timeline.append(dict(phase=row["phase"], action=signature[1], tool=signature[2],
                                     at=now if previous or row["phase"] == "offline" else row["changedAt"]))
            row["timeline"] = timeline[-12:]
            self.observed[key] = (signature, row["timeline"])
        self.observed = {key: value for key, value in self.observed.items() if key in unique}
        return rows

    def poll(self, now=None, include_snapshots=False):
        """Resolve the active session (manual pin or automatic priority) and return its payload."""
        now = time.time() if now is None else now
        snapshots = self.snapshots(now)
        mode = "manual"
        try:
            selection = read_json(self.selection)
            provider, session_id = selection["provider"], selection["sessionId"]
            validate_identity(provider, session_id)
            selected = next((s for s in snapshots if (s["provider"], s["sessionId"]) ==
                             (provider, session_id)), None)
            if selected is None:
                selected = dict(provider=provider, providerLabel=LABELS.get(provider, provider),
                                sessionId=session_id, threadId=session_id, phase="offline", title="")
        except FileNotFoundError:
            # Prefer live work, then the latest status transition. Heartbeats do
            # not steal selection. A pin always takes priority over auto mode.
            mode = "auto"
            selected = max(snapshots, key=lambda s: (s["phase"] in ("working", "waiting"),
                           s["phase"] != "offline", s.get("changedAt", 0)), default={
                               "provider": "", "sessionId": "", "threadId": "", "phase": "offline", "title": ""})
        except (OSError, ValueError, KeyError, TypeError):
            mode = "invalid"
            selected = dict(provider="", providerLabel="", sessionId="", threadId="",
                            phase="offline", title="")
        result = {k: v for k, v in selected.items() if k != "changedAt"}
        result["selectionMode"] = mode
        if include_snapshots:
            result["snapshots"] = [{k: v for k, v in s.items() if k != "changedAt"} for s in snapshots]
        return result


def hook_status(provider, event, payload):
    """Translate documented command hooks; ignore prompts, paths and tool output."""
    if not isinstance(payload, dict):
        raise ValueError("Invalid hook input")
    if provider == "antigravity" and event == "PreToolUse":
        raise ValueError("Antigravity permission hooks are intentionally unsupported")
    session_id = payload.get("conversationId") if provider == "antigravity" else payload.get("session_id")
    tool = payload.get("toolCall", {}).get("name") if provider == "antigravity" else payload.get("tool_name")
    phase = {"SessionStart": "inactive", "UserPromptSubmit": "working", "PreInvocation": "working",
             "PreToolUse": "working", "PostToolUse": "working", "PermissionRequest": "waiting",
             "Stop": "ready", "SessionEnd": "offline", "StopFailure": "error"}.get(event)
    if event == "PreToolUse" and tool in ("ask_question", "ask_user_question", "AskUserQuestion"):
        phase = "waiting"
    if provider == "antigravity" and event == "Stop":
        reason = payload.get("terminationReason")
        if payload.get("error") or reason == "error":
            phase = "error"
        elif reason in ("interrupted", "cancelled", "user_cancelled"):
            phase = "interrupted"
        elif payload.get("fullyIdle") is False:
            phase = "working"
        elif reason and reason != "model_stop":
            phase = "interrupted"
    return session_id, phase


def main():
    """CLI entry point for following, selecting, listing, and reporting agent status."""
    # Define subcommands for polling (`follow`), selection (`select`, `auto`), and reporting (`list`, `report`, `hook`).
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=state_directory())
    commands = parser.add_subparsers(dest="command", required=True)
    follow = commands.add_parser("follow")
    follow.add_argument("--binding", type=Path, default=Path(__file__).with_name("codex-session.json"))
    follow.add_argument("--selection", type=Path)
    follow.add_argument("--once", action="store_true")
    follow.add_argument("--snapshots", action="store_true", help="Include all local agent snapshots for consolidation")
    select = commands.add_parser("select", help="Pin one provider/session")
    select.add_argument("--provider", required=True)
    select.add_argument("--session", required=True)
    commands.add_parser("auto", help="Follow the latest active session")
    list_cmd = commands.add_parser("list", help="List all local agent snapshots as JSON")
    list_cmd.add_argument("--binding", type=Path, default=Path(__file__).with_name("codex-session.json"))
    for name in ("report", "hook"):
        sub = commands.add_parser(name)
        sub.add_argument("--provider", required=True)
        if name == "report":
            sub.add_argument("--session", required=True)
            sub.add_argument("--phase", required=True, choices=sorted(PHASES))
            sub.add_argument("--title", default="")
            sub.add_argument("--owner-pid", type=int)
            sub.add_argument("--ttl", type=int, default=90)
            sub.add_argument("--metadata-json", default="", help="Opt-in redacted display labels and attributed limits; no execution actions")
        else:
            sub.add_argument("--event", required=True)
    args = parser.parse_args()
    # Dispatch the requested bridge operation.
    if args.command == "follow":
        follower, previous = AgentFollower(args.directory, args.binding, args.selection or args.directory / "selection"), None
        while True:
            snapshot = follower.poll(include_snapshots=getattr(args, "snapshots", False))
            if snapshot != previous:
                print(json.dumps(snapshot), flush=True)
                previous = snapshot
            if args.once:
                break
            time.sleep(.5)
    elif args.command == "auto":
        (args.directory / "selection").unlink(missing_ok=True)
    elif args.command == "select":
        validate_identity(args.provider, args.session)
        args.directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        fd, name = tempfile.mkstemp(dir=args.directory, prefix=".selection-")
        try:
            with os.fdopen(fd, "w") as out:
                json.dump({"provider": args.provider, "sessionId": args.session}, out)
            os.replace(name, args.directory / "selection")
        finally:
            Path(name).unlink(missing_ok=True)
    elif args.command == "list":
        follower = AgentFollower(args.directory, args.binding, args.directory / "selection")
        print(json.dumps([{k: v for k, v in s.items() if k != "changedAt"} for s in follower.snapshots()]))
    elif args.command == "report":
        if not 1 <= args.ttl <= 86400:
            parser.error("TTL must be 1–86400 seconds")
        if len(args.metadata_json.encode()) > 8192:
            parser.error("Metadata too large")
        try:
            display = json.loads(args.metadata_json) if args.metadata_json else {}
            if not isinstance(display, dict):
                raise ValueError("Expected object")
        except ValueError:
            parser.error("Metadata must be a JSON object")
        publish(args.directory, args.provider, args.session, args.phase, args.title, args.owner_pid, args.ttl, display)
    else:
        # Observational hooks must never block or change the harness's decision.
        import sys
        try:
            raw = sys.stdin.buffer.read(1048577)
            if len(raw) > 1048576:
                raise ValueError("Hook input too large")
            session_id, phase = hook_status(args.provider, args.event, json.loads(raw))
            if phase:
                # CLI status-line reports include quota and a live owner. Hooks
                # carry neither; retain these while reporting the new phase.
                display, owner = None, None
                if args.provider == "antigravity":
                    try:
                        previous = read_json(record_path(args.directory, args.provider, session_id))
                        owner = previous.get("ownerPid")
                        if type(owner) is not int or owner <= 0:
                            owner = None
                        if owner is not None:
                            os.kill(owner, 0)
                            display = previous.get("metadata")
                    except (OSError, ValueError, TypeError):
                        owner = None
                publish(args.directory, args.provider, session_id, phase, owner_pid=owner,
                        ttl=86400 if owner else 3600, display=display)
        except (OSError, ValueError, TypeError, AttributeError):
            pass
        if args.provider == "antigravity":
            print(json.dumps({"decision": "stop"} if args.event == "Stop" else {}))


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
