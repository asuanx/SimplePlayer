from pathlib import Path
import subprocess
import json

for name, video, audio in [("av.mp4", "h264", "aac"), ("av.mkv", "h264", "aac"),
                           ("hevc.mov", "hevc", "aac"), ("legacy.avi", "mpeg4", "mp3")]:
    path = Path("Tests/Generated") / name
    data = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path]))
    assert [s["codec_name"] for s in data["streams"]] == [video, audio]
    assert float(data["format"]["duration"]) >= 34.99
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", path, "-map", "0", "-f", "null", "-"], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-ss", "29", "-i", path,
                    "-t", "1", "-vf", "setpts=0.5*PTS,fps=60", "-af", "atempo=2", "-f", "null", "-"], check=True)
    print(name, video, audio, data["format"]["duration"], "FFmpeg decode / seek / 2x OK")
assert subprocess.run(["ffprobe", "-v", "quiet", "Tests/Generated/broken.mp4"]).returncode != 0
print("Truncated file rejected")
for name, size in [("First Light.mp4", (1440, 810)), ("First Light.mkv", (1440, 810)), ("Daybreak.mp4", (720, 1280))]:
    path = Path("Tests/Generated") / name
    data = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path]))
    video = data["streams"][0]
    assert (video["width"], video["height"]) == size
    assert [s["codec_name"] for s in data["streams"]] == ["h264", "aac"]
    assert 39.99 <= float(data["format"]["duration"]) < 40.1
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", path, "-map", "0", "-f", "null", "-"], check=True)
    print(name, size, "Synthetic scene decode OK")
