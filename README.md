# Cassette · Open-Source Virtual Cassette Player for iOS & iPadOS

**DECK-MAN 的开源替代产品 · v1.1 规划 · 原创代码 MIT License · Simulator-First 端到端闭环**

> 把一张专辑放进实时 3D 渲染的虚拟磁带随身听：在原生 iPhone 与 iPad 上挑选磁带、观察压带轮与齿轮联动、在透明探索版机身上透视机械结构、遭遇散带时亲手卷回。

本项目采用独立名称、原创工业设计、原创代码与合规素材，与 DECK-MAN 及 Sony 无任何官方关联。

先读 [市场与开源需求 MRD](MRD.md)，再看 [产品需求 PRD](PRD.md) 与 [实施计划 PLAN](PLAN.md)。技术调研与参考源码见 [source-review.md](source-review.md)，当前真实工程进度见 [HANDOFF.md](HANDOFF.md)。

---

## 计划核心特性（v1.1）

- **3 款内置原创复古机身（混合 3D 资产路线）**：
  - **T-01 Classic Silver**：银色拉丝铝合金、深色透明窗、橙色 Play 键。
  - **B-02 Retro Blue-Silver**：经典蓝银双色金属漆面与高对比度按键。
  - **C-03 Transparent Edition**：半透明探索外壳，直接透视内部齿轮、压带轮、主轴与磁头联动。
  - **USDZ 扩展规范**：v1.1 以高精度参数化 3D 机械件为正式交付路径，同时交付 USDZ 节点/材质规范与 Model I/O 最小适配接口（面向最终用户的任意外部 USDZ 导入另行规划）。
- **高拟真 Metal 实时渲染**：PBR + 预滤波摄影棚 IBL（Diffuse / Specular / BRDF LUT）+ 各向异性 GGX 拉丝金属 + Tone Mapping + Fresnel 透明观察窗 + 姿态动态反光（真机 Core Motion / 模拟器序列注入与手动调节）。
- **完整玩法与物理模拟**：
  - 媒体位置解析双卷轴（避免逐帧积分累计误差，视觉卷径采用平方半径插值保持面积约束）。
  - **XPBD 柔性磁带散带物理** + 手指 / Apple Pencil 旋转卷轴手动收带（并配无障碍等价操作）。
  - **多形态与折叠屏交互**：支持直板 iPhone、原生 iPad 横竖屏、应用内虚拟折角四形态（Closed / Open / Laptop / Tent），并接入系统公开折叠 API（原生 Duo 模拟器验证取决于宿主工具链）。
- **双音源与复古声音系统**：
  - 本地音乐（MP3 / M4A / AAC / WAV / FLAC 事务导入、专辑轮播带架、实时搜索、本地封面映射 3D 磁带标签、每盘独立续播）。
  - Apple Music（`MusicKit` 生产适配器 + 模拟器 Mock 闭环；遵循 Apple 4.5.2，Apple Music 磁带合盖后进入待机，由用户显式播放）。
  - 独立机械音效 + 静态底噪开关 + 可选本地 **Tape DSP**（磁饱和、高频滚降、Wow & Flutter，默认关闭）。
- **双语、无障碍与独立效果开关**：中英双语切换、Accessibility 语义审计与 Reduce Motion；动态反光、机械音效、静态底噪、Tape DSP、触觉反馈 5 项独立可控。

---

## 验证策略与当前状态

- **统一状态口径**：严格区分 `Simulator Verified`、`Mock Verified`、`Build Verified`、`Simulator-Verification Pending` 与 `Device-Verification Pending`（详见 [MRD.md](MRD.md) §5）。
- **当前状态**：已完成 v0.4 工程底座（纯 Swift 状态机、解析卷轴、本地持久化、T05 动态 PBR、基础六键 Metal 机身与 iPhone 13 模拟器启动）；**v1.1 规划已吸收 GPT-6.3 Astra Ultra 独立复审修订，待确认后按 [PLAN.md](PLAN.md) 启动 V1-M1 实施**。
