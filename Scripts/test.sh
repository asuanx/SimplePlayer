#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
xcrun --sdk iphonesimulator --show-sdk-version
shasum -a 256 -c Tests/Synthetic.sha256
mkdir -p Vendor/Generated out
unzip -oq Tests/Synthetic.zip -d Vendor/Generated
SIM_TESTS=1 bash Scripts/generate.sh
device="$(xcrun simctl list devices available -j | python3 -c '
import sys,json
groups=json.load(sys.stdin)["devices"]
available=[d for runtime in sorted(groups,reverse=True) if "iOS" in runtime for d in groups[runtime] if d["name"].startswith("iPhone")]
if not available: raise SystemExit("No iPhone runtime")
print(available[0]["udid"])')"
xcrun simctl bootstatus "$device" -b > out/boot.log &
boot_pid=$!
trap 'wait "$boot_pid" || true' EXIT
xcodebuild -project SimplePlayer.xcodeproj -scheme SimplePlayer -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath .build/DerivedData \
  -parallel-testing-enabled NO -resultBundlePath "out/Tests-$(date +%s).xcresult" \
  CODE_SIGNING_ALLOWED=NO test | tee out/simulator.log
