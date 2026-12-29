# 编译与安装

Windows 11 安装 Git、PowerShell 7、Python 3、FFmpeg 和 Swift for Windows（VS 2022 C++ 工具及 Windows SDK）。根目录运行 pwsh -File Scripts/check.ps1。只检查可移植逻辑、资源和脚本。iOS 需 Mac，使用 xcode-27 镜像的 Xcode 27.2，运行 bash Scripts/generate.sh，再运行 bash Scripts/test.sh。首次下载需访问 GitHub 与 VideoLAN。Bundle ID 在 project.yml 或 BUNDLE_ID 环境变量修改。无 Expo 入口。

## 私有云编译

先核对 GitHub 账户私有仓库 Actions 余量和预算，macOS 分钟与产物存储可能收费，镜像会滚动更新。获授权后将源码推到自己的私有库，禁用公开访问。推送或手动启动模拟器任务，无签名凭据。查看 xcodebuild 输出、测试报告和实际 Xcode 版本。手动签名任务只允许可信默认分支，使用带审核的 ios-signing 环境。不要将 Apple 密码、验证码或签名文件放入代码、聊天或日志。

## Ad Hoc 私测

需要有效 Apple Developer Program，设备连接 Windows 的 Apple 设备应用，点序列号查看并复制 UDID，向开发者门户登记。创建与 Bundle ID 匹配的显式 App ID、Apple Distribution 证书及含私钥的密码保护 p12，创建 Ad Hoc 描述文件勾选证书和设备。签名环境 Secrets 设 P12_BASE64、P12_PASSWORD、PROFILE_BASE64、TEAM_ID、BUNDLE_ID。只在本机对文件使用 [Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) | Set-Clipboard，粘贴到对应 Secret 后清除剪贴板。手动触发导出，临时钥匙串用后销毁。无凭据则待签名。

核对签名、到期时间、Team、标识、描述文件中的 ProvisionedDevices 含目标 UDID。仅下载 IPA 无法证明安装。用 Scripts 下的 manifest 模板和生成命令，在自己可控的受限 HTTPS 站点放 IPA 和 manifest，分别使用短时签名 GET 链接，系统安装器需直接访问，无浏览器 cookie、登录跳转或自签证书。Safari 点 itms-services 链接，按系统确认，等图标完成，启动并实际播放后记录。未登记设备不能靠分享链接安装。失败查网络、证书链、URL 转义、Content-Type、设备、签名和系统策略，可借 Mac 用 Xcode Devices and Simulators 安装。

新增设备后重做描述文件并重新导出。到期前更新证书和描述文件，保持同 Team 和 Bundle ID，提高构建号，覆盖安装验证设置仍在。泄露时撤下下载、删除产物、轮换 Secrets、在门户吊销证书并重签受影响应用；撤链接无法远程清除已安装副本。

## 其他渠道

TestFlight 使用 App Store Connect 应用记录和分发签名，在获授权的 Mac 用 Xcode Archive → Distribute App → App Store Connect 上传，完成合规问题，测试页新建外部组、提交 Beta 审核、邮件邀请，朋友在 TestFlight 安装。每个构建最长 90 天，提前提高构建号上传并给组开放更新，不提交公开 App Store 发布。免费个人账号仅用连接真机的 Mac，Xcode 加账号选 Personal Team、自动签名、唯一 ID、打开开发者模式后 Run，描述文件约 7 天后需重签。

参考 [Apple 账号](https://developer.apple.com/help/account/basics/about-your-developer-account/)、[Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile)、[TestFlight](https://developer.apple.com/testflight/)、[GitHub 签名](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)、[镜像清单](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)。
