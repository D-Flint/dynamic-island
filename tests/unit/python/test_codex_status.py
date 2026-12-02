"""Tests CodexFollower and SessionFollower rollout discovery, lifecycle phases, and rate-limit parsing."""
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from CodexStatus import CodexFollower, SessionFollower


class CodexFollowerTests(unittest.TestCase):
    """Unit tests for CodexFollower /proc scanning, bound vs. live discovery, and subagent filtering."""

    def setUp(self):
        """Set up a temporary home, fake /proc root, and CodexFollower instance."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.proc = self.root / "proc"
        self.proc.mkdir()
        self.sessions = self.root / ".codex" / "sessions"
        self.sessions.mkdir(parents=True)
        self.binding = self.root / "codex-session.json"
        self.follower = CodexFollower(self.binding, proc_root=self.proc, home=self.root)

    def open_fd(self, pid, fd_name, target, exe="/usr/bin/codex"):
        """Create a fake /proc/<pid>/fd symlink and optional exe link for process discovery."""
        fd_dir = self.proc / str(pid) / "fd"
        fd_dir.mkdir(parents=True, exist_ok=True)
        exe_link = fd_dir.parent / "exe"
        if exe is not None and not exe_link.exists() and not exe_link.is_symlink():
            exe_link.symlink_to(exe)
        link = fd_dir / str(fd_name)
        if link.exists() or link.is_symlink():
            link.unlink()
        link.symlink_to(target)
        return link

    def write_session(self, path, session_id, *events, source=None):
        """Write a rollout JSONL file starting with session_meta followed by event records."""
        payload = {"id": session_id}
        if source is not None:
            payload["source"] = source
        lines = [json.dumps({"type": "session_meta", "payload": payload})]
        lines.extend(json.dumps(event) for event in events)
        path.write_text("\n".join(lines) + "\n")

    def test_single_proc_walk_checks_bound_inode_and_live_discovery_with_malformed_fallback(self):
        """Verify single /proc walk per snapshot, inode-based bound tracking, and corrupt binding fallback."""
        bound = self.root / "bound.jsonl"
        self.write_session(bound, "bound-id", {"type": "event_msg", "payload": {"type": "task_started"}})
        opened_bound = self.root / "alias.jsonl"
        opened_bound.hardlink_to(bound)
        self.binding.write_text(json.dumps({"threadId": "bound-id", "rolloutPath": str(bound)}))

        discovered = self.sessions / "rollout-live.jsonl"
        self.write_session(discovered, "live-id", {"type": "event_msg", "payload": {"type": "task_started"}})

        self.open_fd("123", "1", opened_bound)
        live_fd = self.open_fd("123", "2", discovered)
        exe_link = self.proc / "123" / "exe"

        def phases():
            return {row["sessionId"]: row["phase"] for row in self.follower.snapshots(1000, 128)}

        with (patch.object(Path, "iterdir", autospec=True, side_effect=Path.iterdir) as directories,
              patch("CodexStatus.os.readlink", wraps=os.readlink) as links):
            self.assertEqual(phases(), {"bound-id": "working", "live-id": "working"})
            self.assertEqual([call.args[0] for call in directories.call_args_list].count(self.proc), 1)
            self.assertEqual([call.args[0] for call in links.call_args_list].count(exe_link), 1)

            # Replacing the bound path changes its inode while Codex still holds the original.
            replacement = bound.with_suffix(".new")
            self.write_session(replacement, "bound-id", {"type": "event_msg", "payload": {"type": "task_started"}})
            replacement.replace(bound)
            self.assertEqual(phases(), {"bound-id": "offline", "live-id": "working"})

            # A malformed binding drops only the bound entry and preserves live discovery.
            self.binding.write_text("[")
            self.assertEqual(phases(), {"live-id": "working"})

            live_fd.unlink()
            self.assertEqual(self.follower.snapshots(1001, 128), [])
            self.assertFalse(self.follower.live)

    def test_process_and_path_filtering(self):
        """Ensure only rollout-*.jsonl files under .codex/sessions held by codex processes are reported."""
        log = self.sessions / "rollout-1.jsonl"
        outside = self.root / "rollout-outside.jsonl"
        other_name = self.sessions / "notes.jsonl"
        for path, sid in ((log, "in-tree"), (outside, "outside"), (other_name, "wrong-name")):
            self.write_session(path, sid, {"type": "event_msg", "payload": {"type": "task_started"}})

        self.open_fd("123", "1", log)
        self.open_fd("123", "2", outside)
        self.open_fd("123", "3", other_name)
        self.assertEqual([row["sessionId"] for row in self.follower.snapshots(100, 128)], ["in-tree"])

        # Non-codex or missing exe links are ignored.
        exe_link = self.proc / "123" / "exe"
        exe_link.unlink()
        exe_link.symlink_to("/usr/bin/python")
        self.assertEqual(self.follower.snapshots(101, 128), [])
        exe_link.unlink()
        self.assertEqual(self.follower.snapshots(102, 128), [])

        missing_proc = CodexFollower(self.binding, proc_root=self.root / "missing-proc", home=self.root)
        self.assertEqual(missing_proc.snapshots(103, 128), [])

    def test_live_discovery_and_subagent_filtering(self):
        """Verify malformed/partial headers are skipped and completed subagents leave the active list."""
        live = self.sessions / "rollout-live.jsonl"
        self.write_session(live, "live-id", {"type": "event_msg", "payload": {"type": "task_started"}})
        bad = self.sessions / "rollout-bad.jsonl"
        bad.write_text("{invalid}\n")
        partial = self.sessions / "rollout-partial.jsonl"
        partial.write_text('{"type": "session_meta", "payload": {"id": "partial"}}')
        not_meta = self.sessions / "rollout-notmeta.jsonl"
        not_meta.write_text(json.dumps({"type": "event_msg", "payload": {"type": "task_started"}}) + "\n")
        child = self.sessions / "rollout-child.jsonl"
        self.write_session(child, "child-id", {"type": "event_msg", "payload": {"type": "task_started"}},
                           source={"subagent": "thread"})
        guardian = self.sessions / "rollout-guardian.jsonl"
        self.write_session(guardian, "guardian-id", {"type": "event_msg", "payload": {"type": "task_started"}},
                           source={"subagent": {"other": "guardian"}})

        for idx, path in enumerate((live, bad, partial, not_meta, child, guardian), start=1):
            self.open_fd("200", idx, path)

        rows = {row["sessionId"]: row for row in self.follower.snapshots(1000, 128)}
        self.assertEqual({sid: row["phase"] for sid, row in rows.items()},
                         {"live-id": "working", "child-id": "working"})
        self.assertEqual(rows["live-id"]["source"], "Live Codex lifecycle")

        with live.open("a") as stream:
            stream.write(json.dumps({"type": "event_msg", "payload": {"type": "task_complete"}}) + "\n")
        with child.open("a") as stream:
            stream.write(json.dumps({"type": "event_msg", "payload": {"type": "task_complete"}}) + "\n")

        rows = {row["sessionId"]: row for row in self.follower.snapshots(1001, 128)}
        self.assertEqual({sid: row["phase"] for sid, row in rows.items()}, {"live-id": "ready"})

    def test_bound_transitions_dedup_limit_and_rate_limits(self):
        """Verify bound deduplication, title sanitization, rate-limit schema, close/reopen, and cap."""
        bound = self.sessions / "rollout-bound.jsonl"
        self.write_session(
            bound,
            "bound-id",
            {
                "timestamp": "2026-11-11T10:00:00Z",
                "type": "event_msg",
                "payload": {
                    "type": "token_count",
                    "rate_limits": {
                        "primary": {"used_percent": 42, "window_minutes": 300, "resets_at": 2000000000},
                        "secondary": {"used_percent": 75, "window_minutes": 10080},
                    },
                },
            },
            {"type": "event_msg", "payload": {"type": "task_complete"}},
        )
        self.binding.write_text(json.dumps({
            "threadId": "bound-id",
            "rolloutPath": str(bound),
            "title": "  Bound\n\tTitle\x00  ",
        }))
        fd_bound = self.open_fd("300", "1", bound)

        # Bound rollout in .codex/sessions appears once as the bound row, with sanitized title and full limit schema.
        rows = self.follower.snapshots(1999999999, 128)
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual((row["sessionId"], row["phase"], row["title"], row["source"], row["disconnected"]),
                         ("bound-id", "ready", "Bound Title", "Bound Codex lifecycle", ""))
        limits = row["metadata"]["limits"]
        self.assertEqual(limits[0], {
            "window": "5h",
            "source": "Codex session rate limits",
            "usedPercent": 42,
            "remainingPercent": None,
            "remainingAllowance": "",
            "resetAt": "2033-05-18T03:33:20+00:00",
            "observedAt": "2026-11-11T10:00:00+00:00",
        })
        self.assertEqual(limits[1]["window"], "weekly")
        self.assertEqual(self.follower.snapshots(2000000001, 128)[0]["metadata"]["limits"], limits)

        # Closing fd transitions bound session to offline/session-closed and clears limits; reopening restores ready.
        fd_bound.unlink()
        closed = self.follower.snapshots(2000000002, 128)[0]
        self.assertEqual((closed["phase"], closed["disconnected"], closed["metadata"]), ("offline", "session-closed", {}))
        fd_bound = self.open_fd("300", "1", bound)
        reopened = self.follower.snapshots(2000000003, 128)[0]
        self.assertEqual(reopened["phase"], "ready")
        self.assertEqual(reopened["metadata"]["limits"], limits)

        # Missing bound rollout reports source-unavailable while retaining the pinned identity.
        bound.unlink()
        fd_bound.unlink()
        missing = self.follower.snapshots(2000000004, 128)[0]
        self.assertEqual((missing["sessionId"], missing["phase"], missing["disconnected"]),
                         ("bound-id", "offline", "source-unavailable"))

        # Limit caps discovered live sessions independently of the bound row.
        self.binding.unlink()
        for idx, sid in enumerate(("first", "second"), start=1):
            extra = self.sessions / f"rollout-{idx}.jsonl"
            self.write_session(extra, sid, {"type": "event_msg", "payload": {"type": "task_started"}})
            self.open_fd("300", idx + 1, extra)
        limited = self.follower.snapshots(2000000005, 1)
        self.assertEqual(len(limited), 1)


class FollowerTests(unittest.TestCase):
    """Unit tests for SessionFollower incremental JSONL state machine and rate-limit updates."""

    def setUp(self):
        """Create a temporary rollout JSONL file initialized with session_meta."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "session.jsonl"
        self.append({"type": "session_meta", "payload": {"id": "this-session"}})
        self.follower = SessionFollower("this-session", self.path)

    def append(self, event):
        """Append one JSON record to the session log."""
        with self.path.open("a") as out:
            out.write(json.dumps(event) + "\n")

    def event(self, kind, **kwargs):
        """Append an event_msg record of the given kind."""
        self.append({"type": "event_msg", "payload": {"type": kind, **kwargs}})

    def item(self, kind, **kwargs):
        """Append a response_item record of the given kind."""
        self.append({"type": "response_item", "payload": {"type": kind, **kwargs}})

    def test_bootstraps_current_work_then_finishes_then_resumes(self):
        """Verify turn_id matching keeps newer turns working when stale completion events arrive."""
        self.event("task_started", turn_id="1")
        self.assertEqual(self.follower.poll(), "working")
        self.item("message", phase="final")
        self.assertEqual(self.follower.poll(), "working")
        self.event("task_complete", turn_id="1")
        self.assertEqual(self.follower.poll(), "ready")
        self.event("task_started", turn_id="2")
        self.event("task_complete", turn_id="1")
        self.assertEqual(self.follower.poll(), "working")

    def test_waits_only_for_blocking_questions_and_resumes_on_answer(self):
        """Verify blocking request_user_input triggers waiting until its matching call_id replies."""
        self.event("task_started")
        self.item("function_call", name="functions.request_user_input_async", call_id="async")
        self.assertEqual(self.follower.poll(), "working")
        self.item("function_call", name="functions.request_user_input", call_id="blocking")
        self.assertEqual(self.follower.poll(), "waiting")
        self.item("function_call_output", call_id="unrelated")
        self.assertEqual(self.follower.poll(), "waiting")
        self.item("function_call_output", call_id="blocking")
        self.assertEqual(self.follower.poll(), "working")

    def test_partial_and_malformed_records_do_not_lose_completion(self):
        """Verify corrupt JSON lines are skipped and partial lines resume cleanly once flushed."""
        self.event("task_started")
        self.assertEqual(self.follower.poll(), "working")
        with self.path.open("a") as out:
            out.write('bad JSON\n{"type":"event_msg","payload":{"type":"task_com')
        self.assertEqual(self.follower.poll(), "working")
        with self.path.open("a") as out:
            out.write('plete"}}\n')
        self.assertEqual(self.follower.poll(), "ready")

    def test_refuses_another_session(self):
        """Verify SessionFollower raises ValueError when the log session ID mismatches."""
        wrong = SessionFollower("another-session", self.path)
        with self.assertRaises(ValueError):
            wrong.poll()

    def test_reopens_replaced_log(self):
        """Verify replacing the rollout file resets follower state to the new log contents."""
        self.event("task_started")
        self.assertEqual(self.follower.poll(), "working")
        replacement = self.path.with_suffix(".new")
        replacement.write_text(json.dumps({"type": "session_meta", "payload": {"id": "this-session"}}) + "\n")
        replacement.replace(self.path)
        self.assertEqual(self.follower.poll(), "inactive")
        self.event("task_started")
        self.assertEqual(self.follower.poll(), "working")

    def test_quota_time_is_the_log_event_time(self):
        """Verify observedAt reflects the token_count log timestamp and clears when omitted."""
        self.follower.apply({"timestamp": "2026-11-11T10:00:00Z", "type": "event_msg", "payload": {
            "type": "token_count", "rate_limits": {"primary": {"used_percent": 42, "window_minutes": 300}}}})
        self.assertEqual(self.follower.limits[0]["observedAt"], "2026-11-11T10:00:00+00:00")
        self.follower.apply({"timestamp": "2026-11-11T11:00:00Z", "type": "event_msg", "payload": {"type": "task_started"}})
        self.assertEqual(self.follower.limits[0]["observedAt"], "2026-11-11T10:00:00+00:00")
        self.follower.apply({"type": "event_msg", "payload": {"type": "token_count", "rate_limits": {
            "primary": {"used_percent": 43, "window_minutes": 300}}}})
        self.assertNotIn("observedAt", self.follower.limits[0])

    def test_rate_limits_update_and_reset_with_log_replacement(self):
        """Verify rate_limits replace prior windows, reject invalid values, and clear on log replacement."""
        self.event("token_count", rate_limits={"primary": {"used_percent": 23, "window_minutes": 300, "resets_at": 2000000000},
                                               "secondary": {"used_percent": 75, "window_minutes": 10080}})
        self.follower.poll()
        self.assertEqual([(row["window"], row["usedPercent"]) for row in self.follower.limits], [("5h", 23), ("weekly", 75)])
        self.event("token_count", rate_limits={"primary": {"used_percent": True, "window_minutes": 300},
                                               "secondary": {"used_percent": 20, "window_minutes": 60}})
        self.follower.poll()
        self.assertEqual(self.follower.limits[0]["window"], "unknown")
        self.assertEqual(len(self.follower.limits), 1)
        replacement = self.path.with_suffix(".new")
        replacement.write_text(json.dumps({"type": "session_meta", "payload": {"id": "this-session"}}) + "\n")
        replacement.replace(self.path)
        self.follower.poll()
        self.assertEqual(self.follower.limits, [])

    def test_interrupted_and_failed_are_not_success(self):
        """Verify turn_aborted and task_failed map to interrupted and error rather than ready."""
        self.event("task_started")
        self.event("turn_aborted")
        self.assertEqual(self.follower.poll(), "interrupted")
        self.event("task_started")
        self.event("task_failed")
        self.assertEqual(self.follower.poll(), "error")

    def test_terminal_state_clears_unanswered_question(self):
        """Verify turn_aborted clears pending waiting state for unanswered tool calls."""
        self.event("task_started")
        self.item("custom_tool_call", name="request_user_input", call_id="q")
        self.assertEqual(self.follower.poll(), "waiting")
        self.event("turn_aborted")
        self.assertEqual(self.follower.poll(), "interrupted")


if __name__ == "__main__":
    unittest.main()
