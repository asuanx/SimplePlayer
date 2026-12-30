"""Verify the timestamps in app screenshots against the original synthetic video.

Run after check.ps1 and evidence.py. This is an offline check for the specific
clock fixtures; it does not inspect the application's accessibility values.
"""
import argparse
from pathlib import Path

import cv2
import numpy as np

from timing_check import reference, stamp, view


def capture(folder, name, bank):
    path = folder / f"{name}.png"
    frame = cv2.imdecode(np.frombuffer(path.read_bytes(), np.uint8), cv2.IMREAD_COLOR)
    geometry = view(frame) if frame is not None else None
    if not geometry:
        raise ValueError(f"Missing synthetic clock in {path.name}")
    time, score, margin = stamp(frame, geometry, bank)
    state = geometry[0]
    print(f"{name:14s} {time:5d} ms  {state:9s}  match {score:.3f}  margin {margin:.3f}")
    return time, state


def check_continuous(folder, bank):
    for ext in ["mp4", "mov", "mkv", "avi"]:
        for tag, expected, start, end in [("intro", "bilingual", 0, 15000),
                                           ("29", "question", 29000, 31180)]:
            name = f"{ext}-{tag}"
            time, state = capture(folder, name, bank)
            if state != expected or not start <= time < end:
                raise ValueError(f"Unexpected caption or capture time for {name}")


def check_jumps(frames):
    paused, forward, back, scrub, resumed = [item[0] for item in frames]
    for time, state in frames:
        if time < 15000:
            expected = "bilingual"
        elif 29000 <= time < 31180:
            expected = "question"
        else:
            expected = "blank"
        if state != expected:
            raise ValueError(f"Caption mismatch at {time} ms: {state}, expected {expected}")
    # Same jump tolerance as XCTest's whole-second slider readout. The 150 ms
    # subtitle edge requirement is measured separately from continuous video.
    if abs(forward - paused - 10000) > 1000 or abs(back - forward + 10000) > 1000:
        raise ValueError("The decoded frames did not move by ten seconds in each direction")
    if abs(back - paused) > 1000:
        raise ValueError("The return frame is not near the original position")
    if not 15000 <= scrub < 29000 or not 2000 <= resumed - scrub <= 11000:
        raise ValueError("Unexpected frame after scrubbing or resuming")
    print(f"Video deltas: forward {forward - paused:+d}, back {back - forward:+d}, "
          f"resume {resumed - scrub:+d} ms")


def verify(folder):
    bank = reference()
    check_continuous(folder, bank)
    check_jumps([capture(folder, f"avi-{name}", bank)
                 for name in ("paused", "forward", "back", "scrub", "resumed")])
    print("Four formats and the AVI seek sequence passed the burned-in frame check.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="One exported docs/Evidence/<run> folder")
    verify(parser.parse_args().folder)
