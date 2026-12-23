# iPhone 13 模拟器运行验证

2026-12-23 HKT。在 Apple M4 Pro 上创建项目专用的 Cassette iPhone 13 模拟器，运行 iOS 26.2 (23C52)。用户授权安装 Apple 官方 arm64 运行时，下载约 8.39 GB。应用为本地 Debug 模拟器构建，包标识 `local.cassette.smoke`。

| 操作 | 实际观察 |
|---|---|
| 启动模拟器、安装并打开 Cassette | 首次启动模拟器约 29 秒完成。App 启动后材质页可见，银色面板、窗片、双卷轴和三键成功出图。[正视截图](material-front.png) |
| 切到左 15° 并关闭窗片 | 侧面可见，窗片的反光消失，带盘仍可见。[交互截图](material-left-window-off.png) |
| 打开音频探针 | 显示「Metal 管线已创建」和橙色三角形 |
| 按播放，等待第一曲结束 | 界面显示曲 1、代次 1、48,000 Hz、0.395 s。未按下一曲的情况下，界面随后显示曲 2、代次 2、44,100 Hz、1.227 s |
| 曲 2 播放时按定位 0.5 秒，再按停止 | 定位后曲 2 的代次变为 3，时钟回到较早的位置并继续走。按停止后显示「已停止」。[诊断截图](audio-stop.png) |

复测修正了初版中缺失的「材质」标签图标。模拟器重新构建、安装和启动后确认新图标显示。

音频截图与读数来自模拟器中应用的节点时钟。扬声器实际输出、锁屏后台播放、音频中断与耳机路由未在本轮测量。iPhone 真机启动、音频与手感验收仍待进行。

## 复现

以 [T04 的模拟器构建命令](../T04/README.md) 生成 `$scratch/products/Debug-iphonesimulator/Cassette.app`。在已注册运行时上准备项目模拟器，然后运行以下命令。模拟器标识可从 `xcrun simctl list devices available` 获取。

```sh
xcrun simctl boot "$sim"
xcrun simctl bootstatus "$sim" -b
xcrun simctl install "$sim" "$scratch/products/Debug-iphonesimulator/Cassette.app"
xcrun simctl launch "$sim" local.cassette.smoke
# 看到材质页面后采图
xcrun simctl io "$sim" screenshot material-front.png
```
