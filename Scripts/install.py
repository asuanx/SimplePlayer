"""Build private OTA files locally. Never publish or print signed links."""
from pathlib import Path
import getpass
import html
import plistlib
import sys
from urllib.parse import quote, urlsplit
import zipfile

def https(url):
    if any(char.isspace() or ord(char) < 32 or ord(char) == 127 for char in url) or "\\" in url:
        raise ValueError("Invalid URL characters")
    parsed = urlsplit(url)
    if (parsed.scheme != "https" or not parsed.hostname or "@" in parsed.netloc
            or "#" in url or parsed.port == 0 or parsed.netloc.endswith(":")):
        raise ValueError("Use a direct HTTPS URL without userinfo or fragment")
    return url


def install_page(app, manifest):
    href = "itms-services://?action=download-manifest&url=" + quote(manifest, safe="")
    build = html.escape(str(app["CFBundleVersion"]))
    version = html.escape(str(app.get("CFBundleShortVersionString", "")))
    details = f"版本 {version} · 构建 {build}" if version else f"构建 {build}"
    return f"""<!doctype html>
<html lang="zh-Hans">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer">
<meta name="robots" content="noindex,nofollow">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<title>安装播放器</title>
<style>
:root {{ color-scheme:light dark; font:17px/1.55 -apple-system,BlinkMacSystemFont,system-ui,sans-serif }}
body {{ margin:0 auto; padding:clamp(36px,14vh,140px) 24px 40px; max-width:26rem; overflow-wrap:anywhere }}
h1 {{ font-size:2rem; margin:0; line-height:1.25 }}
small {{ display:block; margin:.4rem 0 2rem; color:#575760 }}
a {{ display:block; text-align:center; margin:1.5rem 0; padding:13px 18px; font-weight:600;
     background:#0063cf; border-radius:14px; color:white; text-decoration:none }}
a:focus-visible {{ outline:3px solid currentColor; outline-offset:-6px }}
aside {{ font-size:.9rem; color:#575760 }}
@media(prefers-color-scheme:dark) {{ small,aside {{ color:#c0c0c8 }} }}
</style>
<main>
<h1>播放器</h1>
<small>{details} · iPhone 私测</small>
<p>请用已登记的 iPhone 在 Safari 打开此页。点按下方按钮后，按系统提示确认安装。</p>
<a href="{html.escape(href, quote=True)}">安装到此设备</a>
<aside>安装后从主屏幕打开「播放器」。若链接已过期，请向提供安装包的人索取新链接。</aside>
</main></html>"""


def generate(ipa, link, manifest, out):
    # Reject both kinds of bad links before touching an existing install pair.
    link = https(link)
    manifest = https(manifest)
    if link == manifest:
        raise ValueError("The IPA and plist need distinct URLs")
    with zipfile.ZipFile(ipa) as z:
        app_info, = [name for name in z.namelist() if name.startswith("Payload/") and name.endswith(".app/Info.plist") and name.count("/") == 2]
        app = plistlib.loads(z.read(app_info))
        if app_info.replace("Info.plist", "embedded.mobileprovision") not in z.namelist():
            raise ValueError("Missing embedded profile")
    data = plistlib.loads(Path(__file__).with_name("manifest.template.plist").read_bytes())
    item = data["items"][0]
    item["assets"][0]["url"] = link
    item["metadata"]["bundle-identifier"] = app["CFBundleIdentifier"]
    item["metadata"]["bundle-version"] = str(app["CFBundleVersion"])
    payload = plistlib.dumps(data)
    page = install_page(app, manifest)
    out.mkdir(parents=True, exist_ok=True)
    (out / "manifest.plist").write_bytes(payload)
    (out / "index.html").write_text(page, encoding="utf8")


if __name__ == "__main__":
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_file():
        raise SystemExit("请指定已签名的 IPA 文件，例如 python Scripts/install.py out/SimplePlayer.ipa")
    try:
        generate(Path(sys.argv[1]), getpass.getpass("粘贴 IPA 的 HTTPS 地址（不回显） "),
                 getpass.getpass("粘贴 manifest.plist 的 HTTPS 地址（不回显） "), Path("out/install"))
    except (ValueError, OSError, KeyError, TypeError, EOFError, zipfile.BadZipFile, plistlib.InvalidFileException):
        raise SystemExit("未能生成安装页。请检查导出的 IPA、嵌入的描述文件和两条不同的 HTTPS 直链。") from None
    print("已在本地生成 out/install/manifest.plist 和 index.html。文件内含访问链接，请妥善保管。")
