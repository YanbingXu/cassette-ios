# T01 · 工程和工具链

2026-12-23 HKT，Apple M4 Pro，macOS 15.7.4 (24G517)，Xcode 26.3，iPhoneOS 26.2 SDK。工程入口为 [Cassette.xcodeproj](../../Cassette.xcodeproj)，共享 scheme 为 Cassette。目标选用 arm64、iPhone、iOS 18.0+；18.0 是本阶段部署下限，兼容性待机测。工程无第三方依赖。

| 检查 | 结果与证据 |
|---|---|
| Swift 核心 | macOS 主机可独立编译和执行，[T02](../T02/core.log) |
| iOS Swift 编译、链接与打包 | 通过。直接运行 Swift 驱动及 Metal 工具，组成含 Mach-O、Info.plist 和 default.metallib 的未签名 iOS bundle。[实际输出](direct-build.log) |
| iOS MSL 编译与链接 | 通过。运行 `Scripts/test-metal.sh`，Apple metal 32023.864，iOS AIR → 6,628 字节 metallib，退出 0。Xcode 组件 Metal Toolchain 由用户授权后安装。运行该脚本需能访问 Metal 组件挂载点 |
| Xcode 目标构建 | 通过。使用 `-target Cassette -sdk iphoneos` 和临时 SYMROOT/OBJROOT 进行 Debug 未签名构建，产出可检查的 arm64 Cassette.app 和 7,192 字节 default.metallib。[实际输出](xcodebuild-target.log) |
| Xcode scheme 目标选择 | 受平台识别阻塞。普通沙箱的 scheme 构建在 CompileMetalFile 报找不到 Metal Toolchain，退出 65。放开该访问后的 scheme 构建退出 70，generic/platform=iOS 被 Xcode 标记为不可用，原因为 `iOS 26.2 is not installed`。通用目标选择的报错不足以判断将来的 iPhone 13 是否需要额外组件。[失败摘录](xcodebuild-blocker.log) |
| iOS 模拟器 | iOS 26.2 (23C52) 的 iPhone 13 模拟器已启动，App 安装和 Metal 出图通过。[运行证据](../Simulator/README.md) |
| iPhone 13 | 用户计划稍后提供。iOS 版本、现有签名团队、Developer Mode、首次启动、GPU 渲染和声音均待核实 |

## 复现

以下在 `ios-cassette/` 下执行。脚本中 `DEVELOPER_DIR` 可指向已选好的 Xcode 安装。

```sh
Scripts/test-core.sh
Scripts/test-metal.sh
Scripts/build-ios.sh "$(mktemp -d)"
Scripts/build-ios-direct.sh "$(mktemp -d)/Cassette.app"
```

直接构建使用 iPhoneOS 26.2 SDK 目录，单独驱动生成的 Mach-O 标记 iOS 18.0 最低版本及 SDK 载入版本。用 `codesign -dv` 核实 bundle 无签名。完整 Xcode 构建脚本使用项目 target 构建并禁用签名。两条命令均只验证构建链。遇到沙箱无法访问 Metal 工具链时，可在获准访问该已安装组件的环境执行。

## iPhone 13 到位后

1. 核对「设置 → 通用 → 关于本机」的 iOS 版本。用数据线连接并解锁，若出现信任提示，由机主确认。若首次运行提示需开发者模式，由机主在「隐私与安全性 → 开发者模式」确认并完成设备重启确认。
2. 打开 `Cassette.xcodeproj`，选 Cassette app 目标和手机。签名由机主选择已可用的团队。若缺账号或团队，或 Xcode 要下载额外平台组件，在设置前确认授权。若团队要求唯一包标识，在目标 Build Settings 的 Product Bundle Identifier 设置；Info.plist 使用该变量。
3. Debug Run 后记录机型、iOS 版本、构建号和结果。预期状态为「Metal 管线已创建」，深色区域出现橙色三角形。记录两项是否均出现，随后运行 [T03 真机步骤](../T03/README.md)。记录和截图省略账号、设备唯一标识等个人数据。
