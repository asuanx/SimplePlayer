"""Offline checks of repository inputs, plus no-network OTA and signing validation."""
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import sys
import tempfile
import zipfile
from install import generate
from capture import CASES, phase
for case, stem in CASES.items():
    prefix = f"Test Case '-[SimplePlayerUITests.PlayerFlow {case}]'"
    assert phase(prefix + " started.\n") == (stem, "start")
    assert phase(prefix + " passed (27.283 seconds).\n") == (stem, "passed")
    assert phase(prefix + " failed (1.0 seconds).\n") == (stem, "stop")
assert phase("Test Case '-[SimplePlayerUITests.PlayerFlow testSubtitlePickerCancellation]' started.") is None
assert phase("Test Case '-[SimplePlayerUITests.PlayerFlow testNativeScenery]' started.") is None
assert len(set(CASES.values())) == 3
from simulator import compact, select
assert compact([{"isAvailable": True, "version": "27.2", "identifier": "test.iOS-27",
                 "supportedDeviceTypes": [{"name": "iPhone 17", "identifier": "large"},
                                          {"name": "iPhone 13 mini", "identifier": "small"}]}]) == ("small", "test.iOS-27")
assert select({"iOS-27": [{"name":"iPhone Duo","udid":"a"},{"name":"iPhone 17 Pro","udid":"b"}]}) == "b"

root = Path(__file__).resolve().parents[1]
os.chdir(root)
ui = Path("Tests/UI/PlayerFlow.swift").read_text(encoding="utf8")
ui_tests = set(re.findall(r"\bfunc\s+(test\w+)\s*\(", ui))
display = Path("Scripts/display-check.sh").read_text(encoding="utf8")
display_tests = set(re.findall(r"-only-testing:SimplePlayerUITests/PlayerFlow/(\w+)", display))
assert display_tests and display_tests <= ui_tests, display_tests - ui_tests
assert CASES.keys() <= ui_tests, CASES.keys() - ui_tests
test_script = Path("Scripts/test.sh").read_text(encoding="utf8")
shard_tests = re.findall(r"-only-testing:SimplePlayerUITests/PlayerFlow/(\w+)", test_script)
assert len(shard_tests) == len(set(shard_tests)), "Duplicate UI test across CI shards"
assert set(shard_tests) == ui_tests, (
    f"CI UI shard mismatch: missing={sorted(ui_tests - set(shard_tests))}, "
    f"extra={sorted(set(shard_tests) - ui_tests)}"
)
print(f"UI test references OK: {len(CASES)} recordings, {len(display_tests)} compact display cases, {len(shard_tests)} sharded CI cases")

def unique_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate string catalog key")
        result[key] = value
    return result


catalog = json.loads(Path("Resources/Localizable.xcstrings").read_text(encoding="utf8"),
                     object_pairs_hook=unique_keys)
assert catalog["sourceLanguage"] == "zh-Hans" and catalog["strings"]
for entry in catalog["strings"].values():
    unit = entry["localizations"]["zh-Hans"]["stringUnit"]
    assert unit["state"] == "translated" and unit["value"].strip()
print(f"Simplified Chinese catalog OK: {len(catalog['strings'])} strings")
assert Path("SimplePlayer.md").read_bytes() == Path("docs/Requirements.md").read_bytes()
for doc in ["AGENTS.md", "docs/Acceptance.md", "docs/Build.md", "docs/Design.md", "docs/Architecture.md"]:
    assert Path(doc).stat().st_size > 500
info = plistlib.loads(Path("App/Info.plist").read_bytes())
utis = info["UTImportedTypeDeclarations"]
expected_utis = {
    "org.matroska.srt", "org.aegisub.ass", "org.aegisub.ssa", "org.w3.webvtt",
    "org.matroska.mkv", "public.avi", "org.webmproject.webm",
    "com.adobe.flash-video", "org.bluray.m2ts", "com.microsoft.windows-media-wmv",
}
assert len(utis) == 10 and {u["UTTypeIdentifier"] for u in utis} == expected_utis
assert all(u["UTTypeConformsTo"] and u["UTTypeTagSpecification"]["public.filename-extension"] for u in utis)
assert info["NSFaceIDUsageDescription"] and len(info["UISupportedInterfaceOrientations"]) == 3
assert not plistlib.loads(Path("Resources/PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyTracking"]
png = Path("Resources/Assets.xcassets/AppIcon.appiconset/Icon.png").read_bytes()
assert struct.unpack(">IIBB", png[16:26]) == (1024,1024,8,2)
lock = json.loads(Path("Dependencies.lock.json").read_text())
for key, path in [("font", "Resources/" + info["UIAppFonts"][0]), ("vlc", ".local/vlc.tar.xz"), ("xcodegen", ".local/xcodegen.zip")]:
    if key == "font" or Path(path).exists():
        assert hashlib.sha256(Path(path).read_bytes()).hexdigest() == lock[key]["sha256"]
        print(key, lock[key]["version"], "SHA256 OK")
assert "LESSER GENERAL PUBLIC LICENSE" in Path("Resources/LGPL.txt").read_text()
assert "OPEN FONT LICENSE" in Path("Resources/OFL.txt").read_text()
if Path(".local/tools").exists():
    sys.path.insert(0, str(root / ".local/tools"))
try:
    from fontTools.ttLib import TTFont
except ImportError:
    print("fontTools not installed, skipping local cmap scan")
else:
    font = TTFont("Resources/" + info["UIAppFonts"][0])
    assert font["name"].getDebugName(6) == "NotoSansCJKsc-Regular"
    assert all(ord(c) in font.getBestCmap() for c in "中文字幕测试你忘了今天是什么日子吗？")
    print("Font cmap and PostScript name OK:", len(font.getBestCmap()))
for name, expected in [
    ("Synthetic", {"av.mp4", "av.mkv", "legacy.avi", "hevc.mov", "captions.srt", "broken.mp4"}),
    ("Scenes", {"First Light.mp4", "First Light.mkv", "Daybreak.mp4", "Lake.srt"}),
]:
    archive = Path(f"Tests/{name}.zip")
    assert hashlib.sha256(archive.read_bytes()).hexdigest() == archive.with_suffix(".sha256").read_text().split()[0]
    with zipfile.ZipFile(archive) as fixtures:
        assert sorted(fixtures.namelist()) == sorted(expected)
        fixtures.extractall("Tests/Generated")
assert hashlib.sha256(Path("Tests/Art/FirstLight.png").read_bytes()).hexdigest() == \
    "567b7ab06eb5087b081f035e10f0a98c68e38e84795c49d6f4d21e68264a67d4"
BANNED_SYMBOLS = re.compile(
    r"\b(URLSession|WKWebView|NSLog|print|AVSystemController|AVKit|AVPlayerViewController|NativeSurface)\b"
)
EMPTY_BUTTON = re.compile(
    r"\bButton\b(?:\s*\((?:[^()]|\([^()]*\))*\))?\s*\{\s*\}|\bButton\s*\([^)]*\baction\s*:\s*\{\s*\}"
)


def strip_swift_comments(code: str) -> str:
    """Strip Swift // and nested /* */ comments while preserving string literals and interpolations."""
    out: list[str] = []
    n = len(code)

    def scan_code(i: int, stop_paren: bool) -> int:
        paren_depth = 1 if stop_paren else 0
        while i < n:
            ch = code[i]
            if stop_paren:
                if ch == "(":
                    paren_depth += 1
                    out.append(ch)
                    i += 1
                    continue
                if ch == ")":
                    paren_depth -= 1
                    out.append(ch)
                    i += 1
                    if paren_depth == 0:
                        return i
                    continue
            if ch == "#" or ch == '"':
                j = i
                while j < n and code[j] == "#":
                    j += 1
                hashes = j - i
                if j < n and code[j] == '"':
                    multiline = code[j:j + 3] == '"""'
                    delim = '"""' if multiline else '"'
                    end_seq = delim + "#" * hashes
                    esc_prefix = "\\" + "#" * hashes
                    interp_seq = esc_prefix + "("
                    k = j + len(delim)
                    out.append(code[i:k])
                    while k < n:
                        if code.startswith(interp_seq, k):
                            out.append(interp_seq)
                            k = scan_code(k + len(interp_seq), stop_paren=True)
                            continue
                        if code.startswith(esc_prefix, k) and k + len(esc_prefix) < n:
                            out.append(code[k:k + len(esc_prefix) + 1])
                            k += len(esc_prefix) + 1
                            continue
                        if code.startswith(end_seq, k):
                            out.append(end_seq)
                            k += len(end_seq)
                            break
                        out.append(code[k])
                        k += 1
                    i = k
                    continue
            if ch == "/" and i + 1 < n:
                nxt = code[i + 1]
                if nxt == "/":
                    i += 2
                    while i < n and code[i] != "\n":
                        i += 1
                    continue
                if nxt == "*":
                    i += 2
                    depth = 1
                    out.append(" ")
                    while i < n and depth > 0:
                        if code[i:i + 2] == "/*":
                            depth += 1
                            i += 2
                        elif code[i:i + 2] == "*/":
                            depth -= 1
                            i += 2
                        else:
                            if code[i] == "\n":
                                out.append("\n")
                            i += 1
                    continue
            out.append(ch)
            i += 1
        return i

    scan_code(0, stop_paren=False)
    return "".join(out)


def check_swift_source(code: str, label) -> None:
    stripped = strip_swift_comments(code)
    banned = BANNED_SYMBOLS.search(stripped)
    assert not banned, f"Banned symbol {banned.group(0)!r} in {label}"
    empty = EMPTY_BUTTON.search(stripped)
    assert not empty, f"Empty button action {empty.group(0)!r} in {label}"


for bad_sample in (
    "import AVKit\n",
    "let vc = AVPlayerViewController()\n",
    "struct NativeSurface: View {}\n",
    "Button(\"Tap\") { }\n",
    "Button {\n    // placeholder\n} label: {\n    Text(\"Tap\")\n}\n",
    "Button(role: .destructive) {\n} label: { Text(\"Del\") }\n",
    "Button(action: {\n}) { Text(\"Tap\") }\n",
):
    try:
        check_swift_source(bad_sample, "<selftest>")
        raise AssertionError(f"Static check failed to reject: {bad_sample!r}")
    except AssertionError as exc:
        if str(exc).startswith("Static check failed"):
            raise
check_swift_source(
    '/// never use AVKit or AVPlayerViewController here\n'
    '/* nested /* NativeSurface */ comment */\n'
    'Button {\n    action("\\(name ?? "")")\n} label: {\n    Text("OK")\n}\n',
    "<selftest-ok>",
)

for base in ["App","Storage","Subtitles","Playback","Features"]:
    for file in Path(base).rglob("*.swift"):
        check_swift_source(file.read_text(encoding="utf8"), file)
with tempfile.TemporaryDirectory() as temp:
    folder = Path(temp)
    sample = folder / "fixture.ipa"
    with zipfile.ZipFile(sample,"w") as z:
        z.writestr("Payload/Test.app/Info.plist", plistlib.dumps(dict(CFBundleIdentifier="local.check",
                   CFBundleVersion="12", CFBundleShortVersionString="1.1")))
        z.writestr("Payload/Test.app/embedded.mobileprovision", b"test")
    ipa = "https://example.invalid/test.ipa?a=1&b=2"
    manifest = "https://example.invalid/p.plist?a=b&c=d"
    generate(sample, ipa, manifest, folder)
    entry = plistlib.loads((folder / "manifest.plist").read_bytes())["items"][0]
    assert entry["metadata"]["bundle-version"] == "12" and entry["assets"][0]["url"] == ipa
    page = (folder / "index.html").read_text(encoding="utf8")
    assert "%26c%3Dd" in page and "版本 1.1 · 构建 12" in page and "安装到此设备" in page
    assert "no-referrer" in page and ipa not in page and "https://" not in page
    previous = (folder / "manifest.plist").read_bytes()
    bad_pairs = [(ipa, ipa)]
    for invalid in ("http://example.invalid", "https://example.invalid#section", "https://@example.invalid",
                    "https://example.invalid:99999", "https://example.invalid/a b", "https://example.invalid/\n"):
        bad_pairs.extend([(invalid, manifest), (ipa + "&build=2", invalid)])
    for first, second in bad_pairs:
        try:
            generate(sample, first, second, folder)
            raise AssertionError("Bad install link was accepted")
        except ValueError:
            pass
        assert (folder / "manifest.plist").read_bytes() == previous
        assert (folder / "index.html").read_text(encoding="utf8") == page
    env = dict(os.environ, TEAM_ID="TEST", BUNDLE_ID="local.check")
    profile = dict(UUID="12345678-0000-0000-0000-000000000000", TeamIdentifier=["TEST"],
                   ApplicationIdentifierPrefix=["PREFIX"], Platform=["iOS"], ProvisionedDevices=["device"],
                   DeveloperCertificates=[b"test-only"],
                   Entitlements={"application-identifier":"PREFIX.local.check"},
                   ExpirationDate=dt.datetime(2099,1,1))
    for ok, patch in [(True, {}), (False, {"ProvisionedDevices":[]}), (False, {"ExpirationDate":dt.datetime(2000,1,1)}),
                      (False, {"TeamIdentifier":["wrong"]}), (False, {"Entitlements":{"application-identifier":"PREFIX.other"}}),
                      (False, {"Platform":["tvOS"]}), (False, {"ProvisionsAllDevices": True}),
                      (False, {"Entitlements":dict(profile["Entitlements"], **{"get-task-allow":True})})]:
        (folder / "profile.plist").write_bytes(plistlib.dumps(dict(profile,**patch)))
        test = subprocess.run([sys.executable, "Scripts/profile.py", temp], env=env, capture_output=True)
        assert (test.returncode == 0) == ok
    (folder / "profile.plist").write_bytes(plistlib.dumps(profile))
    fingerprint = hashlib.sha1(b"test-only").hexdigest().upper()
    for ok, identity in [(True, fingerprint + " Apple Distribution"), (False, ""),
                         (False, fingerprint + " Apple Development"), (False, "0" * 40 + " Apple Distribution")]:
        (folder / "identities").write_text(identity, encoding="ascii")
        test = subprocess.run([sys.executable, "Scripts/profile.py", temp, "--match"], env=env, capture_output=True)
        assert (test.returncode == 0) == ok
    print("Local fixtures: 13 invalid URL pairs rejected without overwrite; 8 profile and 4 identity cases passed")
print("Resources, license files, synthetic archive, static checks, OTA escaping and profile validation OK")
