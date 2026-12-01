# Flutter 3.50.1 stable 升级报告

基线为 main 的 465a25e。GitHub Actions 的 PR、发布与多平台流水线，以及 Xcode Cloud 安装脚本锁定 Flutter 3.50.1。官方归档与本机 `flutter --version` 均确认 Dart 3.14.0，Flutter revision 为 ae9b586f34。

## 兼容修改

- 按 [Flutter 3.50 迁移指南](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui) 迁移 Material、Cupertino 导入及本地化委托。升级后原导入产生 44 条弃用提示，迁移后 analyzer 零问题。
- Flutter 更新了 Darwin 插件集成与分析目录排除。保留仓库现有 Flutter assemble 兼容脚本和原生构建入口。
- Intel 与 ARM DMG 默认文件名此前相同，本机顺序打包时已复现覆盖。Intel 名称增加 `-x86_64` 后缀。
- 当前桌面库由 Go 构建脚本生成，Dart 经 FFI 使用现有 C ABI。仓库未发现 Rust 或 `hook/build.dart` 的发布路径。Android VPN Service、Apple Packet Tunnel 及共享容器接口均沿用现有设计。

- Android 初次构建被 Flutter 拒绝，Gradle 8.13 低于 9.3.1。按 3.50.1 SDK 模板升级 Gradle 9.5.0、AGP 9.3.1、Kotlin 2.4.20，保留 Flutter 自动生成的旧 Kotlin 插件和 DSL 兼容开关。AGP lint 在 JDK 17 调用 Java 21 的 List.removeLast 失败，Android CI 改为 JDK 21，并使用单独 Flutter 配置实测。

## 验证

| 范围 | 命令与结果 |
| --- | --- |
| 基线 | Flutter 3.41.4 下 `flutter analyze` 零问题，`flutter test` 347 项通过。 |
| 迁移后 | Flutter 3.50.1 下 `flutter pub get` 成功，`flutter analyze` 零问题，`flutter test --reporter expanded` 347 项通过。 |
| macOS ARM64 | `make build-macos-arm64` 成功（UI 迁移后已重建）。镜像通过 `hdiutil verify`，挂载后主程序、PacketTunnel 和 Go dylib 均为 arm64。 |
| macOS Intel | `make build-macos-x64` 在 ARM 主机交叉打包成功。挂载后主程序、PacketTunnel 和 Go dylib 均为 x86_64。 |
| macOS 签名与 ABI | 两个挂载的 App 均通过 `codesign --verify --deep --strict`。两份 dylib 经 `nm -gU` 确认导出 `IsXrayDownloading`，从挂载的 ARM64 DMG 经 Dart FFI 实际加载并调用，返回 0。App 内调用、VPN 建连、Intel 运行及 Ventura 真机仍需验证。 |
| iOS | `make build-ios-ipa` 成功归档 Runner 和嵌入的 PacketTunnel。归档通过深度签名校验，两个目标均带 packet-tunnel-provider 与同一 App Group。App Store 导出缺 Apple 账户和 iOS Distribution 证书。开发签名归档中的 App 经 `xcrun devicectl device install app` 安装到 iPhone 16e，`xcrun devicectl device process launch` 启动成功。VPN 建连、状态、断开待交互验证。 |
| Android | `make build-android-apk` 首次完成三种 ABI 的 Go 库编译，Gradle 校验失败。升级工具链并使用 JDK 21 后重跑成功，生成 release APK 和 AAB。本机使用 debug 签名。Go 库覆盖 arm64-v8a、armeabi-v7a、x86_64，Manifest 定义 VPN Service、BIND_VPN_SERVICE 和前台服务权限。ADB 暂无连接设备，Service 启停、状态、后台恢复待真机验证。 |
| Linux / Windows | 本机为 macOS arm64。待各自 x64 runner 执行 `make build-linux-x64` / `make build-windows-x64`，并检查正式发布包的 Go 共享库、加载、核心进程与 IPC 生命周期。 |

回退时撤销本工作树的升级差异，恢复分支原有 SDK 配置与 Flutter 3.41.4 工具链，再重新解析依赖和构建。仓库既有规则忽略 Dart 的 pubspec.lock，本次沿用该规则。
