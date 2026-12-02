"""Small, on-demand ASUS D-Bus bridge for the island's hardware tab.

No polling daemon, root privileges, shell interpolation or direct EC writes.
Writes affect only the selected lighting device or fan/profile, through asusd.
"""
from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


# ---- D-Bus endpoints, hardware enums, and Aura/Slash protocol mappings ----
SERVICE = "xyz.ljones.Asusd"
ROOT = "/xyz/ljones"
PROFILES = {"Balanced": 0, "Performance": 1, "Quiet": 2}
FANS = {"CPU", "GPU", "MID"}
EFFECTS = {"Static": 0, "Breathe": 1, "Rainbow cycle": 2,
           "Rainbow wave": 3, "Pulse": 10}
AURA_INTERFACE = "xyz.ljones.Aura"
RGB_FIELDS = ("effect", "rgb", "rgb2", "speed", "brightness")
SLASH_INTERFACE = "xyz.ljones.Slash"
# ASUS SlashMode values are firmware IDs, not positions in the effect list.
SLASH_MODES = {"Static": 0x06, "Bounce": 0x10, "Slash": 0x12, "Loading": 0x13,
               "BitStream": 0x1d, "Transmission": 0x1a, "Flow": 0x19, "Flux": 0x25,
               "Phantom": 0x24, "Spectrum": 0x26, "Hazard": 0x32, "Interfacing": 0x33,
               "Ramp": 0x34, "GameOver": 0x42, "Start": 0x43, "Buzzer": 0x44}
SLASH_PROPERTIES = {"enabled": ("Enabled", "b"), "brightness": ("Brightness", "y"),
                    "mode": ("Mode", "y")}


# ---- D-Bus transport (busctl) and ASUS device discovery ----
def run(*args):
    """Execute a subprocess command without a shell and raise on non-zero exit."""
    result = subprocess.run(list(args), capture_output=True, text=True, timeout=8)
    if result.returncode:
        raise RuntimeError((result.stderr or result.stdout).strip()[:300] or "ASUS command failed")
    return result.stdout.strip()


def get(path, interface, prop):
    """Read a single D-Bus property value from asusd via busctl."""
    return json.loads(run("busctl", "--system", "--json=short", "get-property",
                          SERVICE, path, interface, prop))["data"]


def set_property(path, interface, prop, signature, *values):
    """Write a typed D-Bus property value to asusd via busctl."""
    run("busctl", "--system", "set-property", SERVICE, path, interface,
        prop, signature, *(str(v) for v in values))


def call(method, signature, *values):
    """Invoke a method on asusd's FanCurves D-Bus interface and return parsed JSON."""
    output = run("busctl", "--system", "--json=short", "call", SERVICE, ROOT,
                 "xyz.ljones.FanCurves", method, signature, *(str(v) for v in values))
    return json.loads(output)["data"] if output else None


def device_paths():
    """List all D-Bus object paths exposed under the asusd service tree."""
    return run("busctl", "--system", "--list", "tree", SERVICE).splitlines()


def keyboard(paths=None):
    """Locate the built-in ASUS keyboard Aura D-Bus object path (USB 0b05:19b6)."""
    # GA403UV's built-in keyboard is USB 0b05:19b6. The other Aura device
    # (193b) is independent: never broadcast keyboard writes to every Aura device.
    matches = [p for p in (device_paths() if paths is None else paths)
               if p.startswith(ROOT + "/aura/19b6_")]
    if len(matches) != 1:
        raise RuntimeError("Built-in ASUS keyboard unavailable. Check asusd, then Refresh.")
    return matches[0]


# ---- Slash lid light D-Bus helpers ----
def slash_status(paths):
    """Query current Slash lid-light properties from the 193b USB device, or return None."""
    # asusd registers this lid light on the 193b USB device, whose bus address can change.
    matches = [path for path in paths if path.startswith(ROOT + "/aura/193b_")]
    if len(matches) != 1:
        return None
    path = matches[0]
    output = run("busctl", "--system", "--json=short", "call", SERVICE, path,
                 "org.freedesktop.DBus.Properties", "GetAll", "s", SLASH_INTERFACE)
    properties = json.loads(output)["data"][0]
    if any(properties.get(prop, {}).get("type") != signature
           for prop, signature in SLASH_PROPERTIES.values()):
        return None
    state = {key: properties[prop]["data"] for key, (prop, _) in SLASH_PROPERTIES.items()}
    return {"path": path, "modes": list(SLASH_MODES), **state,
            "mode": next((name for name, code in SLASH_MODES.items() if code == state["mode"]), "")}


def apply_slash(request):
    """Back up, write, and verify a single Slash light setting change through asusd."""
    paths = device_paths()
    before = slash_status(paths)
    if before is None:
        raise RuntimeError("Slash light unavailable. Check asusd, then Reload.")
    key, value = request["setting"], request["value"]
    if before[key] == value:
        return {"ok": True, "slash": before}
    # asusd's brightness setter can power on the light when it is off.
    if key != "enabled" and not before["enabled"]:
        raise ValueError("Turn on the Slash light before adjusting it.")
    saved = backup({"slash": before})
    prop, signature = SLASH_PROPERTIES[key]
    wire_value = SLASH_MODES[value] if key == "mode" else value
    set_property(before["path"], SLASH_INTERFACE, prop, signature, wire_value)
    after = slash_status(paths)
    if after is None or after[key] != value:
        raise RuntimeError(f"ASUS did not retain the Slash light setting. Reload and retry. Previous settings: {saved}")
    return {"ok": True, "slash": after, "backup": saved}


# ---- Request payload validation ----
def integer(value, low, high, name):
    """Verify that value is a strict int within [low, high] before passing it to D-Bus."""
    if type(value) is not int or not low <= value <= high:
        raise ValueError(f"{name} must be an integer from {low} to {high}.")
    return value


def validate_request(request):
    """Validate an incoming JSON hardware action payload and return its action name."""
    action = request.get("action", "status")
    if action in ("status", "telemetry"):
        return action
    if action == "keyboard-step":
        if request.get("direction") not in ("up", "down"):
            raise ValueError("Choose up or down for keyboard brightness.")
        return action
    if action == "slash":
        key, value = request.get("setting"), request.get("value")
        if key == "enabled" and type(value) is bool:
            return action
        if key == "brightness":
            integer(value, 0, 255, "Slash brightness")
            return action
        if key == "mode" and isinstance(value, str) and value in SLASH_MODES:
            return action
        raise ValueError("Choose a supported Slash light setting.")
    if action in ("copy", "save", "paste", "load"):
        if request.get("profile") not in PROFILES or request.get("fan") not in FANS:
            raise ValueError("Choose an available profile and fan.")
        if action in ("copy", "save"):
            validate_request(dict(request, action="curve"))
        return action
    if action == "rgb":
        if request.get("effect") not in EFFECTS:
            raise ValueError("Choose a supported keyboard effect.")
        for key in ("rgb", "rgb2"):
            value = request.get(key)
            if not isinstance(value, list) or len(value) != 3:
                raise ValueError("RGB colors need three channels.")
            for channel in value:
                integer(channel, 0, 255, "RGB channel")
        integer(request.get("brightness"), 0, 3, "Brightness")
        if "brightnessPercent" in request:
            if request["effect"] != "Static":
                raise ValueError("Percentage brightness requires the Static effect.")
            integer(request["brightnessPercent"], 0, 100, "Brightness percentage")
        if request.get("speed") not in ("Low", "Med", "High"):
            raise ValueError("Choose a supported effect speed.")
    elif action in ("curve", "firmware"):
        if request.get("profile") not in PROFILES or request.get("fan") not in FANS:
            raise ValueError("Choose an available profile and fan.")
        if action == "curve":
            points = request.get("points")
            if not isinstance(points, list) or len(points) != 8:
                raise ValueError("Fan curves need exactly eight points.")
            previous = (0, -1)
            for point in points:
                if not isinstance(point, dict):
                    raise ValueError("Each fan point needs temperature and duty values.")
                temp = integer(point.get("temp"), 20, 100, "Temperature")
                pwm = integer(point.get("pwm"), 0, 255, "Fan duty")
                if temp < previous[0] or pwm < previous[1]:
                    raise ValueError("Temperatures and fan speeds must not decrease along the curve.")
                previous = (temp, pwm)
            if type(request.get("enabled")) is not bool:
                raise ValueError("Choose whether the custom curve is enabled.")
    else:
        raise ValueError("Unknown hardware action.")
    return action


# ---- Sysfs telemetry and ASUS hardware state readers ----
def telemetry():
    """Read CPU temperature (k10temp) and fan RPMs (asus) directly from hwmon sysfs."""
    result = {"cpuTemp": None, "rpm": {}}
    for device in Path("/sys/class/hwmon").glob("*"):
        try:
            name = (device / "name").read_text().strip()
            if name == "k10temp":
                result["cpuTemp"] = round(int((device / "temp1_input").read_text()) / 1000, 1)
            if name == "asus":
                for number, fan in enumerate(("CPU", "GPU", "MID"), 1):
                    result["rpm"][fan] = int((device / f"fan{number}_input").read_text())
        except (OSError, ValueError):
            continue
    return result


def keyboard_state(path):
    """Read the keyboard's active Aura mode, colors, speed, and brightness level."""
    mode = get(path, AURA_INTERFACE, "LedModeData")
    return {"keyboard": path, "effect": next((k for k, v in EFFECTS.items() if v == mode[0]), None),
            "rgb": mode[2], "rgb2": mode[3], "speed": mode[4],
            "brightness": get(path, AURA_INTERFACE, "Brightness")}


def keyboard_effects(path):
    """List supported keyboard lighting effect names reported by asusd."""
    supported = get(path, AURA_INTERFACE, "SupportedBasicModes")
    return [name for name, value in EFFECTS.items() if value in supported]


def status():
    """Collect a full hardware snapshot (keyboard, profiles, fan curves, Slash, telemetry)."""
    paths = device_paths()
    path = keyboard(paths)
    lighting = keyboard_state(path)
    current = get(ROOT, "xyz.ljones.Platform", "PlatformProfile")
    profiles = {}
    for name, value in PROFILES.items():
        curves = call("FanCurveData", "u", value)[0]
        profiles[name] = {fan: {"enabled": enabled, "points": [
            {"temp": t, "pwm": p} for t, p in zip(temps, pwms)]}
            for fan, pwms, temps, enabled in curves}
    effects = keyboard_effects(path)
    try:
        slash = slash_status(paths)
    except (RuntimeError, OSError, subprocess.TimeoutExpired, ValueError, KeyError):
        # A missing or older Slash interface must not disable keyboard or fan controls.
        slash = None
    return {**lighting, "effect": lighting["effect"] or "Static",
            "effects": effects,
            "activeProfile": next((k for k, v in PROFILES.items() if v == current), "Unknown"),
            "profiles": profiles, "slash": slash, **telemetry()}


# ---- State persistence, backups, and Static brightness intent ----
def state_directory():
    """Return the XDG state directory used for hardware backups, intents, and saved curves."""
    return Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))) / "omarchy/island-hardware"


def backup(snapshot):
    """Persist a timestamped JSON snapshot before mutating hardware state."""
    directory = state_directory()
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"before-{time.time_ns()}.json"
    path.write_text(json.dumps(snapshot, indent=2) + "\n")
    return str(path)


def keyboard_wire(request):
    """Translate a keyboard request into hardware wire values, scaling Static RGB by percent."""
    settings = {key: request[key] for key in RGB_FIELDS}
    percent = request.get("brightnessPercent")
    if percent is not None:
        settings["brightness"] = 3 if percent else 0
        if percent:
            # Static uses the primary RGB color. Round exact halves up in byte space.
            settings["rgb"] = [(channel * percent + 50) // 100 for channel in request["rgb"]]
    return settings


def keyboard_intent(state):
    """Overlay saved unscaled Static RGB/percent intent when hardware readback agrees."""
    # Keep original color and percent only while the complete ASUS readback agrees.
    try:
        intent = json.loads((state_directory() / "keyboard.json").read_text())
        if not isinstance(intent, dict) or "brightnessPercent" not in intent:
            return state
        validate_request(dict(intent, action="rgb"))
    except (OSError, ValueError, TypeError):
        return state
    if all(state[key] == value for key, value in keyboard_wire(intent).items()):
        return dict(state, rgb=intent["rgb"], brightnessPercent=intent["brightnessPercent"])
    return state


@contextmanager
def keyboard_lock():
    """Serialize keyboard reads and writes across the UI panel and Fn-key shortcuts."""
    directory = state_directory()
    directory.mkdir(parents=True, exist_ok=True)
    # Read the current value under the same lock as panel edits and held Fn keys.
    with (directory / "keyboard.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield directory / "keyboard.json"


def write_keyboard(request, before, intent_path):
    """Back up, apply, verify, and record keyboard lighting settings on asusd."""
    saved = backup(before)
    settings = keyboard_wire(request)
    path = before["keyboard"]
    set_property(path, AURA_INTERFACE, "LedModeData",
                 "(uu(yyy)(yyy)ss)", EFFECTS[settings["effect"]], 0,
                 *settings["rgb"], *settings["rgb2"], settings["speed"], "Right")
    set_property(path, AURA_INTERFACE, "Brightness", "u", settings["brightness"])
    # Verify the same device that was backed up, independent of fan or Slash state.
    after = keyboard_state(path)
    if any(after[key] != value for key, value in settings.items()):
        raise RuntimeError(f"ASUS did not retain the requested settings. Reload and retry. Previous settings: {saved}")
    if "brightnessPercent" in request:
        intent = {key: request[key] for key in (*RGB_FIELDS, "brightnessPercent")}
        atomic_write(intent_path, json.dumps(intent, indent=2) + "\n")
    else:
        intent_path.unlink(missing_ok=True)
    return {"ok": True, "state": keyboard_intent(after), "backup": saved}


# ---- Keyboard lighting actions and shortcut stepping ----
def apply_keyboard(request):
    """Validate effect support under lock and apply a full keyboard RGB configuration."""
    with keyboard_lock() as intent_path:
        path = keyboard()
        if request["effect"] not in keyboard_effects(path):
            raise ValueError("This keyboard does not support that effect.")
        return write_keyboard(request, keyboard_state(path), intent_path)


def step_keyboard(direction):
    """Step keyboard brightness up or down (10% in Static, 0-3 steps otherwise)."""
    step = 1 if direction == "up" else -1
    with keyboard_lock() as intent_path:
        path = keyboard()
        before = keyboard_state(path)
        level = before["brightness"]
        if before["effect"] == "Static":
            lighting = keyboard_intent(before)
            current = lighting.get("brightnessPercent", round(level * 100 / 3))
            percent = max(0, min(100, current + step * 10))
            if percent != current:
                request = dict(lighting, brightnessPercent=percent)
                write_keyboard(request, before, intent_path)
            return {"ok": True, "brightnessPercent": percent}

        # Animated effects use the hardware steps. Leave their mode and colors intact.
        new_level = max(0, min(3, level + step))
        if new_level != level:
            saved = backup(before)
            set_property(path, AURA_INTERFACE, "Brightness", "u", new_level)
            if get(path, AURA_INTERFACE, "Brightness") != new_level:
                raise RuntimeError(f"ASUS did not retain keyboard brightness. Previous settings: {saved}")
        return {"ok": True, "brightnessPercent": round(new_level * 100 / 3)}


# ---- Fan curve clipboard and XDG preset persistence ----
def curve_document(request):
    """Serialize a fan curve payload into the versioned clipboard/preset JSON envelope."""
    return {"kind": "island-fan-curve", "version": 1,
            **{key: request[key] for key in ("profile", "fan", "points", "enabled")}}


def read_curve(text, request):
    """Parse and validate an imported clipboard or preset fan curve JSON document."""
    if len(text) > 16384:
        raise ValueError("Fan curve configuration is too large. Copy a curve from Hardware.")
    try:
        value = json.loads(text)
    except ValueError:
        raise ValueError("Invalid fan curve JSON. Copy a curve from Hardware.") from None
    if not isinstance(value, dict) or value.get("kind") != "island-fan-curve" or type(value.get("version")) is not int or value["version"] != 1:
        raise ValueError("Unsupported fan curve configuration. Copy a curve from Hardware.")
    # Source fan/profile are descriptive. Paste always targets the selection.
    curve = {"points": value.get("points"), "enabled": value.get("enabled")}
    validate_request(dict(curve, action="curve", profile=request["profile"], fan=request["fan"]))
    return curve


def transfer_curve(request, action):
    """Handle copy/paste (Wayland clipboard) and save/load (XDG preset files) actions."""
    path = state_directory() / "curves" / f'{request["profile"]}-{request["fan"]}.json'
    if action == "paste":
        return {"ok": True, "curve": read_curve(run("wl-paste", "--no-newline"), request)}
    if action == "load":
        if not path.exists():
            raise ValueError("No saved curve for this fan and profile. Use Save first.")
        return {"ok": True, "curve": read_curve(path.read_text(), request)}
    text = json.dumps(curve_document(request), indent=2) + "\n"
    if action == "copy":
        # wl-copy's clipboard owner outlives its parent. Do not capture pipes
        # inherited by that owner or completion waits until clipboard replacement.
        subprocess.run(["wl-copy", "--type", "text/plain", "--", text],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=8, check=True)
        return {"ok": True}
    atomic_write(path, text)
    return {"ok": True, "savedPath": str(path)}


def atomic_write(path, text):
    """Write text via a temporary file in the target directory and replace atomically."""
    path.parent.mkdir(parents=True, exist_ok=True)
    # Interrupted saves must leave the previous verified settings intact.
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(text)
        temporary.replace(path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


# ---- Request dispatcher and CLI entrypoint ----
def execute(request):
    """Validate and dispatch a hardware action, verifying fan curve writes against asusd."""
    # Reject invalid inputs before even reading the daemon, let alone mutating it.
    action = validate_request(request)
    if action in ("copy", "save", "paste", "load"):
        return transfer_curve(request, action)
    if action == "telemetry":
        return {"ok": True, "telemetry": telemetry()}
    if action == "slash":
        return apply_slash(request)
    if action == "rgb":
        return apply_keyboard(request)
    if action == "keyboard-step":
        return step_keyboard(request["direction"])
    before = status()
    saved = ""
    if action != "status":
        if request["fan"] not in before["profiles"][request["profile"]]:
            raise ValueError("This fan is unavailable in the selected profile.")
        saved = backup(before)
        if action == "firmware":
            call("SetProfileFanCurveEnabled", "usb", PROFILES[request["profile"]], request["fan"], "false")
        else:
            points = request["points"]
            call("SetFanCurve", "u(s(yyyyyyyy)(yyyyyyyy)b)",
                 PROFILES[request["profile"]], request["fan"],
                 *(p["pwm"] for p in points), *(p["temp"] for p in points),
                 str(request["enabled"]).lower())
    after = status() if saved else before
    if action == "curve":
        matched = after["profiles"][request["profile"]][request["fan"]] == {
            "points": request["points"], "enabled": request["enabled"]}
    elif action == "firmware":
        matched = not after["profiles"][request["profile"]][request["fan"]]["enabled"]
    else:
        matched = True
    if not matched:
        raise RuntimeError(f"ASUS did not retain the requested settings. Reload and retry. Previous settings: {saved}")
    return {"ok": True, "state": keyboard_intent(after), "backup": saved}


def main():
    """CLI entrypoint: parse JSON or brightness-shortcut args and print a JSON result."""
    try:
        shortcut = len(sys.argv) == 3 and sys.argv[1] == "keyboard-brightness"
        request = {"action": "keyboard-step", "direction": sys.argv[2]} if shortcut else (
            json.loads(sys.argv[1]) if len(sys.argv) == 2 else {"action": "status"})
        if not isinstance(request, dict):
            raise ValueError("Hardware request must be an object.")
        result = execute(request)
    except Exception as error:
        result = {"ok": False, "error": str(error)[:400]}
    print(json.dumps(result), flush=True)
    if result["ok"] and shortcut:
        # Report the verified percentage through the same OSD as the stock bindings.
        subprocess.run(["omarchy", "osd", "-i", "keyboard", "-p",
                        str(result["brightnessPercent"])], check=False)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
