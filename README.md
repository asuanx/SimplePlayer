# SimplePlayer · iPhone 本地播放器

面向 iOS 17 及以上的私人播放器。主引擎使用系统 `AVFoundation`（`AVPlayer` + `AVPlayerLayer` 硬件渲染）优先播放，格式不兼容时切换 VideoLAN MobileVLCKit，两条路径共用同一套系统组件播放控制区与沉浸式全屏。SRT、WebVTT、ASS、SSA 统一由应用解析并绘制，不需要手装字体。

当前工作区的本地检查与未验证项见[验收记录](docs/Acceptance.md)。最新全绿[云端 macOS 回归](https://github.com/asuanx/SimplePlayer/actions/runs/52866890161)（提交 `ebcd075`）：iPhone 17 模拟器 22 项核心及集成测试、12 项界面测试全部通过，iPhone arm64 无签名 Release 编译通过（尚未签名或真机安装）；历史 SE 第三代 3 项小屏复测见[52666304631](https://github.com/asuanx/SimplePlayer/actions/runs/52666304631)。

## 在 Windows 查看实测

[对照原版与新版截图](docs/PlaybackReview.md) · [构建和安装说明](docs/Build.md) · [验收记录](docs/Acceptance.md)

播放界面使用黑色背景。横片竖看时在下方黑边显示双语字幕，竖片与全屏下根据实际画面重新排版。蓝色计时片用来校验同步，湖面静帧视频用来观察菜单和字幕位置。测试片均为合成素材。

## 在手机上使用

- 第一次点「选择视频」，到系统「文件」选择已下载的视频。置灰时用右上角「打开视频 → 显示所有文件」。默认原地读取。「复制到应用」会另占一份空间，可在「查看本机副本」查看占用、打开或左划删除。移除记录不会删除原件或副本；长按历史记录可从头播放或切换已看完状态。
- 播放页点「字幕 → 选择字幕」，文件名与文件夹都可不同。若出现多种编码，选择中文正确的预览；点「重新选择编码」可随时预览并核对当前编码。导入后可查看有效数、首条时间与状态，并可在字幕菜单直接切换双语显示方式。空白片段可「跳到首条」。手动关闭后再次打开视频仍保持关闭。
- 「字幕 → 同步和样式」可预览首条、设置双语显示方式与行序、微调偏移（含 ±0.5/±1 秒快捷按钮）、调整样式，并可「浏览全部字幕」搜索对白直接跳转。正数延后，+1000 毫秒会把 29 秒的对白移到 30 秒。只有矢量图形的 ASS 无法显示，复杂动画和卡拉 OK 效果会省略。
- 轻点画面显示或收起播放控件。「更多 → 播放调节」可调亮度、系统音量、按所选步长前后跳转（默认 10 秒，可选 5、10、15、30 秒）。「更多」也能切换音轨、倍速、填充、定时停止和从头播放。两条解码路径均使用统一沉浸式全屏，全屏下轻点画面即可使用顶部字幕和更多菜单、右下角退出全屏按钮或防误触屏幕锁，也可在画面右半向下轻扫退出全屏。
- 有字幕显示时，点「字幕 → 循环当前句」反复听这一句。暂停会保留循环，手动跳转、调整偏移或选择「播完当前」会退出单句循环。横屏时设置在右边，左边保留视频和字幕，可点分隔处的箭头收起。
- 打开增强手势后，两条播放路径均支持：播放时按住画面临时加速（松手恢复原速）、画面两侧双击跳转（800 毫秒内连续同侧点按可累加）、画面中央双击播放/暂停、横滑定位、左侧竖滑调亮度、双指捏合切换适应/填充，以及双击调节面板左、右时间前后跳转。调音量请用系统横向滑块或音量键。设置中可授权一个字幕目录、关闭历史或开启应用锁。应用锁不加密源视频。
- 位置无法恢复时，在原记录中重新选择同一个视频。云端文件先在提供方完成下载；不能保证所有编码组合或受保护内容可播。

## 构建和安装

Windows 11 用 PowerShell 7，安装 Git、Swift、Python 3 和含 ffprobe 的 FFmpeg。运行以下命令执行核心回归和资源、媒体、脚本检查。

~~~powershell
pwsh -File Scripts/check.ps1
~~~

macOS 使用 Xcode 27.2。工程由校验后的固定版本 XcodeGen 生成，首次需网络。测试脚本会再次生成包含合成样本的模拟器工程，归档前重新执行不带 SIM_TESTS 的 generate.sh。

~~~bash
bash Scripts/generate.sh
bash Scripts/test.sh
bash Scripts/device-build.sh
~~~

[模拟器和 iPhone Release 工作流](https://github.com/asuanx/SimplePlayer/actions/workflows/simulator.yml)与无签名 IPA 导出不含签名凭据（默认建议私有仓库，经仓库所有者明确同意公开后也可运行；带签名凭据的 Ad Hoc 工作流仅限私有仓库）。真机导出需要另行配置签名、登记设备并手动触发。请阅读 [中文构建、签名和安装说明](docs/Build.md)，按 Ad Hoc、TestFlight、无签名侧载或借用 Mac 自测的条件选择。

## 大文件和同步复测

Windows 运行 `python Scripts/stress.py` 可在 out/stress 生成本地 31 分钟的合成 MP4（约 2.34 GB）及 62 条 SRT，每分钟重复两处测试点。请确保至少 3 GB 可用空间。它们不会上传。生成后执行 `pwsh -File Scripts/stress-check.ps1`，可在 Windows 完整解码、读出每帧时间戳并使用应用的字幕代码对照三组偏移。将两件素材传入自己的 iPhone「文件」，在播放器里分别选取，比较 00:00:29 与 00:30:29 的对白、拖动响应和内存。原始 462 条字幕只在本人设备验收。

## 交付依据

[工程规则](AGENTS.md) · [完整需求](docs/Requirements.md) · [界面规范](docs/Design.md) · [架构与许可](docs/Architecture.md) · [验收矩阵与未验证项](docs/Acceptance.md) · [依赖锁](Dependencies.lock.json)

个人素材不进仓库。Tests/Synthetic.zip 仅含脚本生成的时间码测试视频、纯音测试信号、截断样本和两条自建字幕，Tests/Scenes.zip 用于检查横竖屏排版。可用 `python Scripts/scenes.py` 将仓库内的原创合成静帧编码成静音测试视频，生成横版 MP4、MKV、竖版 MP4 与双语 SRT。只有 Debug 模拟器测试使用这些素材，正式包不带测试目录。随包版权见 [Notices](Resources/Notices.txt)、[OFL](Resources/OFL.txt)、[LGPL](Resources/LGPL.txt)。分发前须准备相应源码和可重链接材料。
