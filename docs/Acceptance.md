# 验收与复现

执行 Scripts/check.ps1、Scripts/test.sh，真机安装流程见 [Build.md](Build.md)。下表区分 Windows 逻辑、iPhone 模拟器和实机。各文件路径相对仓库根目录。

## 2027-01-01 全面缺陷修复、性能优化、开源能力扩展、云端 CI 回归与无签名 IPA 导出（提交 `4d6b58e`–`0eedc8f`）

本节对应在统一播放界面改动之上完成的全面代码审查、P0/P1 缺陷修复、性能优化、6 项开源播放器能力扩展、测试/脚本/CI 加固、多轮 GitHub Actions `xcode-27` 云端实测及无签名 IPA 打包：
- **核心与播放稳定性修复**：消除字幕边界触发的 1–2 次/秒 SwiftData 主线程写风暴（`PlaybackEngine.wake` 区分 `jumped`）、`Library.init` 逐条 `compactMap` 防单条损坏清库、`NativeEngine` 缓冲态保活与续播定位等待/KVO 释放顺序、兼容扩展名直接路由至 `CompatibleEngine`（截断 MP4 仍判 `.corrupt`）、`CompatibleEngine` 续播静音防 0:00 杂音与重播缓存重置、后台停用音频会话、外部亮度通知追踪（通过独立非隔离 RAII `NotificationToken` 避免 `@Observable` 析构隔离错误）、`/var`↔`/private/var` 路径规范化、188/192 字节重复 TS/M2TS 校验、`NSFileCoordinator` 取消桥接及 `App/Info.plist` 扩展至 10 组导入 UTI。
- **界面交互、字幕与性能**：播完常驻控制区与「重新播放」、锁屏同步锁定方向、VoiceOver 停用增强手势、加载期忽略画面点击、`isControlsVisible` 实时闭包与单指触控追踪、修复竖屏底部控制栏渐变 `.ignoresSafeArea` 导致的 `playerStage` 无障碍高度 `+34 pt` 跳动、修复 iOS 27 `Form` 中 `offsetInput` 聚焦失焦回退、`CaptionsMenuView`/`PlaybackMenuView`/`CaptionBrowserRow` 观察隔离、18 条预编译正则 + ASCII 守卫 + `Unicode.Scalar` 中文识别、双事件双语对（`Cue.renderLines`）、VTT `Style`/`Region` 队列 ID 与对白 `-->` 保护、`previousCue` 首条前防前跳、扩展/数值 HTML 实体、ASS `Bold >= 600`、Apple Big5 HKSCS/CP950 回退、宽描边背景内边距与 `0.005` 位置阈值同步、44 pt 热区补齐及本地化词条双向齐平（266 条简中词条，0 缺失、0 冗余）。
- **新增能力（参考 VLC-iOS / Swiftfin / KSPlayer / IINA，零新增第三方依赖）**：按视频记忆播放参数、字幕浏览「定位当前 / 对齐至此 / 循环此句」、渐进式 A–B 区间循环、按需情境状态胶囊与统一寻址 HUD（含章节触觉与上滑取消）、4 组字幕样式预设、首页/副本原生搜索与可折叠媒体信息面板。
- **测试、脚本与 CI 加固**：修复 `Tests/UI/PlayerFlow.swift` 在 iPhone SE 辅助大字 + `controls = 0` 下的底界断言、`ui.reference`/`ui.portrait` 净画面等待、抽屉/菜单/输入校验前暂停防跨空白段或播完、统一自动隐藏控件坐标点击（`tapControlButton` / `pauseCompatible`）消除 4 秒收起竞态、`testCompatibleScenery` 起点与二句寻址区间加固及 `testCaptionFlows` 键盘聚焦重试；`Scripts/verify.py` 剥离注释后静态拦截 `AVKit`/`AVPlayerViewController`/`NativeSurface`/多行空 `Button` 并校验 10 组 UTI 与 UI 分片完整覆盖；`Scripts/core.ps1` 加 `-swift-version 5` 并纳入 `Storage/Library.swift` 编译验证；`Scripts/test.sh` 采用一次 `build-for-testing` + 分步 `test-without-building`、精简导出 trap 兜底与 `TEST_SCOPE` 支持；`Scripts/generate.sh` 校验 `Vendor/Generated` 注入、`Scripts/device-build.sh` 增检 `FORCE_VLC`、`.github/workflows/simulator.yml` 固定 `actions/cache@55cc8345863c7cc4c66a329aec7e433d2d1c52a9`（v6.1.0，Node 24）缓存 `Vendor/`、超时 40 分钟、支持 `run_ui` 手动开关并在取消时跳过无签名真机构建。

|编号|已验证范围（Windows 本地 + GitHub Actions `xcode-27`）|未验证和复现方法|
|---|---|---|
|P01–P03、H01、F01–F02|Windows 运行 `Scripts/check.ps1`（PowerShell 5.1）全绿：`Tests/Core/Regression.swift`（Swift 5）通过 **1,927** 项核心断言；`Tests/Windows/FileTests.swift` 通过。GitHub Actions 云端（`xcode-27` / Xcode 27.2 / iOS 27.2）运行 [53169008147](https://github.com/asuanx/SimplePlayer/actions/runs/53169008147)（`unit-and-release` 10m8s）、[53173017750](https://github.com/asuanx/SimplePlayer/actions/runs/53173017750)（`a1473b5`）、[53177208063](https://github.com/asuanx/SimplePlayer/actions/runs/53177208063)（`c5a7b9b`）及 [53237514444](https://github.com/asuanx/SimplePlayer/actions/runs/53237514444)（`0eedc8f`，36m30s）均验证 **`SimplePlayerTests.xctest` 25/25 全部通过**（`CoreTests` 1/1、`Integration` 14/14、`PlaybackContinuity` 10/10）及 **`Scripts/device-build.sh` 无签名 iPhone arm64 Release 编译/链接/资源与零测试开关隔离全部通过**。|跨 `53173017750`–`53237514444` 生产应用代码（`a5716d3` 起未改）上的全部 25 项单元/集成与全部 12 项界面用例均已逐项通过；但 `53237514444` 单次运行中 `testNativeScenery` 偶遇 XCTest 60 秒动画空闲超时（该用例在相同应用代码 `53173017750`、`53177208063`、`53181074000` 均一次通过），尚未在同一轮单次运行中同时全绿 12/12，可按需重跑 `53237514444` 复核。|
|S01–S04、U01–U03、A01、A04|云端 `53237514444`（提交 `0eedc8f`）上 **`SimplePlayerUITests.xctest` 11/12 通过**，含完整 **`testCompatibleScenery`（210 s，全屏/锁屏/抽屉/手动位置/竖屏还原）**、**`testCaptionFlows`**、**`testNativeInteractions`**、四格式播放及暂停五步定位；`testNativeScenery` 已在同应用代码 `53173017750`、`53177208063`、`53181074000` 连续通过。离线核验 `53237514444` 导出原图：**`Scripts/screen_check.py` 7/7 全部通过**（`reference`、`wide`、`compat-controls`、`portrait`、`fill`、`native-fullscreen`、`compat-clean` 亮带均为 `0.0%`）；`53237514444` 13 帧烧录时间码中 `mp4`/`mov`/`avi` intro 与 29 秒及 AVI 五步暂停定位全部通过（`forward +9983 ms`、`back -10000 ms`、`resume +6834 ms`，`mkv-29` 因截图晚至 `32100 ms` 落入空白段），四格式全部 13/13 严格命中已于同应用代码 `53173017750` 经 `Scripts/check_captures.py` 全通过。Windows 266 条简中词条、10 组 UTI、字体字形（44,810）、静态禁令与 4 格式 + 3 场景 FFmpeg 全部通过。|`display_checks`（iPhone SE 深色辅助大字高对比度）与 `record_ui` 60 fps 录屏本轮未勾选；SwiftUI/UIKit 真机交互（MPVolumeView、外部亮度变化、VoiceOver、Face ID 应用锁、耳机线控、>2 GB 30 分钟真机长播）及本人原始 462 条 SRT 待真机实测。|
|R01、B01、B02|委托书 `SimplePlayer.md` 与 `docs/Requirements.md` 逐字节 SHA-256 一致（`AF8504AADF794BE123C23465E8CBCC0D2D4FFF8FD24769CE9CEB7A0BC380066F`）；6 项 Shell `bash -n`（LF）、`actionlint`（0 错误）、13 组坏 OTA 链接/8 组描述文件/4 组签名身份测试及 `git diff --check` 全部通过。**无签名 IPA 导出** [53241985739](https://github.com/asuanx/SimplePlayer/actions/runs/53241985739)（提交 `0eedc8f`，耗时 2 分 03 秒）**成功**：产物已下载至本机 `out/SimplePlayer-unsigned.ipa`（`66,563,959` 字节 / `63.48 MiB`，SHA-256 `d01e8e65199c9c498453336e1e79cfca6891d60e89c70c71d6aba66791986688`），本地 zip 校验含 `Info.plist`（`local.simpleplayer.iphone` `1.0.0` 构建 `1`、10 组导入 UTI）、`SimplePlayer`、`NotoSansCJKsc-Regular.otf`、`MobileVLCKit.framework`，不含 `Generated/`、`embedded.mobileprovision`、`_CodeSignature` 或任何测试开关。|无签名 IPA 仅代表构建与结构校验通过，**尚未在真机侧载重签安装或实机运行**；Ad Hoc / TestFlight 签名分发与原地覆盖升级未执行。|

## 2026-12-31 移除原生 AVPlayerViewController，统一播放界面与全屏字幕刷新

应用户反馈与要求（系统原生 `AVPlayerViewController` 全屏期间外挂字幕卡住不动，且两套播放界面割裂），移除 `AVKit` / `AVPlayerViewController` / `NativeSurface`：`NativeEngine` 保留 `AVFoundation` 硬件解码并改用公开 `AVPlayerLayer`（`NativePlayerView`）实现统一 `PlaybackEngine` 渲染接口，两条解码路径全部接入 `CompatiblePlayer` + `PlayerSurfaceHost` + `CompatibleSurface` 与沉浸式横屏全屏。`PlayerSurfaceHost` 在 SwiftUI `View.body` 中独立读取 `session.active`、字幕样式、行序与手势状态并作为值参数驱动 `CaptionOverlay`，避免模态系统全屏暂停刷新。设计例外与原因已记入 [Design.md](Design.md) 与 [Architecture.md](Architecture.md)，原始委托书与需求副本保持逐字节一致。

|编号|已验证范围（Windows 本地）|未验证和复现方法|
|---|---|---|
|P01、P02、U02、S03|Windows 运行 `Scripts/check.ps1` 通过：Swift 5 核心断言 1,773 项、合成文件与授权替身测试、全仓 Swift 语法解析、209 条中文词条、资源/字体/依赖 SHA-256、静态禁令（无 `AVKit` / 私有 API / 假按钮）、4 种格式 + 3 场景 FFmpeg 解码定位与 2× 检查、Shell 语法、actionlint 及 `git diff --check`。另在 Windows 以 `swiftc -parse-as-library -swift-version 5` 独立编译验证 `any PlaybackEngine` 协议存在类型、`ObjectIdentifier` 身份比对、`[weak engine]` 弱引用捕获及 `onGeometryChange` 回调。|Windows 语法解析与逻辑验证不代替 Xcode iOS SDK 编译和运行。需在 Mac / 云端运行 `bash Scripts/test.sh`（覆盖已更新的 `Integration.testRealPlaybackAndCleanup` 中 `AVPlayerLayer` 与 `fill` 切换检查，以及 `PlayerFlow.testNativeScenery` / `testNativeInteractions` 中 MP4 统一沉浸全屏、全屏内字幕正反向跳转实时刷新与抽屉稳定断言）、`bash Scripts/display-check.sh`、`bash Scripts/device-build.sh`，并在真机实测 MP4/MOV/HEVC 与 MKV/AVI 统一播放界面、全屏旋转、字幕同步、亮度/音量与手势。|
|R01、B01|委托书 `SimplePlayer.md` 与 `docs/Requirements.md` 逐字节 SHA-256 一致；UI 录屏（3 项）与小屏（3 项）用例引用校验通过。|本次未触发 GitHub Actions、无签名构建、签名导出或真机安装。|

## 2026-12-31 兼容播放的单击与双击

本节更新下方上一版的手势方案。单击不再先显示控件再回滚，也移除了 360 ms 按钮保护。实现见 `Features/CompatibleSurface.swift`、`Features/CompatiblePlayer.swift`、`Playback/Rules.swift`。

|编号|已验证范围|未验证和复现方法|
|---|---|---|
|P02、U02|Windows 用 `Tests/Core/Regression.swift` 验证 149 ms 不提交、150 ms 到期、151 ms 补交逾期单击，以及距离、拖动取消、同侧连跳和关闭增强手势。另用临时 Swift 程序直接运行 `CompatibleTapMachine`，两种初始显隐 × 左中右 × 0 至 300 ms 逐毫秒 × 第二击按住 30、80、180、300 ms，共 7,224 组通过。恰好 150 ms 时这组模拟先送第二次按下。|测试是逻辑模拟，未测 UIKit 事件分派和屏幕帧。用合成 MKV/AVI 在显示和隐藏状态下分别录制单击与双击，逐帧检查顶栏、进度条和中央按钮。已识别双击应只出现操作反馈。慢于判定窗口的两击可能分别触发显隐。另核对 4 秒自动隐藏临界点、快速打开菜单和拖动滑块。|
|R01、B01、U03|[Windows 检查日志](Evidence/windows-tap-window.log)记录 `pwsh -File Scripts/check.ps1` 通过，含 1,773 项核心断言、文件替身、资源、脚本和合成视频。另通过 `git diff --check`，委托书与需求副本 SHA-256 一致。|本次未运行 GitHub Actions、Xcode 编译、模拟器或真机验证。Mac 上用 `bash Scripts/test.sh` 复测 `testCompatibleScenery`，用 `bash Scripts/display-check.sh` 和 `bash Scripts/device-build.sh` 复查小屏和无签名构建。|

## 2026-12-31 兼容播放单击响应、刷新和小屏布局

本节对应 `13cd040` 之上的本地改动。Windows 已运行 `pwsh -File Scripts/check.ps1` 和 `git diff --check`，见[本轮日志](Evidence/windows-player-response.log)。未运行 GitHub Actions、Xcode 编译、模拟器或真机测试。下方旧版云端结果不覆盖本次改动。

|编号|本轮实现与验证|待验证和复现步骤|
|---|---|---|
|P02、U02|兼容播放在抬手时切换顶栏与进度条，去掉等待双击失败和额外 320 ms 任务。显隐动画为 120 ms，开启减少动态效果后关闭。双击可能短暂看到控件切换，识别后恢复原显隐状态。Windows 核心断言覆盖首击、双击恢复、防重、取消和中央按钮间隔边界。|用合成 MKV 和 AVI 在播放及暂停时点按，录下抬手至控件首次可见的时间。首击附近的中央单键、锁或返回区域有 360 ms 双击保护，检查立即拖进度、点菜单及全屏。复测连续同侧跳转、长按、滑动、捏合、锁屏、4 秒收起、关闭增强手势及 AVKit 原生操作。|
|P01、A03、A05|稳定播放时兼容引擎约每秒复核字幕轨、视频尺寸及已知片长。保留原有播放时钟，画面尺寸在旋转或切换填充时即时检查。亮度提示独立刷新，横滑预览按显示秒数更新。四种格式的 FFmpeg 解码、定位、2 倍速和三个合成场景通过，截断片被拒绝。|实机检查首帧、字幕同步、长片和连续拖动，用 Instruments 记录主线程耗时与掉帧。未测量本次性能改善幅度。|
|U03、S03、S04|顶栏和播放控制限制最大字号，抽屉标题与操作并排布局，时间和字幕微调行宽度不足时换行。已更新 `Tests/UI/PlayerFlow.swift` 的 `testCompatibleScenery`，检查中央双击先播放再暂停及控件显隐。|在 Mac 执行 `bash Scripts/test.sh`、`bash Scripts/display-check.sh` 和 `bash Scripts/device-build.sh`。复测小屏横竖屏、大字、VoiceOver、抽屉键盘、字幕和画面位置。|
|R01、B01、F01|Swift 5 模式通过 1,766 项核心断言和合成文件测试。委托书一致性、209 条中文目录、字体与依赖哈希、资源、脚本、工作流及 UI 用例引用检查通过。|Windows 的 Swift 语法解析未覆盖 Apple 框架类型检查。未签名或分发。|

## 2026-12-31 字幕位置稳定与右侧浮层抽屉改造（本地工作区）

本节对应 `0d36ab2` 之上的未提交本地工作区改动。兼容路径的 `CompatibleSurface` 将 `CaptionOverlay.controls` 固定为 `0`，解除进度条显隐与字幕排版及安全区预留的关联，底栏出现时暂时覆盖，自动与手动位置均不跳动。横屏取消 `HStack` 分栏，保持 `Player.stage` 为完整尺寸的单一视图并独立忽略键盘安全区，通过 `.overlay(alignment: .trailing)` 覆盖 `SideDrawer`（抽屉自身响应键盘，并按 `immersive` 控制是否延伸至顶部），打开抽屉不再隐藏原生导航栏或状态栏，也不改变 `CompatiblePlayer` 的容器安全区忽略策略。原生 `NativeSurface` 保持稳定的 66/70 pt 底部预留与全部系统交互，竖屏面板维持系统 sheet。同步更新字幕位置提示文案、209 条简中目录与 `Regression.swift`、`Integration.swift`、`PlayerFlow.swift` 断言，比较同一句字幕与 `playerStage` 在进度条显隐、抽屉开关前中后及手动位置下的真实 `frame`。

Windows 本地使用 `pwsh -File Scripts/check.ps1` 检查可移植 Swift 5 核心断言（1,733 项）、文件替身、全仓语法、209 条简中目录、资源与依赖哈希、委托书一致性、FFmpeg、脚本及 `git diff --check`，不代替 iOS 构建或运行结果。Xcode iOS SDK 编译、无签名 Release、`SimplePlayerTests`、`SimplePlayerUITests`、`display-check.sh` 紧凑小屏复测、横屏键盘滚动、VoiceOver 与真机实测均待在 Mac 或云端与设备验证。

## 2026-12-31 全面审查与云端全绿验收

本节对应应用与测试提交 `ebcd075`（基于 `76a66f6` 之上提交完整交互改造并经全面代码审查与多轮云端实测定位修复）。

- **审查发现并修复的真实缺陷**：
  1. **30 Hz 主线程高频重绘风暴**：`Session.position` 此前被 `@Observable` 以 30 Hz 推送给控制条、调节面板、章节与字幕设置页，造成高 CPU 占用与界面测试空闲等待超时——已改为 `@ObservationIgnored position` 供字幕与复读使用，新增整秒/定位同步更新的 `displayPosition` 及缓存状态 `hasPreviousCue` / `hasNextCue` / `currentChapterID`；加载态轮询降至 10 Hz 减少启动期主循环抖动。
  2. **兼容路径加载期提前隐藏控件与高倍速单句循环误取消**：`CompatiblePlayer.IdleKey` 补齐 `loading` 门控避免加载期间提前触发 4 秒自动隐藏；`PlaybackRules.isOutsideCueRepeatWindow` 按 `max(1.0, rate)` 缩放 2×/3× 倍速上限容差（核心断言增至 **1,723 项**）。
  3. **iOS 27 兼容画面单击失效**：`CompatibleSurface` 纯 `UIView` + `singleTap.require(toFail: doubleTap)` 在 iOS 27 下无法稳定派发单击——已恢复 `UIControl.touchUpInside` 搭配 320 ms 可取消延迟任务，同时保证双击跳转不闪出底栏。
  4. **横屏侧边抽屉嵌套 `NavigationStack` 导致弹出播放页**：横屏下在 `SideDrawer` 打开「同步和样式」「播放调节」「章节」「字幕编码」时，内部嵌套 `NavigationStack` 会直接触发外层首页 `NavigationStack` 弹出并退回竖屏首页——已新增无嵌套导航栈的内联顶栏 `DrawerHeader` 并在抽屉内以共享 `captionPath` 切换样式与字幕浏览子页（含内联搜索框），彻底消除弹出问题；另将字幕菜单中的「同步和样式」置顶，避免横屏 402 pt 高度下需滚动才能触达。
  5. **横屏顶栏隐藏/锁屏无障碍泄漏与打开菜单被自动关闭**：此前横屏 `topBar` 仅设 `.opacity(0)` 与 `.accessibilityHidden(true)`，导致 iOS 27 锁屏或隐藏后 `captionsMenu` 仍留在无障碍树中；直接卸载则会在打开菜单满 4 秒时将菜单关闭——已将顶栏纳入 `if showsControls` 同步卸载，并以公开 `UIViewControllerRepresentable` 容器 `TopBarHost` 的只读 `hitTest` 在触摸顶栏菜单时提供 12 秒操作宽限（普通画面与底栏仍保持 4 秒自动隐藏）。
- **Windows 本地全量检查**：`Scripts/check.ps1` 全部通过（Swift 5 核心断言 **1,723 项**、Windows 合成文件与授权替身测试、209 条简中目录、NotoSansCJKsc 字形映射与 SHA-256、MobileVLCKit 3.7.5 与 XcodeGen 2.49.1 SHA-256、13 组无效 OTA 链接与 8 组描述文件/4 组签名身份测试、4 种格式 + 3 个场景 FFmpeg 解码/定位/2×、Shell 语法、actionlint、`git diff --check`）。
- **GitHub Actions 云端 iOS 模拟器与无签名真机构建**：[运行 52866890161](https://github.com/asuanx/SimplePlayer/actions/runs/52866890161)（`xcode-27` / Xcode 27.2 / iOS 27.2，总耗时 27 分 19 秒）**全部通过**——iPhone 17 模拟器 [22/22 核心与集成测试 + 12/12 界面测试](Evidence/52866890161/xcode.log) 零失败，无签名 iPhone arm64 Release（`Scripts/device-build.sh`）编译、链接、字体/框架嵌入及无测试开关隔离检查全部通过。
- **离线画面几何与烧录时间码校验**：
  - `python -X utf8 Scripts/screen_check.py` 对本轮导出的 7 张场景原图（`reference`、`wide`、`compat-controls`、`portrait`、`fill`、`native-fullscreen`、`compat-clean`）全部通过，`bright outside bands` 均为 `0.0%`。
  - `python -X utf8 Scripts/check_captures.py docs/Evidence/52866890161` [独立核对 13 张原图](Evidence/52866890161/captures.log) 全部通过：AVI 暂停在 [8.500 秒](Evidence/52866890161/avi-paused.png)，前进到 [18.467 秒](Evidence/52866890161/avi-forward.png)（+9,967 ms），后退到 [8.467 秒](Evidence/52866890161/avi-back.png)（-10,000 ms），拖动并静置 4 秒为 [21.083 秒](Evidence/52866890161/avi-scrub.png)，继续播放推进到 [27.867 秒](Evidence/52866890161/avi-resumed.png)（+6,784 ms），双语与空白状态逐帧吻合。

|格式|首条双语截图（秒）|问句截图（秒）|
|---|---|---|
|MP4|[0.283](Evidence/52866890161/mp4-intro.png)|[30.050](Evidence/52866890161/mp4-29.png)|
|MOV|[0.583](Evidence/52866890161/mov-intro.png)|[30.533](Evidence/52866890161/mov-29.png)|
|MKV|[2.733](Evidence/52866890161/mkv-intro.png)|[29.483](Evidence/52866890161/mkv-29.png)|
|AVI|[3.350](Evidence/52866890161/avi-intro.png)|[30.033](Evidence/52866890161/avi-29.png)|

- **本轮未验证（需实机或签名环境）**：真机 `MPVolumeView` 音量条对齐与外放/蓝牙实听、AirPods 耳机线控、Face ID / 设备密码应用锁与后台隐私遮罩、真实 iCloud / 第三方文件提供方权限与断网回退、实机 >2 GB 30 分钟连续播放与 Instruments 内存/漂移观测、本人原始 462 条 SRT 字幕、Ad Hoc / TestFlight 签名分发与原地升级安装，以及本轮未勾选附加 `display_checks` / `record_ui`（小屏深色大字高对比度与 60 fps 连续录屏同步误差仍沿用下方历史基线）。

## 2026-12-30 三方复核后的本地验收

本节对应 `76a66f6` 之上的未提交工作区，含交接时已有的交互改动。Windows 本地检查通过。[本轮检查日志](Evidence/windows-review-20261230.log) 记录两条命令的输出。未运行 GitHub Actions、Xcode 构建、模拟器或真机验收。下方历史结果只适用于各自版本。

原先的语法检查漏过了两处 Swift 类型错误。对只读的 `OpenVideo.ref` 赋值改为在构造时传入刷新后的引用，`speedBadge` 的访问范围收窄到与其类型一致。前者已纳入 Windows 文件处理编译测试，后者以提取的声明验证访问级别。原有 9 项交互反馈均已逐项检查实现，实机结果仍待确认。

|编号|本轮证据|未验证部分|
|---|---|---|
|R01、B01|委托书与需求副本逐字节相同。Swift 5 模式运行 1,719 项断言。资源哈希、字体、209 项中文目录、脚本和工作流静态检查通过。录屏及小屏脚本各 3 项用例引用有效。|所有 Swift 文件仅做语法解析的部分不代表 iOS 类型检查。需在 Mac 执行 `bash Scripts/test.sh` 和无签名构建。|
|B02|合成材料验证拒绝 13 组无效链接，8 组描述文件与 4 组身份用例通过。|未签名、安装、分发或验证升级。|
|U01、U02、U03|检查首页方向和播放页切换逻辑。更新 PlayerFlow 中的顶栏显隐、暂停收起、双击、锁定、右侧抽屉与左侧真实字幕断言，样式预览有独立标识。|未执行界面用例。需复测返回竖屏、横屏菜单和抽屉旋转、键盘、小屏、辅助功能及系统全屏。|
|F01、F02、H01|Tests/Windows 在临时目录运行生产文件处理代码，覆盖过期视频与目录书签、无匹配、同名语言后缀、坏文件与禁止删除原件。补充历史排序及失败时保留进度的 Apple 测试。|Windows 使用授权替身。真实文件提供方、系统选取器取消、SwiftData 重启及后台存档未测。|
|P01、P02、P03、L01|运行切换、倍速、定位与循环规则。临时 Swift 测试以模拟引擎、音频会话和线控验证后台禁止播放、前台保持暂停、切片隔离、延迟恢复、重复片尾与重播失败。|实际 AVKit 和 VLCKit、系统音量对齐、长按、耳机、来电、应用锁认证、隐私遮罩和亮度恢复需真机复测。|
|S01–S04、A01、A02、A03|合成解析、462 条时间轴、偏移、排版、密集及同起点字幕跳转和单句循环规则通过。新增 Apple 测试覆盖暂停复读、片尾重播及定时停止优先级。|未执行新 XCTest。两引擎字幕高度、首帧、原件、逐帧同步误差与交互需另测。|
|A04|FFmpeg 完成 MP4、MKV、MOV、AVI 解码、定位与 2× 检查，拒绝截断片，另 3 个合成场景解码通过。|未在 iPhone 上实听或检查画面。|
|A05|31 分钟、2,341,484,928 字节合成片完成离线音视频解码。核对 111,600 个时间戳，在 −1、0、+1 秒偏移下共执行 334,800 次字幕检查。|未测实时长播、十次换片、内存趋势、耗电和设备漂移。|

新功能本轮采用「字幕 → 循环当前句」。任意 A–B 区间、按视频记忆播放参数和字幕样式预设暂缓，先验证两条播放路径的循环与定位行为。

## 上一轮交互改造记录（修订前）

本轮针对实机反馈的 9 项播放交互问题与开源播放器（VLC-iOS、Swiftfin、KSPlayer、IINA）实用能力完成改造并同步补齐单测：

- **9 项问题修复**：① `AlignedVolumeView` 覆写公开 `volumeSliderRect(forBounds:)` 与 `routeButtonRect(forBounds:)` 居中拉满音量条；②③ 兼容路径统一横屏与全屏为单一沉浸态、移除独立「横屏观看」菜单项，新增随控制条同步显隐的沉浸顶栏（返回、片名、字幕与更多菜单）并自动隐藏 Home 指示条；④ `ScreenOrientation` 锁定首页竖屏、离开播放页强制回竖屏并带过渡重试、播放页退全屏待设备回正防弹回；⑤ `CaptionLayout` 与 `CaptionOverlay` 消除横屏无控件双重底部留白，最低位置大幅下移；⑥ 双引擎接入长按倍速（默认 2×，可配 2×/2.5×/3×，松手及中断自动恢复原速）；⑦ 兼容路径暂停态不再锁死控件，单击即隐、闲置 4 秒自动隐；⑧ `CompatibleSurface` 改用 `singleTap.require(toFail: doubleTap)` 且双击跳转不唤出底栏、支持 800 ms 同侧连击累加；⑨ 新增 `SideDrawer` 在横屏下以右侧半屏抽屉展示播放调节、字幕同步样式、编码和章节，左半屏实时预览画面与字幕。
- **实用增强与隐藏问题修复**：新增画面横滑自适应寻址、双指捏合适应/填充、全屏防误触屏幕锁、总时长/剩余时间切换、可配步长（5/10/15/30 秒）、隐私安全耳机线控 `RemoteControl`、上下句字幕跳转、兼容路径音频同步延迟（±50 ms）、单曲循环与内嵌章节；同步修复暂停态 30 Hz 定时器空转、`CaptionBrowser` 重复正则重建、切后台不还原亮度、过期书签不刷新、暂停改倍速风险、`Privacy.reveal` 窗口选取、加载期字幕落盘及大字幕边界观察者数量保护。
- **本地验证（Windows）**：`Scripts/check.ps1` 全绿（Swift 5 核心断言 **1,684 项**、全仓 Swift 语法解析、SHA256、字体、静态禁令、OTA/Profile、FFmpeg 4 路解码/定位/2×、Shell 语法、actionlint、`git diff --check` 全部通过）。
- **尚待 Mac / 云端与真机验证**：iOS SDK 全量编译、无签名 Release 检查、新增 `Integration.swift` 与更新后的 `PlayerFlow.swift` 模拟器回归、以及真机 `MPVolumeView` 实机对齐、AirPods 线控、原生 `AVPlayerViewController` 嵌入式与系统全屏下非侵入式长按 2× 手势兼容性（确认松手不误触系统单击及全屏手势传递）、方向物理翻转与横屏右侧抽屉键盘实测。

## 首帧与交互复测

`6074f9a` 云端复测（[52715222812](https://github.com/asuanx/SimplePlayer/actions/runs/52715222812)）17 项核心与集成测试和无签名 Release 编译通过，`avi-intro` 首帧及 AVI 五步暂停定位校验恢复正常；但 `testNativeFullscreen` 因退出按钮在枚举控件耗时期间自动隐藏而失败并引发测试器重启，`testSubtitlePickerCancellation` 因远程文件选择器挂载慢未出现 `TabBar` 失败，`testPausedAVIAdjustmentJumps` 首次打开「更多」菜单触发两次 60 秒动画等待超时，`mp4-intro` 在 `NativeEngine` 加载期间提前发布了字幕。

已将加载期字幕抑制扩展至原生与兼容双引擎（`PlaybackRules.canShowCaptions`），合并重复冷启动用例将 UI 测试从 18 项精简为 12 项（保留全部断言、截图及 `display-check.sh`、`capture.py` 钩子），改为按屏幕坐标点击自动隐藏的浮层按钮、在暂停 AVI 上直接测画面 ±10 秒（弹层 ±10 秒移入 `testPortraitScenery`）、文件选取取消兼容 `表单控制柄` 下拉关闭；另新增横屏视频全屏自动横屏与菜单手动横竖屏切换（通过 `UIWindowScene.requestGeometryUpdate` 兼容系统竖排方向锁定），并将播放页深色外观限定在局部环境与导航栏/弹层内以消除返回浅色首页时的暗色闪烁。Windows `Scripts/check.ps1` 1,646 项核心断言、语法、资源、脚本与工作流检查通过；iOS 模拟器编译、界面回归、真机横屏锁定与返回配色待复跑验证。

## 2026-12-30 iOS 复测

[首轮 b0fcb96](https://github.com/asuanx/SimplePlayer/actions/runs/52702771660) 达到 18 分钟上限，界面测试未完成。7 项界面用例在启动应用时失败，原生全屏用例未定位到入口。无签名 iPhone Release 构建和 17 项核心与集成测试通过。

[复测 639a686](https://github.com/asuanx/SimplePlayer/actions/runs/52707554087) 只修改工作流时限和说明，应用和测试代码不变。iPhone 17 模拟器执行 35 项，通过 32 项。模拟器步骤返回 65，任务达到 30 分钟上限，GitHub 最终标记为取消。详见 [XCTest 与 Release 结果](Evidence/52707554087/xcode.log)。本轮未通过整体验收。

|编号|本次证据与结果|
|---|---|
|B01、F01、H01、S01–S04|无签名 iPhone arm64 Release 编译、链接与资源检查通过。核心和集成测试 17/17 通过，含副本管理、重选后重试、编码记忆、连续定位。未签名、未安装。|
|U01、U02、P02|界面测试 15/18 通过，首轮启动及原生全屏错误未复现。testCompatibleScrubAndGesture 在 PlayerFlow.swift 第 307 行等待播放按钮时失败，失败时控件已不可见，尚未执行拖动和双击。|
|A01、A04|testReference 在第 137 行未找到字幕。日志显示启动后第 260.86 秒才开始查找，样片仅 35 秒。独立 MP4 用例通过。AVI 开场截图显示双语和 0:00，但画面为黑色，check_captures.py 未识别到时间码。另查 AVI 问句帧与暂停定位五步均通过。未确定首帧延迟原因。|
|F02|testSubtitlePickerCancellation 在第 330 行未找到取消或关闭按钮。失败时可访问性层级已有系统最近项目页，未验证取消后保留旧字幕。|
|U03、P03、L01、B02、A02、A03、A05|本轮未执行小屏附加任务、真机测试、签名安装、个人原件或逐帧录屏测量。下方旧版结论仅对应各自提交。|

## 2026-12-30 本地复核

本次本地复核对应应用提交 b0fcb96。Windows 用 `pwsh -File Scripts/check.ps1` 和 `pwsh -File Scripts/stress-check.ps1` 复测。后续 iOS 结果见上表。

|编号|本次检查与结果|尚待验证|
|---|---|---|
|R01、B01、B02|Swift 5 模式 1,634 项核心断言通过。委托书与需求副本逐字节相同。字体、依赖、许可、资源、脚本和工作流检查通过，新增 46 条简中翻译，旧条目保留。|本轮未用 Xcode 编译、签名或安装。|
|S01–S04、F02|合成字幕手选 GB18030 后重开，带或不带 UTF-8 BOM 原先都丢失选择，修后均保留。强制 UTF-16 BOM、无效偏好回退、手动候选、双语和负偏移通过。见 Tests/Core/Regression.swift。|新增 testAutomaticMatchHonorsSavedEncoding 待 Apple 平台运行。编码页、搜索跳转、快捷偏移及渲染待实测。|
|P02、P03、F01、H01|Windows 临时测试提取 Session 的方法或分支，用模拟引擎和音频路由验证。重复定位回调、重播中二次定位、缓冲到期停止和重试快照四组修前失败，修后通过。音频重激活防重、失败、取消和再试通过。|Tests/Apple/PlaybackContinuity.swift 新增失效副本重选后重试及重复定位场景。真实引擎、音频中断、亮度、副本管理和存档待 Xcode 或实机复测。|
|P01、A02–A05|FFmpeg 四种格式解码、定位、倍速与截断拒绝通过。462 条合成字幕通过。31 分钟合成片 2,341,484,928 字节，111,600 帧、三种偏移共 334,800 次时间轴对照通过。|未验证原件、设备内存、实际音画与字幕误差。|
|U01–U03、L01、A01|已复核界面和隐私遮罩改动，Swift 全源语法检查通过。|未运行本轮模拟器、界面自动化、真机认证或后台遮罩测试。|

## 历史云端回归

[第 17 轮，应用提交 bcf440c](https://github.com/asuanx/SimplePlayer/actions/runs/52666304631) 运行 16 分 12 秒，全部步骤通过。iPhone 17 模拟器 [13 项核心与集成测试、18 项界面测试](Evidence/52666304631/xcode.log) 全部通过。iPhone SE 第三代在深色、大字与增强对比度下 [复测 3 项](Evidence/52666304631/display.log) 全部通过。无签名 Release 通过 iPhone arm64 编译、链接、字体、框架及测试数据隔离检查。保留 MPVolumeView.showsRouteButton 弃用与无 AppIntents 依赖的元数据提示。

用 `python -X utf8 Scripts/check_captures.py docs/Evidence/52666304631` [独立读取 13 张原图](Evidence/52666304631/captures.log)。AVI 暂停在 [3.133 秒](Evidence/52666304631/avi-paused.png)，前进到 [13.117 秒](Evidence/52666304631/avi-forward.png)，后退到 [3.117 秒](Evidence/52666304631/avi-back.png)，拖动并等待四秒后为 [20.200 秒](Evidence/52666304631/avi-scrub.png)，继续播放到 [26.733 秒](Evidence/52666304631/avi-resumed.png)。五次画面与界面读秒相符，前三张显示双语，后两张无对白。暂停三秒后跳回旧读数的问题已修复。

|格式|首条双语截图（秒）|问句截图（秒）|
|---|---|---|
|MP4|[1.883](Evidence/52666304631/mp4-intro.png)|[29.267](Evidence/52666304631/mp4-29.png)|
|MOV|[1.600](Evidence/52666304631/mov-intro.png)|[29.983](Evidence/52666304631/mov-29.png)|
|MKV|[2.200](Evidence/52666304631/mkv-intro.png)|[29.583](Evidence/52666304631/mkv-29.png)|
|AVI|[1.667](Evidence/52666304631/avi-intro.png)|[29.017](Evidence/52666304631/avi-29.png)|

截图数值为取图时刻。正常播放的字幕出现与消失误差见末节的独立录屏。

## 逐项验收

|编号|委托项及复现|实现与证据入口|结果和范围|
|---|---|---|---|
|R01|§1 检查环境、原文一致、目录规范、版本与许可|AGENTS.md、docs、Dependencies.lock.json、Scripts/check.ps1|通过 · Windows 日志、原文 SHA256、依赖校验|
|U01|§2 首页空态、选择、最近与继续互斥、侧滑|Features/Home.swift、Tests/UI|设置、空态、继续播放、退出重开和侧滑移除通过，文件提供方真机待验|
|U02|§2 两点字幕、更多、系统全屏返回、表单、确认与失败弹窗|Features、Playback、Tests/UI|模拟器通过菜单、字幕关闭与重启用、设置进出和两引擎全屏，真机手选待验|
|U03|§2/7 小大屏、横竖、超大字、深浅色、对比度、减少动态、VoiceOver、44pt|Features、Design.md，真机逐屏检查|iPhone 17 和 SE 第三代模拟器横竖屏通过。SE 已开深色、辅助大字和增强对比度，首页热区、辅助标签和截字审计通过。VoiceOver、减少动态效果及更大屏真机待验|
|F01|§3 原地、复制、云占位、断网、重启、移动重授权及同名异目录|Storage、Tests/Core，真机逐项重开|模拟器通过异目录键隔离、真实复制、排除备份、旧文件失效后重选替代文件及恢复进度。云端提供方、断网、真实跨进程启动和实机搬移未验证|
|F02|§3 独立选择、大小写和置灰、所有文件、取消、坏文件保留，授权目录手选优先、同名、语言、关闭|Storage、Playback、Tests/Core|通过授权临时目录、类型和文件头、同名及语言后缀排序、加载错误保留旧字幕。系统字幕选取器取消后保留旧字幕的模拟器交互通过。实际提供方的选择和权限真机待验|
|P01|§3 AVKit 与备用、单次切换、授权/DRM/损坏/缺音轨/编码错误|Playback、Tests/Core，矩阵见下|通过 · 切换判定、原生与备用路径、截断错误；真实 DRM 和缺音轨未验证|
|P02|§3 定位、±10 秒、速率、音轨、填充、手势开关、系统音量、退出亮度|Features/Player.swift，逐个操作|模拟器通过十秒跳转、MP4 精确定位与倍速、适应和填充、两条路径全屏、MKV 拖动和双击前后跳。真机多音轨、音量与亮度待验|
|P03|§3/5 自动锁屏、来电、后台、耳机、画中画、外播、退出无声|App、Playback，真机中断并返回|模拟器通过播放时防锁、直接调用中断处理后暂停和恢复、退出后还原防锁状态。真实来电、耳机、锁屏、外部屏幕及意外外放未验证|
|H01|§3/5 五秒、暂停、跳转、退出、后台、完播重开、禁用、删除及清空后源文件仍在|Storage、Tests/Core、Tests/Apple|模拟器通过内存库与本地磁盘库重开、禁用历史、完播后从头重开、保留偏移与关闭状态、清除不删源。五秒间隔与后台写入精度、真实跨进程重启待测|
|S01|§4 四种格式、BOM、换行、坏条目、标签、矢量、样式、乱序与脚本|Subtitles、Tests/Core|通过 · Windows Swift 合成回归和模拟器 XCTest|
|S02|§4 编码、歧义预览、手选记忆、无效字节|Subtitles、Storage、Tests/Core|通过 · 两端解码字节与记忆存储；选择预览及文件提供方实操未验证|
|S03|§4 叠层、中文覆盖、内嵌冲突、双语五模式、混排、手选行序、样式重置和预览|Subtitles、Features、Tests/Apple|字体注册、字形、双语规则、实时预览和背景透明度滑块调整及复原通过。画面另见 A01。内嵌冲突与所有样式组合待验|
|S04|§4 毫秒边界、重叠、偏移、正负输入、归零、信息与首条跳转|Subtitles、Playback、Tests/Core|时间轴、±1 秒、半开边界、重叠、延后 3500 毫秒后跳到首条并重新开启字幕通过。实际键盘输入 -1000 毫秒、应用和归零通过|
|L01|§5 无上传与云同步、锁可用性、密码、取消、重试、任务快照、选取不误锁|App、Storage，飞行模式及真机后台|通过 · 静态检查、无业务网络 API；认证和真机断网、抓包、任务快照未验证|
|B01|§6 可生成、图标、测试、Bundle ID、私有 CI、导出与清理|project.yml、Scripts、.github/workflows|通过 · 云端工程生成、模拟器、无签名 Release；签名导出未验证|
|B02|§6/7 设备登记、受限 HTTPS、首次安装、升级保留、到期撤销、TestFlight|Build.md、Scripts，真机|通过 · 合成 IPA 的清单生成、构建号和转义检查通过，13 组坏链接拒绝且未覆盖旧文件，8 组描述文件与 4 组签名身份逻辑检查通过。真实签名、安装与升级未验证|
|A01|§7 两引擎 0–15 秒 TEST 123/中文字幕测试，29–31.180 秒指定问句，查画面与字形|Tests/UI、Tests/Generated|通过 · 首次描边过重；修复后两条路径截图复查通过|
|A02|§7 462 条双语，首条 22.500、第三条 29.000；原件限本人手机|Tests/Core，合成与原件分开|通过 · 462 条合成回归；本人原件未验证|
|A03|§7 旋转、全屏、密集拖动、0.5×/2×、±1 秒、重叠空白；60fps 录屏对照烧录时间逐帧读进出误差，记录机型与最大值，目标 ≤150ms|Playback、Tests/Generated|算法、横竖屏与全屏截图、MP4 连续八次跳转、0.5× 和 2× 推进、正负一秒偏移通过。MP4 和 MKV 正常速度模拟器录屏另见逐帧记录。其他速率、长视频和真机逐帧误差未验证|
|A04|§7 以下四种编码与截断损坏文件，逐个检查声音、画面、拖动、倍速、字幕|Scripts、Tests/UI|通过 · 四种合成视频及截断错误；分项见下|
|A05|§7 真机 >2 GB，连续换片十次，播放三十分钟，Instruments 查旧会话、内存趋势、漂移、后台和亮度|Playback、Storage|模拟器交替打开 MP4 和 MOV 十次并验证上一个引擎的弱引用释放。Windows 已对 2.34 GB、31 分钟的合成片完成全程解码与字幕逻辑检查。真机长播、内存趋势和 Instruments 曲线未验证|

## 媒体矩阵

|输入|实际引擎|声音|画面|定位|倍速|字幕|
|---|---|---|---|---|---|---|
|MP4 H.264 AAC|AVPlayer|未实听|通过|通过，含 29 秒精确跳转|0.5× 和 2× 播放推进通过，速率精度未测|双语及问句通过|
|MOV HEVC AAC|AVPlayer|未实听|通过|前进按钮通过|iOS 未验证|双语及问句通过|
|MKV H.264 AAC|MobileVLCKit 指定兼容路径|未实听|通过|拖动和双击前后跳转通过|iOS 未验证|双语及问句通过|
|AVI MPEG-4 MP3|MobileVLCKit 自动切换|未实听|通过|暂停前后跳转、拖动与恢复播放均通过|iOS 未验证|双语及问句通过|

## 测试证据与复现细节

- Windows 日志见 [windows.log](Evidence/windows.log)。脚本会解开校验后的 Tests/Synthetic.zip，生成 Tests/Generated。每个正常样本 35 秒，480 × 270，60 fps，深蓝底、画面上方带毫秒时间码，音轨是低音量 330 Hz 校验信号。Windows FFmpeg 成功完成四路全程音视频解码、29 秒定位、2 倍速滤镜，拒绝 8 字节截断文件。此结果不能证明 iOS 实际扬声器或蓝牙输出。
- CI 实际使用 GitHub xcode-27-arm64、Xcode 27.2 (27B52)、iOS Simulator SDK 27.2。第一轮 [352eb94](https://github.com/asuanx/SimplePlayer/actions/runs/52551950490) 字体 API 编译失败；第二轮 [7592e7b](https://github.com/asuanx/SimplePlayer/actions/runs/52553001463) SwiftUI 名称冲突。均已修复。
- 第三轮 [34bccf0](https://github.com/asuanx/SimplePlayer/actions/runs/52553867448) iPhone Duo 模拟器，4 个单元测试及 6 个 UI 测试均通过。见 [XCTest 结果](Evidence/52553867448/xcode.log)。人工查看两引擎共八张截图时发现默认描边压住笔画，判定视觉失败。保留 [修复前示例](Evidence/52553867448/mkv-intro.png)。后改用下层描边、上层独立填色。
- 第四轮 [0dafef9](https://github.com/asuanx/SimplePlayer/actions/runs/52555323328) 无签名 iPhone Release 编译、架构和随包资源检查通过，模拟器步骤因 shell 引号截断选机脚本失败。已把选择逻辑独立为 Scripts/simulator.py 并增加测试。
- UI 自动化仅在 Debug 模拟器环境接受白名单合成文件名。前六轮使用两次前进十秒后截图的方法。最终脚本对 MP4、MKV、MOV 和 AVI 全部连续播放，逐条断言双语、空白、问句、空白。另在暂停的 AVI 上拖动、前进十秒和后退十秒，核对实际位置和字幕。单独的交互用例验证字幕关闭和重新启用。MKV 显式要求备用引擎，AVI 用默认探测。截图证明对应时刻可见，单帧不足以推导边界误差或声音。
- 从私库下载指定运行的 simulator-results 后，可执行 python Scripts/evidence.py 运行编号 out/ci 导出原始测试截图与日志摘要。保留期内可在 GitHub 查看运行日志，工作流产物包含日志和导出附件。完整 xcresult 仅在本地 Mac 运行时保存在 out 目录。只应使用合成素材测试运行。脚本不会自动发布或上传。
- 复测原件时，只在本人设备打开影片和本地 462 条 SRT。确认有效数、首条 00:00:22.500，第三条 00:00:29.000，依次测试 +1000、-1000 和 0。不可将本人截图、视频、文件名或对白上传 CI。
- 测量误差时，用另一台 60 fps 或更快设备对准合成影片的时间码与字幕，禁止录入个人内容。记录首次可见、最后消失时画面烧录的时间，与 0、15000、29000、31180 毫秒加偏移逐项相减，分别测试正常速度、0.5×、2×、拖动后和全屏。首帧及拖动期间单独标记，写明机型、系统、帧率、各场景最大绝对误差。30 分钟长测用 python Scripts/stress.py 生成 out/stress/clock-31min.mp4 及同名 SRT。Windows 已生成 2,341,484,928 字节、1,860 秒、62 条字幕，FFmpeg 定位 30:29 后解码 2 秒成功。运行 `pwsh -File Scripts/stress-check.ps1` 在 Windows 完整解码音视频，并把解码后的 111,600 帧真实显示时间戳输给应用的 Swift 解析器与时间轴，分别核对 −1000、0、+1000 毫秒偏移。合计 [334,800 次字幕对照](Evidence/long-playback.log) 均通过。另确认时间戳缺失、起点错误及非数值均会中止。该检查为离线加速解码，仍需在 iPhone 上比较首尾漂移，记录 Instruments 曲线。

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
- [5ecf0e4 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52617306865) 中，8 项单元测试、16 项界面测试、3 项小屏复测、无签名 Release 编译均通过。竖片录屏 53,177,151 字节，超过项目设置的 32 MiB，工作流判失败并丢弃该录屏。见 [测试摘要](Evidence/52617306865/xcode.log) 和 [小屏复测](Evidence/52617306865/display.log)。SE 首页截字已修正，人工查看发现 [辅助大字下横片被字幕遮挡](Evidence/52617306865/compact-wide.png)，原有高度检查未能识别。已增加对黑边区域的实际字幕像素检查、界面测试文字位置断言、带下限的动态字号适配和系统录屏转码。
- [055b1e5 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52653151228) 中，工作流与 9 项截图几何检查通过。[SE 大字双语字幕](Evidence/52653151228/compact-wide.png) 已经完整进入横片下方黑边。见 [测试摘要](Evidence/52653151228/xcode.log) 和 [小屏复测](Evidence/52653151228/display.log)。另取两条 1206 × 2622 的原始 simctl 录屏测量。MP4 读数为 0、15000、29000、31183 毫秒。MKV 为 0、15200、29200、31250 毫秒，两次晚 200 毫秒，未达到 150 毫秒目标。见 [逐帧分析记录](Evidence/52653151228/timing.log)、[第一次消失](Evidence/52653151228/clock-mkv-15000-first.png) 和 [问句首帧](Evidence/52653151228/clock-mkv-29000-first.png)。经核对 VLCKit 的媒体事件缓存逻辑后增加有界校时，后续用同一计时片和检测方法复测。
- [3e1701a 的验证](https://github.com/asuanx/SimplePlayer/actions/runs/52655647813) 中，[13 项单元及集成测试](Evidence/52655647813/xcode.log) 和 [3 项小屏复测](Evidence/52655647813/display.log) 通过。计时片 [复测数据](Evidence/52655647813/timing.log) 显示，MP4 最大观测误差 3 毫秒，MKV 最大观测误差从 200 毫秒降到 33 毫秒，[问句首帧](Evidence/52655647813/clock-mkv-29000-first.png) 为 28.967 秒。17 项 UI 测试中 16 项通过。偏移编辑用例发现光标位于初始零的左边，键入 -1000 会变成 -10000。后改为聚焦时用提示代替默认零，支持中文全角符号及数字。
- [f079d12 的运行](https://github.com/asuanx/SimplePlayer/actions/runs/52658046850) 通过 [13 项核心与集成测试和 16 项界面测试](Evidence/52658046850/xcode.log)、[3 项 SE 小屏检查](Evidence/52658046850/display.log) 和无签名 Release。偏移输入、归零和 [样式滑块操作](Evidence/52658046850/caption-style.png) 通过。唯一失败是 AVI 测试。日志显示点菜单后 XCTest 从第 11.80 秒等待到第 24.42 秒，前进十秒触发时已到测试第 30.64 秒，进度滑块随后读到 0:35，错过第二条字幕。后改为四种格式连续播放，另在 AVI 暂停时检验跳转，避免把操作等待和对白时长绑在一起。
- [63af0c9 的复测](https://github.com/asuanx/SimplePlayer/actions/runs/52660814198) 中，四个片源连续播放用例通过。[AVI 问句](Evidence/52660814198/avi-29.png) 出现在 29.683 秒的截图中。该值是 UI 测试取图时刻，字幕实际出现时间需要另查录屏。另有两项 [界面测试失败](Evidence/52660814198/xcode.log)，编辑用例在导入提示切换期间打开菜单后未定位到输入框，AVI 模拟拖动到 30% 时实际读到 14 秒，超出预估的 10 ± 2 秒。随后复用竖片的字幕面板打开流程，将前后十秒的检查改为比较实际起点与终点，要求两者相差 10 秒，允许整数显示的 1 秒取整误差。独立拖动到时间轴中间，核验真实读数落入 15 至 29 秒的无字幕区间且当前对白消失。[SE 复测](Evidence/52660814198/display.log) 仍通过。
- [2c7349a 的复测](https://github.com/asuanx/SimplePlayer/actions/runs/52663247724) 中，字幕编辑、四格式连续播放、无签名 Release 及 [3 项 SE 检查](Evidence/52663247724/display.log) 通过。[13 项单元及集成测试、18 项界面测试](Evidence/52663247724/xcode.log) 中唯一失败为 AVI 暂停跳转。实测暂停于第 2 秒，点前进十秒，约四秒后进度条又读到第 2 秒，应为第 12 秒。核对 [VLCKit 的缓存读取](https://github.com/videolan/vlckit/blob/3.7.5/Sources/VLCMediaPlayer.m#L781-L791) 和 [libVLC 的事件发送条件](https://github.com/videolan/vlc/blob/3.0.x/lib/media_player.c#L350-L366)，发现会话在暂停三秒后读取了旧时间。已改由兼容引擎在播放时等待新回报，并保留五个定位步骤的原始画面供独立检查。

## 画面与实际录屏

详见 [播放页原图对照](PlaybackReview.md)。f079d12 的 9 组图像检查均通过。iPhone 17 模拟器默认外观与 iPhone SE 第三代深色、辅助大字、增强对比度检查，未发现旧版常驻白色面板。Windows 离线查看页在 Chrome 的 1440 × 1000、1280 × 770 和 390 × 844 视口检查了原图比例、点击放大、Esc 关闭和页内跳转，并实际播放了内嵌的模拟器视频。

下表取自 f079d12 的真实 simctl 录屏。两段分辨率均为 1206 × 2622，MP4 录屏平均 52.47 fps，MKV 录屏平均 55.50 fps。合成片本身为 60 fps。以字幕区域由空变有或由有变空的第一帧为准，读取视频内的时间码，减去该行目标时刻。已人工复核前后帧。读数精度受源视频和录屏采样限制，起始项表示第一个能识别的画面。详见 [逐帧匹配结果](Evidence/52658046850/timing.log)。

|字幕变化|目标（毫秒）|MP4 画面时间与差值|MKV 画面时间与差值|
|---|---:|---|---|
|首条双语可见|0|[0](Evidence/52658046850/clock-mp4-0-first.png) · 0|[0](Evidence/52658046850/clock-mkv-0-first.png) · 0|
|首条消失|15000|[前帧](Evidence/52658046850/clock-mp4-15000-before.png) → [15033](Evidence/52658046850/clock-mp4-15000-first.png) · +33|[前帧](Evidence/52658046850/clock-mkv-15000-before.png) → [15017](Evidence/52658046850/clock-mkv-15000-first.png) · +17|
|问句出现|29000|[前帧](Evidence/52658046850/clock-mp4-29000-before.png) → [29017](Evidence/52658046850/clock-mp4-29000-first.png) · +17|[前帧](Evidence/52658046850/clock-mkv-29000-before.png) → [29000](Evidence/52658046850/clock-mkv-29000-first.png) · 0|
|问句消失|31180|[前帧](Evidence/52658046850/clock-mp4-31180-before.png) → [31183](Evidence/52658046850/clock-mp4-31180-first.png) · +3|[前帧](Evidence/52658046850/clock-mkv-31180-before.png) → [31167](Evidence/52658046850/clock-mkv-31180-first.png) · −13|

另用 ffprobe 读取两段原始录屏每个解码帧的 pts_time 和 best_effort_timestamp_time。[帧时间复查](Evidence/52658046850/capture-time.log) 记录了部分回退或重复的容器时间戳。检查到 MP4 第 39 帧还在应用启动阶段，MKV 第 144 帧附近三个画面均显示 1.133 秒。八个测点各自前后两帧内的时间戳均按顺序递增。报告使用画面内烧录的影片时间，不能把录屏起点或平均帧率直接换算为字幕时刻。

正常速度下本次最大观测绝对偏差分别为 33 毫秒和 17 毫秒，均小于 150 毫秒。该结果仅适用于以上合成片、模拟器、速率和时刻。音轨实听、长时间实际漂移、真机压力与原件验证仍须按上表执行。
