"""Export only named synthetic UI captures and the test/build summary."""
import json
from pathlib import Path
import re
import shutil
import sys
from compact import EXPECTED

run_id = sys.argv[1]
assert run_id.isdigit()
folder = Path(sys.argv[2])
dest = Path("docs/Evidence") / run_id
dest.mkdir(exist_ok=True, parents=True)
report = []
for log in ["simulator.log", "device-build.log"]:
    source = folder / log
    if not source.is_file():
        continue
    report.append(log)
    for line in source.read_text(encoding="utf8", errors="replace").splitlines():
        clean = line.strip()
        if re.match(r"Test Case '.+' (passed|failed) \(", clean) or re.match(r"\*\* (TEST|BUILD) (SUCCEEDED|FAILED) \*\*", clean):
            report.append(clean)
(dest / "xcode.log").write_text("\n".join(report) + "\n", encoding="utf8", newline="\n")
print("\n".join(report))
index = json.loads((folder / "screenshots/manifest.json").read_text(encoding="utf-8"))
scenes = {"reference", "playback-menu", "fill", "home", "history", "settings", "wide", "portrait", "native-controls", "native-landscape",
          "native-fullscreen", "native-full-controls", "compat-revealed",
          "avi-paused", "avi-forward", "avi-back", "avi-scrub", "avi-resumed",
          "caption-menu", "caption-settings", "caption-style", "adjustments", "compat-controls", "compat-fullscreen", "compat-clean"}
for group in index:
    for entry in group["attachments"]:
        if entry["isAssociatedWithFailure"]:
            continue
        name = entry["suggestedHumanReadableName"]
        tag = re.search(r"\.(avi|mkv|mp4|mov)-(intro|29)(\.png)?$", name)
        scene = re.search(r"\.([a-z-]+)(?:\.png)?$", name)
        if tag:
            stem = "-".join(tag.groups()[:2])
        elif scene and scene[1] in scenes:
            stem = scene[1]
        else:
            continue
        file = folder / "screenshots" / Path(entry["exportedFileName"]).name
        assert file.read_bytes().startswith(b"\x89PNG")
        out = dest / (stem + ".png")
        shutil.copyfile(file, out)
        print(entry["deviceName"], out)
if (folder / "display.log").is_file():
    lines = (folder / "display.log").read_text(encoding="utf8").splitlines()
    model = next((s for s in lines if s.startswith("Display test ")), None)
    if model:
        summary = [model] + [line for line in lines if line in {"dark", "accessibility-large", "enabled"}]
        small = folder / "compact-tests.log"
        if small.exists():
            summary.extend(line for line in small.read_text(encoding="utf8", errors="replace").splitlines()
                           if re.match(r"Test Case '.+' (passed|failed) \(", line) or line.startswith("** TEST "))
        (dest / "display.log").write_text("\n".join(summary) + "\n", encoding="utf8", newline="\n")
        for scene in ("compact-" + tag for tag in sorted(EXPECTED)):
            path = folder / "layouts" / (scene + ".png")
            if path.is_file():
                assert path.read_bytes().startswith(b"\x89PNG")
                shutil.copyfile(path, dest / path.name)
                print(model, path.name)
