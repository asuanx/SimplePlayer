"""Read subtitle edges from synthetic iPhone recordings using the burned 60 Hz clock.

Optional Windows analysis tool. Requires opencv-python and numpy. All reference
frames come from the same synthetic video; neither OCR nor a network is used.
"""
import argparse
from pathlib import Path
import zipfile

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
EDGES = [("bilingual", 0), ("blank", 15000), ("question", 29000), ("blank", 31180)]


def feature(clock):
    # Just the changing SS.mmm digits. Normalize out transport control dimming.
    data = clock.astype(np.float32).ravel()
    data -= data.mean()
    return data / max(float(np.linalg.norm(data)), 1.0)


def reference():
    path = ROOT / "Tests/Generated/av.mp4"
    with zipfile.ZipFile(ROOT / "Tests/Synthetic.zip") as archive:
        assert path.read_bytes() == archive.read("av.mp4"), "Run Scripts/check.ps1 first"
    video = cv2.VideoCapture(str(path))
    assert video.get(cv2.CAP_PROP_FPS) == 60
    bank = []
    while True:
        ok, frame = video.read()
        if not ok:
            break
        bank.append(feature(frame[18:49, 238:340, 1]))
    video.release()
    assert len(bank) == 2100
    return np.stack(bank)


def view(frame):
    height, width = frame.shape[:2]
    if width >= height:
        return None
    # Detect the solid blue 16:9 frame. Reject launch, menu and rotation frames.
    b, g, r = np.moveaxis(frame[:, ::max(1, width // 90)].astype(np.int16), -1, 0)
    blue = (b - r > 25) & (b - g > 10) & (r < 60)
    rows = np.flatnonzero(blue.mean(axis=1) > 0.5)
    if not len(rows):
        return None
    top, bottom = rows[0], rows[-1] + 1
    if abs((bottom - top) / width - 9 / 16) > 0.012 or bottom + 0.22 * width > height:
        return None
    # The two cue groups differ in line count. Count bright pixels only in
    # the black region between the lower picture edge and the bottom transport.
    ink = frame[bottom + round(0.04 * width):bottom + round(0.21 * width),
                round(0.1 * width):round(0.9 * width), 1] > 95
    if ink.mean() < 0.012:
        state = "blank"
    elif ink[len(ink) // 2:].mean() > 0.022:
        state = "bilingual"
    else:
        state = "question"
    return state, top, bottom


def stamp(frame, geometry, bank):
    _, top, bottom = geometry
    sample = cv2.resize(frame[top:bottom, :, 1], (480, 270), interpolation=cv2.INTER_AREA)
    vector = feature(sample[18:49, 238:340])
    scores = bank @ vector
    runner, best = np.argsort(scores)[-2:]
    similarity = float(scores[best])
    margin = float(scores[best] - scores[runner])
    if similarity < 0.85 or margin < 0.003:
        raise ValueError(f"Uncertain timecode: score {similarity:.3f}, margin {margin:.4f}")
    return round(int(best) * 1000 / 60), similarity, margin


def measure(path, bank, proof=None):
    video = cv2.VideoCapture(str(path))
    if not video.isOpened():
        raise RuntimeError(f"Missing recording: {path.name}")
    print(f"{path.name}: {int(video.get(cv2.CAP_PROP_FRAME_WIDTH))} x "
          f"{int(video.get(cv2.CAP_PROP_FRAME_HEIGHT))}, reported average {video.get(cv2.CAP_PROP_FPS):.2f} fps")
    before = None
    edges = []
    errors = []
    first = last = None
    missing = 0
    i = 0
    while True:
        ok, frame = video.read()
        if not ok:
            break
        i += 1
        geom = view(frame)
        if geom is None:
            if before and len(edges) < len(EDGES):
                missing += 1
            continue
        if first is None:
            first = stamp(frame, geom, bank)[0]
        state = geom[0]
        old = before[1][0] if before else "blank"
        if state != old:
            if len(edges) >= len(EDGES) or EDGES[len(edges)][0] != state:
                raise ValueError(f"Unexpected transition {old} -> {state} at frame {i}")
            target = EDGES[len(edges)][1]
            now, score, margin = stamp(frame, geom, bank)
            previous = stamp(*before, bank)[0] if before else None
            delta = now - target
            edges.append(state)
            errors.append(abs(delta))
            print(f"  frame {i:4d}  {state:9s} expected {target:5d} ms  "
                  f"before {str(previous):>5}  first {now:5d}  error {delta:+4d} ms  "
                  f"match {score:.3f} margin {margin:.3f}")
            if previous is not None and not 0 <= now - previous <= 150:
                raise ValueError(f"Recording gap across the {target} ms boundary")
            if proof:
                proof.mkdir(exist_ok=True, parents=True)
                if before:
                    assert cv2.imwrite(str(proof / f"{path.stem}-{target}-before.png"), before[0])
                assert cv2.imwrite(str(proof / f"{path.stem}-{target}-first.png"), frame)
        before = frame, geom
    video.release()
    if before:
        last = stamp(*before, bank)[0]
    print(f"  visible clock {first} to {last} ms; unrecognized intervening frames {missing}")
    if len(edges) != len(EDGES) or missing:
        raise ValueError("Incomplete video evidence")
    print(f"  max observed absolute error {max(errors)} ms; target 150 ms")
    return max(errors) <= 150


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Downloaded simulator-results directory")
    parser.add_argument("--proof", type=Path, help="Optional folder for the original frames around each transition")
    args = parser.parse_args()
    templates = reference()
    results = []
    for stem in ["clock-mp4", "clock-mkv"]:
        try:
            results.append(measure(args.folder / (stem + ".mp4"), templates, args.proof))
        except (ValueError, RuntimeError) as error:
            print(f"{stem}: {error}")
            results.append(False)
    raise SystemExit(0 if all(results) else 1)
