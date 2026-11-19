"""Stream five frequency-band levels from the default output monitor."""
import json
import math
import signal
import struct
import subprocess
import sys


def main():
    sink = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
    if not sink:
        return
    process = subprocess.Popen(["parec", "--device=" + sink + ".monitor", "--format=s16le", "--rate=8000", "--channels=1", "--latency-msec=80"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    size = 512
    frequencies = (100, 250, 500, 1000, 2500)
    try:
        while True:
            data = process.stdout.read(size * 2)
            if len(data) != size * 2:
                break
            samples = struct.unpack("<512h", data)
            levels = []
            for frequency in frequencies:
                omega = 2 * math.pi * frequency / 8000
                coeff = 2 * math.cos(omega)
                a = b = 0.0
                for i, sample in enumerate(samples):
                    window = 0.5 - 0.5 * math.cos(2 * math.pi * i / (size - 1))
                    a, b = sample * window + coeff * a - b, a
                magnitude = math.sqrt(max(0, a * a + b * b - coeff * a * b)) / (size * 32768)
                levels.append(round(min(1, math.sqrt(magnitude * 8)), 3))
            print(json.dumps(levels), flush=True)
    finally:
        process.terminate()
        process.wait()


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.SubprocessError, BrokenPipeError):
        pass
