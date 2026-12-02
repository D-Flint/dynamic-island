"""Verify native OpenCode -> local bridge -> live island, with no model request.

Creates an empty temporary local session and a boolean form, then deletes only
that session and its bridge snapshot. Does not touch existing conversations.
"""
import json
import subprocess
import sys
import time

from layout import AGENTS_SOURCE

# The installed bridge also runs as a standalone script with sibling imports.
sys.path.insert(0, str(AGENTS_SOURCE))
from AgentStatus import record_path, state_directory


def api(*args):
    """Run an `opencode api` subcommand and return parsed JSON if present."""
    output = subprocess.check_output(["opencode", "api", *args], text=True)
    return json.loads(output) if output.strip() else None


def wait_for(session_id, phase):
    """Poll live island state until session_id transitions to the expected phase."""
    for _ in range(30):
        result = subprocess.run(["omarchy-shell", "island", "state"], capture_output=True, text=True)
        if result.returncode:
            time.sleep(.2)  # Plugin reload may briefly remove its IPC target.
            continue
        state = json.loads(result.stdout)
        if state.get("session", {}).get("sessionId") == session_id and state["session"]["phase"] == phase:
            print("Native OpenCode -> island:", phase, "on", state.get("screenName"))
            return
        time.sleep(.2)
    raise AssertionError("Island did not receive native OpenCode " + phase)


def main():
    """Exercise OpenCode plugin -> bridge -> live island transitions on a temporary session."""
    # Verify the dynamic-island plugin is active and create an isolated test session.
    plugins = api("plugin.list")["data"]
    plugin = next(p for p in plugins if p["id"] == "dynamic-island")
    assert plugin["state"]["status"] == "active", plugin
    session_id = api("session.create", "--data", json.dumps({"title": "Island integration verification"}))["data"]["id"]
    try:
        # Trigger waiting -> working phase transitions via a temporary form create/cancel.
        form = api("session.form.create", "--param", "sessionID=" + session_id, "--data",
                   json.dumps({"title": "Island integration verification", "fields": [{"key": "check", "type": "boolean"}]}))
        wait_for(session_id, "waiting")
        api("session.form.cancel", "--param", "sessionID=" + session_id, "--param", "formID=" + form["data"]["id"])
        wait_for(session_id, "working")
    finally:
        # Remove the temporary OpenCode session, its bridge record, and collapse the island.
        api("DELETE", "/api/session/" + session_id)
        time.sleep(.3)
        record_path(state_directory(), "opencode", session_id).unlink(missing_ok=True)
        subprocess.run(["omarchy-shell", "island", "collapse"], check=True, capture_output=True)


if __name__ == "__main__":
    main()
