# 架构设计

[English](./ARCHITECTURE.md) | 简体中文

`crossxcodebuild` 将 Xcode 工程编译成目标平台的应用。应用运行时，Swift 计算界面变化，平台后端更新控件。

例如，点击计数器的「+」后，按钮回调修改 `@State`。运行时重新计算读取了计数的视图，找到原来的文本节点，再通知后端更新数字。

## 模块与边界

| 阶段 | 模块职责 |
| --- | --- |
| 构建 | [CrossXcodeBuild](../Sources/CrossXcodeBuild) 读取工程或工作区，解析依赖、编译资源并选择平台宿主 |
| 导入 | [Facades](../Sources/Facades) 让非 Apple 平台也能用 `import SwiftUI`。桌面端还提供 AppKit、UIKit 和 Cocoa 入口 |
| 核心 | [CrossUICore](../Sources/CrossUICore) 提供无平台依赖的 `View`、`ViewBuilder`、`State` 与 `Binding`，供 `CrossSwiftUIRuntime`、`CrossUIBridge`、`SwiftCompose` 与 `SwiftArkUI` 共用 |
| 计算 | [CrossSwiftUIRuntime](../Sources/CrossSwiftUIRuntime) 管理状态和元素树，计算布局，不依赖平台 UI 框架 |
| 显示 | [CrossSwiftUI](../Sources/CrossSwiftUI) 连接窗口、事件循环和平台控件 |

macOS 和 iOS 应用继续使用 Apple SDK。macOS 也能运行构建工具和运行时测试。

### 各平台如何显示界面

- **Windows 和 Linux** 共用 [桌面后端](../Sources/CrossSwiftUI/Desktop)。`NativeAPI` 分别调用 WinUI 3 和 GTK 4。
- **浏览器** 通过 [Web 后端](../Sources/CrossSwiftUI/Web) 和 JavaScriptKit 操作 DOM、SVG 和 CSS。
- **Android** 通过 [JNI 桥接](ANDROID-ZH.md) 将布局交给 Jetpack Compose。
- **HarmonyOS** 通过 [Harmony 后端](../Sources/CrossSwiftUI/Harmony) 将布局交给 ArkTS 宿主。

如果要直接使用平台组件，可选 [SwiftCompose](../specs/swiftcompose.md) 或 [SwiftArkUI](../specs/swiftarkui.md)。两者分别暴露基于 `CrossUICore` 的 `View`、`ViewBuilder`、`State`、`Binding`，并共用 [CrossUIBridge](../specs/ui-bridge.md) 管理组件状态、节点身份、会话、异步刷新合并和事件，由平台负责布局。

### 兼容层负责什么

`CrossAppKit` 和 `CrossUIKit` 将窗口、视图和控件接到桌面系统。`CrossFoundation` 和 [AppleShims](../Sources/AppleShims) 补充非 Apple 平台缺少的接口。具体支持范围见 [API 兼容性表](COMPAT-ZH.md)。

## 渲染通道（Render Pass）

一次更新分六步。要跟踪实现，可以从 [Renderer.swift](../Sources/CrossSwiftUIRuntime/Renderer.swift) 开始。

1. **恢复状态。** 根据视图路径、类型和属性顺序找到之前保存的值。
2. **计算视图。** 执行 `body` 和修饰符，记录对状态的读取。未受影响的分支可以复用。
3. **整理节点。** 保留显式 ID 和 `tag`，向下传递颜色、透明度和交互状态。
4. **计算布局。** 测量内容、确定位置，把弹层移到滚动裁剪区域上方。
5. **比较新旧树。** 在同一父节点下匹配子节点。匹配成功的节点沿用 `NodeID`。
6. **提交变化。** 更新回调表，通知后端增删、移动节点或修改属性和位置，最后调用 `didRender(root)`。

控件用 `NodeID` 查找最新回调，因此复用控件不会调用旧的 `body` 闭包。渲染期间发生的状态写入会合并到后续更新。

## 桌面端后端（基于 NativeAPI 的 Windows 与 Linux 统一后端）

[NativeAPIViewBackend](../Sources/CrossSwiftUI/Desktop/NativeAPIViewBackend.swift) 用 Swift 直接驱动原生视图。Windows 和 Linux 无需额外的 C++ 宿主。

| 排查方向 | 关键实现 |
| --- | --- |
| 尺寸 | `NativeAPILeafMeasurer` 读取原生文本尺寸和控件的固有尺寸 |
| 位置 | `LayoutEngine` 计算坐标，`View.setFrames` 一次提交整批位置 |
| 滚动 | `VirtualList` 按可见范围绑定和回收行。用 Release 构建测量 |
| 弹层 | `AnchoredPopupBridge` 将窗口坐标换算成屏幕坐标，再选择弹出方向 |

窗口边界、键盘和弹层行为见[已知差异](DIVERGENCES-ZH.md)。

## 状态、布局与测试

### 两个窗口会共享状态吗？

每个渲染根节点独立保存 `@State`、`@SceneStorage` 和视图生命周期。两个窗口可以观察同一个模型，模型变化时两边都会刷新。`.id` 和 `ForEach` 的数据 ID 决定局部状态能否复用。

### 什么时候需要重新布局？

文本、字体、约束、对齐方式或子节点身份变化时，运行时会重新测量受影响的部分。只滚动内容时可以复用已有子树。背景和叠加层不决定主视图的尺寸。

### 如何验证？

- 运行时测试使用固定的文本度量，无需打开窗口。
- `ArchitectureGovernanceTests` 检查模块边界和中英文文档一致性。`COMPATTests` 核对[英文兼容性表](COMPAT.md)中的符号。
- 在 Windows 或 Linux 上运行 [`Counter --smoke`](BUILDING-ZH.md#测试)，验证原生窗口和事件循环。窗口会在三秒后关闭。

CrossSwift 是独立项目，与 Apple 无关。
