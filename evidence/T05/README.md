# T05 · 动态材质、各向异性高光与姿态环境反射

2026-12-23 HKT，Apple M4 Pro Metal 离屏验证（950 × 1050，BGRA8 sRGB，4× MSAA）。

## 验证对照

| 画面 | 文件 | 说明 |
|---|---|---|
| 方向性粗糙度（正视） | [dir-roughness-front.png](dir-roughness-front.png) | 各向同性 GGX + 方向性粗糙度纹理 |
| 各向异性 GGX（正视） | [aniso-ggx-front.png](aniso-ggx-front.png) | Anisotropic GGX + 弯折法线环境反射 + Khronos PBR Neutral Tone Mapping |
| 姿态左倾（-18° / -10°） | [tilt-left.png](tilt-left.png) | 仅旋转环境光照矩阵，机身、丝印与触区位置固定 |
| 姿态右倾（+18° / +10°） | [tilt-right.png](tilt-right.png) | 对比左倾，拉丝面板与窗片高光显著移动 |
| 隐藏窗片（各向异性正视） | [aniso-window-off.png](aniso-window-off.png) | 不透明层写深度，窗片关闭深度写入并保留 Fresnel 反射 |

## 实测指标

- 原始日志：[capture.log](capture.log)
- `brdf_panel_diff = 4.035`（两种 BRDF 在拉丝铝区产生可测高光差异）
- `tilt_highlight_diff = 24.146`（左右倾斜环境下高光显著滑动）
- `bg_silhouette_diff = 0.0000`（机身轮廓与文字位置零漂移）
- 帧槽安全复用：`MaterialRenderer` 使用 3 槽 Uniform 环 + `DispatchSemaphore(value: 3)` + `commandBuffer.addCompletedHandler` 释放，超时跳帧不覆盖 GPU 在途数据。
- 姿态控制：[MotionController.swift](../../Materials/MotionController.swift) 接入 `CMMotionManager` 相对姿态 + 低通滤波 + ±22° 限幅，遵循系统 `Reduce Motion` 与用户独立开关；无传感器（模拟器）提供手动倾斜滑块。

## 仍待真机验收项

- iPhone 13 真机倾斜短片与 Xcode GPU Frame Capture 核验（设备到位后补录）。
