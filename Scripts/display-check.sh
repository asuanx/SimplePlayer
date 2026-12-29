#!/bin/bash
# Optional matrix. Use a fresh device so personal Simulator settings and files
# on a developer's Mac are never read, captured or changed.
set -euo pipefail
cd "$(dirname "$0")/.."
app=.build/DerivedData/Build/Products/Debug-iphonesimulator/SimplePlayer.app
test -f "$app/Generated/Daybreak.mp4"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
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
xcrun simctl install "$device" "$app"
xcrun simctl ui "$device" appearance dark
xcrun simctl ui "$device" content_size accessibility-large
xcrun simctl ui "$device" increase_contrast enabled
for setting in appearance content_size increase_contrast; do
    xcrun simctl ui "$device" "$setting" | tee -a out/display.log
done
capture() {
    local scene="$1"
    xcrun simctl launch --terminate-running-process "$device" "$bundle" \
        -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN >> out/display.log
    # Let the true navigation transition, first decoded frame and the import
    # confirmation finish. XCUITest checks interaction separately.
    sleep 6
    xcrun simctl io "$device" screenshot "out/layouts/$scene.png"
    xcrun simctl terminate "$device" "$bundle"
}
capture compact-home
export SIMCTL_CHILD_SYNTHETIC_VIDEO="First Light.mp4"
capture compact-wide
export SIMCTL_CHILD_SYNTHETIC_VIDEO="Daybreak.mp4"
capture compact-portrait
