# 屏幕与交互

## 首页和文件

- 「播放器」用 NavigationStack 和系统 toolbar，右侧「打开视频」菜单和「设置」。空态 ContentUnavailableView 说明本地选择，主按钮「选择视频」。「打开视频」还能查看主动复制的本机副本，清空历史后依然可打开。
- List 将「继续播放」和「最近播放」分组，按日期降序，每个视频只出现一次。默认无缩略图。展示文件名、当前时间和总时长或已看完标记、相对时间。大字时日期移到下一行。左划移除。恢复失败保留旧记录并提示「重新选择文件」。
- 系统文档选择器分别请求视频、字幕、文件夹。「显示所有文件」处理类型缺失，选择后仍验内容。取消不改当前状态。复制需主动选择并提示占用，授权目录可撤销。

## 播放页

观看时用黑色背景连接画面和留白，进入播放页时切换到深色外观。保留系统返回、标题和两个操作菜单。标题省略文件扩展名，记录页保留原名。屏幕下方不常驻文件资料、手势教程和亮度滑块。

- 主引擎用 AVPlayerViewController 的播放、暂停、定位和全屏交互。单击显示系统控制，原生全屏返回后仍可调节字幕。内容覆盖层关闭触摸，不拦截 AVKit 的点按、缩放、音量及边缘返回。字幕选择为导航栏「字幕」→「选择字幕」或「更换字幕」。同级提供显示所有文件、关闭或启用、重新选择编码、跳到首条和同步及样式。
- 「更多」提供「播放调节」、速度、音轨、适应与填充、换片。系统 sheet 中提供前后十秒、亮度和真实设备的 MPVolumeView，模拟器无系统音量滑块时不画空轨。增强手势打开时，双击左右时间可分别跳转十秒，左侧竖滑调整亮度。系统没有公开的手势写音量接口，保留音量键和系统横向滑块。离开后恢复亮度。
- 备用解码器无法挂 AVKit。用系统 Button、Slider 和 SF Symbols 组合必要操作，播放时点按显示或收起，闲置四秒自动收起。播放键在支持系统玻璃按钮的版本使用系统样式。底部只为文字对比加淡入黑色的遮光，保留系统滑块形状。暂停、拖动、VoiceOver 和切换控制启用时保留操作。全屏隐藏系统导航，单击可找回退出键。左右双击和左侧亮度竖滑直接绑定画面，不在原生播放器上添加手势层。
- 交互参考 [VLC for iOS 的控件计时和独立调节](https://github.com/videolan/vlc-ios/blob/7ba260e21c44e7c66cc5e5a9d428f5b2a1c7217a/Sources/Playback/Player/VideoPlayer-iOS/VideoPlayerViewController.swift) 和 [Swiftfin 的播放按钮与进度布局](https://github.com/jellyfin/Swiftfin/blob/72e40d77edae0883d73644e1b44e57bb30d40e4f/Swiftfin/Views/VideoPlayer/PlaybackControls/PlaybackControls.swift)。仅借鉴信息层级与操作出现时机。没有引入这两个应用的代码、图标、品牌或界面资产。

## 字幕

- 导入后短暂显示文件名、有效数、首条时间和开启状态。菜单用实心字幕符号表示开启。无当前对白时可从菜单或「同步和样式」跳到首条。该页长期保留开关状态、首条预览、跳过条目、有限效果提示和编码。编码 sheet 列出真实候选预览，取消不替换旧字幕。
- 外挂字幕是两条播放路径都需要的独立排版功能。AVKit 通过公开的 [videoBounds](https://developer.apple.com/documentation/avkit/avplayerviewcontroller/videobounds) 获取实际画面，通过 [contentOverlayView](https://developer.apple.com/documentation/avkit/avplayerviewcontroller/contentoverlayview) 显示。备用解码器用视频尺寸和填充状态算出可见矩形。横片竖看时，在底部黑边容纳得下整组字幕的情况下，整组放在画面下方。横屏或剩余空间不足时置于画面内，避开安全区和进度条。手动设置垂直位置可覆盖默认位置。
- 默认白字、细黑边、透明背景。双语中有一行中文时，非中文行按主字号的 84% 排版，保留用户行序。描边单独绘制，保护中文字芯。同步用 100 ms Stepper、带符号输入和归零。样式 Form 用真实首条预览，未加载时用明确标识的排版示例。

## 设置和辅助功能

设置用 Form，分播放、字幕、隐私、关于。原生 Picker、Toggle、ColorPicker、Stepper、Slider，恢复及清空需 confirmationDialog，错误用 alert 提供重试或重选。锁屏仅显示锁和「解锁」，独立隐私窗口覆盖系统全屏与弹层。

系统字体、语义色、SF Symbols，图标有中文辅助标签，交互目标至少 44 pt。支持两向横屏、竖屏、安全区与滚动。提高对比度时增加字幕背景不透明度，减少动态效果时关闭自定淡出。系统返回和全屏由平台控制。
