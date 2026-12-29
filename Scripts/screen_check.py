"""Measure synthetic XCUITest captures, without producing or changing images."""
from pathlib import Path
import subprocess
import sys


def measure(folder, stem):
    source = folder / (stem + ".png")
    width = 320
    data = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", source, "-frames:v", "1", "-vf", f"scale={width}:-2:flags=area",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "-",
    ])
    assert len(data) % (width * 3) == 0 and data, stem
    height = len(data) // (width * 3)
    colorful, lights = [], []
    for row in range(height):
        pixels = data[row * width * 3:(row + 1) * width * 3]
        colored = bright = 0
        for rgb in zip(pixels[::3], pixels[1::3], pixels[2::3]):
            if max(rgb) - min(rgb) > 15:
                colored += 1
            if min(rgb) > 130:
                bright += 1
        colorful.append(colored / width)
        lights.append(bright / width)
    # A blank or wrongly cropped player may still expose a caption to XCTest.
    rows = [i for i, value in enumerate(colorful) if value > 0.25]
    assert rows, f"Missing picture in {stem}"
    start, end = min(rows), max(rows) + 1
    coverage = (end - start) / height
    # Count bright horizontal bands outside the picture. Bright scenery
    # inside the movie (snow, sky, reflections) is not player chrome.
    white = sum(value > 0.70 for value in lights[:start] + lights[end:]) / height
    print(f"{stem:<18} picture height {coverage:>6.1%}   bright outside bands {white:>6.1%}")
    assert white < 0.02, f"Unexpected bright panel in {stem}"
    if stem in {"wide", "reference", "compat-controls"}:
        # A 16:9 picture should fill the width in portrait. Both subtitle
        # lines must be visible only after the lower picture edge.
        assert height > width and abs((end - start) / width - 9 / 16) < 0.05, stem
        region = lights[end + 1:end + int(0.20 * height)]
        ink = [i for i, value in enumerate(region) if value > 0.028]
        assert ink and min(ink) >= 4 and max(ink) - min(ink) >= 18, f"Missing bilingual text below picture in {stem}"
    elif stem == "compact-wide":
        assert height > width and 0.24 < coverage < 0.5, f"Wrong small display scene in {stem}"
    elif stem in {"portrait", "fill", "compact-portrait"}:
        assert height > width and coverage > 0.70, f"Incomplete portrait picture in {stem}"
    elif stem in {"native-fullscreen", "compat-clean"}:
        assert width > height and coverage > 0.92, f"Fullscreen canvas did not expand in {stem}"


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    scenes = sys.argv[2:] or ["reference", "wide", "compat-controls", "portrait", "fill",
                              "native-fullscreen", "compat-clean"]
    if not sys.argv[2:] and (directory / "display.log").exists():
        scenes += ["compact-wide", "compact-portrait"]
    for name in scenes:
        measure(directory, name)
