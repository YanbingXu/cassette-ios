# iOS 磁带随身听｜源码阅读与移植决策

[GitHub 私密收藏](https://github.com/stars/YanbingXu/lists/ios-audio-graphics) 便于找项目。下文链接锁定提交，便于复查代码。两者均通过 GitHub API 静态阅读，没有 clone、构建、运行、真机测试或复制第三方资产。

| 参考版本 | 适合借鉴 | 不宜照搬 |
|---|---|---|
| [F1reC/tape-shelf](https://github.com/F1reC/tape-shelf/tree/d320d03b2842926728d26d6ac9561d77b8df7e06) `d320d03b2842926728d26d6ac9561d77b8df7e06` | 装带编排、互锁、卷径、动态仪表 | DOM 输入、Web Audio 时钟、整套场景 |
| [metal-by-example/metal-4-basics](https://github.com/metal-by-example/metal-4-basics/tree/fce3e152dede29d67bbe62caa173636472297265) `fce3e152dede29d67bbe62caa173636472297265` | Metal 资源绑定、PBR、IBL | 海岛场景的透明处理与逐次启动预滤波 |

**建议先做一个面板局部**。同时展示拉丝铝板、一块透明窗、两个卷轴和一只可锁止按键。它能暴露材质通道错误、玻璃遮挡、运动跳变和按压手感四类问题。先用本地音频和普通 iPhone 验证。

## 1 · Tape Shelf 如何把卡座做得像一件实物

### 光照、表面与视差

- [main.js L49–81](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/main.js#L49-L81) 设置 WebGL 抗锯齿、像素比上限 2、sRGB 输出和 Neutral Tone Mapping，曝光 0.92。RoomEnvironment 经 PMREM 预滤波后提供反射，强度 0.42。半球光、暖主光、冷补光和照向架子的聚光灯分工。主光用 2048² PCFSoft 阴影，阴影相机包围的是整套陈列架。随身听可把投影范围收紧到按键和门框，先比较接触阴影与烘焙 AO。
- [main.js L130–156](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/main.js#L130-L156) 先推进动画和交互，再做指针视差与扬声器响应，最后渲染。鼠标视差受 reduced motion 条件限制。手机建议固定机身，低通滤波后的姿态只旋转灯光环境，触摸命中保持稳定。
- [textures.js L103–120](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/textures.js#L103-L120) 与 [deck.js L144–165](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/deck.js#L144-L165) 用水平细纹与面板印刷合成颜色贴图。金属面板 metalness 0.88、roughness 0.36，镀铬件 1、0.12。纹理 aniso 16 是采样过滤，不能生成各向异性高光。试验时先固定相机，扫动条形灯，比较颜色条纹、方向性粗糙度、各向异性 BRDF 三档。只改直接光 BRDF 时，IBL 主导的场景仍可能缺少拉伸高光。
- [deck.js L217–225](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/deck.js#L217-L225) 把透明盒体放在门框前，材质 opacity 0.2、roughness 0.03、clearcoat 1、关闭深度写入。窗内需要真实深度间隔。近景先用单层窗片，避免封闭薄盒前后面重复混合。折射与多层玻璃等画质对照之后再加。

### 从手指到装带

1. [flow.js L111–180](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L111-L180) 射线选取命中对象，从 userData 读交互类型。pending 区分点击与拖动，旋钮值变化触发音效。[deck.js L325–336](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/deck.js#L325-L336) 给小拨杆额外做不可见的盒状命中区。iOS 版可用逆投影视线与零件局部包围盒求交，优先取未被门板遮挡的最近目标。
2. [flow.js L203–253](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L203-L253) 开门 420 ms，使用带过冲的 outBack；闭门 240 ms，加速至锁止后播放关门声。路径点依据门的局部坐标生成，磁带先绕开盒体再旋入，无需碰撞求解器。
3. [flow.js L254–313](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L254-L313) 开始时就请求音频，已有磁带时新带先停到侧面，同步退旧带。取带时从盒子挂到场景，空盒回架和磁带转向并行。随后挂到门节点，落座、轻微回弹、合门、等待音频、恢复进度，最后触发播放。[flow.js L316–359](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L316-L359) 退带时保存位置。
4. **跨项目移植陷阱**。Three.js attach 保持世界姿态，[Entity.swift L29–49](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Entity.swift#L29-L49) 的 addChild 只重设父子关系。换父前缓存旧世界矩阵 W，换父后写入 `local = inverse(newParentWorld) × W`，再插值到落座位置。避免在铰链祖先上使用非均匀缩放。验收时抓换父前后同一时刻的四角世界坐标，应该重合。
5. **异步失败**。源码先设置 loaded 再等待 infoP，catch 后仍可能执行末尾 play。建议把“物理入仓”和“音源可播”分成两个状态，每次换带生成递增 ID，旧请求完成后不得改变新带。失败应保留已入仓、可退带的状态，释放播放键。

### 互锁与触感

[flow.js L361–407](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L361-L407) 先有按下和声音，再判断能否锁止。[deck.js L368–413](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/deck.js#L368-L413) 负责键帽运动、拨杆、表针、计数器进位和主轴联动。

| 输入 | 源码行为 | iOS 建议 |
|---|---|---|
| 未通电、空仓、开门或忙时按 Play | 短按后回弹，默认 150 ms | 保留反馈，不发播放命令 |
| Play、FF、REW | 释放其他走带键与暂停键，当前键锁止 | 互斥枚举，连续按同一键保持幂等 |
| Pause | 仅 play 状态允许切换，可与 Play 共存 | 独立暂停标志，避免 Pause 释放 Play |
| Stop | 释放所有走带键并解除暂停 | 取消未提交的播放请求 |
| Eject | 忙时回弹，有带时走退带流程 | 连按不得产生多个退带任务 |

键帽用 [util.js L5](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/util.js#L5) 的一阶响应 `x += (target-x)·(1-exp(-k·dt))`，压下 k=38、释放 k=26，Z 位移 −0.42x 并绕 X 轴转 0.06x 弧度。达到 90% 行程约 61/89 ms。VU 指针另用速度与阻尼积分。建议把触觉和机械短音放在键帽越过卡扣的一次性事件上，松手音与锁止音分开。[audio.js L468–510](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/audio.js#L468-L510)、[audio.js L565–600](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/audio.js#L565-L600) 用滤波噪声和音调瞬态合成机械声，可用自录采样替换。

### 卷轴与时钟

- [audio.js L223–319](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/audio.js#L223-L319) 以带速倍率为状态，快卷目标为 max(24, 时长秒数/6)，用起末速度平均值积分位置，到边界自动停机。[audio.js L331–376](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/audio.js#L331-L376) 只在正向低于 2.5 倍等条件成立时播放音乐，快卷有独立呼啸声。稳速时估算偏差超过 0.35 秒会重启音源。这是网页播放器的纠偏策略。
- [flow.js L461–464](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L461-L464) 用 real 更新走带，[flow.js L521–535](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L521-L535) 用进度改卷径，再用动画 dt 旋转卷轴并把相同增量交给主轴。[cassette.js L150–170](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/cassette.js#L150-L170) 令 Δ=R²−r₀²，左半径 √(R²−pΔ)，右半径 √(r₀²+pΔ)，角速度 v/r 限幅到 ±26 rad/s。[flow.js L428–434](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/flow.js#L428-L434) 用右卷径相对变化驱动机械计数器，表显不会与秒数线性对应。
- **可复算的偏差**。[main.js L147–178](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/main.js#L147-L178) 将动画 dt 限到 50 ms。若稳定播放时一帧间隔 200 ms，音频模拟前进 200 ms，转角只积分 50 ms。按 [cassette.js L9](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/src/cassette.js#L9) 的 v=4.76 和近似固定 r=1.1，少转约 0.65 rad，即 37°。这是公式推算，未在浏览器复现。
- **改法**。令整面磁带时长 T、位置 p=t/T、线速 v，长度 L=vT。按同一观察方向，左、右角位移量分别为 `2L(R−rL)/Δ`、`2L(rR−r₀)/Δ`，由对长度积分 1/r 得到。模型轴向决定符号。用 Double 计算并对 2π 取余后送 GPU。整面专辑跨曲目时累计上一曲时长。暂停、seek、恢复都由播放位置重建，快卷可只对显示做抗混叠。带长、卷径固定而专辑时长不同，相当于改变虚拟带厚，第一版接受这个近似。

## 2 · Metal 4 Basics 从 USDZ 到 drawable

### 加载和资源绑定

- [App.swift L19–37](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/App/App.swift#L19-L37) 检查系统版本和 supportsFamily(.metal3)，按源码选择 Metal4Renderer 或 Metal2Renderer。README 使用 Metal 3/4 的说法，旧文件实际叫 Metal2Renderer。[MetalView.swift L25–41](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/App/MetalView.swift#L25-L41) 用 UIViewRepresentable 包住 MTKView。可以移用视图边界，注意多次 updateUIView 不要重复初始化资源。
- [Scene.swift L181–271](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Scene.swift#L181-L271) 通过 Model I/O 加载，整理顶点布局、生成正交切线、取 t=0 的局部矩阵、按父子关系挂接。[Entity.swift L22–60](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Entity.swift#L22-L60) 提供层级遍历与命名查找。保留 DoorPivot、PlayKey、ReelL、ReelR 等命名节点，导入时一次定位并校验轴心。机械曲线自行驱动，代码未提供完整 USD 动画播放器。
- [Metal4Renderer.swift L129–191](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L129-L191) 加载 Island.usdz 和 Beach.hdr，环境强度 3，放一个占位灯。逐材质建 PSO，常量和纹理 GPU Resource ID 打包进 material buffer。[Metal4Renderer.swift L194–207](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L194-L207) 把场景资源、常量、材质和 IBL 加入 residency set。动态更换封面时要同时更新材质引用和驻留集合，旧纹理留到引用它的帧完成。
- [Metal4Renderer.swift L212–278](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L212-L278) 和 [PBR.metal L37–57](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L37-L57) 用函数常量特化顶点属性、贴图开关、UV 集合、IBL 和 alpha 模式。首版可按顶点布局、贴图掩码、UV、透明类型及目标格式缓存 PSO。专辑封面内容变化无需重编译。传统路径见 [Metal2Renderer.swift L110–140](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal2Renderer.swift#L110-L140)、[Metal2Renderer.swift L280–318](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal2Renderer.swift#L280-L318)。

### IBL 预计算与着色

1. [ImageBasedLight.swift L88–114](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/ImageBasedLight.swift#L88-L114) 和 [IBL.metal L269–310](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/IBL.metal#L269-L310) 通过计算核把经纬 HDR 转 cubemap，建立预滤波环境和 BRDF LUT。源立方体边长 min(512, HDR 高度/2)，漫反射 32，LUT 512。配置的镜面、漫反射、LUT 采样数分别为 1024、2048、512。
2. [ImageBasedLight.swift L184–235](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/ImageBasedLight.swift#L184-L235) 镜面生成 5 级，粗糙度 0、0.25、0.5、0.75、1，完成后 signal readyEvent。固定摄影棚可离线打包三项输出，运行时只加载。预计算和运行时必须统一立方体朝向、粗糙度映射、LUT 坐标和有效 mip 数。换灯时比较同角度的镀铬球和粗糙度渐变球。
3. [Scene.swift L59–136](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Scene.swift#L59-L136) Base Color 和 Emissive 走颜色语义，其他数据贴图走 raw。[PBR.metal L293–328](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L293-L328) 金属度取 B、粗糙度取 G、透明度贴图取 A，AO 取 R。独立单通道 R 贴图按此采样可能读错，导出时统一 ORM 或明确记录 swizzle。同一 MDLTexture 同时作为颜色和数据时，也要注意缓存只按对象标识索引。
4. [PBR.metal L242–281](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L242-L281) 用顶点切线与 handedness 生成 TBN，缺失时用屏幕导数重建。[PBR.metal L507–526](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L507-L526) 法线与切线都乘 normalMatrix。若做非均匀缩放，建议切线乘模型线性部分，法线用逆转置，再正交化。对拉丝件优先输出稳定切线，避免镜像 UV 造成接缝。
5. [PBR.metal L332–399](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L332-L399)、[PBR.metal L446–503](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L446-L503) 和 [PBR.metal L563–655](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L563-L655) 使用 GGX、Schlick、Lambert。金属度把 F0 从 0.04 插值到基色，压低漫反射。粗糙度平方给直接光 GGX，感知粗糙度直接映射镜面 LOD。LUT 用 N·V 和粗糙度查询。AO 先衰减间接光，再累加直接光与自发光。最终逐片元做 Khronos PBR Neutral，曝光硬编码 1，输出预乘 alpha。注意纯黑基色会跳过漫反射与镜面累加，黑塑料建议明确区分 unlit 并保留介电高光。

### 每帧命令与三个需修改处

[Metal4Renderer.swift L310–363](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L310-L363) 更新相机与帧常量，[Metal4Renderer.swift L365–406](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L365-L406) 遍历每个 submesh 生成 draw call 并排序，等待 IBL、绑定环境资源。[Metal4Renderer.swift L408–458](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L408-L458) 设置深度、顶点与实例地址、PSO 和材质，索引绘制，等待 drawable，提交、通知、呈现并写帧完成值。主体为前向绘制，未见独立动态阴影 pass。

| 问题 | 源码证据 | 项目处理 |
|---|---|---|
| 透明窗变成镂空 | [Metal4Renderer.swift L149–155](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L149-L155) 针对树叶强制 blend → mask，[PBR.metal L646–653](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L646-L653) 丢弃或设为完全不透明 | 根据材质语义分 opaque、mask、window。先渲染不透明，再画窗，深度测试开、写入关。窗色按预乘 alpha 混合，镜面反射独立保留。需要正确 HDR 合成时先线性混合再统一 tone map，比较中间色缓冲的带宽成本 |
| 环境反光固定 | [Metal4Renderer.swift L352–359](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L352-L359) 传单位矩阵，[PBR.metal L446–456](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/PBR.metal#L446-L456) 两种环境采样都乘旋转 | 设备相对姿态转换为环境采样的逆旋转，统一坐标基，校验左右倾斜方向。选择固定相机，绕开示例自动运镜 |
| 帧资源过早复用风险 | [Metal4Renderer.swift L317–335](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L317-L335) 等待后递增索引；[Metal4Renderer.swift L452–458](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Engine/Metal4Renderer.swift#L452-L458) 用递增后的值 signal | 三槽时，第 4 帧将复用第 1 帧的槽 1，等待值却是 3−3=0，且未处理 8 ms 等待超时。每槽保存最后提交值，确认完成才 reset，超时跳帧。这是静态推断的风险，不代表已观测到故障 |

## 3 · 实施顺序与验证

| 顺序 | 最小交付 | 判定方法 |
|---|---|---|
| 1 | 单一 Metal 后端、原创面板、卷轴和可切换窗片 | 固定曝光下逐档切换粗糙度，比较有窗/无窗，黑塑料仍有边缘高光，标签不被裁剪 |
| 2 | 不依赖 UIKit 的 Transport 和 ReelPose | 同一播放位置用 30/60/120 Hz 三种时间序列求值，角度模 2π 一致。验证 rL²+rR² 恒定、零时长、端点、换曲与 seek |
| 3 | 门铰链、换父、按钮、短音和触觉 | 空仓按键、双击退带、装带失败、退带后旧音源才就绪。每次操作只能有一次锁止和一次声音 |
| 4 | 接入真实音频时钟与 GPU 调试 | 后台停止绘制，回前台从播放快照恢复。用帧捕获看玻璃深度状态、纹理通道和资源驻留，给 GPU 制造负载验证三槽复用 |
| 5 | 选择性升级 | 先比较条形灯 + 粗糙度纹理和真正各向异性，再决定是否做折射、散带物理、第二后端 |

建议数据流为：输入 → 机械状态机 → 音频命令。播放器回报曲目、实际位置、速率、代次 → 机械姿态快照 → 渲染。触觉与短音消费一次性机械事件。相机、灯光和掉帧都不能反向推进播放时间。

## 4 · 授权与维护

- [Tape Shelf 根许可](https://github.com/F1reC/tape-shelf/blob/d320d03b2842926728d26d6ac9561d77b8df7e06/LICENSE) 为 MIT。移植有实质内容的代码时保留原版权与许可。外部字体、库另核。
- [Metal 4 Basics 根许可](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/LICENSE) 为 Apache-2.0。保留适用声明、提供许可副本并标明修改。[Shaders/LICENSE L1–3](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Sources/Shaders/LICENSE#L1-L3) 单列 Holger Dammertz 的 radicalInverse_VdC 相关部分为 CC BY 3.0。[Models/LICENSE L1–9](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Resources/Models/LICENSE#L1-L9) 海岛和宝箱为 CC BY 4.0。[Environments/LICENSE L1–5](https://github.com/metal-by-example/metal-4-basics/blob/fce3e152dede29d67bbe62caa173636472297265/Metal4Basics/Resources/Environments/LICENSE#L1-L5) 海滩 HDRI 为 CC0。建议使用原创机身与灯棚并单独登记所用 Shader 来源。
- 收藏列表只做导航，评审以本文 SHA 为准。改动时用 GitHub Compare 对照新旧提交。需要 Xcode 断点、GPU Capture、浏览器交互回归时再按需取相应源码和资源。

