$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
$clip = 'out/stress/clock-31min.mp4'
if (!(Test-Path -LiteralPath $clip) -or !(Test-Path -LiteralPath 'out/stress/clock-31min.srt')) {
    throw 'Run python Scripts/stress.py to create the local-only fixtures first.'
}
$length = (Get-Item -LiteralPath $clip).Length
if ($length -le 2GB) { throw 'Expected a test film larger than 2 GiB.' }
& "$PSScriptRoot/core.ps1"
swiftc -swift-version 5 -O Subtitles/Decoder.swift Subtitles/Parser.swift Subtitles/Timeline.swift Tests/Stress/LongPlayback.swift -o .build/stress.exe
if ($LASTEXITCODE) { throw 'Long playback check did not compile' }
ffmpeg -v error -xerror -nostdin -threads 4 -i $clip -map 0:v:0 -map 0:a:0 -f null -
if ($LASTEXITCODE) { throw 'Full audio/video decode failed' }
Write-Output "FFmpeg decoded the full video and audio streams ($length bytes)."
ffprobe -v error -threads 4 -select_streams v:0 -show_entries frame=best_effort_timestamp_time -of csv=p=0 $clip |
    & .build/stress.exe
if ($LASTEXITCODE) { throw 'Timestamp or subtitle verification failed' }
Write-Output 'This offline test does not measure iPhone memory, frame presentation or audio output.'
