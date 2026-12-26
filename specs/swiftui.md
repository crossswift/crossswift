# CrossSwiftUI

CrossSwiftUI 在移动端复刻 iOS 27 的 SwiftUI，在桌面端复刻 macOS 27 的 SwiftUI。两个版本是视觉、布局和交互的参照，不限定应用的最低部署版本。Apple 平台继续使用系统 SwiftUI。

应用使用 `import SwiftUI` 与标准 `@main App` 入口。[CrossXcodeBuild](../Sources/CrossXcodeBuild) 为目标平台生成宿主。切换目标平台不会让 SwiftUI 视图改用 Material 3 或 ArkUI 的组件语义。需要原生组件的应用显式依赖 [SwiftCompose](swiftcompose.md) 或 [SwiftArkUI](swiftarkui.md)，各自创建会话。

## 宿主分工

[SwiftUI 运行时](../Sources/CrossSwiftUIRuntime) 计算布局、可用空间、视图状态和命中区域。宿主按逻辑坐标摆放内容。文字和控件的测量应与实际绘制使用相同的字体和尺寸，遵循 [布局规范](layout.md) 和 [性能规范](performance.md)。节点实测边界通过 [宿主协议](host-protocol.md) 的只读几何查询比对。

系统负责窗口、输入法、组合输入、剪贴板、读屏、外部链接和显示刷新。宿主向环境传入安全区、深浅色和字体缩放。输入法避让只计算一次。系统返回先交给最上层呈现或导航栈，根页没有可处理的操作时交还系统，详见 [移动系统边界](ui-bridge.md#24-移动系统边界不变量)。

## 外观与窗口

`WindowGroup` 的内容构造器在视图更新时读取可观察状态。切换主题和强调色应刷新已有窗口，清除首选配色后恢复宿主外观。弹层有独立配色时不改变底层窗口。

移动端正文使用 17 点，桌面正文使用 13 点。移动端按钮按控件尺寸决定内边距和圆角。底部标签栏使用胶囊形选中背景、强调色图标和随明暗切换的文字。常驻导航搜索框和紧凑高度下的自动标题采用行内布局，显式标题模式优先。

## 组件行为

| 功能 | 可验证的行为 |
| --- | --- |
| 尺寸类别 | 移动端随窗口宽高重新求值，显式环境覆盖优先。桌面端默认横向和纵向均为 `regular`。 |
| 列表和表单 | `listSectionSpacing` 接受预设和点数。自定义分区间距不改变普通行之间的间距。 |
| 导航与搜索 | 标题显示模式影响标题大小和栏高度。工具栏按位置分配按钮、居中标题、底栏和键盘附件。搜索抽屉根据显示模式、搜索文本和呈现绑定更新。 |
| 编辑与选择 | 紧凑表单用占位文本标识输入项，显式样式优先。键盘类型、自动大写策略及继承的提交键标签传入宿主。滚轮选择回写原始标签，同一绑定上的菜单同步更新。 |
| 弹层 | 按当前可用高度排列固定、比例和系统档位。用户切换档位会回写选择绑定。无绑定时由视图保存选择。自动适配在紧凑高度下全屏展示，旋回竖屏后恢复档位。弹层定位保留安全区原点，独立系统窗口按自身安全区布置内容。 |
| 缩放 | `MagnifyGesture` 支持双指输入与宿主直接回传。按最小变化量触发，结束和取消都重置手势状态，取消不调用结束回调。 |

Android 和鸿蒙的编辑器快照携带 `submitLabel` 和可选的 `boundFocus`。未绑定的编辑器由宿主管理焦点。绑定时，前一项迟到的失焦事件不能清除后一项的焦点。移动端编辑期间隐藏底部标签栏，有键盘工具项时显示附件栏，失焦后恢复。

工具栏按下和松开可能只更新按钮。复用页面时保留同一版本页面收集的标题、搜索框和工具项。弹出层使用运行时解析的锚点，系统返回优先关闭最上层可见的 Popover，跳过未呈现的外层 Sheet。

鸿蒙的单窗口和多窗口入口共用 `HarmonyHost.dispatchInput`。事件 20 提交数值，21 传递缩放阶段、比例、速度和中心点，22 传递指针阶段与根坐标或单独的 `cancel`。第二根手指开始缩放时取消之前的单指操作，避免抬手时意外提交拖拽或点击。事件编号与 [ArkTS 宿主](../Sources/CrossSwiftUI/Harmony/ArkTS/CrossSwiftUIHost.ets) 同步维护。

## 验收

运行 `swift test --filter CrossSwiftUIRuntimeTests` 和 `swift test --filter CrossXcodeBuildTests`。移动端使用 [MobileUIGallery](../Examples/MobileUIGallery) 复核选择器回写、弹层切换、导航、键盘和手势。桌面端使用 [DesktopUIGallery](../Examples/DesktopUIGallery) 对照 macOS。检查窗口变化、深浅色、取消与重复呈现。
