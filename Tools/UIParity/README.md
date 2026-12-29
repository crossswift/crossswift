# CrossSwift UI Parity

在 macOS 和 iOS 应用里给 SwiftUI 视图添加测量点，导出布局与像素读数。用 `crossuiparity diff` 比较两份 JSON，定位变化的属性和方向。完整实验设计见 [Requirements.md](Requirements.md)。

查看 [Windows 与 Linux 修复前后对比](ShapeFixes.md)、[基础图形首次测量与复测步骤](ShapeMeasurements.md)和[还原度判定规则](ShapeAcceptance.md)。同一份图形样本已在 Windows、Linux、macOS 和 iOS 模拟器运行，涵盖圆角、填充、描边和抗锯齿。

[Swift 包](Package.swift) 独立于 CrossSwift 运行时，无第三方依赖。SDK 需要 Swift 5.9+、macOS 13+ 或 iOS 16+。目前提供系统 SwiftUI 适配器及基于 Core Graphics 的像素测量。其他框架可以自行提供局部坐标，UIKit、AppKit 的自动采集适配器和非 Apple 宿主采集器尚未实现。

用 [Gallery 对照与验收](GalleryParity.md) 运行单个状态、采集浅色与深色截图，并逐格比较桌面和移动控件。`crossuiparity gallery plan` 可导出两个 Gallery 的状态计划，`gallery coverage` 可从图表清单定位尚未关联小样的状态。

## 嵌入 SwiftUI 应用

在 Xcode 中将 `Tools/UIParity` 作为本地包添加到测量用的应用目标，选择库产品 `UIParity`。在 SwiftPM 项目中，使用 `.package(path: "…/Tools/UIParity")` 和目标依赖 `.product(name: "UIParity", package: "UIParity")`，路径按项目位置填写。

把探针放在修饰符两侧，可以同时检查内容、外框以及与下一项的间距。下面的内容框为 16 × 8 pt，外框为 24 × 16 pt，两个元素相隔 7 pt。

```swift
import SwiftUI
import UIParity

struct SpacingSample: View {
  var body: some View {
    HStack(spacing: 7) {
      Color.black.frame(width: 16, height: 8)
        .parityProbe("ink")
        .padding(4)
        .parityProbe("padded")
      Color.gray.frame(width: 12, height: 10)
        .parityProbe("next")
    }
    .parityCapture(scene: "padding") { result in
      do {
        let report = try result.get()
        let gap = try report.gap(from: "padded", to: "next", along: .horizontal)
        print(gap, String(decoding: try report.jsonData(), as: UTF8.self))
      } catch {
        print(error)
      }
    }
  }
}
```

- 每个画布内的探针 ID 必须非空且唯一。坐标以画布左上角为原点，向右、向下为正。带符号间距按后一项的起点减去前一项的终点计算。
- 首次挂载、布局或环境读数变化时，SDK 在主线程回调。只改变颜色时传递递增的 `revision` 请求新读数。动画中可能收到多次布局，应用应选取需要的状态保存。
- 可以直接用 `ParityReport(scene:framework:scale:canvasSize:frames:)` 传入其他来源的矩形。各框架独立维护基准，跨框架的报告会被拒绝。

## 测量像素

SDK 不会主动截屏。将与画布同源、等大的原始 `CGImage` 传给报告，按图像来源在 `parityCapture` 中设置 `imageSource: .offscreen` 或 `.screenshot`。像素宽高应等于画布点数乘以实际倍率后四舍五入。整窗截图需要先裁出对应画布，不能缩放。

```swift
var report = try result.get()
try report.measureColor("swatch", in: image, inset: 1)
try report.measureLine("line", in: image, axis: .horizontal, margin: 3)
let data = try report.jsonData()
```

| 读数 | 单位及条件 |
| --- | --- |
| `frame` | SwiftUI 视图边界，单位 pt。绘制的轮廓可能超出边界 |
| `color` | 转为非预乘 sRGB 后，各 RGBA 通道的中位数、最小值、最大值，范围 0…255。向内收缩量 `inset` 以 px 计 |
| `line` | 单条水平或垂直黑白线，要求不透明背景。按垂直于线条的方向扩展 `margin` px，记录逐行或逐列亮度、全图中心坐标和等效厚度。第一个像素的中心在 0.5 px |
| `inputs` | 可选的实验输入。与实际读数分别保存，可用于回查位移、灰度和不透明度等设置 |

对没有布局信息的图片可直接使用 [PixelMeasurements](Sources/UIParity/PixelMeasurements.swift)。采样区域为以左上角为原点的整数像素矩形。越界、空区域和没有线条信号时会抛错，避免把无效读数当成零。

## 测量图形

在单个图形外加白色留边。将探针放在图形的 frame 之后、留边之前。传入对应的原尺寸画布截图。

```swift
var report = try result.get()
try report.measureShape("outline", in: image, kind: .roundedRectangle, margin: 6)
try report.measureShape("ring", in: image, kind: .circle, paint: .stroke, margin: 6)
if let shape = report.probes["ring"]?.shape, let widths = shape.strokeWidths {
  print(shape.bounds.width / report.scale, widths.left / report.scale)
}
```

留边单位为 px，需要包含完整的外扩部分和背景。填充色从中心读取，描边的满覆盖色默认为黑色，可传入独立校准色块的 `strokeInk`。四角等面积半径、逐行轮廓、内外边界与混色直方图见 [PixelShape](Sources/UIParity/ShapeMeasurements.swift)。所有图形原始读数都在源图的物理像素坐标系中。

## 运行示例和比较报告

下面的命令在 `Tools/UIParity` 下执行。仅生成示例工程需要 XcodeGen。

```sh
swift test
xcodegen generate --spec Examples/ProbeApp/project.yml
```

在 Xcode 打开 `Examples/ProbeApp/ProbeApp.xcodeproj`，选择 `ProbeMac` 或 `ProbeIOS`。两端共用[同一份示例](Examples/ProbeApp/Sources/ProbeApp.swift)。逐步调整矩形横向位置、1 px 细线的纵向位置、灰度或不透明度。示例读取实际布局，用 SwiftUI ImageRenderer 单独渲染简单图形。复杂材质需要另行采集系统合成后的截图。

点 **Shapes** 打开[单图形测量](Examples/ProbeApp/Sources/ShapeInspector.swift)。在 **Fill & stroke** 选择图形、填充或描边。对比抗锯齿时优先试用 `Path +0.5 px` 的开关两档。在 **Corners** 选择圆角样式和半径。界面显示外宽、外高和混色像素数，填充显示中心色，圆角填充显示四个等面积半径，描边显示四边厚度。

每页复用一张 ImageRenderer 离屏图，按原始坐标无缩放裁出所选单元。页内切换不会反复渲染，JSON 的 `chartOriginXPt` 与 `chartOriginYPt` 记录该格的位置。用 **Export JSON** 导出。窗口、元素截图请按[复测步骤](ShapeMeasurements.md)采集，与离屏读数分开比较。

选择 **Line**，将位移为 0 px 和 1 px 的两份结果分别导出为 `reference.json` 和 `actual.json`。在 2× 环境中，如果信号完整，中心应相差 0.5 pt，厚度保持 1 px。

```sh
swift run crossuiparity diff reference.json actual.json
swift run crossuiparity diff reference.json actual.json --tolerance-pt 0.5
swift run crossuiparity pixels reference.png actual.png
```

差值为目标值减参照值。默认点数容差为 0。容差作用于几何尺寸、图形轮廓与换算为 pt 的线条中心和厚度。颜色通道和亮度曲线按精确值比较。曲线按中心作整像素对齐，位置变化仍单独报告。实验输入列在结果中，判定只看实测变化。

- 退出码 `0` 表示可比且通过。
- 退出码 `1` 表示超差、探针增减或部分读数无法验证。倍率不同的细线会保留 px 与 pt 两种读数，并标记为未验证。
- 退出码 `2` 表示参数、文件、版本无效，或场景、框架、外观、图像来源、画布尺寸不匹配。

图形的几何读数按 pt 比较，覆盖面积、颜色、混色分布精确比较。倍率不同会标记 `shape.scaleMismatch`，跳过逐行曲线与混色分布。`pixels` 要求原图像素尺寸一致，输出变化像素数、差异包围框、单通道最大差值和每像素最大差值的均值。完全一致返回 0，有变化返回 1，尺寸不符或输入无效返回 2。
