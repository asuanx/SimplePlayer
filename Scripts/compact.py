"""Extract only the views with verified UI state from the small-device pass."""
import json
from pathlib import Path
import shutil
import sys

EXPECTED = {"home", "wide", "portrait", "native-landscape", "caption-settings"}


def export(source: Path, destination: Path):
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf8"))
    selected = {}
    for test in manifest:
        for item in test["attachments"]:
            if item["isAssociatedWithFailure"]:
                continue
            key = item["suggestedHumanReadableName"].removesuffix(".png").rsplit(".", 1)[-1]
            if key in EXPECTED:
                shot = source / Path(item["exportedFileName"]).name
                if not shot.read_bytes().startswith(b"\x89PNG"):
                    raise ValueError("Expected an original simulator PNG")
                selected[key] = shot
    destination.mkdir(exist_ok=True, parents=True)
    for name, path in selected.items():
        shutil.copyfile(path, destination / f"compact-{name}.png")
        print("Captured compact", name)
    missing = EXPECTED - selected.keys()
    if missing:
        raise RuntimeError(f"Missing compact layout captures: {sorted(missing)}")
    if len({path.read_bytes() for path in selected.values()}) != len(EXPECTED):
        raise RuntimeError("Duplicate layout capture")


if __name__ == "__main__":
    export(Path(sys.argv[1]), Path(sys.argv[2]))
