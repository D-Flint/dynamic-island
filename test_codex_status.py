"""Lifecycle integration checks with temporary session logs; never touches Codex."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from CodexStatus import SessionFollower, codex_open_logs, session_is_open


class SessionLivenessTests(unittest.TestCase):
    def test_discovers_only_codex_session_descriptors(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sessions = root / '.codex' / 'sessions'
            sessions.mkdir(parents=True)
            log = sessions / 'rollout-1.jsonl'
            log.write_text('')
            fd = root / 'proc' / '123' / 'fd'
            fd.mkdir(parents=True)
            (fd.parent / 'exe').symlink_to('/usr/bin/codex')
            (fd / '1').symlink_to(log)
            (fd / '2').symlink_to(root / 'rollout-outside.jsonl')
            with patch('CodexStatus.Path.home', return_value=root):
                self.assertEqual(codex_open_logs(root / 'proc'), {str(log)})
                (fd / '1').unlink()
                self.assertEqual(codex_open_logs(root / 'proc'), set())

    def test_only_codex_holding_the_exact_log_counts_and_exit_is_detected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            log = root / 'session'
            other = root / 'other'
            log.write_text('')
            other.write_text('')
            proc = root / 'proc'
            fd = proc / '123' / 'fd'
            fd.mkdir(parents=True)
            (proc / '123' / 'exe').symlink_to('/usr/bin/codex')
            (fd / '4').symlink_to(other)
            self.assertFalse(session_is_open(log, proc))
            (fd / '4').unlink()
            (fd / '4').symlink_to(log)
            self.assertTrue(session_is_open(log, proc))
            (proc / '123' / 'exe').unlink()
            (proc / '123' / 'exe').symlink_to('/usr/bin/python')
            self.assertFalse(session_is_open(log, proc))
            (proc / '123' / 'exe').unlink()
            self.assertFalse(session_is_open(log, proc))
            self.assertFalse(session_is_open(log, root / 'missing'))


class FollowerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "session.jsonl"
        self.append({"type": "session_meta", "payload": {"id": "this-session"}})
        self.follower = SessionFollower("this-session", self.path)

    def append(self, event):
        with self.path.open("a") as out:
            out.write(json.dumps(event) + "\n")

    def event(self, kind, **kwargs):
        self.append({"type": "event_msg", "payload": {"type": kind, **kwargs}})

    def item(self, kind, **kwargs):
        self.append({"type": "response_item", "payload": {"type": kind, **kwargs}})

    def test_bootstraps_current_work_then_finishes_then_resumes(self):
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
        self.event("task_started")
        self.assertEqual(self.follower.poll(), "working")
        with self.path.open("a") as out:
            out.write('bad JSON\n{"type":"event_msg","payload":{"type":"task_com')
        self.assertEqual(self.follower.poll(), "working")
        with self.path.open("a") as out:
            out.write('plete"}}\n')
        self.assertEqual(self.follower.poll(), "ready")

    def test_refuses_another_session(self):
        wrong = SessionFollower("another-session", self.path)
        with self.assertRaises(ValueError):
            wrong.poll()

    def test_reopens_replaced_log(self):
        self.event("task_started")
        self.assertEqual(self.follower.poll(), "working")
        replacement = self.path.with_suffix(".new")
        replacement.write_text(json.dumps({"type": "session_meta", "payload": {"id": "this-session"}}) + "\n")
        replacement.replace(self.path)
        self.assertEqual(self.follower.poll(), "inactive")
        self.event("task_started")
        self.assertEqual(self.follower.poll(), "working")

    def test_quota_time_is_the_log_event_time(self):
        self.follower.apply({"timestamp": "2026-11-11T10:00:00Z", "type": "event_msg", "payload": {
            "type": "token_count", "rate_limits": {"primary": {"used_percent": 42, "window_minutes": 300}}}})
        self.assertEqual(self.follower.limits[0]["observedAt"], "2026-11-11T10:00:00+00:00")
        self.follower.apply({"timestamp": "2026-11-11T11:00:00Z", "type": "event_msg", "payload": {"type": "task_started"}})
        self.assertEqual(self.follower.limits[0]["observedAt"], "2026-11-11T10:00:00+00:00")
        self.follower.apply({"type": "event_msg", "payload": {"type": "token_count", "rate_limits": {
            "primary": {"used_percent": 43, "window_minutes": 300}}}})
        self.assertNotIn("observedAt", self.follower.limits[0])

    def test_rate_limits_update_and_reset_with_log_replacement(self):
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
        self.event("task_started")
        self.event("turn_aborted")
        self.assertEqual(self.follower.poll(), "interrupted")
        self.event("task_started")
        self.event("task_failed")
        self.assertEqual(self.follower.poll(), "error")

    def test_terminal_state_clears_unanswered_question(self):
        self.event("task_started")
        self.item("custom_tool_call", name="request_user_input", call_id="q")
        self.assertEqual(self.follower.poll(), "waiting")
        self.event("turn_aborted")
        self.assertEqual(self.follower.poll(), "interrupted")


if __name__ == "__main__":
    unittest.main()
