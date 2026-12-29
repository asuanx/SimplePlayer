# SimplePlayer · iPhone 本地播放器

面向 iOS 17 及以上的私人播放器。系统 AVKit 优先播放，格式不兼容时尝试 VideoLAN MobileVLCKit。SRT、WebVTT、ASS、SSA 统一由应用解析并绘制，不需要手装字体。

## 在手机上使用

- 第一次点「选择视频」，到系统「文件」选择已下载的视频。置灰时用右上角「打开视频 → 显示所有文件」。默认原地读取。「复制到应用」会另占一份空间，可在「查看本机副本」打开。移除记录不会删除原件或副本。
- 播放页点「字幕 → 选择字幕」，文件名与文件夹都可不同。若出现多种编码，选择中文正确的预览。导入后可查看有效数、首条时间与状态。空白片段可「跳到首条」。手动关闭后再次打开视频仍保持关闭。
- 「字幕 → 同步和样式」可预览首条、设置双语行序、偏移和样式。正数延后，+1000 毫秒会把 29 秒的对白移到 30 秒。只有矢量图形的 ASS 无法显示，复杂动画和卡拉 OK 效果会省略。
- 「更多」切换音轨、倍速与填充。系统全屏先退出再调字幕。横屏可在「更多」显示辅助控制。增强手势在独立操作区，音量按系统滑块或硬件键调整。设置中可授权一个字幕目录、关闭历史或开启应用锁。应用锁不加密源视频。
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

仅在私有仓库中使用 [模拟器和 iPhone Release 工作流](https://github.com/asuanx/SimplePlayer/actions/workflows/simulator.yml)。真机导出需要另行配置签名、登记设备并手动触发。请阅读 [中文构建、签名和安装说明](docs/Build.md)，按 Ad Hoc、TestFlight 或借用 Mac 自测的条件选择。

## 大文件和同步复测

Windows 运行 `python Scripts/stress.py` 可在 out/stress 生成本地 31 分钟的合成 MP4（约 2.34 GB）及 62 条 SRT，每分钟重复两处测试点。请确保至少 3 GB 可用空间。它们不会上传。将两件素材传入自己的 iPhone「文件」，在播放器里分别选取，比较 00:00:29 与 00:30:29 的对白、拖动响应和内存。原始 462 条字幕只在本人设备验收。

## 交付依据

[工程规则](AGENTS.md) · [完整需求](docs/Requirements.md) · [界面规范](docs/Design.md) · [架构与许可](docs/Architecture.md) · [验收矩阵与未验证项](docs/Acceptance.md) · [依赖锁](Dependencies.lock.json)

个人素材不进仓库。Tests/Synthetic.zip 仅含脚本生成的时间码测试视频、纯音测试信号、截断样本和两条自建字幕，正式工程不包含它们。随包版权见 [Notices](Resources/Notices.txt)、[OFL](Resources/OFL.txt)、[LGPL](Resources/LGPL.txt)。分发前须准备相应源码和可重链接材料。
