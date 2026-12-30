# 架构与依赖

- iPhone iOS 17+，SwiftUI、Observation、SwiftData。XcodeGen 2.49.1 生成共享 Scheme，xcode-27 ARM 镜像选 Xcode 27.2 / iOS 27.2（清单中 27.3 路径标 RC，先锁稳定条目，已在云端核验 27B52）。Swift 5 模式便于 Objective-C 框架互操作。
- 会话状态 idle → loading → ready/playing/paused → ended 或 failed。以视频代次、字幕请求代次、任务取消隔离异步工作。AVURLAsset 实际探测，AVPlayerItem 运行失败仅格式可恢复时转 MobileVLCKit 一次，携带目标播放状态、毫秒位置、速率与偏移。授权、DRM、损坏不转。AVPlayerItem 进入 readyToPlay 后再次抑制内嵌字幕轨；原生定位被中途打断时立即解除 seeking 锁；中断后经系统控件恢复播放时自动重新激活音频会话。备用引擎在播完后重播或反向定位时先重置就绪标志并排队定位，避免打开期间丢失时间跳转。会话支持定时停止（按分钟倒计时或播完当前视频）与系统亮度同步，离开撤销观察、停止并释放作用域。后台隐私遮罩复用单一窗口并在解锁后恢复主窗口焦点。音频会话的同步激活和释放交给串行后台队列，恢复播放时检查请求代次与取消状态。
- 字幕解码按 BOM、严格 UTF-8、UTF-16、GB18030 和 Big5 候选；手动「重新选择编码」枚举所有可无错解析的候选并始终展示选择页。纯文本解析处理带空白的 SRT 序号行、仅含空白的 WebVTT NOTE 分隔行、常见 HTML 实体与 VTT 行内时间标签、ASS 样式覆盖取消（如 \b0）及 *Default 样式名；按起始排序、前缀最大结束索引，二分后反查重叠。双语自动识别按「含汉字且无日文假名/韩文音节」区分中文块，兼容中文句内夹杂英文词、中日/中韩双语以及连续块状多行双语。查询时刻为媒体毫秒减偏移，左闭右开；首条跳转在负偏移时跳过已落入 0 毫秒之前的条目。媒体采样与边界重算，暂停或跳转不累加墙钟。[VLCKit 3.7.5 的 time 属性](https://github.com/videolan/vlckit/blob/3.7.5/Sources/VLCMediaPlayer.m#L788-L791) 返回最近一次媒体事件的缓存值。备用引擎在两次回报之间使用 [Core Media 单调时钟](https://developer.apple.com/documentation/coremedia/cmclockgethosttimeclock()) 和引擎实际速率从该锚点估算进度，最多估算 300 毫秒，每次新媒体时间立即重新定位。启动零值、暂停、跳转未完成、改变速度及停止时不延推。定位完成仍以解码器上报值为准。UI 只接收可见对白。系统中文字体优先，Core Text 校验并回退 NotoSansCJKsc-Regular。
- 本地 URL 用安全作用域和最小书签，权限随访问释放。协调读取仅取视频头或分块复制；本地副本保存在 Application Support/Media，排除备份，并支持安全校验目录后删除副本及同步清理副本历史记录。文件标识区分目录，仅在「重新选择文件」时沿用失效记录。SwiftData 本地保存视频引用、时长、进度、日期、完播、字幕关联、手动关闭、偏移和编码；UserDefaults 保存偏好和显式授权文件夹。无 CloudKit、业务联网及分析。
- 依赖来源、版本和 SHA-256 见 Dependencies.lock.json。优先系统框架。VideoLAN 3.7.5 官方发布为 tar.xz 内的动态 XCFramework，SPM 远程 binaryTarget 要求 zip，直接校验解包，避免引入第三方重打包。已查真机 arm64、模拟器 arm64/x86_64，最低 iOS 9。Noto CJK Sans2.004 的 SC OTF 随包带 OFL 与版权。XcodeGen 仅构建使用。
- MobileVLCKit 随包保留 COPYING 和版权。分发前对照 LGPL 2.1、所含编解码器及各组件许可，向接收者一并提供准确对应的库源码、补丁、构建脚本和必要的可重链接对象或本应用完整源码、工程、替换动态库及自行签名说明，允许为调试修改库而逆向工程。仅指向上游首页不足以履约。保留用户替换库的权利，检查签名、平台条款和专利适用性，未核清前不分发。字体原样附许可，不单卖，修改遵守保留名称条款。

## 暂停定位

[libVLC 3 的时间事件](https://github.com/videolan/vlc/blob/3.0.x/lib/media_player.c#L350-L366) 只在播放状态发送。会话在暂停时仍把新位置送入解码器，立即刷新字幕、进度和已开启的本地历史。此时显示的是用户请求的时间，旧事件不能用来确认本次跳转。连续操作只保留最后一个请求。解码器明确报告暂停状态下不支持定位时，立即恢复原读数。

开始播放后，SeekConfirmation 使用单调时钟计时。收到不同于旧样本、距离目标不超过 500 毫秒的新时间后，恢复解码器读数。若连续播放三秒仍未收到匹配值，也以实际媒体时间为准，解除等待。再次暂停会重置该计时。播放结束、换片和关闭会清除等待状态。原生路径沿用 AVPlayer 精确定位回调。这里的窗口用于判断异步跳转是否有回报，正常播放时的字幕同步误差另用录屏测量。

## 显示与布局

兼容引擎在渲染视图挂入窗口且尺寸有效后才启动。首次播放和重播都检查视频输出、画面尺寸与 VLCKit 的 displayedPictures。统计不可用时用媒体时间推进兜底。两条解码路径在等待首帧或处于加载状态期间均暂不发布当前字幕，暂停可撤销尚未启动的请求。应用入口通过 UIApplicationDelegateAdaptor 与 UIWindowScene.requestGeometryUpdate 管理横竖屏切换：横屏视频进入全屏或用户主动选择横屏观看时请求横屏并放行左右横屏，退出全屏或返回首页时恢复竖屏后解除限制。播放页使用局部 colorScheme、深色导航栏工具条和播放器控制器 overrideUserInterfaceStyle，不向根窗口传播 preferredColorScheme，防止返回浅色首页时闪黑。

NativeSurface 在创建时向 AVPlayerViewController.contentOverlayView 添加不可交互的 CaptionOverlay。KVO 订阅公开的 videoBounds，随 representable 销毁解除。CompatibleSurface 使用解码器的 videoSize、画面尺寸和填充状态驱动同一个排版器。两者在尺寸变化时重新布局，字幕文本和样式不变时不再逐帧排版。CaptionLayout 是与 UIKit 无关的几何计算，Windows 和 XCTest 使用相同代码和输入矩阵。字幕通过 UILabel 的真实换行高度在可用空间内二分查找，精度为半点。按字幕、宽度、可用高度和字号环境更新，正常大小不触发反复探测。

播放页不维护另一份播放时钟。兼容路径的播放控制独立于主引擎，播放进度视图单独读取 position。播放调节用系统弹层打开，时间变化只驱动读数更新。定期存档写入重选恢复快照和启用中的本机历史，不用进度替换菜单正在读取的文件元数据。字幕导入成功时 Session 更新事件标识，短暂提示随事件切换自动取消，长期详情留在同步页面。模拟器合成文件白名单只在 Debug 模拟器条件下编译，正式工程不嵌入测试片。界面自动化使用启动时清空的专用偏好域和内存历史库，覆盖空态、设置与播放器，以免已有记录出现在测试图里。无签名真机编译额外检查可执行文件没有这些测试开关。

## 依赖维护与替换

本次 GitHub 托管镜像记录为 xcode-27-arm64 20261216.0451.1，Xcode 27.2 构建 27B52。GitHub 托管标签会更新，不能指定某次镜像快照。CI 显式选择 Xcode 路径并输出版本。若被下架，先在私有分支验证后再改工作流。SwiftData 以 Watch 的唯一 UUID 保存 Codable 记录，EncodingChoice 另按字幕文件键保存手选字符集。生产配置固定关闭 CloudKit，默认数据库和设置不变。连续播放集成测试单独创建临时数据库和偏好域，结束时只清理测试自己创建的文件。原地文件以标准化完整路径匹配，移动后从旧记录重选可沿用 UUID 和进度；跨提供方移动后单独打开可能成为新记录。已复制媒体在 Application Support/Media，排除备份。用户清空记录后可从本机副本列表重开。

- [VideoLAN 发布目录](https://download.videolan.org/pub/cocoapods/prod/) 中的 3.7.5 文件名含 a213fd11 与 6de05adc。核对 [VLCKit 仓库](https://code.videolan.org/videolan/VLCKit) 和其实际 libvlc 子模块、补丁、contrib、构建配置及各组件证书，不能只靠短提交号猜测完整源码。私测分发前准备准确对应的源码包和构建记录。本项目未对库做源代码修改。
- 替换时先运行 bash Scripts/generate.sh，再用兼容的自建动态 XCFramework 替换 Vendor/MobileVLCKit-binary/MobileVLCKit.xcframework，保持模块名、切片和接口一致。直接在生成的工程里重新链接、用接收者自己的证书与描述文件签名。重复生成会重新解压锁定的上游版本，长期替换需改依赖锁及来源。请同时保留各自版权和许可。
- [Noto SC](https://github.com/notofonts/noto-cjk/tree/Sans2.004) 未改名或子集化。随包附 Notices、OFL、LGPL。[XcodeGen](https://github.com/yonaskolb/XcodeGen/releases/tag/2.49.1) 仅用于工程生成，MIT 文本在 docs/XcodeGen-LICENSE.txt。GitHub Actions 以完整提交号固定 checkout 和 upload-artifact。无 CocoaPods 安装或额外 SPM 解析。
