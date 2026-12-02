# macOS 分发规划：Mac App Store 与 GitHub Release

macOS 保留 Mac App Store，并规划通过 GitHub Release 提供直装 DMG，供无法从所在商店获取 XConnect 的用户使用。商店版继续使用沙盒和现有 Packet Tunnel App Extension。按 Apple 的部署矩阵，直装版需要将 Packet Tunnel 打包成 System Extension。参见 [Apple TN3134](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment)。

## Mac App Store 应用与签名

| 项目 | 商店版要求 |
|---|---|
| 主 App | `plus.svc.xconnect`，沿用现有 App Store Connect 记录 |
| 隧道 | `plus.svc.xconnect.PacketTunnel`，作为 `PacketTunnel.appex` 嵌入主 App |
| 沙盒与权限 | Runner 和 PacketTunnel 均启用 App Sandbox。保留 `packet-tunnel-provider` 和共享 App Group `group.plus.svc.xconnect`，以签名后产物的 entitlements 为验收依据 |
| 应用签名 | 使用 XWork Technologies LLC 团队的 Apple Distribution 身份，以及分别绑定主 App 和扩展的 Mac App Store 描述文件 |
| 安装包签名 | 使用同一团队的 Mac Installer Distribution 身份签署上传用 `.pkg` |
| 安装与更新 | 用户通过 Mac App Store 安装及更新。隧道核心随 App 一起发布 |

Xcode 工程已为两个目标设置 `ENABLE_APP_SANDBOX = YES`，并为 Release 引用对应 entitlements 文件。归档验收时检查实际签名中的沙盒、网络扩展和 App Group 权限。参见 [Apple 证书类型](https://developer.apple.com/help/account/certificates/certificates-overview/)。

## Mac App Store 构建产物

| 产物 | 用途 |
|---|---|
| 商店签名 `.pkg` | 正式提交产物。由 Xcode 的 App Store Connect 分发流程导出，可使用 Transporter 上传并等待处理结果 |
| 内部交接 `.dmg` | 可选归档容器，仅用于在发布人员之间交接已签名的 `.pkg`。镜像内放上传包与校验和，挂载后取出 `.pkg` 上传 |
| 商店安装的 App | 用于用户安装，以及验证首次授权、建连、流量、断开和重连 |

构建前使用仓库固定的 Flutter 版本，运行 `make sync-macos-config`，然后从 `macos/Runner.xcworkspace` 的 Runner scheme 执行 Archive。归档后使用 App Store Connect 分发方式导出签名包。参见 [Apple 打包说明](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)及[上传构建指南](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds)。

## GitHub Release 直装 DMG

直装版使用独立的构建配置。保留现有隧道核心，新增 Packet Tunnel System Extension target。宿主 App 负责激活扩展、引导用户完成 macOS 要求的批准，并让 VPN 配置指向直装扩展的 Bundle ID。为直装版规划独立的 App 与扩展标识，并配齐描述文件、App Group、System Extension 安装权限和 `packet-tunnel-provider-systemextension` 权限。开工时确认与商店版并存及旧用户配置迁移方式。

宿主 App、扩展和随包原生代码使用 XWork Technologies LLC 的 Developer ID Application 身份签名，并启用 Hardened Runtime。生成面向用户的 DMG 后，通过 `notarytool` 提交公证，附加公证票据并验证 Gatekeeper。缺少签名材料、公证未通过或真机验收失败时，直装发布任务应停止。参见 [Apple Developer ID](https://developer.apple.com/developer-id/) 和 [Apple 公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/)。

## 发布切换与验收

当前 `make package-mac` 和 GitHub Actions 发布矩阵仍有旧 DMG 入口。商店上传和直装发布分别跟踪签名及验收结果。

1. 配置 Runner 与 PacketTunnel 的商店签名，完成 App Store Connect 导出。对主 App 和嵌入扩展检查签名、团队、描述文件及 entitlements，再用 `pkgutil --check-signature` 核对上传包签名。缺少商店签名材料时让发布任务失败。
2. 支持导出 `.pkg` 和按需生成内部 DMG。核对从 DMG 取出的 `.pkg` 与签名后导出的原件 SHA-256 一致。
3. 通过 App Store Connect 验证上传并确认构建处理成功。商店安装包在受支持的 Apple Silicon 和 Intel Mac 上验证首次授权、DNS 与公网流量、断开释放和重连。
4. 在干净的 Apple Silicon 和 Intel Mac 上，从实际下载的直装 DMG 验证 Gatekeeper、扩展批准、首次建连、DNS 与公网流量、断开释放、重连和同渠道升级。另测与商店版并存时的 VPN 配置隔离。
5. 将 GitHub Release、下载镜像和 README 下载表中的旧直装资产替换为通过上述验收的 Developer ID DMG。切换完成前，旧 `.appex` DMG 和内部交接 DMG 不进入公开下载入口。同步更新下载表生成脚本。

自修复仍使用 App 自身权限和系统设置引导，具体交互见[网络自修复方案](./network-self-repair.md)。历史沙盒试验记录见 [2026-09-19 构建报告](../report/macos-sandbox-spike-2026-09-19.md)。
