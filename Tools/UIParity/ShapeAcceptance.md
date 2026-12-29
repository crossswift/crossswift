# 判定基础图形的还原度

先区分三个问题。相同环境重复采集能否复现，改动后结果是否偏离该端已审核的图像，当前实现是否符合 Apple 的绘制行为。这三项需要分别给出结论。两个桌面后端即使逐像素相同，也可能同时漏掉同一个参数。

## 如何运行

在 macOS 的 `Tools/UIParity/Examples/ProbeApp` 下运行。输入目录是 [AnalyzeShapes 导出的采集组](ShapeMeasurements.md)，包含两页的 `*-screen-0.json` 和同名 PNG。

```sh
swift run AnalyzeShapes check mac
swift run AnalyzeShapes check win > win/checks.json
swift run AnalyzeShapes compare win matched win-linux.csv
```

`check` 从 PNG 重新测量，核对 JSON 与图像是否一致，再为每条规则记录 `id`、`expected`、`observed` 和 `passed`。全部满足返回 0，有规则未满足返回 1，缺少文件、报告与原图不符等输入错误返回 2。稳定性由原始采集阶段逐帧核验。独立运行 `check` 只使用首帧，不验证其余帧。`compare` 导出等尺寸逐格差异，命令成功仅代表生成了数据。

## 本组样本的必要条件

这些条件取自本次 macOS 27.2.1 和 iOS 27.2 模拟器的系统 SwiftUI 实测。它们用于定位已知行为差异，只适用于这套白底画布。系统、背景色、采集方式或画布改变时应先在 Apple 端重新验证。

下面保留首次测量结果。修复后的逐项读数和严格像素差异见 [Windows 与 Linux 修复前后对比](ShapeFixes.md)。

| 规则 | 预期 | Windows 和 Linux 修复前 |
| --- | --- | --- |
| `rectangle.aligned` | 对齐的黑色矩形覆盖完整布局框，混色像素为零 | 符合 |
| `circle.inscribedBounds` | 56 × 40 pt 框内的圆以短边为直径且居中 | 两端都填满 56 × 40 pt |
| `fill.blue` | 中心 sRGB 为 #3366CC | 符合 |
| `fill.halfOpacity` | 50% 黑色叠白的中心为 #808080 | 两端均为 #7F7F7F，通道差 1 |
| `corners.zero` | 半径 0 的两种圆角逐像素相同 | 符合 |
| `corners.style` | 半径 10 pt 的圆弧与连续圆角有区别 | 两端各自均相同 |
| `corners.limit` | 高 40 pt，圆弧半径 20 和 28 pt 的填充相同 | 符合 |
| `stroke.distinct` | 4 种形态、3 档宽度的 12 组居中与内描边分别有区别 | 12 组均相同 |
| `stroke.placement` | 1 pt 的矩形居中描边四边向外扩，内描边外缘贴合布局框 | 居中描边没有向外扩 |
| `antialiasing.shifted` | 显式矩形路径横纵偏移半个像素后，只有开启 AA 才有混色像素 | 关闭后仍有混色像素 |

通过全部条件只能说明这几项行为符合预期。例如圆形的外框正确仍需检查内部轮廓。两种圆角存在区别也无法证明曲线已经正确。各项结果不能换算成还原度百分比。

## 严格像素比较和回归

1. **可比性**。固定样本输入、颜色空间、画布、倍率与像素位置，并记录系统、渲染后端和采集途径。每页连续三帧必须一致。若采集不稳定，先重测。不同尺寸只比较换算后的几何和行为，不缩放截图参与逐像素验收。Windows 150% 与 Linux 几何放大组是同尺寸诊断，单列于原生倍率实验之外。
2. **还原度**。Apple 系统截图是目标。先核对上表中的行为，再看四条边、内外轮廓、四角逐行曲线和颜色。像素一致仅表示指定区域的预乘 sRGB RGBA 差异为零。采集方式、版本或渲染器不同的跨端结果应保留这些条件，不能直接用于同环境回归。
3. **回归**。同平台、同系统版本、同倍率和同后端使用独立的已审核基准图。稳定样本默认用 `crossuiparity pixels` 严格比较。差异图需要保留，更新基准需明确变更意图。当前工具没有自动批准或覆盖基准的步骤。
4. **容差**。若确认某一类边缘存在重复渲染波动，保留严格统计，另为指定区域和样本记录最大通道差及变化像素数的上限。通过多次独立运行校准，再用已知错误验证，例如移动一条 1 px 细线或关掉抗锯齿。没有足够数据时保留“待复核”。测量 AA 的用例不能忽略边缘。本次没有将任何像素容差设为通过条件。

首次测量的 macOS 与 Linux 2× 画布中，半透明矩形有 8,960 个像素不同，单通道最多差 1。Circle 仅 2,859 个像素不同，最大差值 255，且宽度偏了约 16 pt。只看整图变化比例会把这两件事的优先级排反。

## 可以借鉴的实践

- [Web Platform Tests 的参考测试](https://web-platform-tests.org/writing-tests/reftests.html)允许要求一对样本相同或不同。需要近似匹配时同时指定受影响像素数和最大单通道差值。WPT 对比 RGB，本工具对比预乘 RGBA。
- [Playwright 截图测试](https://playwright.dev/docs/test-snapshots)强调环境一致，等待画面稳定，并将单像素的感知阈值与允许变化的像素数分开设置。
- [Chromium 的 Skia Gold 匹配器](https://raw.githubusercontent.com/chromium/chromium/main/ui/base/test/skia_gold_matching_algorithm.h)先尝试精确匹配，支持按用例选择模糊或边缘处理，并可参考历史数据校准参数。
- [Swift Snapshot Testing](https://github.com/pointfreeco/swift-snapshot-testing)强调使用与生成基准时相同的模拟器。[Android 截图测试指南](https://developer.android.com/training/testing/ui-tests/screenshot#platform-differences)讨论了平台差异、固定执行环境与容差带来的取舍。
