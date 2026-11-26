"""Small, on-demand ASUS D-Bus bridge for the island's hardware tab.

No polling daemon, root privileges, shell interpolation or direct EC writes.
Writes affect only the selected lighting device or fan/profile, through asusd.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


SERVICE = "xyz.ljones.Asusd"
ROOT = "/xyz/ljones"
PROFILES = {"Balanced": 0, "Performance": 1, "Quiet": 2}
FANS = {"CPU", "GPU", "MID"}
EFFECTS = {"Static": 0, "Breathe": 1, "Rainbow cycle": 2,
           "Rainbow wave": 3, "Pulse": 10}
SLASH_INTERFACE = "xyz.ljones.Slash"
# ASUS SlashMode values are firmware IDs, not positions in the effect list.
SLASH_MODES = {"Static": 0x06, "Bounce": 0x10, "Slash": 0x12, "Loading": 0x13,
               "BitStream": 0x1d, "Transmission": 0x1a, "Flow": 0x19, "Flux": 0x25,
               "Phantom": 0x24, "Spectrum": 0x26, "Hazard": 0x32, "Interfacing": 0x33,
               "Ramp": 0x34, "GameOver": 0x42, "Start": 0x43, "Buzzer": 0x44}
SLASH_PROPERTIES = {"enabled": ("Enabled", "b"), "brightness": ("Brightness", "y"),
                    "mode": ("Mode", "y")}


def run(*args):
    result = subprocess.run(list(args), capture_output=True, text=True, timeout=8)
    if result.returncode:
        raise RuntimeError((result.stderr or result.stdout).strip()[:300] or "ASUS command failed")
    return result.stdout.strip()


def get(path, interface, prop):
    return json.loads(run("busctl", "--system", "--json=short", "get-property",
                          SERVICE, path, interface, prop))["data"]


def set_property(path, interface, prop, signature, *values):
    run("busctl", "--system", "set-property", SERVICE, path, interface,
        prop, signature, *(str(v) for v in values))


def call(method, signature, *values):
    output = run("busctl", "--system", "--json=short", "call", SERVICE, ROOT,
                 "xyz.ljones.FanCurves", method, signature, *(str(v) for v in values))
    return json.loads(output)["data"] if output else None


def device_paths():
    return run("busctl", "--system", "--list", "tree", SERVICE).splitlines()


def keyboard(paths=None):
    # GA403UV's built-in keyboard is USB 0b05:19b6. The other Aura device
    # (193b) is independent: never broadcast keyboard writes to every Aura device.
    matches = [p for p in (device_paths() if paths is None else paths)
               if p.startswith(ROOT + "/aura/19b6_")]
    if len(matches) != 1:
        raise RuntimeError("Built-in ASUS keyboard unavailable. Check asusd, then Refresh.")
    return matches[0]


def slash_status(paths):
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


def integer(value, low, high, name):
    if type(value) is not int or not low <= value <= high:
        raise ValueError(f"{name} must be an integer from {low} to {high}.")
    return value


def validate_request(request):
    action = request.get("action", "status")
    if action in ("status", "telemetry"):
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


def telemetry():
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


def status():
    paths = device_paths()
    path = keyboard(paths)
    interface = "xyz.ljones.Aura"
    mode = get(path, interface, "LedModeData")
    current = get(ROOT, "xyz.ljones.Platform", "PlatformProfile")
    profiles = {}
    for name, value in PROFILES.items():
        curves = call("FanCurveData", "u", value)[0]
        profiles[name] = {fan: {"enabled": enabled, "points": [
            {"temp": t, "pwm": p} for t, p in zip(temps, pwms)]}
            for fan, pwms, temps, enabled in curves}
    supported = get(path, interface, "SupportedBasicModes")
    try:
        slash = slash_status(paths)
    except (RuntimeError, OSError, subprocess.TimeoutExpired, ValueError, KeyError):
        # A missing or older Slash interface must not disable keyboard or fan controls.
        slash = None
    return {"keyboard": path, "effect": next((k for k, v in EFFECTS.items() if v == mode[0]), "Static"),
            "effects": [k for k, v in EFFECTS.items() if v in supported],
            "rgb": mode[2], "rgb2": mode[3], "speed": mode[4],
            "brightness": get(path, interface, "Brightness"),
            "activeProfile": next((k for k, v in PROFILES.items() if v == current), "Unknown"),
            "profiles": profiles, "slash": slash, **telemetry()}


def backup(snapshot):
    directory = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))) / "omarchy/island-hardware"
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"before-{time.time_ns()}.json"
    path.write_text(json.dumps(snapshot, indent=2) + "\n")
    return str(path)


def curve_document(request):
    return {"kind": "island-fan-curve", "version": 1,
            **{key: request[key] for key in ("profile", "fan", "points", "enabled")}}


def read_curve(text, request):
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
    directory = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))) / "omarchy/island-hardware/curves"
    path = directory / f'{request["profile"]}-{request["fan"]}.json'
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
    directory.mkdir(parents=True, exist_ok=True)
    # Replace atomically so interrupted saves leave the previous preset intact.
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=directory, delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(text)
        temporary.replace(path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)
    return {"ok": True, "savedPath": str(path)}


def execute(request):
    # Reject invalid inputs before even reading the daemon, let alone mutating it.
    action = validate_request(request)
    if action in ("copy", "save", "paste", "load"):
        return transfer_curve(request, action)
    if action == "telemetry":
        return {"ok": True, "telemetry": telemetry()}
    if action == "slash":
        return apply_slash(request)
    before = status()
    saved = ""
    if action != "status":
        if action == "rgb" and request["effect"] not in before["effects"]:
            raise ValueError("This keyboard does not support that effect.")
        if action in ("curve", "firmware") and request["fan"] not in before["profiles"][request["profile"]]:
            raise ValueError("This fan is unavailable in the selected profile.")
        saved = backup(before)
        if action == "rgb":
            set_property(before["keyboard"], "xyz.ljones.Aura", "LedModeData",
                         "(uu(yyy)(yyy)ss)", EFFECTS[request["effect"]], 0,
                         *request["rgb"], *request["rgb2"], request["speed"], "Right")
            set_property(before["keyboard"], "xyz.ljones.Aura", "Brightness", "u", request["brightness"])
        elif action == "firmware":
            call("SetProfileFanCurveEnabled", "usb", PROFILES[request["profile"]], request["fan"], "false")
        else:
            points = request["points"]
            call("SetFanCurve", "u(s(yyyyyyyy)(yyyyyyyy)b)",
                 PROFILES[request["profile"]], request["fan"],
                 *(p["pwm"] for p in points), *(p["temp"] for p in points),
                 str(request["enabled"]).lower())
    after = status() if saved else before
    if action == "rgb":
        matched = all(after[key] == request[key] for key in ("effect", "rgb", "rgb2", "speed", "brightness"))
    elif action == "curve":
        matched = after["profiles"][request["profile"]][request["fan"]] == {
            "points": request["points"], "enabled": request["enabled"]}
    elif action == "firmware":
        matched = not after["profiles"][request["profile"]][request["fan"]]["enabled"]
    else:
        matched = True
    if not matched:
        raise RuntimeError(f"ASUS did not retain the requested settings. Reload and retry. Previous settings: {saved}")
    return {"ok": True, "state": after, "backup": saved}


def main():
    try:
        request = json.loads(sys.argv[1]) if len(sys.argv) == 2 else {"action": "status"}
        if not isinstance(request, dict):
            raise ValueError("Hardware request must be an object.")
        result = execute(request)
    except Exception as error:
        result = {"ok": False, "error": str(error)[:400]}
    print(json.dumps(result), flush=True)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
