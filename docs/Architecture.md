# 架构与依赖

- iPhone iOS 17+，SwiftUI、Observation、SwiftData。XcodeGen 2.49.1 生成共享 Scheme，xcode-27 ARM 镜像选 Xcode 27.2 / iOS 27.2（清单中 27.3 路径标 RC，先锁稳定条目，已在云端核验 27B52）。Swift 5 模式便于 Objective-C 框架互操作。
- 会话状态 idle → loading → ready/playing/paused → ended 或 failed。以视频代次、字幕请求代次、任务取消隔离异步工作。AVURLAsset 实际探测，AVPlayerItem 运行失败仅格式可恢复时转 MobileVLCKit 一次，携带目标播放状态、毫秒位置、速率与偏移。授权、DRM、损坏不转。AVPlayerItem 进入 readyToPlay 后再次抑制内嵌字幕轨；原生引擎额外监听 `player.rate` 与 `timeControlStatus` KVO，且大字幕文件超过 1,200 边界点时降级由播放轮询驱动，避免压垮 `AVPlayer`。会话定时器按状态动态调频：播放 30 Hz、加载 10 Hz、暂停降频至 4 Hz、结束/失败停表省电。中断后经系统控件恢复播放时自动重新激活音频会话。会话统一管理长按临时倍速（`beginSpeedBoost` / `endSpeedBoost`，在暂停、中断、播完、改速、切引擎和关闭时自动复位）、单曲循环（定时停止「播完当前」优先）、内嵌章节读取（`AVURLAsset.loadChapterMetadataGroups` / `VLCMediaPlayer.chapterDescriptions(ofTitle:)`）、兼容路径音频延迟（`currentAudioPlaybackDelay`）、定时停止、后台亮度暂存与恢复，以及隐私安全的 `RemoteControl`（`MPRemoteCommandCenter` + 通用标题 `"播放器"`，禁用 `AVPlayerViewController.updatesNowPlayingInfoCenter`，绝不向锁屏暴露真实文件名）。加载期修改字幕或刷新过期书签可独立落盘元数据而不覆盖旧进度。后台隐私遮罩复用单一窗口并在解锁后仅恢复正常层主窗口焦点。音频会话的同步激活和释放交给串行后台队列，恢复播放时检查请求代次与取消状态。
- 字幕解码按 BOM、严格 UTF-8、UTF-16、GB18030 和 Big5 候选；手动「重新选择编码」枚举所有可无错解析的候选并始终展示选择页。纯文本解析处理带空白的 SRT 序号行、仅含空白的 WebVTT NOTE 分隔行、常见 HTML 实体与 VTT 行内时间标签、ASS 样式覆盖取消（如 \b0）及 *Default 样式名；按起始排序、前缀最大结束索引，二分后反查重叠，并提供 `previousCue` / `nextCue` 上下句字幕定位。双语自动识别按「含汉字且无日文假名/韩文音节」区分中文块，兼容中文句内夹杂英文词、中日/中韩双语以及连续块状多行双语。查询时刻为媒体毫秒减偏移，左闭右开；首条跳转在负偏移时跳过已落入 0 毫秒之前的条目。媒体采样与边界重算，暂停或跳转不累加墙钟。[VLCKit 3.7.5 的 time 属性](https://github.com/videolan/vlckit/blob/3.7.5/Sources/VLCMediaPlayer.m#L788-L791) 返回最近一次媒体事件的缓存值。备用引擎在两次回报之间使用 [Core Media 单调时钟](https://developer.apple.com/documentation/coremedia/cmclockgethosttimeclock()) 和引擎实际速率（支持至 4× 以覆盖长按倍速）从该锚点估算进度，最多估算 300 毫秒，每次新媒体时间立即重新定位。启动零值、暂停、跳转未完成、改变速度及停止时不延推；暂停态修改倍速仅暂存目标值待恢复播放时生效。定位完成仍以解码器上报值为准。UI 只接收可见对白。系统中文字体优先，Core Text 校验并回退 NotoSansCJKsc-Regular。
- 本地 URL 用安全作用域和最小书签，解析发现书签过期（stale）时在安全作用域内自动刷新并回写持久化，权限随访问释放。协调读取仅取视频头或分块复制；本地副本保存在 Application Support/Media，排除备份，并支持安全校验目录后删除副本及同步清理副本历史记录。文件标识区分目录，仅在「重新选择文件」时沿用失效记录。SwiftData 本地保存视频引用、时长、进度、日期、完播、字幕关联、手动关闭、偏移和编码；UserDefaults 保存偏好（含快进步长、长按倍速、剩余时间开关）和显式授权文件夹。无 CloudKit、业务联网及分析。
- 依赖来源、版本和 SHA-256 见 Dependencies.lock.json。优先系统框架。VideoLAN 3.7.5 官方发布为 tar.xz 内的动态 XCFramework，SPM 远程 binaryTarget 要求 zip，直接校验解包，避免引入第三方重打包。已查真机 arm64、模拟器 arm64/x86_64，最低 iOS 9。Noto CJK Sans2.004 的 SC OTF 随包带 OFL 与版权。XcodeGen 仅构建使用。
- MobileVLCKit 随包保留 COPYING 和版权。分发前对照 LGPL 2.1、所含编解码器及各组件许可，向接收者一并提供准确对应的库源码、补丁、构建脚本和必要的可重链接对象或本应用完整源码、工程、替换动态库及自行签名说明，允许为调试修改库而逆向工程。仅指向上游首页不足以履约。保留用户替换库的权利，检查签名、平台条款和专利适用性，未核清前不分发。字体原样附许可，不单卖，修改遵守保留名称条款。

## 播放会话与控制权

进入后台时先禁止播放，暂停引擎、停表并撤销本会话注册的线控，恢复注册前的启用状态与跳转步长。每次激活都有独立标识，切片后排队的旧命令失效。前台且解锁后才处理待打开文件，普通返回保持暂停。音频恢复请求另有标识，防止异步激活期间的暂停采样覆盖用户的播放请求。

单句循环按当前同时显示的字幕取最早起点和最晚终点，加入偏移并裁到媒体范围。回跳成功且落点合理才允许下一轮回跳。片尾依次检查暂停或中断、播完停止、单句循环和全片循环。重复片尾事件不能重启已结束的会话。上一句和下一句按不同起点二分查找，同一时刻出现的多条字幕算一组。

文件授权在读取时检查书签是否过期，在可访问期间刷新并返回新引用。刷新目录授权与是否找到同名字幕分开处理。Windows 合成测试替代系统文件提供方，实际权限生命周期仍需设备验证。

## 暂停定位

[libVLC 3 的时间事件](https://github.com/videolan/vlc/blob/3.0.x/lib/media_player.c#L350-L366) 只在播放状态发送。会话在暂停时仍把新位置送入解码器，立即刷新字幕、进度和已开启的本地历史。此时显示的是用户请求的时间，旧事件不能用来确认本次跳转。连续操作只保留最后一个请求。解码器明确报告暂停状态下不支持定位时，立即恢复原读数。

开始播放后，SeekConfirmation 使用单调时钟计时。收到不同于旧样本、距离目标不超过 500 毫秒的新时间后，恢复解码器读数。若连续播放三秒仍未收到匹配值，也以实际媒体时间为准，解除等待。再次暂停会重置该计时。播放结束、换片和关闭会清除等待状态。原生路径沿用 AVPlayer 精确定位回调。这里的窗口用于判断异步跳转是否有回报，正常播放时的字幕同步误差另用录屏测量。

## 显示与布局

兼容引擎在渲染视图挂入窗口且尺寸有效后才启动。首次播放和重播都检查视频输出、画面尺寸与 VLCKit 的 displayedPictures。统计不可用时用媒体时间推进兜底。两条解码路径在等待首帧或处于加载状态期间均暂不发布当前字幕，暂停可撤销尚未启动的请求。应用入口通过 UIApplicationDelegateAdaptor 与 UIWindowScene.requestGeometryUpdate 管理方向：首页与设置页固定 `.portrait`，进入播放页放行 `.allButUpsideDown`；横屏视频进全屏按设备物理方向请求 `.landscapeLeft`/`.landscapeRight` 并放行 `.landscape`，退出全屏先切回 `.portrait` 并在设备回正后再恢复自由旋转防止弹回，离开播放页立即锁定 `.portrait` 并含 160 ms 过渡重试兜底。播放页使用局部 colorScheme、深色导航栏工具条和播放器控制器 overrideUserInterfaceStyle，不向根窗口传播 preferredColorScheme，防止返回浅色首页时闪黑。横屏下播放调节、字幕同步与样式、编码选择和章节列表统一通过 `SideDrawer` 以 `.overlay(alignment: .trailing)` 覆盖在保持完整尺寸的同一 `Player.stage` 之上，不挤压画面，也不因打开抽屉隐藏原生导航栏、状态栏或切换 `CompatibleSurface` 的容器安全区忽略策略（`immersive ? .all : []` 仅随沉浸态变化），且 `stage` 独立忽略键盘安全区而抽屉响应键盘；使用可见的收起按钮、把手与内联顶栏 `DrawerHeader`（不嵌套 `NavigationStack`，避免破坏外层首页导航栈），VoiceOver 开启时隐藏底层 `stage` 并推送屏幕变更通知。竖屏使用系统 sheet。两种布局共享面板选择和字幕导航路径，编码选择优先展示。

NativeSurface 在创建时向 AVPlayerViewController.contentOverlayView 添加不可交互的 CaptionOverlay，维持稳定的 66/70 pt 底部预留并完整保留 AVKit 系统手势。KVO 订阅公开的 videoBounds，随 representable 销毁解除。CompatibleSurface 使用解码器的 videoSize、画面尺寸和填充状态驱动同一个排版器，并将 `CaptionOverlay.controls` 固定为 0，彻底解除控制条显隐与字幕排版及安全区预留的耦合。两者在尺寸变化时重新布局，字幕文本和样式不变时不再逐帧排版。CaptionLayout 是与 UIKit 无关的几何计算，Windows 和 XCTest 使用相同代码和输入矩阵。字幕通过 UILabel 的真实换行高度在可用空间内二分查找，精度为半点。按字幕、宽度、可用高度和字号环境更新，正常大小不触发反复探测。

播放页不维护另一份播放时钟。兼容路径的播放控制独立于主引擎，`CompatibleSurface` 移除 `UITapGestureRecognizer(numberOfTapsRequired: 2)`，直接由 `UIControl` 触控事件驱动可移植短窗状态机 `CompatibleTapMachine`（首击抬手至第二击按下上限 150 ms、距离 45 pt、单次触控漂移 18 pt / 时长 300 ms 上限）：关闭增强手势、锁屏、抽屉打开或同侧连跳时抬手立即响应；开启增强手势时第二击按下立即冻结待提交单击、抬手确认双击，双击不切换控件显隐，也不临时禁用按钮。首次按下给可见控件的自动收起计时续期。单击提交前核对引擎和操作计数，防止延迟任务覆盖新操作。超过窗口的下一次画面按下会先提交仍在等待的上一击，长按/滑动/捏合/多指/离开页面即时取消挂起状态；控件显隐采用显式 120 ms 短动画（减少动态效果时关闭）。`CompatibleEngine` 将字幕轨检查、画面尺寸复核与片长读取降频缓存至 1 Hz（旋转/填充与就绪前即时刷新），避免 30 Hz 主线程高频锁入 libVLC；`Session.source` 标记 `@ObservationIgnored`、`changeBrightness` 增加变化阈值过滤、兼容路径横滑预览按整秒节流、亮度 HUD 独立子视图观察，消除播放与手势期间的无效整页重绘。播放进度视图单独读取按整秒或定位事件更新的 `displayPosition`（底层毫秒时钟 `position` 以 `@ObservationIgnored` 保持 30 Hz 供字幕与复读使用，避免高频触发 SwiftUI 整页重绘）。播放调节面板将时间观察限制在读数视图内，字幕面板的上下句状态与章节高亮通过变化时才更新的缓存属性驱动。定期存档写入重选恢复快照和启用中的本机历史，不用进度替换菜单正在读取的文件元数据。字幕导入成功时 Session 更新事件标识，短暂提示随事件切换自动取消，长期详情留在同步页面。模拟器合成文件白名单只在 Debug 模拟器条件下编译，正式工程不嵌入测试片。界面自动化使用启动时清空的专用偏好域和内存历史库，覆盖空态、设置与播放器，以免已有记录出现在测试图里。无签名真机编译额外检查可执行文件没有这些测试开关。

## 依赖维护与替换

本次 GitHub 托管镜像记录为 xcode-27-arm64 20261216.0451.1，Xcode 27.2 构建 27B52。GitHub 托管标签会更新，不能指定某次镜像快照。CI 显式选择 Xcode 路径并输出版本。若被下架，先在私有分支验证后再改工作流。SwiftData 以 Watch 的唯一 UUID 保存 Codable 记录，EncodingChoice 另按字幕文件键保存手选字符集。生产配置固定关闭 CloudKit，默认数据库和设置不变。连续播放集成测试单独创建临时数据库和偏好域，结束时只清理测试自己创建的文件。原地文件以标准化完整路径匹配，移动后从旧记录重选可沿用 UUID 和进度；跨提供方移动后单独打开可能成为新记录。已复制媒体在 Application Support/Media，排除备份。用户清空记录后可从本机副本列表重开。

- [VideoLAN 发布目录](https://download.videolan.org/pub/cocoapods/prod/) 中的 3.7.5 文件名含 a213fd11 与 6de05adc。核对 [VLCKit 仓库](https://code.videolan.org/videolan/VLCKit) 和其实际 libvlc 子模块、补丁、contrib、构建配置及各组件证书，不能只靠短提交号猜测完整源码。私测分发前准备准确对应的源码包和构建记录。本项目未对库做源代码修改。
- 替换时先运行 bash Scripts/generate.sh，再用兼容的自建动态 XCFramework 替换 Vendor/MobileVLCKit-binary/MobileVLCKit.xcframework，保持模块名、切片和接口一致。直接在生成的工程里重新链接、用接收者自己的证书与描述文件签名。重复生成会重新解压锁定的上游版本，长期替换需改依赖锁及来源。请同时保留各自版权和许可。
- [Noto SC](https://github.com/notofonts/noto-cjk/tree/Sans2.004) 未改名或子集化。随包附 Notices、OFL、LGPL。[XcodeGen](https://github.com/yonaskolb/XcodeGen/releases/tag/2.49.1) 仅用于工程生成，MIT 文本在 docs/XcodeGen-LICENSE.txt。GitHub Actions 以完整提交号固定 checkout 和 upload-artifact。无 CocoaPods 安装或额外 SPM 解析。
