#!/bin/bash
# Only compile and link for iPhone. This product cannot be installed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p out
SIM_TESTS=0 bash Scripts/generate.sh
xcodebuild -project SimplePlayer.xcodeproj -scheme SimplePlayer -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build | tee out/device-build.log
app=.build/DerivedData/Build/Products/Release-iphoneos/SimplePlayer.app
test ! -e "$app/Generated"
if LC_ALL=C grep -aqE 'SYNTHETIC_VIDEO|SYNTHETIC_UI|FORCE_VLC|SimplePlayer\.SyntheticUITests' "$app/SimplePlayer"; then
    echo "Unexpected simulator test entry point in the device binary." >&2
    exit 1
fi
test -f "$app/NotoSansCJKsc-Regular.otf"
test -f "$app/Frameworks/MobileVLCKit.framework/MobileVLCKit"
xcrun lipo -verify_arch arm64 "$app/SimplePlayer"
xcrun lipo -verify_arch arm64 "$app/Frameworks/MobileVLCKit.framework/MobileVLCKit"
echo "Unsigned iPhone Release linked; no installation or signing."
