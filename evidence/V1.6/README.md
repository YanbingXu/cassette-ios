# V1.6 Gate D 验证报告（Self-Audit Closure Sprint · G01–G06）

- **日期**：2026-12-24
- **目标**：针对 v1.5 自检扫描出的核心缺口完成全面收官升级：Metal PBR 接触阴影/螺丝 AO/玻璃斜向反光与刻度细节（G01）、A/B 面 180° 物理翻面装带仪式（G02）、`PhotosPicker` 系统相册自定义封面贴图（G03）、带架拖拽磁带入仓（G04）、7 条完整 `CassetteUITests` 端到端用例（G05）以及全量视觉与发布校验（G06）。

---

## 1. 交付与验证分层（严格诚实分层）

| 编号 | 能力 / 检查项 | 分层标签 | 结果与说明 |
|---|---|---|---|
| G01 | Metal PBR 接触阴影、螺丝 AO、玻璃斜向高光、磁带窗刻度与 `A/B` 标章 | `Host Verified` (Mac GPU) + `Simulator Verified` | [t01-silver.png](themes/t01-silver.png) · [t01-shell-orange-sideb.png](themes/t01-shell-orange-sideb.png) |
| G02 | A/B 面 180° 空间翻转装带仪式（`DeckMechanics.beginFlipSide` + OLED 翻面键） | `Host Verified` + `Build Verified` | `CoreChecks` 验证单次 apex 切面与回正；双端截屏可见 `↻ SIDE A` 交互胶囊 |
| G03 | `PhotosPicker` 自定义 1:1 专辑封面持久化（`LibraryStore.saveCustomCover`） | `Host Verified` + `Build Verified` | `CoreChecks` 验证 `custom-cover.jpg` 原子落盘与 `artworkVersion` 递增 |
| G04 | 带架专辑卡片 `.draggable(tape.id)` → 3D 机身 `.dropDestination` 吸附装带 | `Build Verified` | 双端无冲突编译通过，琥珀色高亮边框生效 |
| G05 | `CassetteUITests` 扩充至 7 条 E2E 用例（`test01`–`test07`） | `Build Verified`（宿主 Xcode 组件限制说明见下） | `-target CassetteUITests -sdk iphonesimulator` `BUILD SUCCEEDED`；本机 Xcode 26.3 因 `iOS 26.2` 平台组件未注册导致 `xcodebuild -scheme ... test` 报错 `Unable to find a destination`（属本机环境注册问题，非代码缺陷） |
| G06 | `Scripts/verify-release.sh` + `iphoneos26.2` + `iphonesimulator26.2` + 双模拟器实拍 | `Host Verified` + `Build Verified` + `Simulator Verified` | [iphone13-v16-home.png](simulator/iphone13-v16-home.png) · [ipad-pro-v16-workbench.png](simulator/ipad-pro-v16-workbench.png) |
