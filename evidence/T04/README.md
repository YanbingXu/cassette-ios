# T04 · 局部面板材质样片

2026-12-23 HKT，Apple M4 Pro 用 Metal 离屏渲染。三视图保持同一正交构图、灯光、曝光和输出色域。窗片开关对照保持正视。

| 画面 | 样片 |
|---|---|
| 正视 | [front.png](front.png) |
| 左 15° | [left-15.png](left-15.png) |
| 右 15° | [right-15.png](right-15.png) |
| 正视，隐藏窗片 | [front-window-off.png](front-window-off.png) |

## 参数与重建

- [MaterialScene.swift](../../Materials/MaterialScene.swift) 以毫米定义原创倒角网格，+X 向右、+Y 向上、+Z 朝视点。前面板 105 × 114 × 4.6 mm，窗片 87.4 × 52.5 × 0.95 mm。闭合窗的参考铰链轴平行于 X，经过 (0, 42, 4.4) mm。本阶段只呈现闭合与隐藏两个对照状态。
- [MaterialStudy.metal](../../Materials/MaterialStudy.metal) 用面板的世界 X 实现横向纹理切线，Y 方向控制程序纹理强度，像素覆盖较小时淡出细纹。材质编号独立设置金属、黑塑料、橙色按键、玻璃、带盘和轴芯。文字是程序生成的 R8 遮罩，按世界 XY 投影。用三个固定解析软箱，线性颜色计算后输出 sRGB。
- [MaterialRenderer.swift](../../Materials/MaterialRenderer.swift) 同时服务 iOS 的 MTKView 和 macOS 离屏采样。固定 950 × 1050，Mac 使用 4× MSAA。先绘实体并写深度，再在深度测试下混合窗片，窗片关闭深度写入。场景只有固定观察角度，动态反光和材料粗糙度对比属于 T05。
- 在 iOS 工程的「材质」标签内可切换视角和窗片。三个实体键当前仅用于视觉对照。「音频探针」标签保留 M0 编译、Metal 管线和音频验证入口。

```sh
# 在 ios-cassette/ 下执行
Scripts/capture-materials.sh "$PWD/evidence/T04"
Scripts/build-ios.sh "$(mktemp -d)"

scratch="$(mktemp -d)"
xcodebuild -project Cassette.xcodeproj -target Cassette -configuration Debug -sdk iphonesimulator \
  ARCHS=arm64 SYMROOT="$scratch/products" OBJROOT="$scratch/objects" CODE_SIGNING_ALLOWED=NO build
```

## 实际验证和验收

- Mac GPU 成功出图四张。窗片开关后依然能看见卷轴和 DEMO TAPE 字样，三角度下可辨识面板拉丝与边缘轮廓。图像来自同一个实时渲染器，F01 所需的独立离线参考和人工视觉认可仍待完成。[采样输出](capture.log)
- iPhoneOS SDK 和 iPhone Simulator SDK 的未签名构建均成功，产物分别包含 iOS 与 iOS Simulator Mach-O 及各自的 Metal 库。iOS 26.2 模拟器已启动并运行 App，可查看实际材质画面。T01/T03 的签名、iPhone 首次启动、真机音频与锁屏均待实测。[iPhoneOS 构建](iphoneos-build.log) / [iPhone Simulator 构建](iphonesimulator-build.log) / [模拟器运行](../Simulator/README.md)
