$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
if (Test-Path .local/kit/LocalApp/Programs/Swift) {
    $kit = "$PWD\.local\kit"
    $swift = "$kit\LocalApp\Programs\Swift"
    $env:Path = "$kit;$swift\Toolchains\6.4.4+NoAsserts\usr\bin;$env:Path"
    $env:SDKROOT = "$swift\Platforms\6.4.4\Windows.platform\Developer\SDKs\Windows.sdk"
}
New-Item -ItemType Directory -Force .build | Out-Null
swiftc --version
swiftc -swift-version 5 Subtitles/Decoder.swift Subtitles/Parser.swift Subtitles/Timeline.swift Subtitles/CaptionLayout.swift Playback/Rules.swift Storage/Library.swift Tests/Core/Regression.swift -o .build/core.exe
if ($LASTEXITCODE) { throw 'Swift compilation failed' }
& .build/core.exe
if ($LASTEXITCODE) { throw 'Regression failed' }
swiftc -swift-version 5 Subtitles/Decoder.swift Subtitles/Parser.swift Subtitles/Timeline.swift Playback/Rules.swift Storage/Files.swift Tests/Windows/FileTests.swift -o .build/file-tests.exe
if ($LASTEXITCODE) { throw 'File handling compilation failed' }
& .build/file-tests.exe
if ($LASTEXITCODE) { throw 'File handling regression failed' }
swiftc -frontend -parse -swift-version 5 Scripts/export-recording.swift
if ($LASTEXITCODE) { throw 'Recording utility parse failed' }
$files = Get-ChildItem -Recurse App,Features,Playback,Storage,Subtitles,Tests -Filter '*.swift'
swiftc -frontend -parse -swift-version 5 $files.FullName
if ($LASTEXITCODE) { throw 'Swift parse failed' }
