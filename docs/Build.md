# 编译与安装

Windows 11 安装 Git、PowerShell 7、Python 3、FFmpeg 和 Swift for Windows（VS 2022 C++ 工具及 Windows SDK）。根目录运行 pwsh -File Scripts/check.ps1。该命令编译可移植逻辑和文件处理代码，使用 Tests/Windows 中的合成文件及授权替身，检查全部 Swift 的语法、资源和脚本。它不验证 Apple 框架类型或真实文件权限。iOS 需 Mac，使用 xcode-27 镜像的 Xcode 27.2，运行 bash Scripts/generate.sh，再运行 bash Scripts/test.sh。首次下载需访问 GitHub 与 VideoLAN。Bundle ID 在 project.yml 或 BUNDLE_ID 环境变量修改。无 Expo 入口。还可运行 bash Scripts/device-build.sh 验证 arm64 无签名 Release，包括框架嵌入、中文字库和测试样本隔离。此命令不导出 IPA。

## 私有云编译

先核对 GitHub 账户私有仓库 Actions 余量和预算，macOS 分钟与产物存储可能收费，镜像会滚动更新。获授权后将源码推到自己的私有库，禁用公开访问。推送或手动启动模拟器任务，无签名凭据。查看 xcodebuild 输出、测试报告和实际 Xcode 版本。手动签名任务只允许可信默认分支，使用带审核的 ios-signing 环境。不要将 Apple 密码、验证码或签名文件放入代码、聊天或日志。

[GitHub 标准运行器表](https://docs.github.com/en/actions/reference/runners/github-hosted-runners#standard-github-hosted-runners-for-public-repositories) 将 xcode-27 列为标准 macOS。公开仓库在该标签下的计算免费且无每月累计时长上限。[单个托管任务仍限制六小时](https://docs.github.com/en/actions/reference/limits)，大型运行器和额外存储有[独立计费规则](https://docs.github.com/en/billing/concepts/product-billing/github-actions)。公开会使[提交历史、构建记录及日志对外可见](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/managing-repository-settings/setting-repository-visibility)，无法收回已复制的内容。经仓库所有者明确同意切换为公开仓库后，无签名的模拟器和无签名 IPA 工作流允许在公开仓库运行；带签名凭据的 Ad Hoc 工作流仍限定私有仓库。

### 小屏和辅助功能

手动触发 iOS simulator 时可选 display_checks。工作流在 `ui-tests (ui-interactions)` 分片结束后直接复用其 `.build/DerivedData`，创建额外的临时 iPhone 模拟器，优先选择运行时支持的紧凑机型，开启深色、辅助功能大字和增强对比度。用 test-without-building 重新运行首页和设置、原生横片与竖片三组用例，验证字幕和操作状态后提取截图。脚本退出时只清理它创建的临时设备。会额外使用 macOS 计算时间。手边有 Mac 时，先运行 bash Scripts/test.sh，再运行 bash Scripts/display-check.sh。下载 `simulator-results-ui-interactions` 后查看 layouts 目录和 display.log，确认文字清晰、按钮和字幕完整、无重叠。该检查不能替代真机 VoiceOver、音量和中断测试。

另一个独立选项 record_ui 只在手动触发时开启。Scripts/capture.py 在 GitHub 托管模拟器上按当前 `TEST_SCOPE` 监听所属分片的合成用例起止信号，用 simctl 录制竖片播放、字幕菜单、同步页面和播放调节的操作（`ui-interactions` 分片），以及 MP4 和 MKV 计时片的连续播放（`ui-media` 分片）。不录系统文件选择器。只有通过用例的录屏能进入产物。超过单项上限时用系统 AVFoundation 缩小录屏，核对时长后保存。竖片录屏上限 32 MiB，两段计时片各 12 MiB。普通推送不录制。Windows 下载对应分片产物后可直接打开 portrait-session.mp4、clock-mp4.mp4 和 clock-mkv.mp4。上传失败时等 15 秒再试一次，重试产物名为 `simulator-results-<shard>-retry`，不重新编译。

手动复测时可以勾选 concise_report，全部测试和断言照常执行，只上传计时片的首条与问句帧、AVI 暂停定位五步原图、字幕样式页、故障附件、小屏检查与日志。此选项不影响 record_ui。完整截图检查和离线查看页需要使用未精简的截图集。原始 xcresult 中的附件保持不变。

### 在 Windows 查看画面与计时

先下载手动运行的产物到 out/ci。用其中的实际运行编号替换下面的「运行编号」。若直接查看仓库中的留档截图，不必下载产物或重新导出。几何检查仅分析生成的测试图。计时检查和定位检查还需可选的 Python 包 numpy 和 opencv-python，不会在 App 中引入任何依赖。只使用本项目 CI 的合成计时片录屏与截图。

~~~powershell
pwsh -File Scripts/check.ps1
python -X utf8 Scripts/evidence.py 运行编号 out/ci
python -X utf8 Scripts/screen_check.py docs/Evidence/运行编号
python -X utf8 Scripts/timing_check.py out/ci --proof out/frames
python -X utf8 Scripts/review.py 运行编号 --movie out/ci/portrait-session.mp4
~~~

最后一步生成 out/SimplePlayer-review.html。可直接用 Windows 浏览器离线打开，原始截图与录屏内嵌在一个文件中，无需本地服务器。已有完整截图但没有录屏时，可以去掉 --movie 参数和路径，只生成图片对照。查看完整页面需要同一轮有 display_checks 的产物。

Scripts/timing_check.py 从蓝色测试片定位画面，用字幕区域的亮色字形识别双语、空白、问句的切换。再将画面上烧录的秒数和毫秒部分，与 Tests/Synthetic.zip 内 2,100 个原始视频帧逐一匹配。目标时间为 0、15000、29000、31180 毫秒。读数不确定、缺少转换、关键帧间隔过大或误差超出 150 毫秒时会报错。--proof 保存转换前一帧和转换后的首帧，便于逐张人工复核。结果受模拟器和录屏采样影响，录屏帧率以文件实测为准。

### 独立核对暂停跳转

含五张 AVI 定位截图的运行，在 Windows 上执行以下命令。完整报告和精简报告都能用。先执行 check.ps1 解包并验证源片。将「运行编号」替换为验收记录中的对应编号。

~~~powershell
python -X utf8 Scripts/check_captures.py docs/Evidence/运行编号
~~~

该命令只读取截图像素。先确认四种格式的首条与问句截图落在对应时段，再依次读取 AVI 暂停、前进、后退、拖动、继续播放时的烧录时间。十秒跳转的差值允许一秒偏差，与界面读秒检查一致。另核对回到起点、拖到无对白区间及继续推进。任一原图缺失、时间码不明确、画面未跳转或字幕状态错误都会终止。静态截图不能测量连续播放的字幕边界延迟，后者需要前节的录屏分析。

### 可选的本地长片检查

在 Windows 根目录运行以下两条命令。生成素材需要 3 GB 以上剩余空间。只处理项目生成的合成片，不访问本人的视频。

~~~powershell
python -X utf8 Scripts/stress.py
pwsh -File Scripts/stress-check.ps1
~~~

第二步完整解码两条音视频流。ffprobe 将解码帧的时间戳逐个传给 Swift 命令行测试程序，用与应用相同的字幕解码、解析和查找实现对照 31 分钟的预期对白。长片留在已忽略的 out/stress，可以拷贝到本人手机，配套检查真实播放、反复定位和内存。素材不进云端构建或源码包。

## Ad Hoc 私测

需要有效 Apple Developer Program，设备连接 Windows 的 Apple 设备应用，点序列号查看并复制 UDID，向开发者门户登记。创建与 Bundle ID 匹配的显式 App ID、Apple Distribution 证书及含私钥的密码保护 p12，创建 Ad Hoc 描述文件勾选证书和设备。签名环境 Secrets 设 P12_BASE64、P12_PASSWORD、PROFILE_BASE64、TEAM_ID、BUNDLE_ID。只在本机对文件使用 [Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) | Set-Clipboard，粘贴到对应 Secret 后清除剪贴板。手动触发导出，临时钥匙串用后销毁。无凭据则待签名。

核对签名、到期时间、Team、标识、描述文件中的 ProvisionedDevices 含目标 UDID。仅下载 IPA 无法证明安装。用 Scripts 下的 manifest 模板和生成命令，在自己可控的受限 HTTPS 站点放 IPA 和 manifest，分别使用短时签名 GET 链接，系统安装器需直接访问，无浏览器 cookie、登录跳转或自签证书。Safari 点 itms-services 链接，按系统确认，等图标完成，启动并实际播放后记录。未登记设备不能靠分享链接安装。失败查网络、证书链、URL 转义、Content-Type、设备、签名和系统策略，可借 Mac 用 Xcode Devices and Simulators 安装。

新增设备后重做描述文件并重新导出。到期前更新证书和描述文件，保持同 Team 和 Bundle ID，提高构建号，覆盖安装验证设置仍在。泄露时撤下下载、删除产物、轮换 Secrets、在门户吊销证书并重签受影响应用；撤链接无法远程清除已安装副本。

## 其他渠道

TestFlight 使用 App Store Connect 应用记录和分发签名，在获授权的 Mac 用 Xcode Archive → Distribute App → App Store Connect 上传，完成合规问题，测试页新建外部组、提交 Beta 审核、邮件邀请，朋友在 TestFlight 安装。每个构建最长 90 天，提前提高构建号上传并给组开放更新，不提交公开 App Store 发布。免费个人账号仅用连接真机的 Mac，Xcode 加账号选 Personal Team、自动签名、唯一 ID、打开开发者模式后 Run，描述文件约 7 天后需重签。

在无 Mac 的 Windows 环境使用免费个人账号自测时，可手动触发 Unsigned IPA export 工作流（或在 Mac 运行 bash Scripts/unsigned-ipa.sh），导出不含签名与描述文件的 out/SimplePlayer-unsigned.ipa（产物保留一天）。下载后通过本机侧载工具（如 SideStore）用个人免费 Apple ID 在设备端现场重签安装，同样受 7 天有效期限制。此工作流不涉及签名密钥或自动发布；如在公开仓库向他人分发含 MobileVLCKit 的二进制产物，须同时遵循 docs/Architecture.md 中的 LGPL 2.1 源码与可重链接义务。仅导出无签名 IPA 不代表已在真机安装成功。

参考 [Apple 账号](https://developer.apple.com/help/account/basics/about-your-developer-account/)、[Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile)、[TestFlight](https://developer.apple.com/testflight/)、[GitHub 签名](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)、[镜像清单](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)。

## 可复现操作

本次 Windows 11 专业版 26100 使用 PowerShell 7、Swift 6.4.4、Windows SDK 10.0.26100、VS 2022 Build Tools、Python 3.12、Git for Windows、FFmpeg 9。新电脑从 [Swift Windows 安装页](https://www.swift.org/install/windows/) 安装 Swift 并确认 swiftc --version；此工作区 .local/kit 是独立工具链，不提交。可选 python -m pip install fonttools 检查字体映射，actionlint 1.7.12 检查工作流。其内置标签表较旧，.github/actionlint.yaml 显式登记已实跑的托管标签 xcode-27。脚本会先执行生产 Swift 逻辑，再做全源语法、授权材料格式、资源哈希及 FFmpeg 测试。合成视频已随源码提供，重建才需 python Scripts/fixtures.py，生成后检查 Tests/Synthetic.sha256 并一并更新。严禁换成个人媒体。

~~~powershell
git clone git@github.com:asuanx/SimplePlayer.git
Set-Location SimplePlayer
pwsh -File Scripts/check.ps1
gh run list --workflow simulator.yml
gh run view 运行编号 --log-failed
gh run download 运行编号 -n simulator-results -D out/ci
~~~

如需手动复测，先查看 [Actions 使用量](https://github.com/settings/billing) 及 [预算与超支保护](https://github.com/settings/billing/budgets)。当前项目只用标准托管运行器，按账户当月包含的计算额与存储分别扣减，失败运行也消耗额度，私库可设 Actions 零额外预算且阻止超量。详见 [GitHub 计费](https://docs.github.com/en/billing/concepts/product-billing/github-actions)。`iOS simulator` 工作流拆分为并行任务：`unit-and-release`（限 20 分钟，运行全部单元与集成测试及无签名 iPhone Release，上传 `unit-and-release-results`）与双分片 `ui-tests`（`ui-media` 与 `ui-interactions`，各限 25 分钟，CI 下仅对 UI 分片启用一次失败自动重试并上传 `simulator-results-<shard>`）；各任务通过固定 SHA 的 `actions/cache` 按 `Dependencies.lock.json` 缓存 `Vendor/` 压缩包（仍每次校验 SHA-256），产物保留两天。本地 Mac 默认 `bash Scripts/test.sh`（`TEST_SCOPE=all`）仍一次性运行全部测试。完整 xcresult 保留在本地 Mac 的 out 目录，云端只上传检查所需的附件和日志，减少存储用量。签名任务限 35 分钟，IPA 保留一天。无授权不要改付费设置。私有库部分保护功能受套餐限制，不能配审批时仅让本人保有写权限，先检查默认分支 SHA 和全部脚本，再操作签名。

Mac 本地选择 DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer，先 export 该变量。BUNDLE_ID=com.yourcompany.simpleplayer bash Scripts/generate.sh 可以覆盖标识；随后 open SimplePlayer.xcodeproj，选择共享 SimplePlayer 方案。若测试后要真机运行，先重新生成干净工程。测试工程的 Vendor/Generated 为模拟器专用合成资源。Xcode 自测用自动签名，Ad Hoc 导出工作流用手动签名。确认 Release 的 .app 无 Generated 文件夹。

### 在 Windows 生成安装页

1. 在仓库 Actions → Ad Hoc export → Run workflow 选择受信任的默认分支。先确认环境账户、预算与完整证书。脚本从描述文件读取 UUID，匹配证书指纹和私钥，使用 release-testing 导出，无自动发布。安装包含设备描述，限制仓库和产物访问。下载 registered-devices 压缩包到项目外并解压，或在项目内使用已忽略的 out/。
2. 核验可使用 Mac 的 security cms -D -i 文件路径 仅在本地检查 TeamIdentifier、Entitlements、ProvisionedDevices、ExpirationDate，使用 security find-identity -v -p codesigning 核查有效签名身份。Windows 可将 IPA 作为 zip 解包，取 Payload 下的 embedded.mobileprovision，通过 OpenSSL cms -verify -inform DER -in 文件路径 -noverify -out out/profile.plist 读出字段，再在本地用 Python plistlib 读取。-noverify 仅用于查字段，不能认证证书链。不得把设备列表或证书传给在线解析站。
3. 在已有、支持短时签名 URL 的私有对象存储或自管 HTTPS 网关准备两个对象地址，例如 builds/版本号/player.ipa 和 builds/版本号/manifest.plist。禁止列目录，使用可信 TLS 证书，IPA 类型 application/octet-stream，plist 类型 application/xml。先上传 IPA，预签两个对象的 GET（可先为尚未上传的 plist 签发读取地址），有效期足够覆盖安装。确保访问凭证不会写进公开网页或日志。
4. 运行 python Scripts/install.py out/SimplePlayer.ipa，依提示先粘贴 IPA 签名地址，再粘贴 manifest 签名地址。脚本先校验两条不同的 HTTPS 直链，再从 IPA 读取真实 Bundle ID、版本和构建号，输出 out/install/manifest.plist 和 out/install/index.html，全程不上传。地址不合法时保留原文件。页面明示构建号，安装前确认目标版本。用完后删除本机和受限站点上不再使用的带签名链接文件。将 plist 放到预签的路径，安装页放在有访问限制的站点，只有本人及登记的朋友可访问。更新签名 URL 后重新生成整套文件。用未登录浏览器测试两个短时链接能直接返回各自文件。手机用 Safari 打开受限页面，点「安装到此设备」。若系统策略不允许网页安装，回到已登记设备的 Mac 安装流程。
5. 验收需原地升级，核查应用启动、字幕及历史保留，不卸载旧版。手动导出工作流用 GitHub run number 作构建号，本地归档也需提高 CURRENT_PROJECT_VERSION。到期前重复导出并更新页面。Ad Hoc、TestFlight 及 Personal Team 不共用描述文件。

### 故障定位

- 下载中断或校验不符时删除 Vendor 内对应下载缓存后重试，勿跳过 SHA。XcodeGen 校验失败看 .generated.yml、project.yml 和版本。找不到模拟器时核对 xcrun simctl list devices available 与目标 SDK。
- 编译失败先看 simulator.log 的首个 error 和前后文件位置；UI 失败用 Mac 的 Xcode 打开 xcresult，查看失败断言和截图。Windows 可查看导出的截图。不得上传用户原视频作为复现材料。
- 签名任务因缺 Secret、Team 不匹配、描述过期、证书无私钥等会提前中止。为防止泄露，签名日志不上传。确认使用的是 Apple Distribution、显式 App ID 和包含目标设备的 Ad Hoc 文件；归档出错请在可信 Mac 本地用相同参数复现。GitHub 临时运行器销毁前清除钥匙串及导入的文件。
