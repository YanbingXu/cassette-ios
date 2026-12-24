# V1.4 Gate B 验证报告（Phase 2 · Immersive Cassette）

- **日期**：2026-12-24
- **范围**：三期总规划第二期 `V01–V08`（真三维微透视相机与手势检视、6DoF 立体装退带动画、C-03 真实啮合三齿轮 + 金属飞轮传动、5 款自定义卡带壳材质 + 零冗余 Mixtape 编带器、沉浸专注模式、iPad 实时曲目队列）
- **验证环境**：Apple M4 Pro · macOS 15.7.4 · Xcode 26.3 (`17C529`) · iOS 26.2 SDK & Simulator Runtime

---

## 1. 交付清单（V01–V08）

| 编号 | 模块 | 关键文件 | 核心实现 |
|---|---|---|---|
| V01/V02 | 真三维微透视相机 & 检视手势 | `Materials/MaterialStudy.metal`、`Materials/MaterialRenderer.swift`、`App/PlayerController.swift`、`App/DeckPlayerScreen.swift` | 正交升级为微透视投影（`persp = 1 / max(0.55, 1 - depth/480)`），支持机身区域轻拖 3D 检视（yaw ±22° / pitch ±12°）与松手弹簧回正 |
| V03 | 6DoF 立体装退带仪式 | `Core/Mechanics.swift`、`Materials/MaterialStudy.metal` | 卡带入仓/退仓由纯 Y 轴平移升级为 Y + Z + Pitch 6DoF 立体斜插轨迹，与外翻玻璃仓门空间协同 |
| V04 | 高细节机身与侧边拨轮 | `Materials/MaterialScene.swift`、`Materials/MaterialStudy.metal` | 新增右侧边音量滚轮、卡带壳 5 颗微距螺丝、内部 PCB 芯片/电路走线与阴影层次 |
| V05 | C-03 精确啮合三齿轮与金属飞轮 | `Core/DriveTrain.swift`、`Materials/MaterialScene.swift`、`Materials/MaterialStudy.metal` | 左驱动轮（14T, r=8.4mm）↔ 中间惰轮（11T, r=6.6mm）↔ 右驱动轮（14T, r=8.4mm）节圆严格相切、反向精确齿比啮合，并新增右侧镀铬金属飞轮（`Part.flywheel`）与传动皮带 |
| V06 | 自定义卡带壳与零冗余 Mixtape | `Core/CassetteDesign.swift`、`Core/LibraryStore.swift`、`App/CassetteEditorSheet.swift` | 5 款物理卡带壳材质（Classic Brown / Matte Black / Vintage Cream / Studio Orange / Midnight Blue）+ 标签标题/艺人/强调色实时编辑；Mixtape 通过 `TrackRecord.sourceTapeID` 跨专辑引用原音频文件，零磁盘拷贝 |
| V07 | 沉浸专注模式 & iPad 队列工作台 | `App/DeckPlayerScreen.swift`、`Core/L10n.swift` | 新增顶栏 Focus 专注模式一键隐藏外围 UI 独享 3D 机身；iPad 双栏右侧新增 OLED 下方实时曲目横滑队列；底栏新增「定制卡带」入口 |
| V08 | Gate B 全量视觉与回归验收 | `Tests/CoreChecks.swift`、`Tests/CaptureMaterials.swift` | 新增 `DriveTrainKinematics` 齿比啮合断言、自定义卡带与零冗余 Mixtape 事务单测、6 组 Metal 离屏图与 iPhone 13 / iPad Pro 双模拟器实机截屏 |

---

## 2. 自动化与实机构建结果（严格证据分层）

| 验证类别 | 分层标签 | 结果 | 关键证据 |
|---|---|---|---|
| `Scripts/test-core.sh` | `Host Verified` | PASS | `ALL V1.4 CORE / PHYSICS / FOLDABLE / USDZ / DSP / STORE / DRIVETRAIN CHECKS PASSED`（含 14:11 齿比啮合 & 零冗余 Mixtape 校验） |
| `Scripts/test-audio.sh` | `Host Verified` | PASS | 多采样率锚点 + 非主线程无锁流式 `AVAudioSourceNode` + 立体声 `TapeDSP`（`meanDiff=0.0913`） |
| `Scripts/capture-materials.sh ... v1-themes` | `Host Verified` (Mac GPU) | PASS | `t01-silver.png`、`t01-inspect-3d.png`、`t01-6dof-insert.png`、`t01-shell-orange.png`、`b02-blue-silver.png`、`c03-transparent.png`（`d12=25.798, d13=32.686`） |
| `Scripts/build-ios.sh` (`iphoneos26.2`) | `Build Verified` | PASS | `** BUILD SUCCEEDED **`（arm64 真机无签名包） |
| `Cassette` + `CassetteUITests` (`iphonesimulator26.2`) | `Build Verified` | PASS | 双 Target 均 `** BUILD SUCCEEDED **` |
| iPhone 13 模拟器启动 & 渲染 | `Simulator Verified` | PASS | [iphone13-v14-home.png](simulator/iphone13-v14-home.png) |
| iPad Pro 11-inch 模拟器双栏工作台 | `Simulator Verified` | PASS | [ipad-pro-v14-workbench.png](simulator/ipad-pro-v14-workbench.png) |
| 真机物理震感 / 陀螺仪 / Apple Music DRM | `Device-Verification Pending` | 透明保留 | 未改变边界声明 |

---

## 3. 视觉证据索引

- Metal 离屏渲染：[t01-inspect-3d.png](themes/t01-inspect-3d.png) · [t01-6dof-insert.png](themes/t01-6dof-insert.png) · [c03-transparent.png](themes/c03-transparent.png) · [t01-shell-orange.png](themes/t01-shell-orange.png) · [t01-silver.png](themes/t01-silver.png) · [b02-blue-silver.png](themes/b02-blue-silver.png)
- 模拟器实拍：[iphone13-v14-home.png](simulator/iphone13-v14-home.png) · [ipad-pro-v14-workbench.png](simulator/ipad-pro-v14-workbench.png)
