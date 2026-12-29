"""Encode only the pinned synthetic picture for simulator layout regression."""
from pathlib import Path
import hashlib
import subprocess
import tempfile
import zipfile

tests = Path(__file__).resolve().parents[1] / "Tests"
art = tests / "Art" / "FirstLight.png"
if hashlib.sha256(art.read_bytes()).hexdigest() != "567b7ab06eb5087b081f035e10f0a98c68e38e84795c49d6f4d21e68264a67d4":
    raise SystemExit("Expected the original synthetic test still")

archive = tests / "Scenes.zip"
with tempfile.TemporaryDirectory() as temp:
    folder = Path(temp)
    for name, size in [("First Light.mp4", "1440:810"), ("Daybreak.mp4", "720:1280")]:
        subprocess.run([
            "ffmpeg", "-v", "error", "-i", art, "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
            "-vf", f"scale={size}:force_original_aspect_ratio=increase,crop={size},setsar=1,"
                   "tpad=stop_mode=clone:stop_duration=40,fps=24",
            "-t", "40", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-threads", "4",
            "-preset", "veryfast", "-crf", "16", "-g", "960", "-c:a", "aac", "-movflags", "+faststart",
            "-map_metadata", "-1", folder / name,
        ], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-i", folder / "First Light.mp4", "-c", "copy",
                    "-fflags", "+bitexact", folder / "First Light.mkv"], check=True)
    (folder / "Lake.srt").write_text(
        "1\n00:00:00,000 --> 00:00:22,500\nMorning found us on the lake.\n天亮时，我们已在湖心。\n\n"
        "2\n00:00:25,000 --> 00:00:38,000\nThe mountains caught the first light.\n第一缕阳光落在山巅。\n",
        encoding="utf-8", newline="\n")
    with zipfile.ZipFile(archive, "w") as output:
        for path in sorted(folder.iterdir()):
            output.writestr(zipfile.ZipInfo(path.name), path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
(tests / "Scenes.sha256").write_text(hashlib.sha256(archive.read_bytes()).hexdigest() + "  Tests/Scenes.zip\n",
                                     newline="\n")
print("Encoded synthetic scenes:", archive.stat().st_size, "bytes")
