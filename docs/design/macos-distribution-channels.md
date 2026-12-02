# macOS 分发规划：Mac App Store

2026-12-02 决定，XConnect 的 macOS 正式版统一通过 **Mac App Store（MAS）** 分发。主 App 和隧道扩展启用 App Sandbox，沿用现有 Packet Tunnel App Extension。Apple 的部署矩阵将 macOS 上采用 App Extension 的 Packet Tunnel 限定为 App Store 分发，因此停止将历史直装 DMG 作为正式安装入口。参见 [Apple TN3134](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment)。

## 应用与签名

| 项目 | 商店版要求 |
|---|---|
| 主 App | `plus.svc.xconnect`，沿用现有 App Store Connect 记录 |
| 隧道 | `plus.svc.xconnect.PacketTunnel`，作为 `PacketTunnel.appex` 嵌入主 App |
| 沙盒与权限 | Runner 和 PacketTunnel 均启用 App Sandbox。保留 `packet-tunnel-provider` 和共享 App Group `group.plus.svc.xconnect`，以签名后产物的 entitlements 为验收依据 |
| 应用签名 | 使用 XWork Technologies LLC 团队的 Apple Distribution 身份，以及分别绑定主 App 和扩展的 Mac App Store 描述文件 |
| 安装包签名 | 使用同一团队的 Mac Installer Distribution 身份签署上传用 `.pkg` |
| 安装与更新 | 用户通过 Mac App Store 安装及更新。隧道核心随 App 一起发布 |

Xcode 工程已为两个目标设置 `ENABLE_APP_SANDBOX = YES`，并为 Release 引用对应 entitlements 文件。归档验收时检查实际签名中的沙盒、网络扩展和 App Group 权限。参见 [Apple 证书类型](https://developer.apple.com/help/account/certificates/certificates-overview/)。

## 构建产物与用途

| 产物 | 用途 |
|---|---|
| 商店签名 `.pkg` | 正式提交产物。由 Xcode 的 App Store Connect 分发流程导出，可使用 Transporter 上传并等待处理结果 |
| 内部交接 `.dmg` | 可选归档容器，仅用于在发布人员之间交接已签名的 `.pkg`。镜像内放上传包与校验和，挂载后取出 `.pkg` 上传 |
| 商店安装的 App | 用于用户安装，以及验证首次授权、建连、流量、断开和重连 |

构建前使用仓库固定的 Flutter 版本，运行 `make sync-macos-config`，然后从 `macos/Runner.xcworkspace` 的 Runner scheme 执行 Archive。归档后使用 App Store Connect 分发方式导出签名包。参见 [Apple 打包说明](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)及[上传构建指南](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds)。

## 发布切换与验收

当前 `make package-mac` 和 GitHub Actions 发布矩阵仍有旧 DMG 入口。下面是实施与验收清单，实现在打包和发布流水线中跟进。

1. 配置 Runner 与 PacketTunnel 的商店签名，完成 App Store Connect 导出。对主 App 和嵌入扩展检查签名、团队、描述文件及 entitlements，再用 `pkgutil --check-signature` 核对上传包签名。缺少商店签名材料时让发布任务失败。
2. 支持导出 `.pkg` 和按需生成内部 DMG。核对从 DMG 取出的 `.pkg` 与签名后导出的原件 SHA-256 一致。
3. 停止通过 GitHub Release、下载镜像和 README 下载表推广旧直装 DMG。同步更新下载表生成脚本，避免后续发版恢复旧入口。将公开安装指引指向 Mac App Store。
4. 通过 App Store Connect 验证上传并确认构建处理成功，再在受支持的 Apple Silicon 和 Intel Mac 上使用商店渠道安装的构建验证 VPN 授权、DNS 与公网流量、断开释放和重连。

自修复仍使用 App 自身权限和系统设置引导，具体交互见[网络自修复方案](./network-self-repair.md)。历史沙盒试验记录见 [2026-09-19 构建报告](../report/macos-sandbox-spike-2026-09-19.md)。
