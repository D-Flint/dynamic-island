"""Run Dynamic Island's offline Python, Node and Qt Quick regression suites."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from layout import ROOT, SOURCE, copy_plugin


# Test directories and supported Qt Quick test suite names.
TESTS = ROOT / "tests"
PYTHON_TESTS = TESTS / "unit/python"
NODE_TESTS = TESTS / "unit/node"
QML_SUITES = ("agents", "audio", "display", "hardware", "layout", "music", "notifications", "settings", "timer")


def run_python(modules):
    """Run Python unittest discovery or targeted modules with feature directories on PYTHONPATH."""
    # Display and other helpers also run as standalone scripts in the installed plugin.
    paths = [ROOT, PYTHON_TESTS, *(SOURCE / name for name in ("agents", "audio", "display", "hardware", "music", "settings"))]
    env = dict(os.environ, PYTHONPATH=os.pathsep.join(map(str, paths)))
    args = ["-v", *modules] if modules else ["discover", "-v", "-s", str(PYTHON_TESTS)]
    return subprocess.call([sys.executable, "-B", "-m", "unittest", *args], cwd=ROOT, env=env)


def run_qml(suites, runner):
    """Stage a helper-free plugin fixture and run Qt Quick tests offscreen with stub imports."""
    env = os.environ.copy()
    # The shell's GTK theme and Wayland platform require a live display.
    env["QT_QPA_PLATFORM"] = "offscreen"
    env.pop("QT_QPA_PLATFORMTHEME", None)
    with tempfile.TemporaryDirectory(prefix="island-qml-tests-") as directory:
        fixture = Path(directory)
        copy_plugin(fixture, include_helpers=False)
        (fixture / "review-assets").mkdir()
        results = []
        for suite in suites or QML_SUITES:
            # Tests use relative imports just as the installed plugin does.
            tests = fixture / "tests" / suite
            shutil.copytree(TESTS / suite, tests)
            imports = ["-import", str(TESTS / "music/imports")]
            # Audio uses the same controllable Process and collector as Hardware.
            if suite == "audio":
                imports = ["-import", str(TESTS / "hardware/imports"), *imports]
            if suite in ("hardware", "timer"):
                imports = ["-import", str(tests / "imports"), *imports]
            # NotificationState and IslandPreferences share the offline Quickshell/FileView stand-ins with Timer.
            if suite in ("notifications", "settings"):
                imports = ["-import", str(TESTS / "timer/imports"), *imports]
            results.append(subprocess.call([runner, "-input", str(tests), *imports], cwd=fixture, env=env))
        return next((code for code in results if code), 0)


def main():
    """Dispatch CLI selection to the Python, Node, or QML test runner."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=("python", "node", "qml"))
    parser.add_argument("targets", nargs="*", help="Python modules, Node filenames, or QML suite names")
    args = parser.parse_args()
    if args.suite == "python":
        return run_python(args.targets)
    if args.suite == "node":
        files = [NODE_TESTS / name for name in args.targets] if args.targets else sorted(NODE_TESTS.glob("test_*.mjs"))
        return subprocess.call(["node", "--test", *map(str, files)], cwd=ROOT)
    unknown = set(args.targets) - set(QML_SUITES)
    if unknown:
        parser.error("unknown QML suite: " + ", ".join(sorted(unknown)))
    runner = os.environ.get("QMLTESTRUNNER") or shutil.which("qmltestrunner")
    if runner is None and Path("/usr/lib/qt6/bin/qmltestrunner").is_file():
        runner = "/usr/lib/qt6/bin/qmltestrunner"
    if runner is None:
        parser.error("install Qt 6 Quick Test or set QMLTESTRUNNER to its executable")
    return run_qml(args.targets, runner)


if __name__ == "__main__":
    sys.exit(main())
