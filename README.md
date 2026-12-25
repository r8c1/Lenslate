<p align="center">
  <img src="Artwork/Lenslate.png" width="100" alt="译镜应用图标">
</p>

<h1 align="center">译镜 · Lenslate</h1>

<p align="center"><strong>在 Mac 上划词看译文，框选读双语。</strong></p>

<p align="center">
  <a href="https://r8c1.github.io/Lenslate/#demo">在线体验</a> ·
  <a href="#快速开始">下载安装</a> ·
  <a href="https://github.com/r8c1/Lenslate/releases/tag/v0.5.3">v0.5.3 发行说明与校验值</a> ·
  <a href="https://github.com/r8c1/Lenslate/issues">反馈问题</a> ·
  <a href="LICENSE">MIT License</a>
</p>

译镜是一款开源的 macOS 原生菜单栏工具，能把屏幕上的英文翻译成简体中文。默认使用 Apple 离线翻译，装好英中语言包即可使用，无需 API 密钥。

- **划词翻译**　读网页或文档时，选中一句英文，按 <kbd>⌥ D</kbd>，在选区旁的浮窗里看原文和译文。
- **框选翻译**　遇到扫描件、图片或软件界面里无法选中的文字，按 <kbd>⌥ ⇧ T</kbd> 框住要读的部分。译镜在本机识别文字，把中文排在对应的英文旁边或下方。

![框选双栏网页后的效果，中文标题紧邻英文标题，译文按段落排列在原文下方](docs/bilingual.png)

<p align="center"><sub>双语对照效果，使用内置示例和预置译文 · <a href="docs/example.png">查看英文原图</a></sub></p>

## 快速开始

安装包适用于搭载 **Apple 芯片**的 Mac，系统需为 **macOS 15 或更高版本**。任选一种方式安装即可。

| 安装包 | 安装方式 |
| --- | --- |
| [下载 DMG](https://github.com/r8c1/Lenslate/releases/download/v0.5.3/Lenslate-0.5.3-arm64.dmg) | 打开磁盘映像，把「译镜」拖入「应用程序」。 |
| [下载 PKG](https://github.com/r8c1/Lenslate/releases/download/v0.5.3/Lenslate-0.5.3-arm64.pkg) | 双击安装包，按向导完成安装。 |

> 包内应用采用本机签名，未通过 Apple 公证，macOS 可能会拦截。你也可以[从源码构建](#构建与验证)。

1. 从「应用程序」打开译镜。若首页提示缺少英中语言包，点击「下载语言包」。
2. 在首页「框选练习」里拖选一段英文，按 <kbd>Tab</kbd> 切换双语和仅译文。练习无需录屏权限，使用预置译文时会有提示。
3. 在其他应用里使用时，按需在「系统设置 → 隐私与安全性」中授权。两种翻译方式可以独立使用。

| 想做什么 | 所需权限 | 授权后怎么用 |
| --- | --- | --- |
| 翻译选中的文字 | 辅助功能 | 回到原应用，重新选中英文，按 <kbd>Option</kbd> + <kbd>D</kbd>。 |
| 翻译屏幕上的区域 | 录屏与系统录音 | 按 <kbd>Option</kbd> + <kbd>Shift</kbd> + <kbd>T</kbd>，框住完整的句子后松手。 |

关闭主窗口后，译镜会留在菜单栏。点击带“文”字的取景框图标，可以重新打开主窗口、分别修改两组快捷键，或选择「检查更新…」。

## 阅读与摘录

- **核对原文**　框选后，把鼠标移到译文上查看对应的英文。按住空格可暂时查看整个原画面，松开恢复译文。按 <kbd>Tab</kbd> 切换显示模式时无需重新翻译。
- **对照教程**　读英文安装教程时，按 <kbd>P</kbd> 固定译文，把浮窗拖到终端旁边，边看步骤边操作。译镜会尽量原样保留代码、文件路径和命令参数。
- **连续读 PDF**　翻到下一页，再按 <kbd>⌥ ⇧ T</kbd>。看到上次的虚线框后，按回车就能翻译同一位置的新内容。
- **摘录到笔记**　按 <kbd>⌘ C</kbd> 复制译文，<kbd>⇧ ⌘ C</kbd> 复制原文，<kbd>⌥ ⌘ C</kbd> 复制逐段双语。按 <kbd>Esc</kbd> 退出阅读。

框选只翻译当前屏幕上的静态区域，不改动原文件，也不会跟随页面滚动。小字号、复杂背景和多栏排版可能影响识别或阅读顺序。遇到译文放不下或部分段落翻译失败时，按 <kbd>D</kbd> 查看详情，失败的段落可以单独重试。

<a name="比较翻译质量和速度"></a>

## 翻译引擎与隐私

点击首页右上角的引擎名称，可以用同一句英文试译，比较译文和耗时后再启用。

| 引擎 | 配置 |
| --- | --- |
| Apple 离线（默认） | 在首页下载英中语言包。macOS 26.4 及以上可选「速度优先」或「质量优先」。 |
| DeepL | 填写自己的 DeepL API 密钥，支持 Free 和 Pro。 |
| Ollama | 启动本机服务，填写已下载且支持 JSON 输出的模型名。译镜连接 `http://127.0.0.1:11434/api/chat`。 |
| 自定义模型 | 填写兼容 Chat Completions 的完整 HTTPS 接口地址、模型名和 API 密钥。服务需支持 Bearer 认证和 JSON 输出。 |

**截图留在本机。** 译镜只在你主动触发划词时读取选中的文字，不通过剪贴板取词，也不保存截图、识别文本或译文历史。为了复用上次选区，译镜会在本机保存显示器信息和选框坐标，可从菜单栏选择「忘记上次选区」清除。

**切换到其他引擎后，待译文字会交给所选服务处理。** 划词时会先显示目标地址和选中文字，点击「确认并翻译」后才发送。框选和应用内练习会直接发送待译文字。处理敏感内容前，可从菜单栏选择「切回 Apple 离线」。

第三方服务可能收费。外部引擎配置和密钥仅保存在内存中，重启后恢复 Apple 离线。

<details>
<summary>常见问题</summary>

**为什么选中了英文却读不到文字？**

划词依赖前台应用提供选中文字。先在译镜首页点击「刷新状态」检查辅助功能权限。部分网页控件和扫描版 PDF 无法提供文字，可以改用框选。若刚授权仍未生效，从菜单栏退出译镜后重新打开。

**为什么练习区显示「预置译文」？**

使用 Apple 离线时，练习区实时翻译需要 macOS 26 或更高版本和英中语言包。这个限制只针对练习区，macOS 15 也可以在其他应用中划词和框选。

**怎么更新译镜？**

译镜运行时默认每天检查一次更新，可以在菜单栏关闭自动检查。0.4.2 及更早版本需要先退出旧版，再手动安装一次新版。更新会重启应用，请先复制需要保留的译文。

</details>

## 构建与验证

译镜使用 Swift、SwiftUI 和 AppKit 开发，通过 [Vision 识别文字](Sources/Recognition.swift)，由[排版模块](Sources/Typesetting.swift)根据原文位置和周围留白安排译文。

在 Mac 上安装包含 macOS 26.4 或更新版本 SDK 的 Xcode 或 Command Line Tools。首次构建或测试会下载并校验 [Sparkle](https://github.com/sparkle-project/Sparkle)，缓存到 `.build/`。

```sh
git clone https://github.com/r8c1/Lenslate.git
cd Lenslate
```

构建需要固定的代码签名身份。首次在本机开发时，可运行 `./Tools/local-signing.sh`。它会在当前用户的登录钥匙串中创建签名证书和不可导出的私钥。已有 Apple 开发签名身份时，可通过环境变量 `SIGNING_IDENTITY` 指定。

```sh
./build.sh
open dist/译镜.app
```

运行 `./test.sh` 检查划词、文字识别、分栏排版、翻译和复制。默认测试使用内置样本与模拟接口，无需第三方密钥，也不会截取桌面。

<details>
<summary>集成测试、打包与发布</summary>

以下集成测试需要 macOS 26 或更高版本和已安装的英中语言包。运行前台测试时请暂停键鼠操作。

| 命令 | 用途 |
| --- | --- |
| `./test.sh --selection-apps` | 在 Safari、Chrome、文本编辑和预览中验证划词，需要辅助功能授权。加 `--benchmark` 可测量浮窗响应时间。 |
| `./test.sh --screens` | 用本地 PDF、网页和软件界面样本检查识别与排版。加 `--acceptance` 运行预留样本，或加 `--latency` 测量响应时间，后者需要录屏授权。 |
| `./test.sh --performance` | 在 macOS 26.4 及以上测量识别、翻译和排版耗时。 |

构建后执行 `./package.sh`，在 `dist/` 生成 DMG 和 PKG。可加 `dmg` 或 `pkg` 单独打包。首次制作 DMG 会下载 dmgbuild 及其依赖。

维护者发布新版前，先更新 [Info.plist](Resources/Info.plist) 中的版本号和构建号，在 [Releases](Releases/) 目录添加对应版本的发行说明，并将改动提交到本地 `main` 分支。

- 默认本机配置下，`./release.sh` 只在本地准备和验证发布文件。
- `./release.sh --publish` 会发布到 GitHub Releases，并更新 README、官网和签名清单。若已提交清单后发布中断，可用 `./release.sh --resume` 复核并继续。

正式分发前请阅读[签名、公证与升级验证](Tools/DISTRIBUTION.md)。请勿手动修改已签名的更新清单。

</details>

## 反馈与贡献

欢迎在 [Issues](https://github.com/r8c1/Lenslate/issues) 提交问题和建议，也欢迎通过 [Pull Request](https://github.com/r8c1/Lenslate/pulls) 改进代码或文档。

反馈识别或排版问题时，请附上 macOS 和译镜版本、使用的应用与翻译引擎、复现步骤和预期效果。如果能用[内置样图](docs/example.png)复现，标出框选范围就很有帮助。分享截图前请遮住私人信息和密钥。

## 友链

**本项目认可 [LINUX DO 社区](https://linux.do/) 倡导的「真诚、友善、团结、专业」。**

## 许可证

译镜采用 [MIT License](LICENSE) 开源。应用内置的 Sparkle 使用其自身的许可证，许可文本随应用一同分发。
