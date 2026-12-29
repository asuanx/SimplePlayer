"""Create only synthetic test inputs. Never search the local media library."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import zipfile

root = Path(__file__).resolve().parents[1]
folder = root / "Tests/Generated"
folder.mkdir(exist_ok=True)
os.chdir(folder)
font = Path(os.environ.get("TEST_FONT", "C:/Windows/Fonts/arial.ttf" if os.name == "nt" else "/System/Library/Fonts/Supplemental/Arial.ttf"))
shutil.copyfile(font, "test.ttf")
overlay = "drawtext=fontfile=test.ttf:text='%{pts\\:hms}':fontsize=32:fontcolor=white:x=(w-tw)/2:y=22"
inputs = ["-f", "lavfi", "-i", "color=c=0x133055:s=480x270:r=60:d=35",
          "-f", "lavfi", "-i", "sine=frequency=330:sample_rate=44100:duration=35",
          "-vf", overlay, "-af", "volume=0.1"]

def run(*args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True)

run(*inputs, "-c:v", "libx264", "-preset", "veryfast", "-crf", "24", "-g", "60", "-c:a", "aac", "av.mp4")
run("-i", "av.mp4", "-c", "copy", "av.mkv")
run(*inputs, "-c:v", "libx265", "-preset", "ultrafast", "-x265-params", "log-level=error:pools=4",
    "-tag:v", "hvc1", "-g", "60", "-c:a", "aac", "hevc.mov")
run(*inputs, "-c:v", "mpeg4", "-q:v", "5", "-g", "60", "-c:a", "libmp3lame", "legacy.avi")
Path("broken.mp4").write_bytes(b"\x00\x00\x00\x18ftyp")
Path("captions.srt").write_text("1\n00:00:00,000 --> 00:00:15,000\nTEST 123\n中文字幕测试\n\n"
                                "2\n00:00:29,000 --> 00:00:31,180\n你忘了今天是什么日子吗？", encoding="utf8")
names = ["av.mp4", "av.mkv", "hevc.mov", "legacy.avi", "broken.mp4", "captions.srt"]
with zipfile.ZipFile("../Synthetic.zip", "w", zipfile.ZIP_DEFLATED) as z:
    for name in names:
        z.write(name)
Path("../Synthetic.sha256").write_text(hashlib.sha256(Path("../Synthetic.zip").read_bytes()).hexdigest() + "  Tests/Synthetic.zip\n", newline="\n")
print("Synthetic archive bytes:", Path("../Synthetic.zip").stat().st_size)
