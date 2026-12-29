# 验收与复现

执行 Scripts/check.ps1、Scripts/test.sh，真机使用 Build.md 安装。按下表测试；未验证表示没有运行该层级，后续实测记录按编号补充。各文件路径相对仓库根目录。

|编号|委托项及复现|实现与证据入口|初始状态|
|---|---|---|---|
|R01|§1 检查环境、原文一致、目录规范、版本与许可|AGENTS.md、docs、Dependencies.lock.json、Scripts/check.ps1|未验证|
|U01|§2 首页空态、选择、最近与继续互斥、侧滑|Features/Home.swift、Tests/UI|未验证|
|U02|§2 两点字幕、更多、系统全屏返回、表单、确认与失败弹窗|Features、Playback、Tests/UI|未验证|
|U03|§2/7 小大屏、横竖、超大字、深浅色、对比度、减少动态、VoiceOver、44pt|Features、Design.md，真机逐屏检查|未验证|
|F01|§3 原地、复制、云占位、断网、重启、移动重授权及同名异目录|Storage、Tests/Core，真机逐项重开|未验证|
|F02|§3 独立选择、大小写和置灰、所有文件、取消、坏文件保留，授权目录手选优先、同名、语言、关闭|Storage、Playback、Tests/Core|未验证|
|P01|§3 AVKit 与备用、单次切换、授权/DRM/损坏/缺音轨/编码错误|Playback、Tests/Core，矩阵见下|未验证|
|P02|§3 定位、±10 秒、速率、音轨、填充、手势开关、系统音量、退出亮度|Features/Player.swift，逐个操作|未验证|
|P03|§3/5 自动锁屏、来电、后台、耳机、画中画、外播、退出无声|App、Playback，真机中断并返回|未验证|
|H01|§3/5 五秒、暂停、跳转、退出、后台、完播重开、禁用、删除及清空后源文件仍在|Storage、Tests/Core、Tests/Apple|未验证|
|S01|§4 四种格式、BOM、换行、坏条目、标签、矢量、样式、乱序与脚本|Subtitles、Tests/Core|未验证|
|S02|§4 编码、歧义预览、手选记忆、无效字节|Subtitles、Storage、Tests/Core|未验证|
|S03|§4 叠层、中文覆盖、内嵌冲突、双语五模式、混排、手选行序、样式重置和预览|Subtitles、Features、Tests/Apple|未验证|
|S04|§4 毫秒边界、重叠、偏移、正负输入、归零、信息与首条跳转|Subtitles、Playback、Tests/Core|未验证|
|L01|§5 无上传与云同步、锁可用性、密码、取消、重试、任务快照、选取不误锁|App、Storage，飞行模式及真机后台|未验证|
|B01|§6 可生成、图标、测试、Bundle ID、私有 CI、导出与清理|project.yml、Scripts、.github/workflows|未验证|
|B02|§6/7 设备登记、受限 HTTPS、首次安装、升级保留、到期撤销、TestFlight|Build.md、Scripts，真机|未验证|
|A01|§7 两引擎 0–15 秒 TEST 123/中文字幕测试，29–31.180 秒指定问句，查画面与字形|Tests/UI、Tests/Generated|未验证|
|A02|§7 462 条双语，首条 22.500、第三条 29.000；原件限本人手机|Tests/Core，合成与原件分开|未验证|
|A03|§7 旋转、全屏、密集拖动、0.5×/2×、±1 秒、重叠空白；60fps 录屏对照烧录时间逐帧读进出误差，记录机型与最大值，目标 ≤150ms|Playback、Tests/Generated|未验证|
|A04|§7 以下四种编码与截断损坏文件，逐个检查声音、画面、拖动、倍速、字幕|Scripts、Tests/UI|未验证|
|A05|§7 真机 >2 GB，连续换片十次，播放三十分钟，Instruments 查旧会话、内存趋势、漂移、后台和亮度|Playback、Storage|未验证|

## 媒体矩阵

|输入|实际引擎|声音|画面|定位|倍速|字幕|
|---|---|---|---|---|---|---|
|MP4 H.264 AAC|未验证|未验证|未验证|未验证|未验证|未验证|
|MOV HEVC AAC|未验证|未验证|未验证|未验证|未验证|未验证|
|MKV H.264 AAC|未验证|未验证|未验证|未验证|未验证|未验证|
|AVI MPEG-4 MP3|未验证|未验证|未验证|未验证|未验证|未验证|
