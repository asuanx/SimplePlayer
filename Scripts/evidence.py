"""Save a concise, non-personal subset of a private synthetic simulator run."""
import json
from pathlib import Path
import re
import shutil
import sys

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
index = json.loads((folder / "screenshots/manifest.json").read_text())
for group in index:
    for entry in group["attachments"]:
        if entry["isAssociatedWithFailure"]:
            continue
        name = entry["suggestedHumanReadableName"]
        tag = re.search(r"\.(avi|mkv|mp4|mov)-(intro|29)(\.png)?$", name)
        if not tag:
            continue
        file = folder / "screenshots" / Path(entry["exportedFileName"]).name
        assert file.read_bytes().startswith(b"\x89PNG")
        out = dest / ("-".join(tag.groups()[:2]) + ".png")
        shutil.copyfile(file, out)
        print(entry["deviceName"], out)
