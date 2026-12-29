"""Build private OTA files locally. Never publish or print signed links."""
from pathlib import Path
import getpass
import html
import plistlib
import sys
from urllib.parse import quote, urlsplit
import zipfile

def https(url):
    parsed = urlsplit(url)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password or parsed.fragment:
        raise ValueError("Use a direct HTTPS URL without userinfo or fragment")
    return url

def generate(ipa, link, manifest, out):
    with zipfile.ZipFile(ipa) as z:
        app_info, = [name for name in z.namelist() if name.startswith("Payload/") and name.endswith(".app/Info.plist") and name.count("/") == 2]
        app = plistlib.loads(z.read(app_info))
        if app_info.replace("Info.plist", "embedded.mobileprovision") not in z.namelist():
            raise ValueError("Missing embedded profile")
    data = plistlib.loads(Path(__file__).with_name("manifest.template.plist").read_bytes())
    item = data["items"][0]
    item["assets"][0]["url"] = https(link)
    item["metadata"]["bundle-identifier"] = app["CFBundleIdentifier"]
    item["metadata"]["bundle-version"] = str(app["CFBundleVersion"])
    out.mkdir(parents=True, exist_ok=True)
    (out / "manifest.plist").write_bytes(plistlib.dumps(data))
    href = "itms-services://?action=download-manifest&url=" + quote(https(manifest), safe="")
    page = ('<!doctype html><html lang="zh-Hans"><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
            '<meta name="referrer" content="no-referrer"><title>安装播放器</title>'
            '<h1>播放器</h1><p>请在已登记的 iPhone 上用 Safari 打开。</p><a href="' +
            html.escape(href, quote=True) + '">安装到此设备</a></html>')
    (out / "index.html").write_text(page, encoding="utf8")

if __name__ == "__main__":
    generate(Path(sys.argv[1]), getpass.getpass("IPA HTTPS URL: "), getpass.getpass("Manifest HTTPS URL: "), Path("out/install"))
    print("Generated out/install locally. No upload performed.")
