"""Own staged Hyprland layouts, readback, confirmation, and hotplug recovery.

Runs both as a per-session UNIX-socket service (`serve`) and as a one-shot IPC
client (`request`) invoked by `DisplayClient.qml` to inspect outputs, preview
layout edits with a 15-second confirmation timer, and recover from hotplug or
lid-state changes.
"""

import argparse
from collections import Counter
from copy import deepcopy
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import select
import socket
import subprocess
import sys
import tempfile
import time
import uuid


# Supported override keys, Hyprland mode/position patterns, and IPC/preview limits.
FIELDS = ("enabled", "x", "y", "transform", "refreshMode")
MODE = re.compile(r"^(\d+)x(\d+)(?:@|$)")
REFRESH_MODE = re.compile(r"(\d{1,5})x(\d{1,5})@(\d{1,4}(?:\.\d{1,3})?)")
POSITION = re.compile(r"^(-?\d+)x(-?\d+)$")
TIMEOUT = 15
SOCKET = ".di.sock"
MAX_REQUEST = 65536


class DisplayError(RuntimeError):
    """User-facing error raised when a display operation or validation fails."""
    pass


def atomic_write(path, text):
    """Write text to path via a synced temporary file and atomic rename."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(text)
            stream.flush()
            os.fsync(stream.fileno())
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def hardware(row):
    """Return a normalized (make, model, serial) tuple for hardware matching."""
    return tuple(str(row.get(field) or "").strip().casefold() for field in ("make", "model", "serial"))


def overrides_for(saved, outputs):
    """Match saved per-output overrides to live outputs by connector or unique hardware ID."""
    counts = Counter(row["identity"] for row in outputs.values())
    saved_counts = Counter(tuple(entry["identity"]) for entry in saved)
    matches = {}
    for name, row in outputs.items():
        identity = row["identity"]
        candidates = [entry for entry in saved if tuple(entry["identity"]) == identity]
        exact = next((entry for entry in candidates if entry["connector"] == name), None)
        if exact:
            matches[name] = exact
        elif (any(identity) and counts[identity] == saved_counts[identity] == 1
              and not candidates[0].get("ambiguous")):
            matches[name] = candidates[0]
    return matches


def valid_fields(fields):
    """Validate an override field mapping against allowed keys and value bounds."""
    return (isinstance(fields, dict) and fields and set(fields) <= set(FIELDS)
            and ("enabled" not in fields or type(fields["enabled"]) is bool)
            and ("transform" not in fields or type(fields["transform"]) is int and 0 <= fields["transform"] <= 7)
            and ("refreshMode" not in fields or isinstance(fields["refreshMode"], str)
                 and REFRESH_MODE.fullmatch(fields["refreshMode"]) is not None)
            and ("x" in fields) == ("y" in fields)
            and all(type(fields[key]) is int and abs(fields[key]) <= 100000 for key in ("x", "y") if key in fields))


def read_saved(path):
    """Load and validate the persisted display overrides from island-displays.json."""
    try:
        data = json.loads(path.read_text())
    except FileNotFoundError:
        return []
    except (ValueError, OSError) as error:
        raise DisplayError("Could not read the saved display layout.") from error
    if not isinstance(data, dict) or data.get("version") != 1 or not isinstance(data.get("outputs"), list):
        raise DisplayError("The saved display layout has an unsupported format.")
    for entry in data["outputs"]:
        if (not isinstance(entry, dict) or not isinstance(entry.get("connector"), str)
                or not isinstance(entry.get("identity"), list) or len(entry["identity"]) != 3
                or not all(isinstance(value, str) for value in entry["identity"])
                or not valid_fields(entry.get("fields"))):
            raise DisplayError("The saved display layout contains an invalid output.")
    return data["outputs"]


def base_rule(rules, row):
    """Find the highest-precedence Hyprland base monitor rule applying to row."""
    return next((rule for rule in reversed(rules)
                 if rule["output"] == row["name"] or rule["output"].startswith("desc:")
                 and row["description"].startswith(rule["output"][5:].strip())),
                next((rule for rule in rules if not rule["output"]), {}))


def same_refresh_mode(left, right):
    """Return True if two WIDTHxHEIGHT@RATE strings match within Hyprland's rate rounding."""
    # Hyprland advertises two decimal places and reports the exact active rate.
    # Keep the tolerance below the difference between 59.94 Hz and 60 Hz.
    a = REFRESH_MODE.fullmatch(left or "")
    b = REFRESH_MODE.fullmatch(right or "")
    return bool(a and b and a.groups()[:2] == b.groups()[:2]
                and abs(float(a[3]) - float(b[3])) <= .011)


def logical_size(row):
    """Return floor-scaled logical (width, height) after applying rotation transform."""
    width, height = row["width"], row["height"]
    if row["transform"] % 2:
        width, height = height, width
    return math.floor(width / row["scale"]), math.floor(height / row["scale"])


def layout_error(outputs):
    """Return an error string if no display remains enabled or any active tiles overlap."""
    tiles = [row for row in outputs.values() if row["enabled"] and not row["mirror"]]
    if not tiles:
        return "Leave at least one display on."
    for index, left in enumerate(tiles):
        width, height = logical_size(left)
        for right in tiles[index + 1:]:
            other_width, other_height = logical_size(right)
            if (left["x"] < right["x"] + other_width and right["x"] < left["x"] + width
                    and left["y"] < right["y"] + other_height and right["y"] < left["y"] + height):
                return f'{left["name"]} and {right["name"]} overlap.'
    return ""


def lua_string(value):
    """Encode a string using Lua decimal byte escapes to avoid syntax injection."""
    # Decimal byte escapes work for EDIDs with arbitrary Unicode and prevent a
    # connector or description from introducing executable Lua syntax.
    return '"' + "".join(f"\\{byte:03d}" for byte in value.encode()) + '"'


class Hyprland:
    """Backend adapter for querying Hyprland monitor state and applying Lua rule overlays."""

    def __init__(self, runtime):
        """Initialize runtime paths for Hyprland base rules and generated overlay rules."""
        self.runtime = runtime
        self.rules_path = runtime / "island-display-rules.lua"
        self.base_path = runtime / "island-display-base"

    @staticmethod
    def command(*args):
        """Invoke hyprctl with args and return stripped stdout, raising DisplayError on failure."""
        result = subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=2)
        if result.returncode:
            raise DisplayError(result.stderr.strip() or "Hyprland IPC is unavailable.")
        return result.stdout.strip()

    def monitor_json(self):
        """Query `j/monitors all` directly over Hyprland's UNIX socket."""
        # Avoid spawning hyprctl for every inventory polling tick.
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(2)
            client.connect(str(self.runtime / ".socket.sock"))
            client.sendall(b"j/monitors all")
            return json.load(client.makefile("r"))

    def inventory(self):
        """Combine live Hyprland monitor JSON with base rules into normalized output state."""
        raw = self.monitor_json()
        keys = ("output", "mode", "scale", "position", "transform", "disabled", "mirror")
        parts = self.base_path.read_bytes().decode().split("\0")[:-1]
        rules = [dict(zip(keys, parts[index:index + len(keys)])) for index in range(0, len(parts), len(keys))]
        outputs = {}
        for item in raw:
            name = item["name"]
            if name == "FALLBACK":
                continue
            base = base_rule(rules, item)
            enabled = not item["disabled"]
            mode = MODE.match(base.get("mode", "")) or next(
                (m for mode in item["availableModes"] if (m := MODE.match(mode))), None)
            modes = [value.removesuffix("Hz") for value in item["availableModes"]]
            position = POSITION.fullmatch(base.get("position", ""))
            width, height = (item["width"], item["height"]) if enabled and item["width"] else (
                tuple(map(int, mode.groups())) if mode else (max(item["width"], 1), max(item["height"], 1)))
            refresh_modes = sorted({value for value in modes if (match := REFRESH_MODE.fullmatch(value))
                                    and (int(match[1]), int(match[2])) == (width, height)},
                                   key=lambda value: float(value.split("@")[1]))
            rate = item["refreshRate"]
            configured_mode = base.get("mode", "")
            refresh_mode = (f"{width}x{height}@{rate:.3f}" if enabled and rate > 0
                            else configured_mode if REFRESH_MODE.fullmatch(configured_mode)
                            else f"{width}x{height}@{rate:.3f}" if rate > 0 else "")
            scale = base.get("scale", "")
            if enabled or scale in ("", "auto"):
                scale = item["scale"]
            # Disabled outputs can report stale geometry or zero scale. A
            # preferred-mode estimate is replaced by verified geometry on enable.
            outputs[name] = dict(name=name, description=item["description"],
                                 model=item["model"].strip() or item["description"] or name,
                                 identity=hardware(item), enabled=enabled,
                                 base_enabled=base.get("disabled") != "true",
                                 internal=name.startswith(("eDP-", "LVDS-", "DSI-")),
                                 x=item["x"] if enabled or not position else int(position[1]),
                                 y=item["y"] if enabled or not position else int(position[2]),
                                 transform=item["transform"] if enabled else int(base.get("transform") or 0),
                                 scale=float(scale) if float(scale or 0) > 0 else 1,
                                 width=width, height=height, refreshMode=refresh_mode,
                                 refreshModes=refresh_modes,
                                 mirror=base.get("mirror") or ("" if item["mirrorOf"] == "none" else item["mirrorOf"]))
        return outputs

    @staticmethod
    def lid_closed():
        """Return True if ACPI or Omarchy hardware state reports a closed laptop lid."""
        states = list(Path("/proc/acpi/button/lid").glob("*/state"))
        if states:
            return any("closed" in path.read_text() for path in states)
        try:
            return subprocess.run(["omarchy-hw-laptop-closed"], timeout=2,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
        except FileNotFoundError:
            return False

    def apply(self, overlays, outputs):
        """Write island-display-rules.lua atomically, reload Hyprland, and check config errors."""
        entries = []
        for name, fields in overlays.items():
            properties = [f"name={lua_string(name)}", f"description={lua_string(outputs[name]['description'])}"]
            if "enabled" in fields:
                properties.append("disabled=" + ("false" if fields["enabled"] else "true"))
            if "x" in fields:
                properties.append(f'position="{fields["x"]}x{fields["y"]}"')
            if "transform" in fields:
                properties.append(f'transform={fields["transform"]}')
            if "refreshMode" in fields:
                properties.append("mode=" + lua_string(fields["refreshMode"]))
            entries.append("{" + ",".join(properties) + "}")
        atomic_write(self.rules_path, "return {" + ",\n".join(entries) + "}\n")
        if self.command("reload") != "ok":
            raise DisplayError("Hyprland rejected the layout reload.")
        errors = self.command("configerrors")
        if errors:
            raise DisplayError("Hyprland reported a configuration error.")


class Controller:
    """State machine managing saved display layouts, staged previews, and hotplug recovery."""

    def __init__(self, backend, path, clock=time.monotonic, sleep=time.sleep):
        """Load saved overrides from path and initialize controller tracking state."""
        self.backend = backend
        self.path = path
        self.clock = clock
        self.sleep = sleep
        self.saved = read_saved(path)
        self.outputs = {}
        self.applied = None
        self.lid = False
        self.preview = None
        self.message = ""
        self.retry_at = 0

    def topology(self):
        """Return a mapping of connected output names to hardware identity tuples."""
        return {name: row["identity"] for name, row in self.outputs.items()}

    def generation(self):
        """Return a content hash of current outputs used to guard against stale edits."""
        return hashlib.sha256(json.dumps(self.outputs, sort_keys=True).encode()).hexdigest()

    def effective(self, saved):
        """Compute runtime overlay rules from saved overrides, lid state, and safety fallbacks."""
        outputs = self.outputs
        overlays = {name: dict(entry["fields"]) for name, entry in overrides_for(saved, outputs).items()}
        # On a bandwidth-limited connector, keep the saved preference for a
        # later reconnection and leave this output on its base mode for now.
        for name, fields in overlays.items():
            advertised = outputs[name]["refreshModes"]
            if ("refreshMode" in fields and advertised
                    and not any(same_refresh_mode(mode, fields["refreshMode"]) for mode in advertised)):
                fields.pop("refreshMode")
        intended = {name: overlays.get(name, {}).get("enabled", row["base_enabled"])
                    for name, row in outputs.items()}
        external = any(intended[name] and not row["internal"] and not row["mirror"] for name, row in outputs.items())
        if self.lid and external:
            for name, row in outputs.items():
                if row["internal"]:
                    intended[name] = False
                    if name in overlays or row["base_enabled"]:
                        overlays.setdefault(name, {})["enabled"] = False
        if any(intended[name] and not row["mirror"] for name, row in outputs.items()) or not outputs:
            return overlays, ""
        # Prefer to leave the internal panel available if none of the saved
        # enabled displays are connected. Never write this fallback to disk.
        usable = [name for name, row in outputs.items() if not row["mirror"]]
        if not usable:
            return overlays, ""
        fallback = min(usable, key=lambda name: (not outputs[name]["internal"], name))
        overlays.setdefault(fallback, {})["enabled"] = True
        return overlays, fallback

    @staticmethod
    def matches(outputs, expected):
        """Return True when live outputs satisfy every expected field state."""
        for name, fields in expected.items():
            row = outputs.get(name)
            if not row or any((not same_refresh_mode(row[key], value) if key == "refreshMode" else row[key] != value)
                              for key, value in fields.items() if key == "enabled" or row["enabled"]):
                return False
        return True

    def install(self, overlays, expected, topology=None):
        """Apply overlays via the backend and poll until Hyprland verifies the expected state."""
        self.backend.apply(overlays, self.outputs)
        deadline = self.clock() + 2.5
        while self.clock() < deadline:
            self.outputs = self.backend.inventory()
            if topology is not None and topology != self.topology():
                raise DisplayError("Connected displays changed. The preview was canceled.")
            if self.matches(self.outputs, expected) and any(row["enabled"] and not row["mirror"] for row in self.outputs.values()):
                self.applied = overlays
                return
            self.sleep(.05)
        raise DisplayError("Hyprland did not verify the display layout.")

    def expected(self, overlays):
        """Build the expected enabled/override field map after applying overlays."""
        return {name: {"enabled": row["base_enabled"], **overlays.get(name, {})}
                for name, row in self.outputs.items()}

    def refresh(self):
        """Poll inventory and lid state, enforce preview deadlines, and reconcile drift."""
        # A stalled inventory must not extend the confirmation deadline.
        if self.preview and self.clock() >= self.preview["deadline"]:
            self.revert("Display changes reverted.")
        self.outputs = self.backend.inventory()
        self.lid = self.backend.lid_closed()
        if self.preview:
            if self.topology() != self.preview["topology"] or self.lid != self.preview["lid"]:
                self.revert("Connected displays or lid state changed. The preview was reverted.", restore=False)
            elif not self.matches(self.outputs, self.preview["expected"]):
                self.revert("The live layout changed. The preview was reverted.")
            return

        overlays, _ = self.effective(self.saved)
        if not self.outputs or self.clock() < self.retry_at:
            return
        if self.applied != overlays or (overlays and not self.matches(self.outputs, self.expected(overlays))):
            # With no saved layout, leave existing runtime monitor choices alone
            # unless this service has stale rules from an interrupted preview.
            if overlays or self.applied or (self.applied is None and self.backend.rules_path.exists()):
                self.retry_at = self.clock() + 3
                self.install(overlays, self.expected(overlays))
            self.applied = overlays

    def start_preview(self, generation, edits):
        """Validate draft edits, apply them temporarily, and start the confirmation window."""
        if self.preview or generation != self.generation():
            raise DisplayError("Display layout changed. Review it before applying.")
        if not isinstance(edits, dict) or not edits or not set(edits) <= self.outputs.keys():
            raise DisplayError("Select connected displays to edit.")
        candidate = deepcopy(self.saved)
        matches = overrides_for(candidate, self.outputs)
        counts = Counter(row["identity"] for row in self.outputs.values())
        proposed = deepcopy(self.outputs)
        for name, fields in edits.items():
            if not valid_fields(fields):
                raise DisplayError("Invalid display coordinates or orientation.")
            row = proposed[name]
            if row["mirror"] and set(fields) != {"enabled"}:
                raise DisplayError("Mirrored displays use the mode and arrangement of their source.")
            row.update(fields)
            if "refreshMode" in fields and (not row["enabled"] or fields["refreshMode"] not in row["refreshModes"]):
                raise DisplayError("Select a supported refresh rate for this display's current resolution.")

        def save_fields(name, fields):
            """Merge validated fields for one output into the candidate override list."""
            row = proposed[name]
            entry = matches.get(name)
            if entry is None:
                entry = {"identity": list(row["identity"]), "fields": {}}
                candidate.append(entry)
                matches[name] = entry
            entry.update(connector=name, ambiguous=entry.get("ambiguous", False) or counts[row["identity"]] > 1)
            entry["fields"].update(fields)

        for name, fields in edits.items():
            save_fields(name, fields)
        overlays, fallback = self.effective(candidate)
        expected = self.expected(overlays)
        # Reflowing a base 'auto' rule during reload can move neighboring
        # displays. Persist the coordinates shown on the arrangement map.
        for name, row in proposed.items():
            row["enabled"] = expected[name]["enabled"]
            if row["enabled"] and not row["mirror"]:
                save_fields(name, {"x": row["x"], "y": row["y"]})
        if fallback:
            raise DisplayError("Leave at least one display on.")
        error = layout_error(proposed)
        if error:
            raise DisplayError(error)
        overlays, _ = self.effective(candidate)
        expected = self.expected(overlays)
        for name, row in proposed.items():
            if row["enabled"] and not row["mirror"]:
                expected[name]["transform"] = row["transform"]
                if self.outputs[name]["enabled"] and row["refreshMode"]:
                    expected[name].setdefault("refreshMode", row["refreshMode"])
        before = {name: {key: row[key] for key in FIELDS if key != "refreshMode" or row[key]}
                  for name, row in self.outputs.items()}
        self.preview = dict(token=uuid.uuid4().hex, candidate=candidate, topology=self.topology(),
                            before=before, expected=expected, lid=self.lid, deadline=0)
        try:
            self.install(overlays, expected, self.preview["topology"])
            if error := layout_error(self.outputs):
                raise DisplayError(error)
            self.preview["deadline"] = self.clock() + TIMEOUT
            self.message = ""
        except (DisplayError, OSError, ValueError, subprocess.SubprocessError) as error:
            self.revert("Display changes reverted.", restore=self.topology() == self.preview["topology"])
            raise DisplayError(str(error)) from error

    def revert(self, message, restore=True):
        """Cancel any active preview and restore the saved layout or pre-preview live state."""
        preview, self.preview = self.preview, None
        overlays, _ = self.effective(self.saved)
        try:
            if self.outputs:
                self.install(overlays, self.expected(overlays))
                if restore and not self.matches(self.outputs, preview["before"]):
                    restored = deepcopy(overlays)
                    for name, fields in preview["before"].items():
                        if name in self.outputs and not self.matches(self.outputs, {name: fields}):
                            restored.setdefault(name, {}).update(fields)
                    self.install(restored, preview["before"])
                    # Keep the old live-only adjustments until a user config
                    # change or another transaction replaces them.
                    self.applied = overlays
        except (DisplayError, OSError, ValueError, subprocess.SubprocessError):
            self.applied = None
            self.retry_at = 0
            raise DisplayError("Could not verify the restored layout. Display recovery will retry.")
        self.message = message

    def handle(self, request):
        """Dispatch an IPC action (`inventory`, `preview`, `confirm`, `revert`) and return state."""
        self.refresh()
        action = request.get("action")
        if action == "preview":
            self.start_preview(request.get("generation"), request.get("edits"))
        elif action in ("confirm", "revert"):
            if not self.preview or request.get("token") != self.preview["token"]:
                raise DisplayError("This display preview has already ended.")
            if action == "revert":
                self.revert("Display changes reverted.")
            else:
                candidate = self.preview["candidate"]
                atomic_write(self.path, json.dumps({"version": 1, "outputs": candidate}, indent=2) + "\n")
                self.saved, self.preview = candidate, None
                self.message = "Display layout saved."
        elif action != "inventory":
            raise DisplayError("Unknown display action.")
        return self.state()

    def state(self, error=""):
        """Serialize current display inventory, pending preview countdown, and status message."""
        matches = overrides_for(self.saved, self.outputs)
        displays = []
        for name, row in self.outputs.items():
            output = {key: value for key, value in row.items() if key not in ("identity", "base_enabled")}
            if not row["enabled"] and name in matches:
                output.update({k: v for k, v in matches[name]["fields"].items() if k != "enabled"})
            displays.append(output)
        displays.sort(key=lambda row: (not row["internal"], row["name"]))
        pending = self.preview
        return dict(displays=displays, generation=self.generation(), error=error,
                    fallback=self.effective(self.saved)[1] if not pending else "",
                    message=self.message, lidClosed=self.lid,
                    pending=dict(token=pending["token"], seconds=max(0, math.ceil(pending["deadline"] - self.clock())))
                    if pending else None)


def runtime_directory():
    """Return the Hyprland instance runtime directory for the current graphical session."""
    return Path(os.environ["XDG_RUNTIME_DIR"]) / "hypr" / os.environ["HYPRLAND_INSTANCE_SIGNATURE"]


def boot_time():
    """Return monotonic boot time so preview timeouts do not drift across suspend."""
    # Keep the 15-second limit even if the laptop suspends during a preview.
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def serve(runtime, state_path):
    """Run the single-instance UNIX socket server, refreshing state and hot-reloading on edits."""
    # The signature directory scopes the socket and lock to one graphical session.
    # Poll the full inventory because disabling a display also emits remove events.
    source = Path(__file__).resolve()
    revision = source.stat().st_mtime_ns
    with (runtime / "island-display.lock").open("a+") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        lock.seek(0)
        lock.truncate()
        lock.write(str(os.getpid()))
        lock.flush()
        address = runtime / SOCKET
        address.unlink(missing_ok=True)
        controller = Controller(Hyprland(runtime), state_path, clock=boot_time)
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
            server.bind(str(address))
            address.chmod(0o600)
            server.listen()
            try:
                while ((runtime / ".socket.sock").exists() and source.exists()
                       and controller.backend.base_path.exists()):
                    if not controller.preview and source.stat().st_mtime_ns != revision:
                        break
                    ready, _, _ = select.select([server], [], [], .5)
                    if not ready:
                        try:
                            controller.refresh()
                        except (DisplayError, OSError, ValueError, subprocess.SubprocessError) as error:
                            controller.message = str(error)
                        continue
                    with server.accept()[0] as client:
                        client.settimeout(.5)
                        try:
                            request = json.loads(client.makefile("rb").readline(MAX_REQUEST))
                            result = controller.handle(request if isinstance(request, dict) else {})
                        except (DisplayError, OSError, ValueError, subprocess.SubprocessError) as error:
                            result = controller.state(str(error))
                        try:
                            client.sendall(json.dumps(result).encode() + b"\n")
                        except OSError:
                            pass
            finally:
                address.unlink(missing_ok=True)
    # A reinstall replaces the service next to the QML. Let an in-flight
    # preview finish before handing the instance socket to the updated code.
    if source.exists() and source.stat().st_mtime_ns != revision:
        os.execv(sys.executable, [sys.executable, str(source), "serve"])


def main():
    """CLI entry point supporting `serve` daemon mode and `request` IPC mode."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("serve", "request"))
    parser.add_argument("payload", nargs="?")
    args = parser.parse_args()
    try:
        runtime = runtime_directory()
        if args.mode == "serve":
            state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
            serve(runtime, state / "omarchy/island-displays.json")
        else:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
                client.settimeout(16)
                client.connect(str(runtime / SOCKET))
                client.sendall(args.payload.encode() + b"\n")
                print(client.makefile().readline())
    except (DisplayError, KeyError, OSError) as error:
        if args.mode == "serve":
            raise SystemExit(str(error)) from error
        print(json.dumps({"error": "Display controller is unavailable."}))


if __name__ == "__main__":
    main()
