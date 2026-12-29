#!/bin/bash
# Optional matrix. Use a fresh device so personal Simulator settings and files
# on a developer's Mac are never read, captured or changed.
set -euo pipefail
cd "$(dirname "$0")/.."
app=.build/DerivedData/Build/Products/Debug-iphonesimulator/SimplePlayer.app
test -f "$app/Generated/Daybreak.mp4"
mkdir -p out/layouts
read -r model runtime < <(xcrun simctl list runtimes -j | python3 Scripts/simulator.py --compact)
device=$(xcrun simctl create "SimplePlayer-Matrix-$$" "$model" "$runtime")
cleanup() {
    xcrun simctl shutdown "$device" || true
    xcrun simctl delete "$device"
}
trap cleanup EXIT
printf 'Display test %s %s\n' "$model" "$runtime" | tee out/display.log
xcrun simctl bootstatus "$device" -b >> out/display.log
xcrun simctl ui "$device" appearance dark
xcrun simctl ui "$device" content_size accessibility-large
xcrun simctl ui "$device" increase_contrast enabled
for setting in appearance content_size increase_contrast; do
    xcrun simctl ui "$device" "$setting" | tee -a out/display.log
done
report=".build/Display-$(date +%s).xcresult"
shots="$report-attachments"
# Reuse the real alert, menu, playback and caption assertions. No fixed
# launch delay or assumption that a screenshot means the video opened.
tests=0
xcodebuild -project SimplePlayer.xcodeproj -scheme SimplePlayer -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath .build/DerivedData \
  -parallel-testing-enabled NO -resultBundlePath "$report" \
  -only-testing:SimplePlayerUITests/PlayerFlow/testSettings \
  -only-testing:SimplePlayerUITests/PlayerFlow/testNativeScenery \
  -only-testing:SimplePlayerUITests/PlayerFlow/testPortraitScenery \
  CODE_SIGNING_ALLOWED=NO test-without-building | tee out/compact-tests.log || tests=$?
xcrun xcresulttool export attachments --path "$report" --output-path "$shots"
python3 Scripts/compact.py "$shots" out/layouts
exit "$tests"
