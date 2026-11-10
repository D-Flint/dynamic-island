"""Local harness status bridge and follower. No model calls or transcript discovery."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import tempfile
import time

from CodexStatus import SessionFollower


PHASES = {"working", "waiting", "ready", "interrupted", "error", "inactive", "offline"}
LABELS = {"codex": "Codex", "opencode": "OpenCode", "commandcode": "Command Code",
          "antigravity": "Antigravity", "claude": "Claude Code", "gemini": "Gemini CLI"}


def state_directory():
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "omarchy/island-agents"


def validate_identity(provider, session_id):
    if not isinstance(provider, str) or not re.fullmatch(r"[a-z][a-z0-9-]{0,39}", provider):
        raise ValueError("Invalid provider")
    if not isinstance(session_id, str) or not 0 < len(session_id) <= 256:
        raise ValueError("Invalid session ID")


def record_path(directory, provider, session_id):
    validate_identity(provider, session_id)
    key = hashlib.sha256((provider + "\0" + session_id).encode()).hexdigest()
    return directory / (key + ".json")


def read_json(path):
    with path.open("rb") as stream:
        raw = stream.read(16385)
    if len(raw) > 16384:
        raise ValueError("Status too large")
    result = json.loads(raw)
    if not isinstance(result, dict):
        raise ValueError("Expected object")
    return result


def publish(directory, provider, session_id, phase, title="", owner_pid=None, ttl=90):
    target = record_path(directory, provider, session_id)
    if phase not in PHASES:
        raise ValueError("Invalid phase")
    now = time.time()
    record = dict(provider=provider, sessionId=session_id, phase=phase, title=str(title)[:180],
                  updatedAt=now, changedAt=now, ttl=ttl, ownerPid=owner_pid)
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
    provider, session_id = record["provider"], record["sessionId"]
    validate_identity(provider, session_id)
    phase = record["phase"]
    if phase not in PHASES:
        raise ValueError("Invalid phase")
    updated, changed, ttl = (record[k] for k in ("updatedAt", "changedAt", "ttl"))
    if any(isinstance(n, bool) or not isinstance(n, (float, int)) or not math.isfinite(n)
           for n in (updated, changed, ttl)) or not 1 <= ttl <= 86400:
        raise ValueError("Invalid timestamps")
    if updated > now + 5 or changed > updated + 5:
        raise ValueError("Future status")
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
    if dead or now - updated > ttl:
        phase = "offline"
    return dict(provider=provider, providerLabel=LABELS.get(provider, provider), sessionId=session_id,
                threadId=session_id, phase=phase, title=str(record.get("title") or "")[:180],
                changedAt=changed)


class AgentFollower:
    def __init__(self, directory, binding, selection):
        self.directory, self.binding, self.selection = directory, binding, selection
        self.codex = None
        self.codex_status = None
        self.codex_changed = 0

    def codex_snapshot(self, now):
        session_id, title = "", ""
        try:
            binding = read_json(self.binding)
            session_id, path = binding["threadId"], binding["rolloutPath"]
            validate_identity("codex", session_id)
            title = str(binding.get("title") or "")[:180]
            if self.codex is None or (self.codex.thread_id, str(self.codex.path)) != (session_id, path):
                self.codex = SessionFollower(session_id, path)
                self.codex_status = None
            phase = self.codex.poll()
            status = (session_id, phase)
            if status != self.codex_status:
                self.codex_changed = self.codex.path.stat().st_mtime if self.codex_status is None else now
                self.codex_status = status
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            self.codex = None
            phase = "offline"
        return dict(provider="codex", providerLabel="Codex", sessionId=session_id, threadId=session_id,
                    phase=phase, title=title, changedAt=self.codex_changed)

    def snapshots(self, now=None):
        now = time.time() if now is None else now
        snapshots = [self.codex_snapshot(now)]
        for path in self.directory.glob("*.json"):
            try:
                record = read_json(path)
                if record_path(self.directory, record["provider"], record["sessionId"]) != path:
                    continue
                snapshots.append(normalize(record, now))
            except (OSError, ValueError, KeyError, TypeError):
                continue
        return snapshots

    def poll(self, now=None, include_snapshots=False):
        now = time.time() if now is None else now
        snapshots = self.snapshots(now)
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
            selected = max(snapshots, key=lambda s: (s["phase"] in ("working", "waiting"),
                           s["phase"] != "offline", s.get("changedAt", 0)))
        except (OSError, ValueError, KeyError, TypeError):
            selected = dict(provider="", providerLabel="", sessionId="", threadId="",
                            phase="offline", title="")
        result = {k: v for k, v in selected.items() if k != "changedAt"}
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
        else:
            sub.add_argument("--event", required=True)
    args = parser.parse_args()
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
        publish(args.directory, args.provider, args.session, args.phase, args.title, args.owner_pid, args.ttl)
    else:
        # Observational hooks must never block or change the harness's decision.
        import sys
        try:
            raw = sys.stdin.buffer.read(1048577)
            if len(raw) > 1048576:
                raise ValueError("Hook input too large")
            session_id, phase = hook_status(args.provider, args.event, json.loads(raw))
            if phase:
                publish(args.directory, args.provider, session_id, phase, ttl=3600)
        except (OSError, ValueError, TypeError, AttributeError):
            pass
        if args.provider == "antigravity":
            print(json.dumps({"decision": "stop"} if args.event == "Stop" else {}))


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
