"""Extract only the views with verified UI state from the small-device pass."""
import json
import re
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


def concise(source: Path, destination: Path):
    """Keep the actual timing frames, style control and diagnostic evidence."""
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf8"))
    destination.mkdir(exist_ok=True, parents=True)
    retained = 0
    for test in manifest:
        chosen = []
        for item in test["attachments"]:
            file = source / Path(item["exportedFileName"]).name
            name = item["suggestedHumanReadableName"].removesuffix(".png")
            diagnostic = file.suffix == ".txt" or (item["isAssociatedWithFailure"] and file.suffix == ".png")
            evidence = (re.search(r"\.(avi|mkv|mp4|mov)-(intro|29)$", name)
                        or re.search(r"\.avi-(paused|forward|back|scrub|resumed)$", name)
                        or name.endswith(".caption-style"))
            if diagnostic or evidence:
                shutil.copyfile(file, destination / file.name)
                chosen.append(item)
                retained += file.stat().st_size
        test["attachments"] = chosen
    (destination / "manifest.json").write_text(json.dumps(manifest), encoding="utf8")
    print("Selected simulator attachments in bytes", retained)


if __name__ == "__main__":
    if sys.argv[1] == "--concise":
        concise(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        export(Path(sys.argv[1]), Path(sys.argv[2]))
