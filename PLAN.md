# 实施计划 PLAN v1.1 · DECK-MAN 开源替代产品（Simulator-First）

相关文档：[MRD](MRD.md) / [PRD](PRD.md) / [项目总览](README.md) / [源码调研](source-review.md) / [开发交接](HANDOFF.md)

**状态**：v1.1（已吸收 GPT-6.3 Astra Ultra 独立复审意见，补齐 B01–B04、H01–H12 与 M01–M5 修订，待确认后执行）。在已建成的 v0.4 工程底座上增量演进，共分 **6 个里程碑（V1-M1 至 V1-M6）、14 个具有明确依赖关系与独立验收标准的工作包（P01–P14）**。

---

## 里程碑与关键依赖

```text
v0.4 已有底座
   │
   ├── V1-M1 (P01–P02): 授权审计 + 事务修复 + Universal/双语 + 双音源契约 + 高精度3D三主题 + IBL + 帧槽安全 + USDZ最小适配
   ├── V1-M2 (P03–P04): 封面异步提取与缓存身份 + 轮播/网格/列表带架 + 搜索 + 异步五格式真实解码导入
   ├── V1-M3 (P05–P06): XPBD 松弛长度求解器 + 动态 Ribbon + Deck 卡带状态 + 手指/Pencil 卷带与无障碍等价操作
   ├── V1-M4 (P07–P08): 原生 iPad/多形态布局 + 原生 Duo API 接入 + 虚拟折角回滞去抖与一次性播放意图
   ├── V1-M5 (P09–P11): Local/MusicKit/Mock 双音源与 E09 独立时钟 + 统一音频路由/底噪/Haptics Mock + 实时安全 Tape DSP
   └── V1-M6 (P12–P14): 全量自动化回归 + iPhone/iPad(/Duo) 正式主入口端到端验收 + 脱敏开源包干净复建
```

---

## V1-M1 · 工程底座加固、合规审计与高精度 3D 三主题（E01 / E02 / E04 / E07 / E10）

| 包 | 实施内容（含 Astra Ultra 复审前置项） | 必须具备的完成证据 |
|---|---|---|
| **P01 基础加固、授权审计与双音源契约** | 1. **逐文件许可审计（B04）**：创建 `LICENSE`（MIT 原创代码）、`ThirdPartyNotices.md` 与逐文件来源清单，优先核验现有 `pbrNeutralToneMapping` 来源。<br>2. **曲库事务缺陷修复（B01）**：候选索引提交成功后再更新内存、目录移动/索引提交恢复日志、索引损坏禁止静默覆盖为空库、删除先验路径后更索引、v0.4 旧索引迁移。<br>3. **前置双音源数据模型（H03）**：定义 `PlaybackSource`、可选 `duration`、`PlaybackProvider` 协议与缺失时长降级规则。<br>4. **Universal 与工具链预检（H04/B03）**：开启 `TARGETED_DEVICE_FAMILY = "1,2"` 与 iPad 横竖屏，共享单实例控制器防多窗口冲突；核验本机 Xcode/SDK/iPad/Duo 模拟器可用性。<br>5. **双语基础**：建立中英本地化 `L10n`。 | 事务故障注入测试全过（写失败/损坏保留/迁移/删除）；iPhone & iPad 原生分辨率启动截图；逐文件来源清单与工具链预检报告落盘。 |
| **P02 高精度 3D 三主题、IBL、帧槽安全与 USDZ 适配** | 1. 升级 [MaterialScene.swift](Materials/MaterialScene.swift) / [MaterialStudy.metal](Materials/MaterialStudy.metal)：深凹磁带仓、螺丝、联动齿轮、压带轮、磁头、透明磁带壳、带基条；实现 **T-01 银铝 / B-02 蓝银 / C-03 透明探索版**。<br>2. 实现 Diffuse Irradiance、Prefiltered Specular mip 与 BRDF LUT 实际参与着色；定义 C-03 多层透明绘制顺序与深度规则；视觉卷径改为**平方半径插值**（M03）。<br>3. **帧槽安全修复（H09）**：encoder 失败或未提交时立即归还信号量，覆盖 Ribbon/标签/主题生命周期。<br>4. **USDZ 最小适配（M04）**：输出节点/轴心/预算规范 + `ModelIO` 加载适配接口 + 自有最小样件（含缺节点/非法轴心/失败回退）。 | 三款六键机身正/斜视/开闭门/播停对照图 + C-03 透视无穿模检查；轮廓与丝印锚点零漂移检验；帧槽失败恢复压力测试；USDZ 合法/异常样件单测。 |

---

## V1-M2 · 封面映射、轮播带架与异步五格式导入（E02 / E03）

| 包 | 实施内容 | 必须具备的完成证据 |
|---|---|---|
| **P03 异步封面提取与缓存身份** | 提取本地音频内嵌封面并合成 3D 磁带标签纹理（严格限定本地/授权素材，遵守 B02）；缓存键绑定 `(sourceType, tapeID, artworkVersion, themeID)`，异步提交前校验装载实例 ID；限制解码分辨率与缓存容量，坏图/缺图/超限时回退复古程序标签；支持磁带壳风格切换。 | 同名不同封面换带、坏图/超大图、快速切带取消过期请求单测与模拟器 3D 截图。 |
| **P04 轮播带架、搜索与异步五格式导入** | 实现横向拟物专辑轮播（Carousel）+ 网格/列表切换 + 实时搜索；将文件探测、真实解码校验与复制移出主线程并支持取消与安全作用域释放；验证真实 MP3、M4A/AAC、独立 `.aac`、WAV、FLAC 与损坏样本。 | 五格式真实音频导入→解码→播放→跨曲→续播→重命名→安全删除端到端测试通过，附格式支持报告与模拟器截图。 |

---

## V1-M3 · XPBD 散带物理与手动/Pencil 卷带（E06）

| 包 | 实施内容 | 必须具备的完成证据 |
|---|---|---|
| **P05 XPBD 松弛长度求解器与 Ribbon 渲染** | 新增纯 Swift `Core/TapePhysics.swift`：固定时间步 + 受限子步 XPBD 求解器，定义**超过绷紧路径的松弛长度（slack length）**为收敛目标（H08），明确柔度、迭代次数与边界碰撞；Metal 新增动态 Ribbon 渲染通道（遵守 P02 帧槽生命周期）。 | 主机数值回归（不发散/无 NaN、松弛长度平滑归零、掉帧重置累积时间）+ Mac GPU 动态 Ribbon 渲染图。 |
| **P06 卡带状态、画圈卷带与无障碍等价操作** | 在 `Deck` 新增绑定装载实例的 `.jammed` 状态（冻结媒体位置、阻断 Play/远程/合盖播放，收带不改续播点，收回后回 `READY`）；实现手指/Pencil 共用卷轴角度追踪（含 `±π` 跨界、圆心死区、反向拖拽、取消、卡带中退带）+ 触发棘轮事件 + 「一键卷回」无障碍操作。 | 卡带互锁与手势边界单测通过；iPhone & iPad 模拟器完成「播放 → 触发散带 → 画圈收带 → 恢复播放」录屏与事件日志。 |

---

## V1-M4 · 多形态布局与折叠屏开合联动（E07）

| 包 | 实施内容 | 必须具备的完成证据 |
|---|---|---|
| **P07 自适应多形态与原生折叠接入** | 实现直板 iPhone 竖屏、原生 iPad 横竖屏（左轮播带架 + 右 3D 随身听与宽大卷带区）及折叠四形态布局；按系统版本可用性判断接入公开折叠 API（如 `onHingeChange` / 布局区域）。 | 横竖屏旋转、窗口尺寸变化与命中区测试；iPhone & iPad 模拟器截图；若本机有 Duo 模拟器则补原生测试，否则标 `Simulator-Verification Pending`。 |
| **P08 虚拟折角回滞去抖与一次性播放意图** | 实现完备区间 `Closed [0°,20°]`、回滞区 `(20°,75°)`、`Laptop [75°,130°)`、`Open [130°,180°]` 与显式 `Tent` 模式（H05）；合盖仅消费绑定 `(source, load, command)` 的一次性播放意图（B02：仅限本地音源及显式允许合盖播放，Apple Music 合盖进 `READY`）；Stop/Eject/换带/换源/卡带/中断/失败/重启均撤销意图。 | 连续角度扫描、边界抖动、快速开合、未备齐合盖与意图撤销单测；模拟器四形态切换与开合闭环录屏。 |

---

## V1-M5 · 双音源、独立后台时钟、统一音频图与 Tape DSP（E04 / E05 / E08 / E09）

| 包 | 实施内容 | 必须具备的完成证据 |
|---|---|---|
| **P09 双音源 Provider、跨音源竞态与 E09 集成** | 实现 `LocalAudioProvider`、`MusicKitProvider`（含本地化 `NSAppleMusicUsageDescription`、App ID/MusicKit 配置说明与全失败分支）与 `MockMusicKitProvider`（共用状态与失败契约）；串行协调层防跨音源迟到副作用（H06）；修预览期间远程暂停与滑出防重触；将媒体检查点独立于 Metal 帧刷新，区分跨曲失败与真实末曲自然结束（H07）；补齐 Now Playing 封面与远程控制所有权。 | 跨音源延迟启动/乱序 seek/A→B→A/无绘制后台时钟推进/第二曲失败保位/Mock 全失败路径单测通过；`iphoneos` 与 `iphonesimulator` 构建通过。 |
| **P10 统一音频路由、增强音效、底噪与 Haptics Mock** | 统一音乐、机械短音、底噪与 DSP 音频路由及会话所有权（H10）；补齐卡带堵转、棘轮、快卷呼啸、电机轻声与独立 **Static Noise**（限本地/模拟素材，明确后台总线策略）；新增可记录事件的 **Core Haptics Mock** 与 **Core Motion 可复放姿态序列**（M05）。 | 音频总线静默/后台抑制测试、模拟器真实出声校验、Haptics Mock 事件次数/强度/开关断言、Motion 序列滤波断言。 |
| **P11 实时安全本地 Tape DSP** | 在本地 PCM 路径插入预分配缓冲的实时安全 Tape DSP（软削波磁饱和、高频滚降 + Head Bump、Wow & Flutter、限幅器）；参数平滑过渡，seek/换曲/变采样率重置延迟线与滤波状态，实时回调零阻塞零分配。 | 离线 DSP 回归（旁路一致性、频响对比、调制范围、峰值不溢出、无 NaN、切换无爆音、跨采样率时钟误差 P50/P95/最大报告）。 |

---

## V1-M6 · 全量回归、正式入口双模拟器验收与开源交付（E09 / E10）

| 包 | 实施内容 | 必须具备的完成证据 |
|---|---|---|
| **P12 聚合自动化回归与正式播放器测试** | 提供 `Scripts/test-all.sh` 一键运行全部主机自动化回归，并新增基于**正式播放器路径**（而非仅 `AudioProbe`）的混合采样率跨曲与 60 秒媒体时钟误差回归。 | `Scripts/test-all.sh` 退出码 0，失败用例具备明确非零退出码，全套日志归档 `evidence/V1/`。 |
| **P13 正式主入口双模拟器端到端验收** | 在 **iPhone 模拟器**与 **iPad 模拟器**（及可用时的 Duo 模拟器）通过正式主播放器完成全量用户路径：三款机身、轮播搜索、五格式本地导入播停跨曲续播、散带画圈收带、虚拟折角四形态、Mock Apple Music、静噪与 Tape DSP、中英双语与无障碍语义审计（Accessibility Inspector）。 | 静态截图 + 动态录屏 + 命令/代次/媒体位置事件日志 + 本地音频输出验证，逐用例记录设备、运行时、配置与状态，归档 `evidence/V1/README.md`。 |
| **P14 脱敏开源发布包与干净目录复建** | 按白名单从独立 `ios-cassette/` 生成脱敏源码包（剥离个人路径、私人收藏导航、本地原始日志、账号令牌与未授权素材），核验 `LICENSE` / `ThirdPartyNotices.md` / 逐文件来源清单，在干净临时目录完成 `iphoneos` + `iphonesimulator` + 自动化测试复建，更新 `README.md` 与 `HANDOFF.md`（附统一 `Device-Verification Pending` 清单）。 | 干净目录复建成功日志、许可核验清单、最终交付报告。 |

---

# v1.3 – v1.5 三期总体演进计划（GPT-6.3 Astra 独立复审定稿 · 基线 `558ae35`）

> 历史 P01–P14 保留为 v1.1/v1.2 基线映射；从 v1.3 起采用 **三期 24 个工作包（S01–S08 / V01–V08 / O01–O08）+ 三道验收门禁（Gate A / Gate B / Gate C）** 增量推进，严格区分 `Host Verified` / `Build Verified` / `Mock Verified` / `Simulator E2E Verified` / `Device-Verification Pending`。

## 第一期（v1.3 · Reliable Player：交互稳固、真实听歌闭环与自动化 UI 回归）

| 包 | 目标与核心工作 | 必须具备的完成证据（DoD） |
|---|---|---|
| **S01 验收基线与可观测性** | 新增 `CassetteUITests` XCUITest Target 与共享 Scheme；为六键/带架/曲目/设置补齐稳定 `accessibilityIdentifier`；支持测试隔离曲库目录与启动参数；新增 `Core/PlaybackDiagnostics.swift` 结构化事件日志；停止 `Scripts/test-all.sh` 覆盖历史 `evidence/V1/themes`。 | 正式 App 可由自动化测试冷启动；iPhone/iPad 可识别六键与带架；历史证据目录不被覆盖。 |
| **S02 曲库并发事务与导入可靠性** | 为 `LibraryStore` 引入严格串行事务隔离（actor / 内部事务锁）与带 `txID` 的写前日志；导入分层（后台探测/临时目录准备 → 串行索引提交）；恢复失败保留日志并支持重试；消除关键保存静默 `try?`；统一强制验收 **MP3 / M4A / 独立 AAC / WAV / FLAC**（保留 CAF）。 | 导入同时保存检查点不丢索引；删除事务中断恢复通过；100 次并发混合事务压力测试通过。 |
| **S03 流式解码与实时安全 Tape DSP** | 用后台 `StreamingDecoder` + 固定容量预分配 SPSC `PCMBufferQueue`（≤32 MiB）替代主线程全曲 `decodeStereoPCM`；`AVAudioSourceNode` 实时回调无阻塞锁、无堆分配、无文件 I/O、无 Task 创建；首次内置演示专辑生成移出首屏主线程。 | 60 分钟长曲 PCM 缓冲固定不线性增长；60 秒混合采样率时钟误差 P95 ≤50 ms；稳态欠载为 0；DSP 100 次切换无 NaN。 |
| **S04 播放协调器与统一状态机** | 拆分 `PlaybackCoordinator` / `PlaybackSession` 串行化同/跨 Provider 异步操作（校验 `sourceID/loadID/commandID/trackInstanceID`）；`Deck.swift` 未知时长保留 `Duration?`（移除虚构 180 秒）；修复跨曲失败覆盖续播位置。 | 确定性乱序竞态矩阵（A→B→A、倒序 Seek、预览期远程暂停、跨曲失败保位）全绿。 |
| **S05 Apple Music 正式入口** | 新增带架 `Apple Music` 浏览/搜索/装带入口（`AppleMusicBrowser` + 可测试 `MusicCatalogClient`）；保持曲目索引对齐（缺失曲目显式不可播）；区分重复曲目实例；补齐 `Info.plist` 多语言授权说明。 | 模拟器全状态合同测试（无授权/拒绝/受限/无订阅/断网/缺曲/未知时长/恢复本地）全绿；真 DRM 保持 `Device-Verification Pending`。 |
| **S06 共享投影六键、手势与无障碍** | 建立 CPU/GPU 共享 `DeckProjection`（保证小屏按键命中区 ≥44×44 pt）；提取纯 Swift `WindingGesture` / `TransportGesture`（进死区清旧角、换带重置 `manualWindAngle`）；修复 iPhone 标题/状态截断与 iPad 窄窗适配。 | 六键连续 100 次无误锁；滑出取消不重触；换带不继承旧卷带角；VoiceOver 独立可达六键与一键卷回。 |
| **S07 封面缓存与真实听歌体验** | 新增 `ArtworkRepository`（区分 `fallback`/`embedded` 与内容摘要，彻底消除 3D 标签缓存键碰撞，限制并发与内存）；明确区分曲目时间与整带时间；支持进度条拖动定位、元数据自动读取、最近播放与收藏；隐藏工程诊断入口。 | 同名不同封面快速切带无错图；空库→导入→播停→拖动→退带→重启续播→重命名→删除全链路闭环。 |
| **S08 双模拟器 E2E 回归（Gate A）** | 在 iPhone 13 与 iPad Pro 模拟器运行 `CassetteUITests` 核心 UI 回归矩阵（冷启动、六键、换带、选曲、续播、散带卷回、折角、Mock AM、DSP 开关、旋转），结果归档 `evidence/V1.3/`。 | Gate A：4/4 主机回归 + 曲库并发压测 + 流式长曲音频验证 + 双 SDK 编译 + 双模拟器 UI E2E 全绿。 |

## 第二期（v1.4 · Immersive Cassette：DECK-MAN 级 3D 视觉质感、立体装带与自定义卡带）

- **V01** 统一毫米级三维机械 `SceneGraph` 与微透视 `DeckCamera`（CPU/GPU 门轴与投影统一）。
- **V02** PBR 8 类材质区分、接触阴影（AO）、仓门阴影联动与透明壳分层渲染优化。
- **V03** 三款机身高细节模块化几何构建器（凹入螺丝、键帽曲率与侧壁、C-03 电机/飞轮/皮带/真实啮合齿轮与 PCB 元件）。
- **V04** 6DoF 电影感三维装带/退带仪式（`positionXYZ + rotationQuaternion` 旋转入仓落座微回弹 + 带架拖拽吸附）。
- **V05** 真实齿数传动 `DriveTrain`、升级 XPBD 散带材质/扭转反射与精准棘轮反馈。
- **V06** 原创差异化能力：**自定义卡带外观**（壳色/卷轴/标签/手写体/A-B 面）与 **Mixtape 编辑器**（引用曲目不重复复制、C46/C60/C90 规格与翻面）。
- **V07** 沉浸式专注观察模式（手动旋转回正、双指缩放、iPad 队列工作台、Pencil 卷带区，三类手势严格隔离）。
- **V08（Gate B）** `3 主题 × 3 视角 × 6 状态 = 54` 场景自动化视觉基线与性能预算验收，归档 `evidence/V1.4/`。

## 第三期（v1.5 / OSS 1.0 · Flagship Open Source：USDZ 精模、社区扩展与真机闭环）

- **O01** 完整 6 键 + 机械节点 `USDZ-SPEC.md`、`chassis-v1.schema.json` 与真实最小 USDZ 样件校验器。
- **O02** `ChassisProvider`（`Parametric` + `USDZ`）正式精模渲染管线与无损回退。
- **O03** 原创旗舰精模 `R-04 Studio Reference`（含可编辑源工程与明确授权；未就绪前保持 `Pending`）。
- **O04** 数据驱动社区扩展模板（`StarterTheme` / `StarterCassette` / `StarterChassis`）与完整开发者文档。
- **O05** 逐文件 `PROVENANCE.json` / `ASSET-MANIFEST.json`、固定第三方上游 SHA、`PRIVACY.md` / `SECURITY.md` 审计。
- **O06** GitHub Actions CI 工作流与白名单干净目录复建发布脚本 `Scripts/verify-release.sh`。
- **O07** 真机 14 项验收矩阵（D01–D14：真 Apple Music DRM、10 分钟锁屏、蓝牙路由、Core Haptics、Core Motion、Pencil、VoiceOver、30 分钟温升）；无真机条件项诚实保留 `Device-Verification Pending`。
- **O08（Gate C）** 中英文 README、动态演示、Issue/PR 模板与独立授权后的公开 `v1.5.0`（OSS 1.0）发布。
