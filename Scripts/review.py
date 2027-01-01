"""Assemble one offline review from actual, named synthetic XCUITest captures."""
import argparse
import base64
from html import escape
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "docs/Evidence"

STYLE = """
:root{color-scheme:dark;--fg:#f5f5f6;--muted:#a5abb1;--line:#303338}
*{box-sizing:border-box}
html{font:16px/1.55 system-ui,"Microsoft YaHei",sans-serif;background:#121315;color:var(--fg)}
body{margin:0 auto;max-width:1220px;padding:0 34px}
header,nav,section,footer{padding:28px 0}
header{display:flex;align-items:baseline;justify-content:space-between;gap:12px;flex-wrap:wrap}
h1,h2,p,figure{margin:0}
h1{font-size:23px;font-weight:600;letter-spacing:-.4px}
small,footer,header p,section p,figcaption{color:var(--muted)}
small,footer,header p{font-size:14px}
nav{display:flex;gap:14px 30px;flex-wrap:wrap;border-block:1px solid var(--line);padding:13px 0}
a{color:#e7e9eb;text-underline-offset:5px;text-decoration:none}
a:hover,a:focus-visible{color:#94d2fc;text-decoration:underline}
h2{font-size:clamp(24px,2.6vw,32px);font-weight:600;letter-spacing:-.5px;line-height:1.35}
section{border-bottom:1px solid var(--line);padding:40px 0 50px}
section p{max-width:46em;margin:9px 0 25px}
.gallery{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:30px 22px}
.landscape{grid-template-columns:repeat(2,minmax(0,1fr))}
figure{display:flex;flex-direction:column;gap:12px;align-items:center}
button{padding:0;border:0;background:none;cursor:zoom-in;color:var(--fg);font:inherit}
button:focus-visible,a:focus-visible,video:focus-visible{outline:3px solid #80caff;outline-offset:5px}
figure img,video{display:block;width:auto;height:auto;max-width:100%;max-height:76vh;object-fit:contain}
figure img{border:1px solid #2e3034;image-orientation:from-image}
figure button{max-width:100%}
figcaption{font-size:15px;text-align:center}
video{margin:0 auto;background:black}
dialog{padding:0;border:0;overflow:visible;background:none;max-width:98vw;max-height:96vh}
dialog::backdrop{background:#08090af5}
dialog img{display:block;max-height:92vh;max-width:96vw;object-fit:contain}
dialog button{display:block;cursor:zoom-out}
footer{display:flex;justify-content:space-between;gap:16px;flex-wrap:wrap;margin-bottom:24px}
@media(min-width:691px){
 header{padding:20px 0}
 #compare{padding-top:25px}
 #compare p{max-width:none}
 #compare figure img{max-height:clamp(390px,100vh - 310px,880px)}
}
@media(max-width:690px){
 body{padding:0 18px}
 nav{gap:10px 20px}
 header,section{padding:25px 0}
 .gallery{grid-template-columns:1fr}
 figure img{max-height:74vh}
}
@media(prefers-contrast:more){:root{--muted:white;--line:#aeb1b8}}
"""

JS = """
const dialog=document.querySelector('dialog'),screen=dialog.querySelector('img');
for(const button of document.querySelectorAll('figure button')){
  button.addEventListener('click',()=>{
    const image=button.querySelector('img');
    screen.src=image.src;screen.alt=image.alt;
    dialog.showModal();
  });
}
dialog.addEventListener('click',()=>dialog.close());
dialog.addEventListener('close',()=>screen.removeAttribute('src'));
"""


def as_data(file, kind):
    return "data:" + kind + ";base64," + base64.b64encode(file.read_bytes()).decode("ascii")


def build(folder, movie, output):
    if not folder.name.isdigit():
        raise ValueError("Expected a numeric run ID")
    rendered, nav = [], []

    def block(key, short, title, detail, content):
        nav.append(f'<a href="#{key}">{escape(short)}</a>')
        rendered.append(f'<section id="{key}"><h2>{escape(title)}</h2><p>{escape(detail)}</p>{content}</section>')

    def gallery(items, horizontal=False):
        parts = []
        for stem, text in items:
            file = EVIDENCE / "52557429587/mp4-intro.png" if stem == "before" else folder / (stem + ".png")
            with file.open("rb") as src:
                data = src.read(24)
            assert data.startswith(b"\x89PNG")
            w, h = struct.unpack(">II", data[16:24])
            # XCUITest can store a landscape PNG in sensor orientation with
            # EXIF orientation 6 or 8. The browser honors that tag on display.
            if horizontal and w < h:
                w, h = h, w
            tag = f'<img src="{as_data(file, "image/png")}" width="{w}" height="{h}" alt="{escape(text)}">'
            parts.append(f'<figure><button aria-label="放大查看{escape(text)}">{tag}</button>'
                         f'<figcaption>{escape(text)}</figcaption></figure>')
        variant = " landscape" if horizontal else ""
        return f'<div class="gallery{variant}">' + "".join(parts) + "</div>"

    block("compare", "前后对照", "同一段视频，两版播放器",
          "前两张为同一计时片，蓝底和数字来自视频。第三张为竖片。点击图片放大，再点一次返回。",
          gallery([("before", "原版 · 横片"), ("reference", "新版 · 同一横片"), ("portrait", "新版 · 竖片")]))
    if movie:
        if movie.name != "portrait-session.mp4" or not 0 < movie.stat().st_size <= 32 * 1024 ** 2:
            raise ValueError("Expected the CI portrait capture")
        poster = as_data(folder / "portrait.png", "image/png")
        block("movie", "操作录屏", "从打开视频到调节播放",
              "录屏从模拟器启动测试程序开始。程序自动载入静音测试片和独立 SRT，测试脚本点按字幕菜单、同步和样式、播放调节。湖面来自原创静帧。",
              f'<video controls playsinline preload="metadata" aria-label="播放操作录屏" poster="{poster}" src="{as_data(movie, "video/mp4")}"></video>')
    block("controls", "播放控制", "轻点画面，显示控制",
          "原生解码（AVPlayerLayer）与兼容解码（MobileVLCKit）统一使用系统组件构建的播放控制区。横片竖看时，完整保留宽高比，字幕优先使用下方黑边。",
          gallery([("wide", "观看中"), ("native-controls", "MP4 · 原生解码控制"), ("compat-controls", "MKV · 兼容解码控制")]))
    block("wide", "横屏", "全屏观看",
          "同一画面在两条解码路径下的统一沉浸全屏实测，顶栏、锁屏与实时字幕体验完全一致。",
          gallery([("native-fullscreen", "MP4 · 全屏"), ("native-full-controls", "MP4 · 点按后"),
                   ("compat-clean", "MKV · 全屏"), ("compat-revealed", "MKV · 点按后")], True))
    subtitle = [("caption-menu", "字幕菜单"), ("caption-settings", "同步和样式")]
    if (folder / "caption-style.png").is_file():
        subtitle.append(("caption-style", "字幕样式"))
    else:
        subtitle.append(("adjustments", "播放调节"))
    block("captions", "字幕", "同步和样式",
          "字幕可以独立选择。同步设置显示首条文字、当前编码和偏移。文件信息只在导入后短暂出现，随后恢复片名。",
          gallery(subtitle))
    block("adjust", "更多", "更多播放选项",
          "模拟器不提供硬件音量控制。iPhone 分支使用系统音量视图。填充模式会裁去横片两侧，适合希望铺满画面的场景。",
          gallery([("playback-menu", "更多菜单"), ("adjustments", "播放调节"), ("fill", "填充画面")]))
    block("small", "小屏大字", "iPhone SE 第三代",
          "在小屏模拟器中同时开启深色、辅助功能大字和增强对比度。可对照常规字号检查字幕位置。",
          gallery([("compact-home", "首页"), ("compact-wide", "横片竖看"), ("compact-portrait", "竖片")]))
    block("library", "首页与设置", "返回播放器",
          "空状态打开系统文件选择器。返回后，历史记录来自实际播放过的测试视频，不展示敏感缩略图。",
          gallery([("home", "本地视频"), ("history", "继续播放"), ("settings", "设置")]))
    policy = "default-src 'none'; img-src data:; media-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'"
    html = f"""<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="{policy}">
<title>SimplePlayer · 模拟器实测</title><style>{STYLE}</style>
<body id="top"><header><h1>SimplePlayer</h1><p>iPhone 模拟器实测 · iOS 27.2</p></header>
<nav aria-label="实测目录">{"".join(nav)}</nav>
<main>{"".join(rendered)}</main>
<footer><span>本地离线查看 · 构建 {folder.name} · 画面来自合成测试素材，未在真机安装</span><a href="#top">回到顶部 ↑</a></footer>
<dialog aria-label="放大查看"><button aria-label="关闭"><img alt=""></button></dialog>
<script>{JS}</script></body></html>"""
    output.parent.mkdir(exist_ok=True, parents=True)
    output.write_text(html, encoding="utf8")
    print(f"{output.name}: {len(rendered)} sections, {html.count('<figure>')} source screenshots, {output.stat().st_size} bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=int)
    parser.add_argument("--movie", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "out/SimplePlayer-review.html")
    args = parser.parse_args()
    build(EVIDENCE / str(args.run), args.movie, args.output)
