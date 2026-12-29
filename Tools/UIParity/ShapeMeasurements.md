# 基础图形首次测量

本文保留修复前的读数与采集方法。最新结果见 [Windows 与 Linux 修复前后对比](ShapeFixes.md)。

2026-12-29 · 以 Windows 和 Linux 的 CrossSwift 输出为对比对象，macOS 和 iOS 的系统 SwiftUI 为参照。所有结果来自测试图形本身。保留当前渲染行为，未修改渲染器或更新 Golden。

用 [10 项行为和颜色检查](ShapeAcceptance.md)判断样本是否满足指定条件，再查逐像素差异。移除示例的条件编译后重新采集，6 组共 36 帧窗口或控件图与首次采集逐像素相同。单独的 macOS 离屏填充页有 32 个像素变化，最大通道差值为 1。示例的单图形模式使用同一张离屏画布的原始裁图，不为每个单元另起一次渲染。

## Windows 与 Linux

同一份 [SwiftUI 样本](Examples/ProbeApp/Shapes/ShapeChart.swift) 由两端的 `NativeRenderer` 与 `NativeAPIViewBackend` 挂载。每端各有两张 304 × 672 逻辑单位的画布，共 96 个样本。每页在独立进程中启动，稳定后取三帧，要求三帧解码后的像素完全相同。

**对齐物理像素的实验**使用 Windows 150% 原生缩放和 Linux GTK 1×。Linux 在创建图形前将尺寸、半径和线宽都乘 1.5。两端画布都是 456 × 1008 px，无截图缩放或插值。这个实验用于隔离栅格化差异，Linux 原生倍率结果另列。

| 对齐后的样本 | Windows 1.5× | Linux 1×，几何 ×1.5 | 两格不同像素数 |
| --- | ---: | ---: | ---: |
| 黑色 Rectangle，宽 × 高 | 84 × 60 px | 84 × 60 px | 0 |
| 蓝色 Rectangle，中心 sRGB | #3366CC | #3366CC | 0 |
| 白底 50% 黑色，中心 sRGB | #7F7F7F | #7F7F7F | 0 |
| 圆弧圆角，目标 15 px，混色像素数 | 89 | 115 | 115 |
| Circle，中心轴宽 × 高 | 83.906 × 60 px | 83.949 × 60 px | 226 |
| 目标 0.75 px 的矩形描边，左边 | 0.875 px | 0.753 px | 284 |
| 目标 1.5 px 的矩形描边，左边 | 1.000 px | 1.502 px | 560 |
| 目标 3 px 的矩形描边，左边 | 3.000 px | 3.000 px | 0 |
| 横纵各偏移 0.5 px 的矩形，AA 开启 | 288 个混色像素 | 288 个混色像素 | 0 |

- 目标 0.75 px 时 Windows 左、上、右、下分别约为 0.875、1.000、0.875、0.749 px。目标 1.5 px 时四边均为 1.000 px。应分别测量每条边。
- 96 格中 12 格完全相同。填充与描边页有 12,222 / 459,648 个像素不同，圆角页有 5,300 / 459,648 个像素不同。逐格差异之和与整图统计相符。
- 端内同尺寸比较显示，Windows 与 Linux 的两种圆角样式在 12 档半径、两种 AA 输入下均相同。每端 `stroke` 与 `strokeBorder` 的 4 种形态 × 3 档宽度也全部相同。原生 Linux 1× 和 2× 均能复现。

## 按实际显示倍率测量

所有图形框均为 56 × 40 pt。表中的长度为原始像素数除以显示倍率。圆角栏显示四角等面积半径的平均值，输入半径为 10 pt。AA 栏统计显式矩形路径横纵各平移半个物理像素后，开启与关闭抗锯齿时的混色像素数。

| 采集环境 | Circle 轴宽 × 高，pt | 圆弧 / 连续，pt | 1 pt 矩形 stroke / strokeBorder 外宽，pt | AA 开 / 关，px |
| --- | ---: | ---: | ---: | ---: |
| Windows 1.5× | 55.937 × 40 | 10.133 / 10.133 | 55.665 / 55.665 | 288 / 288 |
| Linux 1× | 55.949 × 40 | 10.110 / 10.110 | 56 / 56 | 192 / 192 |
| Linux 2× | 55.975 × 40 | 10.023 / 10.023 | 56 / 56 | 384 / 384 |
| macOS 2× | 39.984 × 39.984 | 10.005 / 10.400 | 57 / 56 | 384 / 0 |
| iOS 模拟器 3× | 39.992 × 39.992 | 10.002 / 10.397 | 56.999 / 56 | 576 / 0 |

- **轮廓**。Apple 把圆内接于较短边，左侧约留 8 pt。两个桌面后端在这个非正方形框内都画成了胶囊形。改用显式 `Circle.path(in:)` 的偏移样本后，宽高回到约 40 pt。
- **圆角**。半径 10 pt 时，Apple 的两种样式在 macOS 和 iOS 模拟器分别相差 219 和 336 个像素。半径 20 与 28 pt 的圆弧样本相同。连续曲线的等面积半径不能直接用来替换 SwiftUI 的输入参数。
- **描边**。Apple 的居中描边会外扩，内描边保持布局框外缘。两个桌面后端的两条绘制路径在本组样本中没有区别。
- **填充与 AA**。纯蓝色四端都读到 #3366CC。50% 黑色合成到白色时，两个桌面端读到 127，Apple 两端读到 128。以实测中心色归一化，避免把整片半透明填充算成抗锯齿。对齐像素网格的直边可能没有混色像素，所以必须另测半像素路径。
- **采集途径**。在 Apple 端，屏幕与同倍率 ImageRenderer 的填充页分别有 13,213 和 23,294 个像素不同。表格均采用窗口或控件截图，离屏图单独保存。

### 优先排查的代码

1. 检查 [StyledShapeView](../../Sources/CrossSwiftUIRuntime/StylesAndShapes.swift) 的盒形优化和 [桌面画布路径](../../Sources/CrossSwiftUI/Desktop/NativeAPIViewBackend.swift)。保留 `Circle` 的内接正圆路径，分别检查普通填充和显式 Path。
2. 检查 [RoundedRectangle 初始化](../../Sources/CrossSwiftUIRuntime/Styles.swift) 是否保存并传递 `style`。比较每行轮廓和四角缺失面积，避免只调一个半径。
3. 检查描边是否统一内缩了半个线宽，及 `FillStyle.isAntialiased` 是否传到桌面画布。Windows 的亚像素宽度需再结合 GDI+ 的路径和画笔参数排查。

## 采样规则

每格 76 × 56 pt。填充页从左到右为 Rectangle、圆弧 RoundedRectangle、连续 RoundedRectangle、Circle。前六行分别为黑色、关闭 AA、显式偏移路径、显式偏移路径关闭 AA、蓝色、50% 黑色。之后为 0.5、1、2 pt，每个宽度按居中描边、内描边排列。圆角页四列为两种样式的 AA 开、两种样式的 AA 关，行半径为 0、1、2、4、6、8、10、12、16、18、20、28 pt。

[形状测量](Sources/UIParity/ShapeMeasurements.swift) 仅支持单个、轴对齐、实色填充或空心描边。画布必须已合成，不透明且有至少一圈纯色背景。取样框的中心应位于实色内部或描边的空心区域。对渐变、重叠、阴影和多层效果要分层制作样本。

- 颜色先转为 8 位 sRGB。将像素与背景的 RGB 差投影到前景与背景的差向量上，截断至 0…1 后量化为 0…255。填充以前景中心色校准，细描边使用独立实色样本校准。这是有效覆盖率估计，不能还原材质的原始透明度。
- `pixelBounds` 包含所有非零覆盖像素。`bounds` 与 `innerBounds` 由中心行、中心列两侧的覆盖率积分估计。描边只有一个半覆盖像素时无法唯一确定其子像素位置，约定居于该像素中心。厚度仍由积分确定。
- 填充矩形每角的缺失面积为对应象限面积减覆盖面积。等面积半径为 `sqrt(max(0, 缺失面积) / (1 − π/4))`。同时保存四角逐行内缩量。小半径受量化影响较大，保留三位小数便于复查。
- `mixedPixelCount` 统计 1…254 的有效覆盖值，`mixedHistogram` 记录八档分布。像素比较使用预乘 sRGB RGBA 任一通道发生变化的像素数，不自动对齐或缩放。

## 如何复测

本次使用 CrossSwift `18abc30`，NativeAPI Swift 绑定 `439fe920`，对应 core `716bf75`。两个桌面宿主均为 x86_64、Swift 6.4.2。Windows 构建号 26300，Win32 / GDI+。Linux 为 Ubuntu 24.04.5、GTK 4.14.5，使用独立 Xvfb 会话及已挂载控件的 GTK 快照。macOS 27.2.1（26B131）使用 ScreenCaptureKit 读取当前进程的测试窗口。iOS 27.2（24B8117）使用 iPhone 18 Pro 模拟器的 XCTest 元素截图，未覆盖真机。

从 `Tools/UIParity/Examples/ProbeApp` 运行。共用的图形样本只导入 `SwiftUI`。Apple 使用系统 SwiftUI，Windows 和 Linux 使用 CrossSwift 的同名模块。XcodeGen 为两个 Apple 测试目标分别选取采集文件。SwiftPM 通过 `PARITY_HOST` 选择 Windows、Linux 的采集程序或 macOS 分析工具，默认值为 `analysis`。

Windows、Linux 需要 CrossSwift 同级的 `nativeapi/bindings/swift` 和匹配的 `core`，也可分别设置 `CROSSSWIFT_PATH` 和 `NATIVEAPI_SWIFT_PATH`。各组输出放入不同的空目录，以下用当前目录举例。每次进程只渲染一页，避免跨窗口复用旧内容。

```powershell
# 在交互桌面的 PowerShell 中运行。保持窗口完整可见。
$env:PARITY_HOST = 'windows'
$env:NATIVEAPI_ENABLE_WINUI3 = '0'
swift build --build-system native -Xcxx -D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH
.build\debug\DesktopShapeProbe.exe paint
.build\debug\DesktopShapeProbe.exe corners
```

```sh
# GTK 4，分别运行 GDK_SCALE=1 和 2。显示器需要容纳完整画布。
PARITY_HOST=linux swift build
export GDK_BACKEND=x11 GDK_SCALE=1
dbus-run-session -- xvfb-run -a -s "-screen 0 1600x2200x24 -nolisten tcp" \
  sh -ec '.build/debug/DesktopShapeProbe paint && .build/debug/DesktopShapeProbe corners'
# 与 Windows 150% 匹配的额外一轮使用 GDK_SCALE=1 和 PARITY_GEOMETRY_SCALE=1.5
```

```sh
# Apple 端。选择装有对应运行时、画布放得下的模拟器。
xcodegen generate
xcodebuild -project ProbeApp.xcodeproj -scheme ProbeMac -destination 'platform=macOS' \
  -resultBundlePath mac.xcresult test
xcodebuild -project ProbeApp.xcodeproj -scheme ProbeIOS \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -parallel-testing-enabled NO -resultBundlePath ios.xcresult test
xcrun xcresulttool export attachments --path mac.xcresult --output-path raw-mac
xcrun xcresulttool export attachments --path ios.xcresult --output-path raw-ios
```

在 macOS 端集中分析。将各桌面端的六张 PNG 与两份 `*-scale.json` 放到各自输入目录。Apple 导出目录直接保留 manifest。最后两个参数分别是显示倍率和可选的几何放大系数。正常采集省略后者。诊断组以两者乘积作为标准画布每单位对应的像素数，并在 `inputs` 中保留两个原值。

```sh
swift run AnalyzeShapes raw-win win Windows 26300 1.5
swift run AnalyzeShapes raw-linux linux Linux 24.04.5 2
swift run AnalyzeShapes raw-matched matched Linux 24.04.5 1 1.5
swift run AnalyzeShapes raw-mac mac macOS 27.2.1 2
swift run AnalyzeShapes raw-ios ios 'iOS Simulator' 27.2 3
swift run AnalyzeShapes compare win matched win-linux.csv
swift run AnalyzeShapes compare mac linux mac-linux.csv
swift run AnalyzeShapes check mac
# 首次测量返回 1，修复后的四个桌面采集组均返回 0
swift run AnalyzeShapes check win > win/checks.json
swift run --package-path ../.. crossuiparity pixels win/paint-screen-0.png matched/paint-screen-0.png
swift run --package-path ../.. crossuiparity diff win/paint-screen-0.json matched/paint-screen-0.json
```

每组导出 `measurements.csv`、原图、逐帧报告与 `*-pairs.json` 端内对照。CSV 后缀为 Px 的长度均以物理像素记录。SDK 示例查看 [README](README.md)。
