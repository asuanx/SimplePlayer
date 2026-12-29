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
preferred=next((d for d in available if d['name'] in ['iPhone 17 Pro','iPhone 16 Pro','iPhone 17']),available[0])
print(preferred['udid'])')"
xcrun simctl bootstatus "$device" -b > out/boot.log &
boot_pid=$!
report="out/Tests-$(date +%s).xcresult"
export_screens() {
    wait "$boot_pid" || true
    if [[ -d "$report" ]]; then
        xcrun xcresulttool export attachments --path "$report" --output-path out/screenshots || echo "Attachments remain in xcresult"
    fi
}
trap export_screens EXIT
xcodebuild -project SimplePlayer.xcodeproj -scheme SimplePlayer -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath .build/DerivedData \
  -parallel-testing-enabled NO -resultBundlePath "$report" \
  CODE_SIGNING_ALLOWED=NO SWIFT_COMPILATION_MODE=wholemodule test | tee out/simulator.log
