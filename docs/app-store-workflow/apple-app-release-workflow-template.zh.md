# 苹果 App 上架工作流模板

每次发布复制一份，填入当次的平台、版本、构建号、负责人和证据。正式上架、TestFlight 外测、自定产品页各自登记状态。用北京时间或团队统一时区记录关键操作。

## 1. 发布单

| 字段 | 填写 |
| --- | --- |
| App 名称 / Apple ID / Bundle ID / 签名团队 | |
| 仓库 / PR / 发布提交或标签 | |
| 发布负责人 / 审核联系人的登记位置 | |
| 平台 / 商店版本 / Build | macOS：　　iOS / iPadOS： |
| 主语言 / 商店语言 / 地区 / 价格 | |
| 发布方式 | 自动 / 手动 / 指定最早时间 |
| 本次变更 / 回退方式 | |
| 资料目录 / ASC 入口 | |

建议归档结构为 `APP-上架-信息/<App>/通用`、`macOS` 和 `iOS-iPadOS`。通用目录保存上架文案、指南源稿和复盘。平台目录保留版本单、真机原图、上传成品及上传清单，每轮记录关联的版本和构建号。

## 2. 确认产品并生成商店构建

- [ ] 在仓库、安装包和 App Store Connect 三处核对 App / Bundle ID / 团队。Mac 如果装了多个同 ID 的实例，用完整 `.app` 路径确认身份。
- [ ] 从发布提交生成归档，记录营销版本和每平台 build 号。XConnect 以 `pubspec.yaml` 的 `version: X.Y.Z+BUILD` 为源，macOS Archive 前运行 `make sync-macos-config`。
- [ ] 归档用对应的 App Store 分发签名和权限，记录产物、提交、打包参数和构建号。开发签名 DMG 单独归档。
- [ ] 上传构建，等待 Apple 处理完成。在平台版本页选择实际要送审的 build，记录页面显示的完整号，按照实际加密实现完成所需的出口合规回答或文稿。
- [ ] 在目标设备安装候选版本，记录设备和系统、首次启动、主路径成功与失败反馈、权限提示和退出行为。XConnect 要验证导入 VLESS、系统 VPN 授权、真实连接可用和断开。

依据 [上传构建](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) 和 [选择送审构建](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit/)。

## 3. 准备商店资料

- [ ] 「App 信息」按语言填写名称和副标题，确认类别、年龄分级、内容权利和相关协议。名称冲突时读取字段报错，处理后保存并切回各语言核对。
- [ ] 按平台、语言分别填写版本描述、推广文本、关键词、新功能、支持网址、营销网址及版权等对应字段。宣传用实际能力表述，避免无依据的性能承诺。
- [ ] 在实际运行的 Mac、iPhone、iPad 上用演示配置拍摄。优先展示核心流程，如首页未连接、导入、已连接。逐张核对节点、账号、凭据、通知与窗口边缘。
- [ ] 根据 Apple 当期规格和 Media Manager 的实际槽位处理图片。从对应设备的真实图导出，保持界面比例，按平台、屏幕类型和语言上传。等处理完成后核对张数、顺序和预览。默认产品页与自定产品页分别登记。
- [ ] 按实际的数据流核对 App 隐私标签、隐私政策和 App 内告知。VPN App 逐条核对 Apple 5.4，包括组织开发者、系统 VPN API、使用前的数据告知，以及分发地区适用的许可信息。

依据 [App 信息与平台版本](https://developer.apple.com/help/app-store-connect/create-an-app-record/view-and-edit-app-information)、[截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) 和 [App Review 指南](https://developer.apple.com/app-store/review/guidelines/)。

## 4. 准备审核复现

- [ ] 核对审核联系人及 Notes。按真实情况设置是否需要登录。若主流程可直接打开，写明无需注册或登录，再列安装、操作和验收步骤。
- [ ] 主流程需要测试服务时，使用专项测试配置。用拟送审构建确认配置可用，在正式审核和重试期间保持有效，审核用配置经指定私密入口交付。公开资料使用示例。
- [ ] 可附简短双语说明或录屏。录屏展示安装后启动、必要权限、主流程成功状态和退出。记录设备、构建、拍摄日期和附件位置。

审核备注可按下列结构填写，按钮名称以各平台送审构建为准。

> Sign-in is not required for the primary flow.  
> Open the app and tap +. Choose the link entry option, paste the review-only VLESS link, and save it.  
> On the home screen, select the saved profile and tap Connect. If the system prompts you, allow the app to add a VPN configuration.  
> Confirm the status shows Connected, then tap Disconnect to end the test.  
> Optional workspace features require a user-operated or authorized server.

依据 [Apple 审核资料指引](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/)。

## 5. 送审和发布

- [ ] 提交前最后对照平台、版本、Build、语言、首屏截图、审核说明和发布方式。确认自动发布或手动发布符合本次安排。
- [ ] 每个平台在版本页「添加以供审核」，进入 App 审核稿核对项目后正式提交。记录时间和页面显示的送审状态。
- [ ] 如果配置 TestFlight 外测，填写 Beta 测试和审核信息，选择构建，提交 Beta 审核。有可用的外测构建后，用测试设备验证邀请或公开链接、安装与反馈。
- [ ] 如果使用自定产品页，单独登记素材、深链接和审核状态。后台要求关联 App 版本时，将对应平台版本加入提交稿，再核对自定页状态。
- [ ] 如果被拒，记录 Apple 原文、条款、受影响版本和处理人。核实需要只改资料还是重新构建，保留上一轮处理记录。
- [ ] 获批后按发布方式操作。在目标地区打开公开商店页验证版本、文案、媒体和下载，从商店安装验证主路径，记录结果和证据。

依据 [提交 App](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/) 和 [App 与送审状态](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-submission-statuses/)。

## 状态记录

| 时间 | 平台或渠道 | 版本 / Build | 观察到的状态 | 证据链接 | 负责人 / 下一步 |
| --- | --- | --- | --- | --- | --- |
| | macOS 正式版 | | | | |
| | iOS / iPadOS 正式版 | | | | |
| | TestFlight 外测 | | | | |
| | 自定产品页 | | | | |

常用记录顺序为「本地归档 → 上传并处理 → 绑定构建 → 添加以供审核 → 正式提交 → 等待审核 → 审核通过 → 商店可下载 → 安装验收」。每一项用实际产物或后台状态确认。
