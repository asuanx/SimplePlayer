# iPhone 播放界面实测

[截图来源 f079d12](https://github.com/asuanx/SimplePlayer/actions/runs/52658046850) · [核心测试、UI 测试和无签名 Release](Evidence/52658046850/xcode.log) · [小屏检查](Evidence/52658046850/display.log)

除标注的旧版对照外，本页截图来自该轮（统一播放界面前的历史基线，当时主引擎仍使用 `AVKit` / `AVPlayerViewController`）通过的界面用例；当前已停用 `AVPlayerViewController` 并将两条解码路径统一至 `AVPlayerLayer` + 同一套沉浸控制区，最新验收与待复测项见 [验收记录](Acceptance.md)。其后修复了兼容引擎暂停定位时进度退回旧时间的问题，[历史云端回归](https://github.com/asuanx/SimplePlayer/actions/runs/52666304631) 全部通过，见 [AVI 五步定位原图与测试结果](Acceptance.md#历史云端回归)。

以下图片由 XCUITest 从正在运行的 iPhone 模拟器截取。链接保留原始 PNG，页面中只缩小显示。设备为 iPhone 17 和 iPhone SE 第三代模拟器，系统版本为 iOS 27.2。实机外观会随 iOS 版本、机型、显示设置和视频比例变化。

## 同一条 MP4

三张图均取自同一计时片的前 15 秒。蓝色背景和顶部运行时间来自测试片。新版保留系统导航按钮，字幕导入信息在标题区域短暂显示，播放时不再常驻白色控制面板。横片在竖屏完整显示时，空白处为保持比例产生的黑边。

两版都保持画面比例。以屏幕高度为基准，视频外大面积亮色横条从原来的 50.3% 降到 0%。测量时把屏幕按比例缩到 320 像素宽，排除视频区域后，逐行统计超过七成像素呈亮色的行数。视频面积按原比例保留，可在「更多」选择填充。

|原版|新版导入时|新版观看时|
|:---:|:---:|:---:|
|<img alt="原版计时片" width="250" src="Evidence/52557429587/mp4-intro.png">|<img alt="导入提示位于导航栏" width="250" src="Evidence/52658046850/mp4-intro.png">|<img alt="新版计时片" width="250" src="Evidence/52658046850/reference.png">|

## 画面与控制

风景取自项目生成的原创静帧，编码为静音测试片。字幕由应用读取独立 SRT 后显示。横片竖看时两行字幕完整放入下方黑边。竖片和填充模式下，字幕位于画面内。填充会裁掉画面两侧。

|横片适应|横片填充|竖片|
|:---:|:---:|:---:|
|<img alt="适应" width="250" src="Evidence/52658046850/wide.png">|<img alt="填充" width="250" src="Evidence/52658046850/fill.png">|<img alt="竖片" width="250" src="Evidence/52658046850/portrait.png">|

|历史原生控制（统一前 AVKit）|兼容播放控制|播放调节|
|:---:|:---:|:---:|
|<img alt="统一前 AVKit 历史截图" width="250" src="Evidence/52658046850/native-controls.png">|<img alt="兼容引擎" width="250" src="Evidence/52658046850/compat-controls.png">|<img alt="播放调节" width="250" src="Evidence/52658046850/adjustments.png">|

模拟器没有物理音量滑块。iPhone 设备分支在调节面板内使用系统 MPVolumeView，实机音量、亮度和耳机中断仍待验证。

## 全屏

以下前两张为统一播放界面前的历史截屏（当时主引擎由系统 `AVKit` 处理全屏）；当前版本中两条解码路径已统一采用右下角按钮进入沉浸式全屏（与下方 MKV 交互一致），播放期间控件自动收起，轻点可重新显示顶栏、进度条与退出按钮。

![统一前 AVKit 横屏全屏（历史截图）](Evidence/52658046850/native-fullscreen.png)

![统一前 AVKit 点按后显示系统控制（历史截图）](Evidence/52658046850/native-full-controls.png)

![MKV 控件自动收起](Evidence/52658046850/compat-clean.png)

![MKV 点按后重新显示](Evidence/52658046850/compat-revealed.png)

## 字幕和历史

|字幕菜单|同步和样式|继续播放|
|:---:|:---:|:---:|
|<img alt="字幕菜单" width="250" src="Evidence/52658046850/caption-menu.png">|<img alt="首条字幕和偏移设置" width="250" src="Evidence/52658046850/caption-settings.png">|<img alt="退出后生成的继续播放记录" width="250" src="Evidence/52658046850/history.png">|

|播放选项|实时预览|应用设置|
|:---:|:---:|:---:|
|<img alt="播放选项" width="250" src="Evidence/52658046850/playback-menu.png">|<img alt="字幕样式" width="250" src="Evidence/52658046850/caption-style.png">|<img alt="应用设置" width="250" src="Evidence/52658046850/settings.png">|

## 小屏和大字

iPhone SE 第三代模拟器启用深色模式、辅助功能大字和增强对比度。字号增大时允许换行，增强对比度时增加字幕背景遮光。[调整前](Evidence/52617306865/compact-wide.png) 的四行大字遮挡画面。现在播放器按实际字高和下方剩余空间排版，不把字号降到用户选定值以下。

|首页|横片竖看|竖片|
|:---:|:---:|:---:|
|<img alt="小屏大字首页" width="240" src="Evidence/52658046850/compact-home.png">|<img alt="小屏大字横片" width="240" src="Evidence/52658046850/compact-wide.png">|<img alt="小屏大字竖片" width="240" src="Evidence/52658046850/compact-portrait.png">|

## 自行核对

根目录使用 Python 3 和 FFmpeg 运行以下命令。脚本检查画面高度、黑边、主体下方的字幕以及异常的大面积亮色区域。截图只能证明捕获时刻的像素和布局。另见[两条路径的录屏时间码](Evidence/52658046850/timing.log) 与[验收矩阵](Acceptance.md)。真机视听、VoiceOver 和安装验证需要实际设备。

~~~powershell
python -X utf8 Scripts/screen_check.py docs/Evidence/52658046850
python -X utf8 Scripts/review.py 52658046850
~~~

第二条命令生成纯图片版 out/SimplePlayer-review.html。打开文件即可离线查看，点图放大，按 Esc 关闭。想加入本轮视频可按 [Build.md](Build.md) 下载短期云端产物 simulator-results。手动勾选 record_ui 后，portrait-session.mp4 记录竖屏打开字幕及调节面板的操作。运行器只接收随仓库分发的合成测试素材。
