#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
xcrun --sdk iphonesimulator --show-sdk-version
shasum -a 256 -c Tests/Synthetic.sha256
shasum -a 256 -c Tests/Scenes.sha256
mkdir -p Vendor/Generated out
unzip -oq Tests/Synthetic.zip -d Vendor/Generated
unzip -oq Tests/Scenes.zip -d Vendor/Generated
SIM_TESTS=1 bash Scripts/generate.sh
device="$(xcrun simctl list devices available -j | python3 Scripts/simulator.py)"
xcrun simctl bootstatus "$device" -b > out/boot.log &
boot_pid=$!
report="out/Tests-$(date +%s).xcresult"
export_screens() {
    wait "$boot_pid" || true
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
        xcrun simctl shutdown "$device" || true
    fi
    if [[ -d "$report" ]]; then
        if [[ "${CONCISE_REPORT:-0}" == 1 ]]; then
            if xcrun xcresulttool export attachments --path "$report" --output-path "$report-attachments"; then
                python3 Scripts/compact.py --concise "$report-attachments" out/screenshots || echo "Concise attachment export failed; attachments remain in xcresult"
            else
                echo "Attachments remain in xcresult"
            fi
        else
            xcrun xcresulttool export attachments --path "$report" --output-path out/screenshots || echo "Attachments remain in xcresult"
        fi
    fi
}
trap export_screens EXIT
relay_test_output() {
    if [[ "${RECORD_PLAYER:-0}" == 1 ]]; then
        python3 Scripts/capture.py "$device"
    else
        cat
    fi
}
xcodebuild -project SimplePlayer.xcodeproj -scheme SimplePlayer -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath .build/DerivedData \
  -parallel-testing-enabled NO -resultBundlePath "$report" \
  CODE_SIGNING_ALLOWED=NO SWIFT_COMPILATION_MODE=wholemodule test | relay_test_output | tee out/simulator.log
