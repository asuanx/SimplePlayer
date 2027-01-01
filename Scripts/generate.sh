#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Vendor
python3 - <<'PY'
import json, hashlib, pathlib, subprocess, os, re
locked = json.load(open('Dependencies.lock.json'))
for key, path in [('font','Resources/NotoSansCJKsc-Regular.otf'),('vlc','Vendor/vlc.tar.xz'),('xcodegen','Vendor/xcodegen.zip')]:
    spec = locked[key]
    file = pathlib.Path(path)
    def valid():
        return file.exists() and hashlib.sha256(file.read_bytes()).hexdigest() == spec['sha256']
    if not valid() and key != 'font':
        subprocess.run(['curl','-fsSL','--retry','3',spec['url'],'-o',path],check=True)
    if not valid(): raise SystemExit('SHA256 mismatch: '+key)
    if key != 'font': subprocess.run(['tar','-xf',path,'-C','Vendor'],check=True)
bundle = os.environ.get('BUNDLE_ID')
spec = pathlib.Path('project.yml').read_text()
if os.environ.get("SIM_TESTS") == "1":
    updated = spec.replace(
        "      - Resources",
        "      - Resources\n      - path: Vendor/Generated\n        type: folder\n        buildPhase: resources",
        1,
    )
    if updated == spec or "path: Vendor/Generated" not in updated:
        raise SystemExit("Failed to inject Vendor/Generated into project.yml")
    spec = updated
if bundle:
    if not re.fullmatch(r'[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+',bundle): raise SystemExit('invalid bundle')
    spec = spec.replace('local.simpleplayer.iphone',bundle)
pathlib.Path('.generated.yml').write_text(spec)
PY
trap 'rm -f .generated.yml' EXIT
Vendor/xcodegen/bin/xcodegen generate --spec .generated.yml
test -f SimplePlayer.xcodeproj/xcshareddata/xcschemes/SimplePlayer.xcscheme
