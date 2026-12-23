# V1.1 交付与 Simulator-First 验收报告

2026-12-23 HKT，Apple M4 Pro，macOS 15.7.4，Xcode 26.3 (`17C529`)，iOS 26.2 SDK / Simulator Runtime (`Cassette iPhone 13` + `iPad Pro 11-inch (M5)`)。

> 状态口径严格遵循 [MRD.md](../../MRD.md) §5：`Simulator Verified` / `Mock Verified` / `Build Verified` / `Simulator-Verification Pending` / `Device-Verification Pending`，绝不混同完成状态。

---

## 一、自动化回归与双端构建证据

| 验证项 | 命令 / 环境 | 状态 | 证据路径 |
|---|---|---|---|
| 全量自动化回归（Core 状态机 + M03 视觉面积守恒 + B01 事务故障注入/损坏备份/v0.4 迁移 + P02 USDZ 适配 + P05/P06 XPBD 散带与卡带 + P07/P08 折叠回滞与 B02 合盖策略 + P11 Tape DSP + 离线音频 + Metal 编译 + 三主题离屏出图） | `Scripts/test-all.sh` | **通过（exit 0）** | [test-all.log](test-all.log) |
| 三款 3D 机身主题 + 预滤波 IBL + BRDF LUT 离屏对照 | Mac GPU 4× MSAA | **通过**（`t01 vs b02 = 25.380`，`t01 vs c03 = 31.553`） | [t01-silver.png](themes/t01-silver.png) · [b02-blue-silver.png](themes/b02-blue-silver.png) · [c03-transparent.png](themes/c03-transparent.png) |
| Universal iPhone + iPad (`iphoneos26.2`) 未签名构建 | `Scripts/build-ios.sh` | **`Build Verified`** | [iphoneos-build.log](iphoneos-build.log) |
| Universal iPhone + iPad (`iphonesimulator26.2`) 构建 | `xcodebuild -sdk iphonesimulator` | **`Build Verified`** | [iphonesimulator-build.log](iphonesimulator-build.log) |
| iPhone 13 模拟器安装启动（v0.4 索引无缝迁移 + 静音恢复 `00:22 / 00:40` + 3D 中文标签与六键） | `Cassette iPhone 13` (iOS 26.2) | **`Simulator Verified`** | [sim-iphone13-home.png](sim-iphone13-home.png) |
| iPad Pro 11-inch 原生双栏启动（左侧轮播带架+搜索+本地/Mock AM 卡片 + 右侧 3D 随身听） | `iPad Pro 11-inch (M5)` (iOS 26.2) | **`Simulator Verified`** | [sim-ipad-home.png](sim-ipad-home.png) |
| 工具链与模拟器预检 | `xcodebuild` / `simctl` | 已记录（确认无官方 Duo 运行时） | [P01-preflight.log](P01-preflight.log) |

---

## 二、E01–E10 统一交付状态矩阵

| 能力 | 当前状态 | 已验证内容 | 保留待验项 |
|---|---|---|---|
| **E01 三款 3D 机身 + IBL + 帧槽防泄漏 + USDZ 最小适配** | `Simulator Verified` (主机+双模拟器) | T-01/B-02/C-03 离屏与双模拟器运行、齿轮/磁头/压带轮/螺丝、信号量失败即归还、USDZ 最小样件与缺节点单测 | 真机 GPU 帧时与 Frame Capture（`Device-Verification Pending`） |
| **E02 三主题 + 异步封面映射** | `Simulator Verified` | 三主题实时切换、缓存键 `(sourceType, tapeID, artworkVersion, theme, title)`、异步封面加载校验装载实例 | 人工最终审美评审（`Device-Verification Pending`） |
| **E03 轮播带架、搜索与事务曲库** | `Simulator Verified` + `Mock Verified` | B01 写失败回滚、删失败回滚、损坏备份防空库覆盖、v0.4 迁移、轮播/列表/搜索 UI、后台异步解码校验 | 真机长期存储与实际外部文件导入五格式样本录屏 |
| **E04 双音源架构（Local / MusicKit / Mock）** | `Build Verified` + `Mock Verified` | 统一 `PlaybackProvider`、可选时长支持、`Info.plist` 含 `NSAppleMusicUsageDescription`、生产代码编过 `iphoneos`、Mock 目录在 iPad 模拟器实显 | 真机 Apple Music 订阅账号授权与 DRM 实播（`Device-Verification Pending`） |
| **E05 六键机械与跨音源竞态** | `Simulator Verified` | 预览期间 Pause 撤销恢复、长按滑出防重触、跨音源异步过期补偿停止、跨曲失败与自然到尾分离、M03 视觉平方半径面积守恒 | 真机物理手感（`Device-Verification Pending`） |
| **E06 XPBD 散带物理与手动/Pencil 卷带** | `Simulator Verified` | 固定步长 XPBD 松弛长度归零、动态 3D Ribbon 渲染、`Deck.jammed` 态冻结位置、画圈拖拽含 `±π` 跨界与圆心死区 + 「一键卷回」无障碍按钮 | 真实 Apple Pencil 压感与悬停（`Device-Verification Pending`） |
| **E07 多形态与折叠屏适配** | 虚拟折角 `Simulator Verified`；原生 Duo `Simulator-Verification Pending` | 原生 iPhone 竖屏 + 原生 iPad 双栏实机截图、完备折角回滞区间与一次性合盖播放意图（遵守 B02） | 官方 iPhone Duo 系统模拟器（需新版宿主工具链）与真实折叠铰链 |
| **E08 机械音效、底噪、Tape DSP 与 Haptics Mock** | `Mock Verified` + `Build Verified` | 实时安全零分配本地 Tape DSP（精确旁路、峰值 ≤0.98、零 NaN）、静态底噪、卡带/棘轮短音、Core Haptics 事件记录器 | 真机扬声器/耳机听感与真实 Taptic Engine 震感（`Device-Verification Pending`） |
| **E09 后台独立时钟与系统控制** | `Build Verified` | 独立于 Metal 帧刷新的 5 秒检查点循环、Now Playing、远程命令与中断/路由监听 | 真机 10 分钟锁屏跨曲、来电与拔耳机实测（`Device-Verification Pending`） |
| **E10 双语、无障碍与开源合规** | `Simulator Verified` (双语/合规文件) | 根 `LICENSE` (MIT)、`ThirdPartyNotices.md`（含 Khronos Apache-2.0 归属与逐文件清单）、中英切换、5 项独立开关 | 真机 VoiceOver 实际读屏导航（`Device-Verification Pending`） |

---

## 三、一键复现命令

```sh
cd ios-cassette
Scripts/test-all.sh
Scripts/build-ios.sh "$(mktemp -d)"
```
