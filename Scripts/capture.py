"""Opt-in, bounded recording of one synthetic UI test on a hosted Mac."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import uuid

CASE = "Test Case '-[SimplePlayerUITests.PlayerFlow testPortraitScenery]'"
LIMIT = 32 * 1024 * 1024


def phase(line: str):
    if not line.startswith(CASE):
        return None
    if line.startswith(CASE + " started."):
        return "start"
    if line.startswith(CASE + " passed ("):
        return "passed"
    return "stop"


def run(device: str):
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("GITHUB_EVENT_NAME") != "workflow_dispatch":
        raise SystemExit("Recording is restricted to manually dispatched synthetic CI tests.")
    uuid.UUID(device)
    output = Path("out/portrait-session.mp4")
    if output.exists():
        raise SystemExit("Refusing to replace an existing recording.")
    recorder = None
    with tempfile.TemporaryDirectory(dir="out") as tmp, Path("out/recording.log").open("wb") as log:
        source = Path(tmp) / "capture.mp4"

        def finish():
            nonlocal recorder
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
            size = source.stat().st_size if source.exists() else 0
            print(f"Simulator recording process exited with {recorder.returncode}, captured {size} bytes.", flush=True)
            if not size:
                print("Simulator capture produced no media. See the recorder output in recording.log.", flush=True)
            recorder = None

        try:
            for line in sys.stdin:
                sys.stdout.write(line)
                sys.stdout.flush()
                status = phase(line)
                if status == "start" and recorder is None and not output.exists():
                    print("Recording the synthetic portrait test.", flush=True)
                    recorder = subprocess.Popen(
                        ["xcrun", "simctl", "io", device, "recordVideo", "--codec=h264", str(source)],
                        stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                    )
                elif recorder is not None and (status or line.startswith("Test Case '")):
                    finish()
                    if status == "passed" and source.is_file() and 0 < source.stat().st_size <= LIMIT:
                        source.replace(output)
        finally:
            finish()
    if not output.exists():
        raise SystemExit("No complete recording under the artifact limit. Check recording.log.")


if __name__ == "__main__":
    run(sys.argv[1])
