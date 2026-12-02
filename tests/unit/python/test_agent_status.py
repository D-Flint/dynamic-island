"""Harness integration tests: verifies AgentStatus, Codex, Hermes, and Antigravity tracking with isolated local state."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from AgentStatus import AgentFollower, hook_status, metadata, normalize, publish, read_json, record_path
from CodexStatus import CodexFollower
from HermesStatus import HermesFollower
from install_harnesses import install


AGENTS_SOURCE = Path(__file__).resolve().parents[3] / "src/agents"


class AgentTests(unittest.TestCase):
    """Integration tests for AgentFollower polling, pinning, expiry, and harness adapters."""

    def setUp(self):
        """Create an isolated temp directory with synthetic proc, sessions, and providers."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.binding = self.directory / "binding"
        self.selection = self.directory / "selection"
        self.proc = self.directory / "proc"
        self.proc.mkdir()
        self.sessions = self.directory / ".codex" / "sessions"
        self.sessions.mkdir(parents=True)
        # Inject isolated Hermes and Codex providers instead of monkey-patching globals.
        self.codex = CodexFollower(self.binding, proc_root=self.proc, home=self.directory)
        self.hermes = HermesFollower(self.directory, self.proc)
        self.follower = AgentFollower(
            self.directory, self.binding, self.selection,
            providers=(self.hermes, self.codex),
        )

    def open_codex_log(self, target, pid="123", fd_name="1"):
        """Create a fake /proc/<pid>/fd symlink and codex exe link pointing to target."""
        fd_dir = self.proc / str(pid) / "fd"
        fd_dir.mkdir(parents=True, exist_ok=True)
        exe = fd_dir.parent / "exe"
        if not exe.exists() and not exe.is_symlink():
            exe.symlink_to("/usr/bin/codex")
        link = fd_dir / str(fd_name)
        if link.exists() or link.is_symlink():
            link.unlink()
        link.symlink_to(target)
        return link

    def test_live_codex_is_discovered_then_removed_on_close(self):
        """Verify live Codex rollout logs transition working -> ready -> offline on close."""
        log = self.sessions / 'rollout-live.jsonl'
        log.write_text(json.dumps({'type': 'session_meta', 'payload': {'id': 'live-id'}}) + '\n' +
                       json.dumps({'type': 'event_msg', 'payload': {'type': 'task_started'}}) + '\n')
        fd_link = self.open_codex_log(log)
        self.assertEqual((self.follower.poll()['provider'], self.follower.poll()['phase']), ('codex', 'working'))
        with log.open('a') as stream:
            stream.write(json.dumps({'type': 'event_msg', 'payload': {'type': 'task_complete'}}) + '\n')
        self.assertEqual(self.follower.poll()['phase'], 'ready')
        fd_link.unlink()
        self.assertEqual(self.follower.poll()['phase'], 'offline')
        self.assertFalse(self.codex.live)

    def test_discovery_ignores_malformed_session_header(self):
        """Ensure malformed session_meta lines do not create phantom active sessions."""
        log = self.sessions / 'rollout-bad.jsonl'
        log.write_text('{invalid}\n')
        self.open_codex_log(log)
        self.assertEqual(self.follower.poll()['phase'], 'offline')

    def test_completed_and_internal_subagents_do_not_remain_as_ready(self):
        """Verify subagent/guardian rollouts go offline once completed instead of staying ready."""
        log = self.sessions / 'rollout-child.jsonl'
        log.write_text(json.dumps({'type': 'session_meta', 'payload': {'id': 'child', 'source': {'subagent': 'thread'}}}) + '\n' +
                       json.dumps({'type': 'event_msg', 'payload': {'type': 'task_started'}}) + '\n')
        self.open_codex_log(log, fd_name='1')
        self.assertEqual(self.follower.poll()['phase'], 'working')
        with log.open('a') as stream:
            stream.write(json.dumps({'type': 'event_msg', 'payload': {'type': 'task_complete'}}) + '\n')
        self.assertEqual(self.follower.poll()['phase'], 'offline')
        guardian = self.sessions / 'rollout-guardian.jsonl'
        guardian.write_text(json.dumps({'type': 'session_meta', 'payload': {'id': 'guardian', 'source': {'subagent': {'other': 'guardian'}}}}) + '\n')
        self.open_codex_log(guardian, fd_name='2')
        self.assertEqual(self.follower.poll()['phase'], 'offline')

    def test_one_proc_walk_per_poll_checks_bound_and_discovered_sessions(self):
        """Verify snapshots walk /proc once per poll and handle inode replacement and bad bindings."""
        def session(path, session_id):
            path.write_text(json.dumps({'type': 'session_meta', 'payload': {'id': session_id}}) + '\n' +
                            json.dumps({'type': 'event_msg', 'payload': {'type': 'task_started'}}) + '\n')

        bound = self.directory / 'bound'
        session(bound, 'bound-id')
        opened_bound = self.directory / 'alias'
        opened_bound.hardlink_to(bound)
        self.binding.write_text(json.dumps({'threadId': 'bound-id', 'rolloutPath': str(bound)}))
        discovered = self.sessions / 'rollout-live.jsonl'
        session(discovered, 'live-id')

        self.open_codex_log(opened_bound, fd_name='1')
        live_fd = self.open_codex_log(discovered, fd_name='2')
        exe = self.proc / '123' / 'exe'

        def phases():
            return {row['sessionId']: row['phase'] for row in self.follower.snapshots()}

        with (patch.object(Path, 'iterdir', autospec=True, side_effect=Path.iterdir) as directories,
              patch('CodexStatus.os.readlink', wraps=os.readlink) as links):
            self.assertEqual(phases(), {'bound-id': 'working', 'live-id': 'working'})
            self.assertEqual([call.args[0] for call in directories.call_args_list].count(self.proc), 1)
            self.assertEqual([call.args[0] for call in links.call_args_list].count(exe), 1)

            # Same log path after replacement, but Codex still holds the original inode.
            replacement = bound.with_suffix('.new')
            session(replacement, 'bound-id')
            replacement.replace(bound)
            self.assertEqual(phases(), {'bound-id': 'offline', 'live-id': 'working'})
            self.binding.write_text('[')
            self.assertEqual(phases(), {'live-id': 'working'})
            live_fd.unlink()
            self.assertEqual(phases(), {})

    def test_each_provider_and_session_is_isolated_and_pinning_survives(self):
        """Verify provider/session namespaces stay separate and explicit pinning survives new sessions."""
        publish(self.directory, "opencode", "same", "working")
        publish(self.directory, "commandcode", "same", "waiting")
        self.assertEqual(self.follower.poll()["provider"], "commandcode")
        self.selection.write_text(json.dumps({"provider": "opencode", "sessionId": "same"}))
        publish(self.directory, "antigravity", "child", "ready")
        self.assertEqual(self.follower.poll()["phase"], "working")
        self.assertEqual(self.follower.poll()["provider"], "opencode")
        self.selection.write_text(json.dumps({"provider": "opencode", "sessionId": "missing"}))
        self.assertEqual(self.follower.poll()["phase"], "offline")
        self.assertEqual(self.follower.poll()["sessionId"], "missing")

    def test_invalid_pin_does_not_silently_follow_other_sessions(self):
        """Ensure corrupt selection JSON yields offline rather than auto-switching."""
        publish(self.directory, "opencode", "a", "working")
        self.selection.write_text("[")
        self.assertEqual(self.follower.poll()["phase"], "offline")

    def test_stale_or_dead_reporter_is_unavailable_not_ready(self):
        """Verify expired TTL or dead ownerPid normalizes to offline."""
        publish(self.directory, "opencode", "a", "working", ttl=30)
        record = read_json(record_path(self.directory, "opencode", "a"))
        self.assertEqual(normalize(record, record["updatedAt"] + 31)["phase"], "offline")
        record["ownerPid"] = 1234
        with patch("AgentStatus.os.kill", side_effect=ProcessLookupError):
            self.assertEqual(normalize(record, time.time())["phase"], "offline")

    def test_malformed_partial_future_and_oversized_records_do_not_hide_work(self):
        """Verify corrupt, NaN, oversized, or future-dated state files do not mask healthy sessions."""
        publish(self.directory, "opencode", "a", "working")
        (self.directory / "broken.json").write_text('{"phase":')
        publish(self.directory, "commandcode", "b", "waiting")
        path = record_path(self.directory, "commandcode", "b")
        record = read_json(path)
        record["updatedAt"] = float("nan")
        path.write_text(json.dumps(record))
        self.assertEqual(self.follower.poll()["provider"], "opencode")
        path.write_text(" " * 17000)
        self.assertEqual(self.follower.poll()["provider"], "opencode")
        record["updatedAt"] = time.time() + 100
        with self.assertRaises(ValueError):
            normalize(record, time.time())

    def test_identifiers_cannot_escape_state_directory(self):
        """Ensure path traversal in session or provider names cannot escape the state directory."""
        path = record_path(self.directory, "custom-agent", "../../outside")
        self.assertEqual(path.parent, self.directory)
        with self.assertRaises(ValueError):
            publish(self.directory, "../outside", "a", "working")

    def test_codex_bootstrap_continues_and_returns_after_other_harness_finishes(self):
        """Verify bound Codex outranks duplicate bridge records and resumes focus when other work finishes."""
        log = self.directory / "rollout"
        log.write_text(json.dumps({"type": "session_meta", "payload": {"id": "codex-id"}}) + "\n" +
                       json.dumps({"type": "event_msg", "payload": {"type": "task_started"}}) + "\n")
        self.binding.write_text(json.dumps({"threadId": "codex-id", "rolloutPath": str(log), "title": "Bound title"}))
        self.open_codex_log(log)
        publish(self.directory, "codex", "codex-id", "ready", title="Bridge duplicate")
        polled = self.follower.poll()
        self.assertEqual((polled["provider"], polled["source"], polled["title"]),
                         ("codex", "Bound Codex lifecycle", "Bound title"))
        publish(self.directory, "opencode", "a", "working")
        self.assertEqual(self.follower.poll()["provider"], "opencode")
        publish(self.directory, "opencode", "a", "ready")
        self.assertEqual(self.follower.poll()["provider"], "codex")

    def test_codex_limits_are_attributed_and_expire_at_reset(self):
        """Verify Codex rate-limit metadata carries window/source and preserves data past reset."""
        log = self.directory / "rollout"
        log.write_text(json.dumps({"type": "session_meta", "payload": {"id": "codex-id"}}) + "\n" +
                       json.dumps({"type": "event_msg", "payload": {"type": "token_count", "rate_limits": {
                           "primary": {"used_percent": 42, "window_minutes": 300, "resets_at": 2000000000}}}}) + "\n")
        self.binding.write_text(json.dumps({"threadId": "codex-id", "rolloutPath": str(log)}))
        self.open_codex_log(log)
        limits = self.follower.snapshots(1999999999)[0]["metadata"]["limits"]
        self.assertEqual((limits[0]["window"], limits[0]["usedPercent"]), ("5h", 42))
        self.assertTrue(limits[0]["source"])
        self.assertEqual(self.follower.snapshots(2000000001)[0]["metadata"]["limits"], limits)  # UI marks expired reports as awaiting.

    def test_codex_closed_and_reopened_session_transitions(self):
        """Verify bound Codex reports session-closed with cleared metadata and recovers on reopen."""
        log = self.directory / 'rollout'
        log.write_text(json.dumps({'type': 'session_meta', 'payload': {'id': 'codex-id'}}) + '\n' +
                       json.dumps({'type': 'event_msg', 'payload': {'type': 'task_complete'}}) + '\n')
        self.binding.write_text(json.dumps({'threadId': 'codex-id', 'rolloutPath': str(log)}))
        fd_link = self.open_codex_log(log)
        self.assertEqual(self.follower.snapshots(1)[0]['phase'], 'ready')
        fd_link.unlink()
        closed = self.follower.snapshots(2)[0]
        self.assertEqual((closed['phase'], closed['disconnected'], closed['metadata']), ('offline', 'session-closed', {}))
        self.open_codex_log(log)
        self.assertEqual(self.follower.snapshots(3)[0]['phase'], 'ready')

    def test_quota_observation_survives_heartbeat_without_invented_time(self):
        """Verify valid UTC observedAt is preserved across heartbeats while invalid timestamps are dropped."""
        observed = "2026-11-11T10:00:00Z"
        display = {"limits": [{"source": "Provider", "window": "5h", "usedPercent": 42,
                               "observedAt": observed},
                              {"source": "Legacy", "window": "weekly", "remainingPercent": 20},
                              {"source": "Malformed", "window": "daily", "usedPercent": 10,
                               "observedAt": "2026-11-11T10:00:00"}]}
        publish(self.directory, "opencode", "observed", "working", display=display)
        first = self.follower.poll(include_snapshots=True)["snapshots"]
        row = next(r for r in first if r["sessionId"] == "observed")
        self.assertEqual(row["metadata"]["limits"][0]["observedAt"], "2026-11-11T10:00:00+00:00")
        self.assertNotIn("observedAt", row["metadata"]["limits"][1])
        self.assertNotIn("observedAt", row["metadata"]["limits"][2])
        publish(self.directory, "opencode", "observed", "working", display=display)
        second = self.follower.poll(include_snapshots=True)["snapshots"]
        self.assertEqual(next(r for r in second if r["sessionId"] == "observed")["metadata"], row["metadata"])

    def test_antigravity_background_and_error_are_not_success(self):
        """Verify Antigravity hook translation maps blocking tools, partial stops, errors, and aborts."""
        def phase(event, **payload):
            return hook_status("antigravity", event, {"conversationId": "a", **payload})[1]
        self.assertEqual(phase("PreInvocation"), "working")
        with self.assertRaises(ValueError):
            phase("PreToolUse", toolCall={"name": "ask_question"})
        self.assertEqual(phase("PostToolUse"), "working")
        self.assertEqual(phase("Stop", fullyIdle=False, terminationReason="model_stop"), "working")
        self.assertEqual(phase("Stop", fullyIdle=True, terminationReason="model_stop"), "ready")
        self.assertEqual(phase("Stop", error="failure"), "error")
        self.assertEqual(phase("Stop", terminationReason="max_steps_exceeded"), "interrupted")

    def test_antigravity_terminal_hooks_expire_without_a_heartbeat(self):
        """Verify terminal Antigravity phases expire after 120s while working stays live within TTL."""
        for phase in ("ready", "interrupted", "error", "inactive"):
            publish(self.directory, "antigravity", phase, phase, ttl=3600)
            record = read_json(record_path(self.directory, "antigravity", phase))
            self.assertEqual(normalize(record, record["updatedAt"] + 119)["phase"], phase)
            self.assertEqual(normalize(record, record["updatedAt"] + 121)["phase"], "offline")
        publish(self.directory, "antigravity", "working", "working", ttl=3600)
        record = read_json(record_path(self.directory, "antigravity", "working"))
        self.assertEqual(normalize(record, record["updatedAt"] + 121)["phase"], "working")

    def test_installed_antigravity_hook_contract_and_private_metadata(self):
        """Verify hook installation preserves existing gates, is idempotent, and redacts user prompts."""
        home = self.directory / "home"
        existing = home / ".gemini/config/hooks.json"
        existing.parent.mkdir(parents=True)
        existing.write_text('{"existing-gate":{"enabled":false}}')
        backup = install(home)
        self.addCleanup(lambda: __import__("shutil").rmtree(backup))
        hooks = read_json(existing)
        self.assertEqual(hooks["existing-gate"], {"enabled": False})
        install_backup = install(home)
        self.addCleanup(lambda: __import__("shutil").rmtree(install_backup))
        self.assertEqual(hooks, read_json(existing))
        observer = hooks["dynamic-island"]
        self.assertNotIn("PreToolUse", observer)
        for event in ("PreInvocation", "PostToolUse", "Stop"):
            handler = observer[event][0]
            if "hooks" in handler:
                handler = handler["hooks"][0]
            result = subprocess.run(handler["command"], shell=True, input=json.dumps({
                "conversationId": "fixture", "toolCall": {"name": "view_file"},
                "lastUserInput": "SECRET PROMPT", "fullyIdle": True, "terminationReason": "model_stop"}),
                text=True, capture_output=True, env={**os.environ, "XDG_STATE_HOME": str(self.directory / "state")}, check=True)
            expected = {"decision": "stop"} if event == "Stop" else {}
            self.assertEqual(json.loads(result.stdout), expected)
        output = next((self.directory / "state/omarchy/island-agents").glob("*.json")).read_text()
        self.assertNotIn("SECRET", output)
        self.assertEqual(json.loads(output)["phase"], "ready")

    def test_malformed_hook_fails_open(self):
        """Verify invalid hook stdin payloads exit zero with an empty JSON object."""
        for raw in ('[]', '{', '{"conversationId":null}', '"bad"'):
            result = subprocess.run([sys.executable, str(AGENTS_SOURCE / "AgentStatus.py"), "--directory", str(self.directory),
                                     "hook", "--provider", "antigravity", "--event", "PreToolUse"],
                                    input=raw, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0)
            self.assertEqual(json.loads(result.stdout), {})

    def test_custom_harness_cli_reporting_and_persistent_selection(self):
        """Verify CLI report, select, and auto subcommands control follower focus."""
        command = [sys.executable, str(AGENTS_SOURCE / "AgentStatus.py"), "--directory", str(self.directory)]
        subprocess.run(command + ["report", "--provider", "custom-agent", "--session", "custom-id",
                                  "--phase", "working", "--title", "<b>Plain title</b>"], check=True)
        status = self.follower.poll()
        self.assertEqual((status["providerLabel"], status["phase"], status["title"]),
                         ("custom-agent", "working", "<b>Plain title</b>"))
        subprocess.run(command + ["select", "--provider", "custom-agent", "--session", "custom-id"], check=True)
        publish(self.directory, "opencode", "newer-session", "working")
        self.assertEqual(self.follower.poll()["provider"], "custom-agent")
        subprocess.run(command + ["auto"], check=True)
        self.assertEqual(self.follower.poll()["provider"], "opencode")

    def test_opt_in_metadata_is_bounded_and_limits_are_attributed_not_inferred(self):
        """Verify metadata strips control chars/private keys, caps context length, and validates limits."""
        clean = metadata({"action": "Running\n tests\x00", "project": "<img src='https://invalid'>",
                          "context": "x" * 1000, "prompt": "PRIVATE", "output": "PRIVATE",
                          "command": "echo PRIVATE", "activity": "made-up",
                          "limits": [{"usedPercent": 10}, {"source": "Provider", "usedPercent": 25},
                                     {"source": "Provider", "window": "weekly", "usedPercent": -1,
                                      "remainingPercent": 60, "resetAt": "tomorrow"},
                                     {"source": "Provider", "window": "5h", "usedPercent": True}]})
        self.assertEqual(clean["action"], "Running tests")
        self.assertEqual(len(clean["context"]), 160)
        self.assertNotIn("PRIVATE", json.dumps(clean))
        self.assertNotIn("activity", clean)
        self.assertEqual(clean["limits"][0]["window"], "unknown")
        self.assertEqual(clean["limits"][1]["window"], "weekly")
        self.assertIsNone(clean["limits"][1]["usedPercent"])
        self.assertEqual(clean["limits"][1]["resetAt"], "")
        self.assertEqual(len(clean["limits"]), 2)
        self.assertEqual(metadata(["invalid"]), {})

    def test_observed_lifecycle_timeline_and_expiry_clear_private_context_and_usage(self):
        """Verify timeline deduplicates heartbeats, bounds history to 12 entries, and clears state on expiry."""
        display = {"action": "Running tests", "tool": "unittest", "model": "Reported model",
                   "limits": [{"source": "Fixture", "window": "5h", "usedPercent": 31}]}
        publish(self.directory, "opencode", "a", "working", ttl=30, display=display)
        first = self.follower.poll(include_snapshots=True)
        self.assertEqual(first["metadata"]["model"], "Reported model")
        self.assertEqual(len(first["timeline"]), 1)
        changed = read_json(record_path(self.directory, "opencode", "a"))["changedAt"]
        publish(self.directory, "opencode", "a", "working", ttl=30, display=display)
        self.assertEqual(read_json(record_path(self.directory, "opencode", "a"))["changedAt"], changed)
        self.assertEqual(len(self.follower.poll()["timeline"]), 1, "heartbeats do not add states")
        for phase in ("waiting", "working", "error", "interrupted", "ready"):
            publish(self.directory, "opencode", "a", phase, ttl=30)
            self.assertEqual(self.follower.poll()["timeline"][-1]["phase"], phase)
        for i in range(20):
            publish(self.directory, "opencode", "a", "working" if i % 2 else "waiting", ttl=30)
            self.follower.poll()
        self.assertEqual(len(self.follower.poll()["timeline"]), 12)
        expired = self.follower.poll(now=time.time() + 31)
        self.assertEqual(expired["phase"], "offline")
        self.assertEqual(expired["metadata"], {})
        self.assertEqual(expired["disconnected"], "expired")
        self.assertEqual(expired["timeline"][-1]["phase"], "offline")

    def test_metadata_cli_and_invalid_inputs_do_not_publish_commands(self):
        """Verify CLI metadata filtering strips commands and rejects malformed JSON, oversized payloads, and bad TTLs."""
        command = [sys.executable, str(AGENTS_SOURCE / "AgentStatus.py"), "--directory", str(self.directory),
                   "report", "--provider", "custom", "--session", "a", "--phase", "working"]
        subprocess.run(command + ["--metadata-json", '{"action":"Testing","command":"PRIVATE"}'], check=True)
        self.assertEqual(self.follower.poll()["metadata"], {"action": "Testing"})
        for invalid in ("[]", "{", "x" * 8193):
            result = subprocess.run(command + ["--metadata-json", invalid], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
        for bad in (0, float("nan"), True):
            with self.assertRaises(ValueError):
                publish(self.directory, "custom", "a", "ready", ttl=bad)

    def test_session_duplicates_empty_binding_and_snapshot_bound(self):
        """Verify empty polling returns [] and snapshot lists are capped at 128 entries."""
        self.assertEqual(self.follower.poll(include_snapshots=True)["snapshots"], [])
        for i in range(132):
            publish(self.directory, "custom", str(i), "ready")
        self.assertLessEqual(len(self.follower.snapshots()), 128)


if __name__ == "__main__":
    unittest.main()

class AntigravityCliTests(unittest.TestCase):
    """Unit tests for Antigravity statusLine translation, hook coexistence, and installer chaining."""

    def test_status_line_preserves_distinct_buckets_and_state(self):
        """Verify translate extracts model, waiting state, and valid non-disabled quota buckets."""
        from AntigravityStatus import translate
        session, phase, data = translate({"conversation_id": "conv", "agent_state": "tool_use",
            "tool_confirmation_pending": True, "model": {"display_name": "Model"},
            "quota": {"gemini-5h": {"remaining_fraction": 0.25, "reset_time": "2030-01-01T00:00:00Z"},
                      "claude-5h": {"remaining_fraction": 0.75}, "invalid": {"remaining_fraction": True},
                      "disabled": {"remaining_fraction": 1, "disabled": True}}}, 1000)
        self.assertEqual((session, phase, data["model"]), ("conv", "waiting", "Model"))
        self.assertEqual([(r["window"], r["remainingPercent"]) for r in data["limits"]],
                         [("gemini-5h", 25), ("claude-5h", 75)])
        self.assertTrue(data["limits"][0]["observedAt"])
        self.assertIsNone(translate({"conversation_id": ""}))

    def test_new_cli_snapshot_replaces_quota_without_retaining_old_buckets(self):
        """Verify newer statusLine publishes overwrite earlier quota snapshots cleanly."""
        from AntigravityStatus import translate
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            base = {"conversation_id": "cli", "agent_state": "working"}
            for fraction in (0.8, 0.4):
                session, phase, display = translate({**base, "quota": {"gemini-5h": {"remaining_fraction": fraction}}})
                publish(directory, "antigravity", session, phase, display=display)
            row = read_json(record_path(directory, "antigravity", "cli"))
            self.assertEqual(row["metadata"]["limits"][0]["remainingPercent"], 40)

    def test_hook_preserves_live_cli_quota(self):
        """Verify hook Stop updates preserve existing ownerPid and live CLI quota metadata."""
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            display = {"limits": [{"window": "gemini-5h", "source": "CLI", "remainingPercent": 30}]}
            publish(directory, "antigravity", "cli", "working", owner_pid=os.getpid(), display=display)
            subprocess.run([sys.executable, str(AGENTS_SOURCE / "AgentStatus.py"), "--directory", tmp,
                            "hook", "--provider", "antigravity", "--event", "Stop"],
                           input=json.dumps({"conversationId": "cli", "terminationReason": "model_stop"}),
                           text=True, check=True, capture_output=True)
            row = read_json(record_path(directory, "antigravity", "cli"))
            self.assertEqual(row["phase"], "ready")
            self.assertEqual(row["ownerPid"], os.getpid())
            self.assertEqual(row["metadata"]["limits"][0]["remainingPercent"], 30)

    def test_install_chains_existing_statusline_and_is_idempotent(self):
        """Verify installer wraps an existing statusLine command with --delegate without duplicating on rerun."""
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            settings = home / ".gemini/antigravity-cli/settings.json"
            settings.parent.mkdir(parents=True)
            settings.write_text(json.dumps({"statusLine": {"command": "printf existing", "padding": 2}}))
            install(home)
            first = json.loads(settings.read_text())["statusLine"]
            self.assertIn("--delegate", first["command"])
            self.assertEqual(first["padding"], 2)
            install(home)
            self.assertEqual(json.loads(settings.read_text())["statusLine"], first)
