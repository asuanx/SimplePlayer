#!/bin/bash
set -euo pipefail
set +x
umask 077
cd "$(dirname "$0")/.."
: "${RUNNER_TEMP:?Use an ephemeral macOS runner}"
: "${TEAM_ID:?Missing team}" "${BUNDLE_ID:?Missing identifier}" "${P12_PASSWORD:?Missing password}"
: "${P12_BASE64:?Missing certificate}" "${PROFILE_BASE64:?Missing profile}"
work="$(mktemp -d "$RUNNER_TEMP/player.XXXXXXXX")"
key="$work/temp.keychain-db"
profile=""
cleanup() {
    security delete-keychain "$key" >/dev/null 2>&1 || true
    if [[ -n "$profile" ]]; then rm -f "$profile"; fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
printf %s "$P12_BASE64" | base64 -D > "$work/dist.p12"
printf %s "$PROFILE_BASE64" | base64 -D > "$work/adhoc.mobileprovision"
unset P12_BASE64 PROFILE_BASE64
security cms -D -i "$work/adhoc.mobileprovision" > "$work/profile.plist"
uuid="$(python3 Scripts/profile.py "$work")"
directory="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$directory"
target="$directory/$uuid.mobileprovision"
test ! -e "$target"
profile="$target"
cp "$work/adhoc.mobileprovision" "$profile"
pass="$(openssl rand -hex 24)"
security create-keychain -p "$pass" "$key"
security set-keychain-settings -lut 2400 "$key"
security unlock-keychain -p "$pass" "$key"
security import "$work/dist.p12" -k "$key" -P "$P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
unset P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$key" >/dev/null
security list-keychains -d user -s "$key" "$HOME/Library/Keychains/login.keychain-db"
security find-identity -v -p codesigning "$key" > "$work/identities"
python3 Scripts/profile.py "$work" --match
# Keep the private signing log on the ephemeral runner.
if ! xcodebuild -project SimplePlayer.xcodeproj -scheme SimplePlayer -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$work/App.xcarchive" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
    DEVELOPMENT_TEAM="$TEAM_ID" PROVISIONING_PROFILE_SPECIFIER="$uuid" \
    CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" archive > "$work/archive.log" 2>&1; then
    echo "Archive failed. Check signing configuration and run the simulator build."
    exit 1
fi
app="$work/App.xcarchive/Products/Applications/SimplePlayer.app"
test ! -d "$app/Generated"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$BUNDLE_ID"
codesign --verify --deep --strict "$app"
if ! xcodebuild -exportArchive -archivePath "$work/App.xcarchive" -exportPath "$work/export" \
    -exportOptionsPlist "$work/export.plist" > "$work/export.log" 2>&1; then
    echo "Export failed. Verify profile type, team, certificate and device list."
    exit 1
fi
mkdir -p out
cp "$work/export/"*.ipa out/
echo "Ad Hoc archive exported. Device installation remains unverified."
