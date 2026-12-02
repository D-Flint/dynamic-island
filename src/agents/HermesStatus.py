"""Read Hermes Agent's Linux runtime records for Dynamic Island without importing or starting Hermes."""

import json
import math
import os
from pathlib import Path


def read_runtime(path):
    """Read and parse a bounded JSON object from a Hermes runtime file, returning {} on error."""
    try:
        with path.open("rb") as stream:
            data = stream.read(262145)
        if len(data) <= 262144:
            value = json.loads(data)
            if isinstance(value, dict):
                return value
    except (OSError, ValueError):
        pass
    return {}


def process_start_ticks(proc, pid):
    """Return the process start time in clock ticks from /proc/<pid>/stat, or None if unavailable."""
    if type(pid) is not int or pid <= 0:
        return None
    try:
        # Linux puts the command name in parentheses, and it can contain spaces or ')'.
        fields = (proc / str(pid) / "stat").read_bytes().rsplit(b")", 1)[1].split()
        if fields[0] not in (b"Z", b"X"):
            return int(fields[19])
    except (OSError, IndexError, ValueError):
        pass
    return None


def boot_time(proc):
    """Return the Linux system boot time (btime) in epoch seconds from /proc/stat, or None."""
    try:
        with (proc / "stat").open("rb") as stream:
            for line in stream:
                if line.startswith(b"btime "):
                    return int(line.split()[1])
    except (OSError, ValueError, IndexError):
        pass
    return None


class HermesFollower:
    """Discover live Hermes sessions and aggregate gateway work from local runtime files."""

    def __init__(self, home=None, proc=Path("/proc")):
        """Configure the Hermes home directory, /proc root, and gateway transition cache."""
        self.home = home if home is not None else Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
        self.proc = proc
        self.gateway_changed = None

    def snapshots(self, now, limit):
        """Yield normalized snapshots for live Hermes sessions and active gateway work."""
        # Scan registered active sessions and verify process birth times to reject recycled PIDs.
        registry = read_runtime(self.home / "runtime/active_sessions.json")
        entries = registry.get("entries")
        if isinstance(entries, list) and entries:
            boot = boot_time(self.proc)
            if boot is not None:
                ticks_per_second = os.sysconf("SC_CLK_TCK")
                for entry in entries[:limit]:
                    if not isinstance(entry, dict):
                        continue
                    session = entry.get("session_id")
                    surface = entry.get("surface")
                    started, birth = entry.get("started_at"), entry.get("process_start_time")
                    if (not isinstance(session, str) or not 0 < len(session) <= 256 or "\0" in session
                            or surface not in ("cli", "tui", "desktop", "web")
                            or type(started) not in (int, float) or not 0 <= started <= now + 5
                            or type(birth) not in (int, float) or not 0 < birth <= now + 5):
                        continue
                    ticks = process_start_ticks(self.proc, entry.get("pid"))
                    # Leases store psutil's epoch birth time. Verify it so stale leases
                    # cannot appear live after Linux recycles their PID.
                    if ticks is not None and math.isclose(birth, boot + ticks / ticks_per_second,
                                                          rel_tol=0, abs_tol=0.001):
                        yield self.row(session, "ready", started, "Hermes open session")

        # Inspect gateway runtime state and emit an aggregate working row when agents are active.
        gateway = read_runtime(self.home / "gateway_state.json")
        active = gateway.get("active_agents")
        born = gateway.get("start_time")
        if (gateway.get("kind") == "hermes-gateway"
                and gateway.get("gateway_state") in ("running", "degraded", "draining")
                and type(active) is int and active > 0
                and type(born) is int and born == process_start_ticks(self.proc, gateway.get("pid"))):
            # This count covers the whole gateway. It cannot identify which open
            # conversation is working, so expose one aggregate activity row.
            if self.gateway_changed is None:
                self.gateway_changed = now
            yield self.row("gateway", "working", self.gateway_changed, "Hermes gateway status", "Gateway work")
        else:
            self.gateway_changed = None

    @staticmethod
    def row(session, phase, changed, source, title=""):
        """Construct a normalized Hermes snapshot dictionary for AgentStatus."""
        return dict(provider="hermes", providerLabel="Hermes", sessionId=session, threadId=session,
                    phase=phase, title=title, changedAt=changed, metadata={}, source=source, disconnected="")
