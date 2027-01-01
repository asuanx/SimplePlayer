"""Opt-in recording of allowlisted synthetic UI tests on a hosted Mac."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import uuid

CASES = {
    "testPortraitScenery": "portrait-session",
    "testNative": "clock-mp4",
    "testCompatible": "clock-mkv",
}


def phase(line: str):
    for case, stem in CASES.items():
        prefix = f"Test Case '-[SimplePlayerUITests.PlayerFlow {case}]'"
        if line.startswith(prefix):
            if line.startswith(prefix + " started."):
                return stem, "start"
            if line.startswith(prefix + " passed ("):
                return stem, "passed"
            return stem, "stop"
    return None


def export(source, stem):
    if not source.is_file() or not source.stat().st_size:
        raise RuntimeError(f"No media for {stem}. See recording.log")
    output = Path("out") / (stem + ".mp4")
    limit = (32 if stem == "portrait-session" else 12) * 1024 * 1024
    if source.stat().st_size > limit:
        compact = source.with_suffix(".compact.mp4")
        subprocess.run(["xcrun", "swift", "Scripts/export-recording.swift",
                        str(source), str(compact), str(limit)], check=True, timeout=90)
        source = compact
    if not 0 < source.stat().st_size <= limit:
        raise RuntimeError(f"Invalid capture size for {stem}")
    source.replace(output)


def run(device: str):
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("GITHUB_EVENT_NAME") != "workflow_dispatch":
        raise SystemExit("Recording is restricted to manually dispatched synthetic CI tests.")
    uuid.UUID(device)
    expected_cases = CASES
    scope = os.environ.get("TEST_SCOPE", "all")
    if scope == "ui-media":
        expected_cases = {k: v for k, v in CASES.items() if k in {"testNative", "testCompatible"}}
    elif scope == "ui-interactions":
        expected_cases = {k: v for k, v in CASES.items() if k in {"testPortraitScenery"}}
    if any((Path("out") / (name + ".mp4")).exists() for name in expected_cases.values()):
        raise SystemExit("Refusing to replace an existing recording.")
    recorder = None
    active = None
    passed = {}
    with tempfile.TemporaryDirectory(dir="out") as tmp, Path("out/recording.log").open("wb") as log:
        def finish(success=False):
            nonlocal recorder, active
            if recorder is None:
                return
            if recorder.poll() is None:
                recorder.send_signal(signal.SIGINT)
                try:
                    recorder.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    recorder.terminate()
                    recorder.wait(timeout=5)
                    raise RuntimeError("Simulator did not finish the recording")
            source = Path(tmp) / (active + ".mp4")
            size = source.stat().st_size if source.exists() else 0
            print(f"Simulator recording {active}: exit {recorder.returncode}, {size} bytes.", flush=True)
            if success and recorder.returncode == 0 and size:
                passed[active] = source
            recorder = active = None

        try:
            for line in sys.stdin:
                sys.stdout.write(line)
                sys.stdout.flush()
                if not line.startswith("Test Case '"):
                    continue
                event = phase(line)
                if recorder is not None:
                    finish(event == (active, "passed"))
                if event and event[1] == "start" and event[0] in expected_cases.values() and event[0] not in passed:
                    active = event[0]
                    print(f"Recording the synthetic {active} test.", flush=True)
                    recorder = subprocess.Popen(
                        ["xcrun", "simctl", "io", device, "recordVideo", "--codec=h264",
                         str(Path(tmp) / (active + ".mp4"))],
                        stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                    )
        finally:
            finish()
        # Conversion is deferred so recording or Xcode output never stalls
        # while a new test starts. Raw files stay outside the artifact paths.
        for name, source in passed.items():
            export(source, name)
        if set(passed) != set(expected_cases.values()):
            raise SystemExit("Missing a complete recording. Check test results and recording.log.")


if __name__ == "__main__":
    run(sys.argv[1])
