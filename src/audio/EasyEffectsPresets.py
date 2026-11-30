"""List and switch local EasyEffects output presets for the island."""

import argparse
import getpass
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time


READBACK = b"get_last_loaded_preset:output\n"
SOCKET_TIMEOUT = 1.0
STARTUP_TIMEOUT = 3.0


def xdg_path(variable, default):
    path = Path(os.environ.get(variable, ""))
    return path if path.is_absolute() else default


def output_directory():
    return xdg_path("XDG_DATA_HOME", Path.home() / ".local/share") / "easyeffects/output"


def socket_path():
    # Qt falls back to a per-user runtime directory when XDG_RUNTIME_DIR is unset.
    default = Path(tempfile.gettempdir()) / f"runtime-{getpass.getuser()}"
    return xdg_path("XDG_RUNTIME_DIR", default) / "EasyEffectsServer"


def can_send_name(name):
    # EasyEffects 8.3 accepts 1–100 UTF-8 bytes in a single socket command line.
    try:
        return 1 <= len(name.encode("utf-8")) <= 100 and not any(c in name for c in "/\r\n\0")
    except UnicodeEncodeError:
        return False


def discover(directory):
    try:
        names = (path.stem for path in directory.iterdir() if path.suffix == ".json" and path.is_file())
        return sorted((name for name in names if can_send_name(name)), key=lambda name: (name.casefold(), name))
    except FileNotFoundError:
        return []


def connect(path, timeout=SOCKET_TIMEOUT):
    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client.settimeout(timeout)
    try:
        client.connect(str(path))
    except OSError:
        client.close()
        raise
    return client


def read_active(client, command=READBACK):
    # The server handles load and readback in order on the same connection.
    client.settimeout(SOCKET_TIMEOUT)
    client.sendall(command)
    deadline = time.monotonic() + SOCKET_TIMEOUT
    reply = bytearray()
    while len(reply) < 1024:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError
        client.settimeout(remaining)
        chunk = client.recv(1024 - len(reply))
        if not chunk:
            break
        reply.extend(chunk)
        if b"\n" in chunk:
            return reply.partition(b"\n")[0].decode("utf-8")
    raise OSError("Incomplete EasyEffects preset readback")


def connect_after_launch(path, executable):
    # Service mode leaves the UI hidden and the app can outlive the helper.
    subprocess.Popen([executable, "--service-mode"], stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    deadline = time.monotonic() + STARTUP_TIMEOUT
    while (remaining := deadline - time.monotonic()) > 0:
        try:
            return connect(path, min(SOCKET_TIMEOUT, remaining))
        except (FileNotFoundError, ConnectionRefusedError):
            time.sleep(min(0.1, remaining))
    raise TimeoutError


def status():
    try:
        result = {"presets": discover(output_directory())}
    except OSError:
        return {"presets": [], "error": "statusFailed"}
    try:
        with connect(socket_path()) as client:
            return {**result, "active": read_active(client)}
    except (FileNotFoundError, ConnectionRefusedError):
        if shutil.which("easyeffects") is None:
            return {**result, "active": "", "error": "missing"}
        return {**result, "active": ""}
    except (OSError, UnicodeError):
        return {**result, "error": "statusFailed"}


def apply(name):
    try:
        if not can_send_name(name) or not (output_directory() / (name + ".json")).is_file():
            return {"error": "applyFailed"}
        path = socket_path()
        try:
            client = connect(path)
        except (FileNotFoundError, ConnectionRefusedError):
            executable = shutil.which("easyeffects")
            if executable is None:
                return {"error": "missing"}
            client = connect_after_launch(path, executable)
        with client:
            active = read_active(client, f"load_preset:output:{name}\n".encode("utf-8") + READBACK)
        return {"active": active} if active == name else {"active": active, "error": "applyFailed"}
    except TimeoutError:
        return {"error": "timeout"}
    except FileNotFoundError:
        return {"error": "missing"}
    except (OSError, UnicodeError):
        return {"error": "applyFailed"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("status", "apply"))
    parser.add_argument("name", nargs="?", default="")
    args = parser.parse_args()
    print(json.dumps(status() if args.operation == "status" else apply(args.name)))


if __name__ == "__main__":
    main()
34