# 开发交接记录（v1.7.0-rc1 · 全缺口补齐收官版）

**2026-12-24 已完成 v1.7 终极补齐（`P01–P03`）：落地真 A/B 双面曲目表 + Mixtape A/B 自由分面 + C46/C60/C90 规格（3D 标签实时印刷）、新增 `CassetteWidget` 桌面卡带小组件（`WidgetKit` `systemSmall`/`systemMedium` 双平台编译通过）、抽离 `LibraryCoordinator` 瘦身 `PlayerController` 并升级 GitHub Actions CI。**

| 项目 | 当前值 |
|---|---|
| 产品基线 | [MRD v1.1](MRD.md)、[PRD v1.3](PRD.md)、[PLAN v1.3](PLAN.md)（三期 24 包 `S01–S08 / V01–V08 / O01–O08`） |
| 开源许可 | 原创代码 [LICENSE](LICENSE)（MIT），第三方着色器/参考归属见 [ThirdPartyNotices.md](ThirdPartyNotices.md) |
| 验证结果 | `Scripts/verify-release.sh`（15 项开源治理文件 + 零路径泄漏 + JSON 校验 + Core/Audio/USDZ 回归）与 `Scripts/test-metal.sh` 全绿；`iphoneos26.2`、`iphonesimulator26.2` 与 `CassetteUITests` 均 `BUILD SUCCEEDED` |
| 核心证据入口 | [V1.7 报告](evidence/V1.7/README.md) · [V1.6 Gate D 报告](evidence/V1.6/README.md) · [V1.5 Gate C 报告](evidence/V1.5/README.md) · [远端仓库](https://github.com/YanbingXu/cassette-ios) |
| 下一阶段 | 私有仓已达 **OSS 1.0 发布候选（`v1.5.0-rc1`）**；待用户明确授权后可转为 Public、打 `v1.5.0` Tag 发布，或在有真机/3D 美术资源后按需补齐 `D01–D14` 与 `R-04 Studio Reference` USDZ 精模 |
| 保留待验项 | 原生 iPhone Duo 系统模拟器（`Simulator-Verification Pending`）；Apple Music 真曲 DRM 播放、物理 Core Haptics 震感、真陀螺仪、真机 10 分钟锁屏/发热与 VoiceOver 实机读屏（`Device-Verification Pending`） |

## 历史进度记录

| 版本与日期 | 里程碑 | 状态与证据 |
|---|---|---|
| v0.4 · 12-23 | M0–M6 直板本地随身听候选版 | 主机回归、双 SDK 构建与 iPhone 13 模拟器启动通过（[M6 报告](evidence/M6/README.md)） |
| v1.1 · 12-23 | V1-M1–V1-M6 DECK-MAN 开源替代版（Simulator-First） | 全部 14 个工作包核心落地，双模拟器验证通过（[V1.1 报告](evidence/V1/README.md)） |
| v1.2 · 12-24 | R01–R06 验收整改 + 深色沉浸式 UI + 直接 3D 按键 + 稳定性修复 | 实时立体声 DSP、按键深度裁剪修复、Swift 6 回调隔离修复、GitHub 私有仓建仓推送（[V1.2 报告](evidence/V1.2/README.md)） |
| v1.3 · 12-24 | **一期 Reliable Player（`S01–S08`）** | 并发安全 `LibraryStore`、1 MiB 无锁流式 `TapeAudioEngine`、未知时长修正、正式 Apple Music 浏览器、共享投影与 `CassetteUITests`（[V1.3 报告](evidence/V1.3/README.md)） |
| v1.4 · 12-24 | **二期 Immersive Cassette（`V01–V08`）** | 真三维微透视与手势检视、6DoF 立体装带、C-03 精确啮合三齿轮 + 飞轮、5 款自定义卡带壳 + 零冗余 Mixtape、Focus 模式与 iPad 实时队列（[V1.4 报告](evidence/V1.4/README.md)） |
| v1.5.0-rc1 · 12-24 | **三期 Flagship Open Source（`O01–O08`）** | USDZ 12 节点规范 & `ChassisProvider`、完整开发者/扩展文档、MIT/隐私/安全/溯源审计、GitHub Actions CI、`verify-release.sh` 与 `D01–D14` 透明矩阵（[V1.5 报告](evidence/V1.5/README.md)） |
| v1.6.0-rc1 · 12-24 | **自检缺口收官版（`G01–G06`）** | PBR 接触阴影/螺丝 AO/玻璃反光与刻度、A/B 面 180° 翻面装带、`PhotosPicker` 自定义封面、拖拽入仓与 7 条 `CassetteUITests`（[V1.6 报告](evidence/V1.6/README.md)） |
| v1.7.0-rc1 · 12-24 | **终极补齐版（`P01–P03`）** | 真 A/B 双面曲目表 + Mixtape A/B 分面 + C46/C60/C90 规格、`CassetteWidget` 桌面小组件、`LibraryCoordinator` 抽离与 CI 升级（[V1.7 报告](evidence/V1.7/README.md)） |
