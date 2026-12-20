# 译镜的签名、公证与升级验证

## 本机开发

默认执行 `./build.sh` 和 `./package.sh` 会沿用现有本机身份。应用和嵌入的 Sparkle 组件要通过严格签名检查。DMG 与 PKG 容器没有 Developer ID 签名或公证票据，Gatekeeper 可能拒绝安装。请勿用本机测试结果承诺其他用户可以直接安装。

默认执行 `./release.sh` 会在本机准备候选包、更新清单及发行说明。它会使用原有 Sparkle 账户签名，运行模拟更新并验签。只有明确调用发布或恢复选项才会更改 GitHub 和 Pages。

## 正式构建

准备同一团队的 Developer ID Application 与 Developer ID Installer 证书及其私钥。在发布机上按 [Apple 公证工作流](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)配置 `notarytool` 的钥匙串描述文件。只配置描述文件名，凭据和私钥不要写入项目。

以下命令中的证书全名、团队 ID 和描述文件名均须替换。先在独立目录构建，以免覆盖本机开发版。

```sh
export LENSLATE_DISTRIBUTION=developer-id
export SIGNING_IDENTITY='Developer ID Application: Example (ABCDE12345)'
export INSTALLER_IDENTITY='Developer ID Installer: Example (ABCDE12345)'
export NOTARY_PROFILE='Lenslate-Notary'
export LENSLATE_BUILD_DIR="$PWD/.build/developer-id"
./build.sh
```

按 [Apple 公证准备说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)启用加固运行时和安全时间戳。脚本从内向外重签 Sparkle 辅助程序、框架和主应用，检查开发团队、时间戳与运行时。缺少身份或验证失败即停止，不会回退到本机签名。

## 签名切换前的验证

- 用实际归档的公开安装包比对新旧版的应用标识、Sparkle 公钥、更新地址、版本和双向签名要求。在本仓库已保留两版下载归档的机器上可执行 `/usr/bin/python3 -B Tests/verify_migration.py "$LENSLATE_BUILD_DIR/译镜.app"`。它读取 `.build/release-v<版本>/public-Lenslate-<版本>-arm64.pkg` 并对照归档的 SHA-256。
- 发布脚本也会核对本机已安装的译镜。正式配置下还需提供上个公开版本的归档，或将 `LENSLATE_PREVIOUS_APP` 指向同版本的可信解包副本。不能只靠切换到空构建目录来证明迁移安全。
- 若新旧签名不能互相满足要求，停止原通道自动更新。保留旧版及原签名密钥，单独验证手动安装路径后再安排迁移。不要移除旧身份校验或清空系统授权列表。
- 手动迁移时先复制需要保留的译文，退出旧版，从可信来源安装已验证的新版并重开。分别试一次划词和框选。若系统要求重新授权，在「系统设置 → 隐私与安全性」中按需开启新版译镜的辅助功能和录屏，返回首页刷新，必要时退出重开。确认自定义快捷键、语言包和后续更新可用。

## 正式打包与公证

**下列命令会把两个安装包提交给 Apple。** 仅在已获授权并完成构建检查后运行。建议在单独的终端中配置变量，完成后关闭该终端。

```sh
export LENSLATE_NOTARIZE=1
./package.sh
```

按 [Apple 的打包说明](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)，DMG 使用 Developer ID Application，PKG 使用 Developer ID Installer。脚本先检查载荷，再分别提交两个容器，只接受 `Accepted`。随后装订和验证票据，执行 Gatekeeper 评估。任一环节失败时不会将该批文件移到 `dist/`。先前构建的文件可能仍在该目录。

若需要生成 Sparkle 清单，可在同一配置下直接执行 `./release.sh --reuse-app "$LENSLATE_BUILD_DIR/译镜.app"` **代替**上面的单独打包。这一步也会打包并上传 Apple 公证。清单签名与 SHA-256 计算使用装订后的最终文件，生成后不能再修改安装包。恢复中断的发布时须保持相同配置和准备目录，脚本会复核文件摘要与公证票据。

## 验收清单

1. 运行 `/usr/bin/python3 -B Tests/test_distribution.py`。离线模拟覆盖缺证书、禁止静默降级、团队不匹配、拒绝公证、装订顺序与恢复发布校验。
2. 运行 `/usr/bin/python3 -B Tests/update_cycle.py --from-043` 和 `/usr/bin/python3 -B Tests/update_cycle.py`。用独立标识的测试应用、临时签名密钥和回环服务检查最新版、清单异常、下载包异常及升级重启。此步骤无法验证真实账户的权限继承。
3. 在干净的 Apple 芯片 Mac 上通过浏览器下载 DMG 和 PKG，分开验证文件摘要、首次打开、系统提示、语言包、首次划词与框选。记录系统与架构，不更改 Gatekeeper 策略。
4. 在隔离账户分别从旧版升级到候选版，再从候选版升级到下一正式签名构建。核对冷启动、权限状态、快捷键、重启以及「检查更新…」。记录任何手动操作和系统拒绝。
5. 通过上述验证后再安排面向新用户的分发。若公证、真实安装或迁移未验证，须明确列为待验项。
