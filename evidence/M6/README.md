# M6 · v0.4 候选版本交付与 F01–F10 验收矩阵

2026-12-23 HKT，Apple M4 Pro，macOS 15.7.4，Xcode 26.3，iPhoneOS 26.2 SDK / iOS 26.2 Simulator (`Cassette iPhone 13`)。

> **验收边界说明**：按 [PLAN.md](../../PLAN.md) 与 [REVIEW.md](../../REVIEW.md) 规则，严格区分「主机自动测试」「Mac GPU 离屏渲染」「iOS 模拟器实测」与「真机 / 人工感官待验」，**所有未在 iPhone 13 真机或由人眼/手感实测的项目均明确标为待验**，不冒充通过。

## 一、构建与自动化验证证据

| 检查项 | 执行环境 | 结果 | 证据路径 |
|---|---|---|---|
| 纯 Swift 核心回归（T02 + T06 + T07 20 轮 + T09/T10 持久化 + T11 六键与中断） | macOS Swift 6.2.4 | **通过** | [core.log](core.log) |
| 离线多采样率音频时钟回归（T03） | macOS AVAudioEngine 离线 | **通过**（保留 44.1→48 kHz 约 65.44 ms 观测记录） | [audio.log](audio.log) |
| T05 方向性粗糙度 vs 各向异性 GGX + 姿态反光离屏验证 | Mac GPU 4× MSAA | **通过**（`brdf_panel_diff=4.035`，`tilt_highlight_diff=24.146`，`bg_silhouette_diff=0`） | [T05 报告](../T05/README.md) |
| T12 完整六键机身 Metal 离屏出图 | Mac GPU 4× MSAA | **通过** | [T12 正视图](../T12/front.png) / [capture.log](../T12/capture.log) |
| iPhoneOS Debug 未签名构建（arm64 + `default.metallib`） | Xcode 26.3 (`iphoneos26.2`) | **通过** | [iphoneos-build.log](iphoneos-build.log) |
| iPhone Simulator Debug 构建（arm64 + `default.metallib`） | Xcode 26.3 (`iphonesimulator26.2`) | **通过** | [iphonesimulator-build.log](iphonesimulator-build.log) |
| iPhone 13 模拟器安装、启动与主界面实机截图 | iOS 26.2 Simulator | **通过** | [simulator-player-home.png](simulator-player-home.png) |

## 二、F01–F10 逐项覆盖与待验状态

| 编号 | 能力 | 代码实现 | 已验证证据 | 待真机 / 人工验收项 |
|---|---|---|---|---|
| **F01** | 银色拉丝金属机身与材质层次 | [MaterialScene.swift](../../Materials/MaterialScene.swift), [MaterialStudy.metal](../../Materials/MaterialStudy.metal) | Mac GPU 正/左/右 15°、方向性粗糙度 vs 各向异性 GGX、Khronos PBR Neutral 色调映射、模拟器出图 | 独立离线参考对照、用户视觉认可 |
| **F02** | 深色透明窗与姿态动态反光 | [MaterialRenderer.swift](../../Materials/MaterialRenderer.swift), [MotionController.swift](../../Materials/MotionController.swift) | 深度测试开/写入关、Fresnel 反射、环境旋转高光滑动且文字轮廓零漂移、支持独立开关与 Reduce Motion | iPhone 13 真机倾斜短片与 GPU Frame Capture |
| **F03** | 装带、合门、退带 | [Mechanics.swift](../../Core/Mechanics.swift), [Deck.swift](../../Core/Deck.swift) | 换父四角误差 `1.35×10⁻⁶ mm`、双顺序装带、失败重试与退带、空仓静默 | 真机动画流畅度与视觉观感 |
| **F04** | 机械按键行程、互锁、短音与触感 | [Mechanics.swift](../../Core/Mechanics.swift), [MechanicalFeedback.swift](../../Audio/MechanicalFeedback.swift), [DeckPlayerScreen.swift](../../App/DeckPlayerScreen.swift) | 阻尼运动、单次卡扣事件、程序合成短音与 Core Haptics 独立开关、静音可辨锁止状态 | 真机实际触感与声画时机 |
| **F05** | 卷轴随音频连续差速同步 | [PlaybackClock.swift](../../Core/PlaybackClock.swift), [PlayerController.swift](../../App/PlayerController.swift) | 30/60/120 Hz + 200 ms 停顿角差 `1.34×10⁻⁸ rad`、20 轮装带→播放→停止→退带无串音 | 真机 60 秒稳态媒体时间 P50/P95/最大值实测 |
| **F06** | 本地专辑导入、重命名与安全移除 | [LibraryStore.swift](../../Core/LibraryStore.swift), [ShelfAndSheets.swift](../../App/ShelfAndSheets.swift) | 临时区事务提交、崩溃清理、同名隔离、重命名、只删沙盒副本（保留原文件）、导入预览排序与损坏提示 | 真机使用实际 MP3/M4A/独立 `.aac` 文件逐格式实测 |
| **F07** | 六键控制、曲目列表与跨曲定位 | [Deck.swift](../../Core/Deck.swift), [DeckPlayerScreen.swift](../../App/DeckPlayerScreen.swift) | Pause 保持 Play 锁止、短按 ±10 秒跨曲、长按 350 ms 进入 8 倍静音预览、取消/提交与带尾清零 | 真机长按手势与听感实测 |
| **F08** | 后台与锁屏控制、中断与路由断开 | [TapeAudioEngine.swift](../../Audio/TapeAudioEngine.swift), [Info.plist](../../App/Info.plist) | `UIBackgroundModes: audio`、`MPNowPlayingInfoCenter`、`MPRemoteCommandCenter`、中断与耳机断开优先级处理、后台停绘与禁机械声 | 真机锁屏连续 10 分钟跨曲、来电中断、拔耳机无意外外放 |
| **F09** | 每盘独立续播与防串音 | [LibraryStore.swift](../../Core/LibraryStore.swift), [Deck.swift](../../Core/Deck.swift) | A→B→A 磁盘持久化、5 秒检查点 + 停/退/后台即时落盘、重开静音待机、旧代次回调拦截 | 真机杀进程重启恢复实测 |
| **F10** | 中文界面、单手操作与无障碍 | [DeckPlayerScreen.swift](../../App/DeckPlayerScreen.swift), [ShelfAndSheets.swift](../../App/ShelfAndSheets.swift) | 全中文 UI、≥44×44 pt 命中区、长标题截断、三项效果独立开关、跳过长动画、VoiceOver 标签/值/提示 | 真机 VoiceOver 完整操作路径实测 |

## 三、复现命令

```sh
# 在 ios-cassette/ 目录下执行
Scripts/test-core.sh
Scripts/test-audio.sh
Scripts/test-metal.sh
Scripts/capture-materials.sh "$PWD/evidence/T05" t05
Scripts/capture-materials.sh "$PWD/evidence/T12" t12
Scripts/build-ios.sh "$(mktemp -d)"
```

## 四、已知风险与后续建议

1. **首次冷启动耗时**：首次安装启动时会在应用沙盒生成 3 首内置示例带 CAF（共 40 秒 PCM），首次耗时约 2 秒，后续启动直接读取缓存。后续可改为异步生成以进一步缩短首帧时间。
2. **44.1 → 48 kHz 重采样时钟偏移**：离线测试记录到节点读数领先输出边界约 `65.44 ms`，真机到位后优先核对 `T03` / `T07` 实机表现。
3. **真机性能与发热（T08 / T15）**：60 Hz 连续呈现 P95 ≤16.7 ms 与 20 分钟持续播放发热测试必须在 iPhone 13 Release 构建上实测。
