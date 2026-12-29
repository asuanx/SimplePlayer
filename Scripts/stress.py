"""Generate a local-only long playback and drift fixture (>2 GB)."""
from pathlib import Path
import os
import shutil
import subprocess
import json
import tempfile

folder = Path(__file__).resolve().parents[1] / "out/stress"
folder.mkdir(parents=True, exist_ok=True)
if shutil.disk_usage(folder).free < 3_000_000_000:
    raise SystemExit("Need at least 3 GB free")
movie = folder / "clock-31min.mp4"
subtitle = folder / "clock-31min.srt"
font = Path(os.environ.get("TEST_FONT", "C:/Windows/Fonts/arial.ttf" if os.name == "nt" else "/System/Library/Fonts/Supplemental/Arial.ttf"))
if not movie.exists():
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        shutil.copyfile(font, Path(temp) / "test.ttf")
        params = "nal-hrd=cbr:force-cfr=1"
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin",
                        "-f", "lavfi", "-i", "color=c=0x133055:s=640x360:r=60:d=1860",
                        "-f", "lavfi", "-i", "sine=frequency=330:sample_rate=44100:duration=1860",
                        "-vf", "drawtext=fontfile=test.ttf:text='%{pts\\:hms}':fontsize=42:fontcolor=white:x=(w-tw)/2:y=24",
                        "-af", "volume=0.05", "-c:v", "libx264", "-preset", "ultrafast", "-threads", "4",
                        "-b:v", "10M", "-maxrate", "10M", "-minrate", "10M", "-bufsize", "20M", "-g", "60",
                        "-x264-params", params, "-c:a", "aac", "clock.mp4"], check=True, cwd=temp)
        (Path(temp) / "clock.mp4").rename(movie)
entries = []
for minute in range(31):
    entries.append(f"{2*minute+1}\n00:{minute:02d}:00,000 --> 00:{minute:02d}:15,000\nTEST 123\n中文字幕测试")
    entries.append(f"{2*minute+2}\n00:{minute:02d}:29,000 --> 00:{minute:02d}:31,180\n你忘了今天是什么日子吗？")
subtitle.write_text("\n\n".join(entries), encoding="utf8")
meta = json.loads(subprocess.check_output(["ffprobe","-v","error","-show_format","-of","json",movie]))["format"]
assert float(meta["duration"]) >= 1860 and movie.stat().st_size > 2**31
subprocess.run(["ffmpeg","-v","error","-xerror","-ss","1829","-i",movie,"-t","2","-f","null","-"],check=True)
print("Local-only MP4:",movie.stat().st_size,"bytes,",meta["duration"],"seconds; seek 30:29 OK;",len(entries),"cues")
