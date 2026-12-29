# SimplePlayer 工程约定

每次修改前通读 docs/Requirements.md、Design.md、Architecture.md、Acceptance.md、Build.md，检查 git status -sb 与当前改动。原始委托书和需求副本保持逐字节一致。保留他人工作。

- App 组合入口、生命周期、认证。Features 只发意图和显示状态。Playback 独占引擎和观察者。Subtitles 管解析、时间和绘制。Storage 管授权和本地数据。Resources 仅放随包资产。Tests 只用合成样本。Scripts 负责构建和检查。
- Swift 5 语言模式，iOS 17 起，四空格，类型 UpperCamelCase，成员 lowerCamelCase，毫秒用 Int。UI 和引擎归 MainActor，后台任务可取消并检查代次。错误用中文可操作提示，不记录文件名、URL、对白、书签、密钥或认证信息。使用系统本地化和语义样式，系统已有能力直接用，例外写入设计。
- 禁止私有 API、透明层抢手势、假按钮、演示记录、上传素材、公开仓库和未经授权触发收费任务、签名或分发。依赖更新先查来源、许可和 SHA256。
- Windows 用 pwsh -File Scripts/check.ps1，Mac 用 bash Scripts/test.sh。修改后先跑相关测试，交付前全量检查 git diff --check、资源、脚本、自动化与验收表，逐项记录证据及未验证部分。不得用语法检查代替 iOS 构建。
