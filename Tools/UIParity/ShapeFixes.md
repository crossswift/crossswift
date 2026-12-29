# Windows 与 Linux 基础图形修复复测

2026-12-29 · Windows 150%、Linux 1×、Linux 2× 和 Linux 同尺寸诊断组均由 4/10 提升至 10/10。使用[原有检查](ShapeAcceptance.md)和[原有样本](Examples/ProbeApp/Shapes/ShapeChart.swift)，没有修改判定阈值，也没有替换基准图。

## 六项行为变化

| 检查 | 修复前 | 修复后 |
| --- | --- | --- |
| `circle.inscribedBounds` | 圆形几乎占满 56 × 40 pt 的框 | 在短边上内接，左右各留约 8 pt |
| `fill.halfOpacity` | 50% 黑色叠白为 #7F7F7F | 四组均为 #808080 |
| `corners.style` | 10 pt 圆弧与连续圆角相同 | Windows 相差 94 px，Linux 1×、2× 分别相差 99、211 px，同尺寸组相差 153 px |
| `stroke.distinct` | 12 对描边全部相同 | 四种形态 × 三档线宽，12 对均有区别 |
| `stroke.placement` | 居中描边向内收，外缘没有超出布局框 | 矩形 1 pt 居中描边外宽约 57 pt，内描边外宽 56 pt |
| `antialiasing.shifted` | 偏移半像素的显式矩形路径关闭 AA 后仍有混色 | 四组关闭后均为 0，开启时保留半像素覆盖 |

原来通过的对齐矩形、蓝色填充、零半径和半径上限四项继续通过。[回归测试](../../Tests/CrossSwiftUIRuntimeTests/ShapeDrawingTests.swift)覆盖图形保留、曲线路径、描边、像素对齐、颜色及节点更新。

## 截图读数

以下几何量按实际倍率换算成 pt。圆形宽高来自中心行与中心列的覆盖率积分。抗锯齿会使它略小于外接像素框。圆角为四个角的等面积半径均值，输入均为 10 pt。最后一列只统计偏移半像素的显式矩形路径。

| 采集组 | Circle 宽 × 高 | 圆弧 / 连续 | 1 pt 居中 / 内描边外宽 | AA 开 / 关混色像素 |
| --- | ---: | ---: | ---: | ---: |
| Windows 1.5× | 39.937 × 39.833 | 10.133 / 10.339 | 56.999 / 56 | 288 / 0 |
| Linux 1× | 39.949 × 39.957 | 10.110 / 10.408 | 57.004 / 56 | 192 / 0 |
| Linux 2× | 39.975 × 39.976 | 10.023 / 10.307 | 57 / 56 | 384 / 0 |
| Linux 1×，几何 ×1.5 | 39.966 × 39.969 | 10.087 / 10.306 | 57.004 / 56 | 288 / 0 |
| macOS 2× 参照 | 39.984 × 39.984 | 10.005 / 10.400 | 57 / 56 | 384 / 0 |
| iOS 模拟器 3× 参照 | 39.992 × 39.992 | 10.002 / 10.397 | 56.999 / 56 | 576 / 0 |

## 零容差逐像素比较

每组两张画布共 96 格。只对等尺寸原图比较预乘 sRGB RGBA。单个像素取四通道绝对差的最大值，再对全部像素取平均值和峰值，范围 0 到 255。

| 对比 | 变化格数，前 → 后 | 变化像素，前 → 后 | 平均值，前 → 后 | 峰值，前 → 后 |
| --- | ---: | ---: | ---: | ---: |
| macOS 与 Linux 2× | 87 → 83 | 77,762 → 23,048 | 3.7595 → 0.2309 | 255 → 136 |
| Windows 150% 与 Linux 同尺寸组 | 84 → 85 | 17,522 → 17,692 | 0.6416 → 0.3875 | 168 → 104 |

Windows 与 Linux 的连续圆角样本由 5,802 个差异像素增至 6,928 个。其余三种形态合计减少 956 个，净增 170 个。新增的差异格是 2 pt 矩形居中描边，有 4 个像素不同。两个后端的边缘覆盖仍有差异。通过六条规则不能推断逐像素一致。

## 实现与复现

- [形状与描边](../../Sources/CrossSwiftUIRuntime/ShapeDrawing.swift)保留基本图形和描边位置。实色描边按内外轮廓的奇偶填充生成。[桌面后端](../../Sources/CrossSwiftUI/Desktop/NativeAPIViewBackend.swift)为居中描边分配额外画布，保持逻辑布局尺寸。
- [连续圆角](../../Sources/CrossSwiftUIRuntime/Graphics.swift)按系统 SwiftUI 实测的三段三次贝塞尔曲线近似，短边接近极限时分别缩短两个方向的切线。[黑色叠白](../../Sources/CrossSwiftUIRuntime/DesktopCompositing.swift)在字节量化时保留四舍五入后的背景贡献。
- 关闭 AA 时，水平和垂直边组成的路径按像素中心对齐。曲线与斜线仍由宿主栅格化。偏移半像素的曲线仍有残差，例如连续圆角关闭 AA 后，macOS 2× 有 260 个混色像素，Linux 2× 有 374 个。
- 按[首次测量步骤](ShapeMeasurements.md#如何复测)运行，使用 CrossSwift `18abc30` 加本次工作区修复，NativeAPI Swift 绑定 `439fe920` 与 core `716bf75`。Windows 为 Win32 / GDI+，Linux 为 GTK 4.14.5 / Xvfb。Linux 同尺寸组在绘制前放大几何参数，不缩放截图。Apple 端沿用相同样本的 macOS 27.2.1 窗口和 iOS 27.2 模拟器截图。
- 四个桌面组各两页，每页三帧均一致。两轮独立采集的 24 对 PNG 逐文件相同。用 `AnalyzeShapes check` 核验各组，`AnalyzeShapes compare` 导出逐格结果，用 `crossuiparity pixels` 复核整页总数。
