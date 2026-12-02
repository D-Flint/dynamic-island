"""Tests HermesFollower active session lease validation, gateway work tracking, and corrupt file resilience."""

import json
import os
from pathlib import Path
import tempfile
import unittest

from AgentStatus import AgentFollower
from CodexStatus import CodexFollower
from HermesStatus import HermesFollower


class HermesStatusTests(unittest.TestCase):
    """Unit tests for HermesFollower /proc birth-time checks, lease filtering, and gateway state."""

    def setUp(self):
        """Create temporary home, fake /proc with btime, and isolated AgentFollower."""
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.proc = self.home / "proc"
        self.proc.mkdir()
        (self.proc / "stat").write_text("cpu 0 0 0 0\nbtime 1000\n")
        (self.home / "runtime").mkdir()
        self.registry = self.home / "runtime/active_sessions.json"
        self.gateway = self.home / "gateway_state.json"
        # Inject isolated Hermes and Codex providers with the synthetic /proc root.
        self.follower = AgentFollower(
            self.home / "bridge",
            self.home / "binding",
            self.home / "pin",
            providers=(
                HermesFollower(self.home, self.proc),
                CodexFollower(self.home / "binding", proc_root=self.proc, home=self.home),
            ),
        )

    def process(self, pid, born, state="S"):
        """Write a synthetic /proc/<pid>/stat entry with an embedded parenthesis in comm."""
        path = self.proc / str(pid) / "stat"
        path.parent.mkdir(exist_ok=True)
        # Match Linux's field positions and include an embedded ')' in comm.
        path.write_text(f"{pid} (hermes ) worker) {state} " + "0 " * 18 + f"{born} 0\n")

    def open_sessions(self, *entries):
        """Write active_sessions.json with the given lease entries."""
        self.registry.write_text(json.dumps({"entries": entries}))

    def lease(self, session_id, pid, surface="cli", birth=1005):
        """Build a Hermes session lease record containing private metadata to verify redaction."""
        return dict(session_id=session_id, pid=pid, surface=surface, started_at=1006,
                    process_start_time=birth, lease_id="private", metadata={"chat_id": "private"})

    def gateway_status(self, active, state="running"):
        """Write gateway_state.json for synthetic Hermes gateway process checks."""
        self.gateway.write_text(json.dumps(dict(kind="hermes-gateway", gateway_state=state,
                                                pid=43, start_time=700, active_agents=active)))

    def test_discovers_existing_cli_and_rejects_stale_or_non_chat_leases(self):
        """Verify live CLI leases surface without private metadata while reused, zombie, dead, and gateway leases are ignored."""
        ticks = 5 * os.sysconf("SC_CLK_TCK")
        self.process(42, ticks)
        self.process(43, ticks, state="Z")
        self.open_sessions(self.lease("open-cli", 42), self.lease("reused", 42, birth=1004),
                           self.lease("zombie", 43), self.lease("missing", 44),
                           self.lease("gateway-conversation", 42, surface="gateway:telegram"), [])

        snapshots = self.follower.snapshots(1100)
        self.assertEqual([(row["sessionId"], row["providerLabel"], row["phase"]) for row in snapshots],
                         [("open-cli", "Hermes", "ready")])
        self.assertNotIn("private", json.dumps(snapshots))

        (self.proc / "42/stat").unlink()
        self.assertEqual(self.follower.snapshots(1101), [])

    def test_gateway_appears_only_when_its_live_process_reports_work(self):
        """Verify gateway appears only when active_agents > 0 and drops when idle or PID birth changes."""
        self.process(43, 700)
        self.gateway_status(0)
        self.assertEqual(self.follower.snapshots(1100), [])

        self.gateway_status(2)
        selected = self.follower.poll(1101)
        self.assertEqual((selected["sessionId"], selected["phase"], selected["title"]),
                         ("gateway", "working", "Gateway work"))
        self.gateway_status(1)
        self.assertEqual(self.follower.snapshots(1102)[0]["changedAt"], 1101)

        self.gateway_status(0)
        self.assertEqual(self.follower.snapshots(1103), [])
        self.gateway_status(1, "draining")
        self.assertEqual(self.follower.snapshots(1104)[0]["changedAt"], 1104)
        self.process(43, 701)
        self.assertEqual(self.follower.snapshots(1105), [])

    def test_gateway_work_is_not_attributed_to_an_open_chat(self):
        """Verify gateway background work reports separately from an open desktop chat lease."""
        self.process(42, 5 * os.sysconf("SC_CLK_TCK"))
        self.process(43, 700)
        self.open_sessions(self.lease("desktop-chat", 42, surface="desktop"))
        self.gateway_status(1)
        self.assertEqual({row["sessionId"]: row["phase"] for row in self.follower.snapshots(1100)},
                         {"desktop-chat": "ready", "gateway": "working"})

    def test_invalid_runtime_files_are_ignored(self):
        """Verify malformed active_sessions.json and oversized gateway_state.json fail safely to empty."""
        self.registry.write_text("[null]")
        self.gateway.write_text(" " * 262145)
        self.assertEqual(self.follower.snapshots(1100), [])
