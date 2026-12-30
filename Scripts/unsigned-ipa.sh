#!/bin/bash
# Build an unsigned arm64 iPhone .ipa for local sideloading (e.g. SideStore).
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/device-build.sh
app=.build/DerivedData/Build/Products/Release-iphoneos/SimplePlayer.app
ipa="$PWD/out/SimplePlayer-unsigned.ipa"
stage="$(mktemp -d "${TMPDIR:-/tmp}/simpleplayer-ipa.XXXXXXXX")"
cleanup() {
    rm -rf "$stage"
}
trap cleanup EXIT
mkdir -p "$stage/Payload"
ditto "$app" "$stage/Payload/SimplePlayer.app"
rm -f "$ipa"
(cd "$stage" && zip -qry "$ipa" Payload)
python3 - "$ipa" <<'PY'
import pathlib, sys, zipfile
path = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(path) as archive:
    names = set(archive.namelist())
    required = [
        "Payload/SimplePlayer.app/Info.plist",
        "Payload/SimplePlayer.app/SimplePlayer",
        "Payload/SimplePlayer.app/NotoSansCJKsc-Regular.otf",
        "Payload/SimplePlayer.app/Frameworks/MobileVLCKit.framework/MobileVLCKit",
    ]
    for item in required:
        if item not in names:
            raise SystemExit(f"Missing expected IPA entry: {item}")
    if any(name.startswith("Payload/SimplePlayer.app/Generated/") for name in names):
        raise SystemExit("Unexpected simulator fixture directory in IPA.")
    if "Payload/SimplePlayer.app/embedded.mobileprovision" in names:
        raise SystemExit("Unexpected provisioning profile in unsigned IPA.")
print(f"Unsigned IPA verified: {path} ({len(names)} entries, {path.stat().st_size} bytes)")
PY
