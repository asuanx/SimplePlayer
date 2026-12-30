# 验收与复现

执行 Scripts/check.ps1、Scripts/test.sh，真机使用 Build.md 安装。按下表测试；未验证表示没有运行该层级，后续实测记录按编号补充。各文件路径相对仓库根目录。

|编号|委托项及复现|实现与证据入口|结果和范围|
|---|---|---|---|
|R01|§1 检查环境、原文一致、目录规范、版本与许可|AGENTS.md、docs、Dependencies.lock.json、Scripts/check.ps1|通过 · Windows 日志、原文 SHA256、依赖校验|
|U01|§2 首页空态、选择、最近与继续互斥、侧滑|Features/Home.swift、Tests/UI|设置、空态、继续播放、退出重开和侧滑移除通过，文件提供方真机待验|
|U02|§2 两点字幕、更多、系统全屏返回、表单、确认与失败弹窗|Features、Playback、Tests/UI|模拟器通过菜单、字幕关闭与重启用、设置进出和两引擎全屏，真机手选待验|
|U03|§2/7 小大屏、横竖、超大字、深浅色、对比度、减少动态、VoiceOver、44pt|Features、Design.md，真机逐屏检查|iPhone 17 模拟器横竖屏、首页触控热区、辅助标签和截字审计通过，VoiceOver 与减少动态效果实机待验|
|F01|§3 原地、复制、云占位、断网、重启、移动重授权及同名异目录|Storage、Tests/Core，真机逐项重开|通过 · 异目录键隔离、临时文件书签；提供方、移动、复制和断网真机未验证|
|F02|§3 独立选择、大小写和置灰、所有文件、取消、坏文件保留，授权目录手选优先、同名、语言、关闭|Storage、Playback、Tests/Core|通过 · 授权临时目录、类型和文件头、同名及语言后缀排序、错误保留；系统选取取消与权限真机未验证|
|P01|§3 AVKit 与备用、单次切换、授权/DRM/损坏/缺音轨/编码错误|Playback、Tests/Core，矩阵见下|通过 · 切换判定、原生与备用路径、截断错误；真实 DRM 和缺音轨未验证|
|P02|§3 定位、±10 秒、速率、音轨、填充、手势开关、系统音量、退出亮度|Features/Player.swift，逐个操作|通过 · 模拟器十秒跳转、MP4 精确定位与倍速、适应和填充、两条路径全屏、MKV 拖动和双击前后跳，真机多音轨、音量与亮度待验|
|P03|§3/5 自动锁屏、来电、后台、耳机、画中画、外播、退出无声|App、Playback，真机中断并返回|未验证 · 需要真机中断、耳机与外部屏幕|
|H01|§3/5 五秒、暂停、跳转、退出、后台、完播重开、禁用、删除及清空后源文件仍在|Storage、Tests/Core、Tests/Apple|通过 · SwiftData 内存库、进度覆盖、清除不删源；跨启动与后台落盘未验证|
|S01|§4 四种格式、BOM、换行、坏条目、标签、矢量、样式、乱序与脚本|Subtitles、Tests/Core|通过 · Windows Swift 合成回归和模拟器 XCTest|
|S02|§4 编码、歧义预览、手选记忆、无效字节|Subtitles、Storage、Tests/Core|通过 · 两端解码字节与记忆存储；选择预览及文件提供方实操未验证|
|S03|§4 叠层、中文覆盖、内嵌冲突、双语五模式、混排、手选行序、样式重置和预览|Subtitles、Features、Tests/Apple|通过 · 注册、字形和双语规则；画面另见 A01，内嵌冲突与样式交互未验证|
|S04|§4 毫秒边界、重叠、偏移、正负输入、归零、信息与首条跳转|Subtitles、Playback、Tests/Core|通过 · 时间轴、±1 秒、半开边界、重叠、延后 3500 毫秒后跳到首条并重新开启字幕，表单输入实操待验|
|L01|§5 无上传与云同步、锁可用性、密码、取消、重试、任务快照、选取不误锁|App、Storage，飞行模式及真机后台|通过 · 静态检查、无业务网络 API；认证和真机断网、抓包、任务快照未验证|
|B01|§6 可生成、图标、测试、Bundle ID、私有 CI、导出与清理|project.yml、Scripts、.github/workflows|通过 · 云端工程生成、模拟器、无签名 Release；签名导出未验证|
|B02|§6/7 设备登记、受限 HTTPS、首次安装、升级保留、到期撤销、TestFlight|Build.md、Scripts，真机|通过 · 合成 IPA 的 manifest 生成与描述文件拒绝分支；真实安装与升级未验证|
|A01|§7 两引擎 0–15 秒 TEST 123/中文字幕测试，29–31.180 秒指定问句，查画面与字形|Tests/UI、Tests/Generated|通过 · 首次描边过重；修复后两条路径截图复查通过|
|A02|§7 462 条双语，首条 22.500、第三条 29.000；原件限本人手机|Tests/Core，合成与原件分开|通过 · 462 条合成回归；本人原件未验证|
|A03|§7 旋转、全屏、密集拖动、0.5×/2×、±1 秒、重叠空白；60fps 录屏对照烧录时间逐帧读进出误差，记录机型与最大值，目标 ≤150ms|Playback、Tests/Generated|通过 · 算法、跳转与屏幕片段；逐帧误差及完整压力场景未验证|
|A04|§7 以下四种编码与截断损坏文件，逐个检查声音、画面、拖动、倍速、字幕|Scripts、Tests/UI|通过 · 四种合成视频及截断错误；分项见下|
|A05|§7 真机 >2 GB，连续换片十次，播放三十分钟，Instruments 查旧会话、内存趋势、漂移、后台和亮度|Playback、Storage|未验证 · 需 iPhone、本人本地大文件和 Instruments|

## 媒体矩阵

|输入|实际引擎|声音|画面|定位|倍速|字幕|
|---|---|---|---|---|---|---|
|MP4 H.264 AAC|AVPlayer|未实听|通过|通过，含 29 秒精确跳转|0.5× 设置和 2× 播放推进通过，速率精度未测|双语及问句通过|
|MOV HEVC AAC|AVPlayer|未实听|通过|前进按钮通过|iOS 未验证|双语及问句通过|
|MKV H.264 AAC|MobileVLCKit 强制路径|未实听|通过|前进按钮通过|iOS 未验证|双语及问句通过|
|AVI MPEG-4 MP3|MobileVLCKit 自动切换|未实听|通过|前进按钮通过|iOS 未验证|双语及问句通过|

## 测试证据与复现细节

- Windows 日志见 [windows.log](Evidence/windows.log)。脚本会解开校验后的 Tests/Synthetic.zip，生成 Tests/Generated。每个正常样本 35 秒，480 × 270，60 fps，深蓝底、画面上方带毫秒时间码，音轨是低音量 330 Hz 校验信号。Windows FFmpeg 成功完成四路全程音视频解码、29 秒定位、2 倍速滤镜，拒绝 8 字节截断文件。此结果不能证明 iOS 实际扬声器或蓝牙输出。
- CI 实际使用 GitHub xcode-27-arm64、Xcode 27.2 (27B52)、iOS Simulator SDK 27.2。第一轮 [352eb94](https://github.com/asuanx/SimplePlayer/actions/runs/52551950490) 字体 API 编译失败；第二轮 [7592e7b](https://github.com/asuanx/SimplePlayer/actions/runs/52553001463) SwiftUI 名称冲突。均已修复。
- 第三轮 [34bccf0](https://github.com/asuanx/SimplePlayer/actions/runs/52553867448) iPhone Duo 模拟器，4 个单元测试及 6 个 UI 测试均通过。见 [XCTest 结果](Evidence/52553867448/xcode.log)。人工查看两引擎共八张截图时发现默认描边压住笔画，判定视觉失败。保留 [修复前示例](Evidence/52553867448/mkv-intro.png)。后改用下层描边、上层独立填色。
- 第四轮 [0dafef9](https://github.com/asuanx/SimplePlayer/actions/runs/52555323328) 无签名 iPhone Release 编译、架构和随包资源检查通过，模拟器步骤因 shell 引号截断选机脚本失败。已把选择逻辑独立为 Scripts/simulator.py 并增加测试。
- UI 自动化仅在 Debug 模拟器环境接受白名单合成文件名。让程序按真实路径读取媒体和字幕，检查第一条双语、点两次前进十秒，等到第二条问句并再次截图，打开字幕菜单后手动关闭。MKV 用例显式要求备用引擎，AVI 用默认探测。截图证明对应时刻可见，单帧不足以推导边界误差或声音。
- 从私库下载指定运行的 simulator-results 后，可执行 python Scripts/evidence.py 运行编号 out/ci 导出原始测试截图与日志摘要。完整原始日志保留在 GitHub 运行记录，xcresult 及本地日志从工作流产物下载。只应使用合成素材测试运行。脚本不会自动发布或上传。
- 复测原件时，只在本人设备打开影片和本地 462 条 SRT。确认有效数、首条 00:00:22.500，第三条 00:00:29.000，依次测试 +1000、-1000 和 0。不可将本人截图、视频、文件名或对白上传 CI。
- 测量误差时，用另一台 60 fps 或更快设备对准合成影片的时间码与字幕，禁止录入个人内容。记录首次可见、最后消失时画面烧录的时间，与 0、15000、29000、31180 毫秒加偏移逐项相减，分别测试正常速度、0.5×、2×、拖动后和全屏。首帧及拖动期间单独标记，写明机型、系统、帧率、各场景最大绝对误差。30 分钟长测用 python Scripts/stress.py 生成 out/stress/clock-31min.mp4 及同名 SRT。Windows 已生成 2,341,484,928 字节、1,860 秒、62 条字幕，FFmpeg 定位 30:29 后解码 2 秒成功。需要在 iPhone 上比较首尾漂移，记录 Instruments 曲线。

### 字幕可读性修复后

[第五轮 c2f99e2](https://github.com/asuanx/SimplePlayer/actions/runs/52555783242) 使用 iPhone 17 模拟器。单元测试 6/6 和 UI 测试 6/6 通过，[XCTest 与 Release 日志摘要](Evidence/52555783242/xcode.log)。实际检查下列八张截图，时间码落在目标区间，白色字芯清晰，黑色描边可见，没有方块、乱码和残留控制标签。两组界面的引擎由 AVKit 与备用系统滑块控制区辨认。

|样本|首条双语|第二条问句|
|---|---|---|
|MP4|[01.933](Evidence/52555783242/mp4-intro.png)|[29.617](Evidence/52555783242/mp4-29.png)|
|MOV|[01.250](Evidence/52555783242/mov-intro.png)|[29.100](Evidence/52555783242/mov-29.png)|
|MKV|[01.900](Evidence/52555783242/mkv-intro.png)|[29.533](Evidence/52555783242/mkv-29.png)|
|AVI|[01.233](Evidence/52555783242/avi-intro.png)|[30.183](Evidence/52555783242/avi-29.png)|

模拟器无需付费签名。Release 使用 generic/platform=iOS，检查可执行文件和 MobileVLCKit 的 arm64 架构、字体存在、无测试目录。尚未生成签名 IPA、上传 TestFlight、部署 HTTPS、实机安装或分发。本人原件和真机素材均未进入此项目。警告中包含 MPVolumeView.showsRouteButton 已弃用（保留公开属性隐藏路由入口）、无 AppIntents 依赖的元数据跳过。第五轮还报告音频激活可能阻塞主线程，后续已将该调用移至串行后台队列。

### 原版应用代码验证

[第六轮 2d4db64](https://github.com/asuanx/SimplePlayer/actions/runs/52557429587) 成功。iPhone 17 模拟器重新执行 6 项单元测试和 6 项 UI 测试，全部通过。无签名 iPhone Release 构建成功。参见 [本轮测试与构建日志](Evidence/52557429587/xcode.log)。音频会话主线程警告已消失。仍有系统音量视图路由按钮属性弃用、无 AppIntents 依赖的元数据提示及模拟器启动指标记录失败，未造成测试失败。系统音量滑块在该模拟器不可用，待实机核对。

|原版截图|双语|问句|
|---|---|---|
|MP4|[00.850](Evidence/52557429587/mp4-intro.png)|[29.700](Evidence/52557429587/mp4-29.png)|
|MOV|[01.250](Evidence/52557429587/mov-intro.png)|[29.083](Evidence/52557429587/mov-29.png)|
|MKV|[02.650](Evidence/52557429587/mkv-intro.png)|[29.300](Evidence/52557429587/mkv-29.png)|
|AVI|[01.067](Evidence/52557429587/avi-intro.png)|[29.183](Evidence/52557429587/avi-29.png)|

上述截图保留作原版对照。改版实测另列于下节。签名、分发和实际安装均未执行。

## 播放页改版复测

原版截图与改版截图都由 XCUITest 直接从 iPhone 模拟器截取。蓝色画面上方的运行时间来自 60 fps 合成计时片。另有一组构图检查，采用 Tests/Art/FirstLight.png 这张为项目生成的静帧，通过 Scripts/scenes.py 生成 40 秒横片、竖片和 MKV。片中没有配乐，音轨为静音，双语文字来自单独解析的 Lake.srt。静帧视频用于检查留白、字幕和操作界面，运动与时间边界另用计时片验证。

### 问题记录

- [eafa6f4 的模拟器验证](https://github.com/asuanx/SimplePlayer/actions/runs/52605380491) 中，Xcode 成功编译应用和无签名 iPhone Release。6 项单元测试通过，9 项 UI 测试中 8 项通过。MKV 全屏自动收起后未能点出退出按钮。横屏时导入提示会短时挡住计时片。将提示移到系统标题位置。
- [b109f14 的复测](https://github.com/asuanx/SimplePlayer/actions/runs/52607650868) 确认原生全屏进出、返回首页续播和移除记录、延后并跳到首条字幕通过。仍有 1 项单元测试及 4 项 UI 测试失败。原生控件与字幕间隙不够，MKV 单击唤回失败，临时按钮在测试点击前消失，主引擎开菜单再跳两次会越过 29 秒对白。小屏任务受前置失败影响未执行。已将小屏导出独立于交互测试结果。
- 调整后，原生全屏单独预留底部控制区。计时片测试统一从「播放调节」点击一次前进十秒，留出打开面板和等待 29 秒字幕的时间。关闭与重新启用另在较长对白期间验证，避免字幕自然到期被误判为关闭成功。保留暂停、拖动及连续前后跳转的独立交互检查。
- [f8863ac 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52610262960) 中，iPhone 17 模拟器 8 项核心与集成测试、15 项 UI 测试通过，无签名 iPhone Release 构建成功。见 [XCTest 摘要](Evidence/52610262960/xcode.log)。修复后的 MKV 单击显示及退出全屏、双击前后十秒、拖动和字幕切换均通过。原生全屏控制条与字幕已分开。7 张播放截图的几何检查通过。iPhone SE 第三代的大字首页和竖片可读，但按固定延时采集的横片仍停在首页。本轮未将该图计入通过范围。小屏测试改为运行实际的 XCUITest 后再提取明确命名的原图。
- [b2305c3 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52613353385) 中，真实打开系统字幕选取器后取消、保留旧字幕通过。iPhone 17 中一次连续打开字幕与播放调节面板未定位到亮度控件，SE 的原生横片和竖片用例通过，首页描述被无障碍审计报告截字。无签名 Release 通过，产物上传遇到 ENOTFOUND，未把这次运行计入截图验收。随后让调节面板只有时间文本订阅播放时钟，等待前一弹层关闭后操作第二个，缩短大字模式的首页说明，给产物传输增加一次重试。
- [5ecf0e4 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52617306865) 中，8 项单元测试、16 项界面测试、3 项小屏复测、无签名 Release 编译均通过。竖片录屏 53,177,151 字节，超过项目设置的 32 MiB，工作流判失败并丢弃该录屏。SE 首页截字已修正，人工查看发现辅助大字下横片被字幕遮挡，原有高度检查未能识别。已增加对黑边区域的实际字幕像素检查、界面测试文字位置断言、带下限的动态字号适配和系统录屏转码。
- [055b1e5 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52653151228) 中，工作流与 9 项截图几何检查通过。SE 大字双语字幕已经完整进入横片下方黑边。另取两条 1206 × 2622 的原始 simctl 录屏测量。MP4 读数为 0、15000、29000、31183 毫秒。MKV 为 0、15200、29200、31250 毫秒，两次晚 200 毫秒，未达到 150 毫秒目标。经核对 VLCKit 的媒体事件缓存逻辑后增加有界校时，后续用同一计时片和检测方法复测。
