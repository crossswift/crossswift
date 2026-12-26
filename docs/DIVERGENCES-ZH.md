# 与 Apple SwiftUI 的已知差异

[English](./DIVERGENCES.md) | 简体中文

迁移前，先查 [API 兼容性表](COMPAT-ZH.md)确认接口是否可用。即使能编译，窗口、排版和状态管理仍可能与 Apple 平台不同。

## 平台与原生控件

**Windows 和 Linux 只支持用代码创建 UIKit 界面。** 使用 Storyboard 或 XIB 的页面需要改写。Core Animation 的 GPU 图层合成、多点触控物理模拟和 UIKit Dynamics 暂不可用。

| 平台 | 界面实现 | 迁移时检查 |
| --- | --- | --- |
| macOS | Apple 原生 SwiftUI 和 AppKit | 在 macOS 上跑通，不代表其他平台的界面一致 |
| Windows | NativeAPI 和 WinUI 3 | 字体、快捷键、弹层跨窗口定位 |
| Linux | NativeAPI 和 GTK 4 | 字体、键盘布局、弹层是否被窗口边界裁剪 |

桌面端的 `UIWindowScene` 和 `UIWindow` 对应原生窗口。`NSLayoutConstraint` 和 `UIStackView` 由 CrossUIKit 计算布局。实现见[桌面后端](ARCHITECTURE-ZH.md)。

## 浏览器与移动端宿主

**WebAssembly、Android 和 HarmonyOS 都不能使用 `CrossAppKit` 或 `MenuBarExtra`。**

### 浏览器

- `WindowGroup` 默认挂载到 `#swiftui-root`。容器尺寸决定布局，窗口标题对应 `document.title`。嵌入现有页面时可[指定容器并保留网页标题](BUILDING-ZH.md#嵌入网页)。
- 按钮、输入框和滚动条使用 HTML 控件，字体测量和滚动条外观随浏览器变化。`openURL` 打开新标签页，配色跟随 `prefers-color-scheme`。
- `crossxcodebuild` 通过 `web-manifest.json` 加载图片、矢量资源和本地化目录。部署时要复制整个产物目录。

### Android 和 HarmonyOS

使用 `import SwiftUI` 时，Swift 计算状态和布局，平台 UI 线程显示更新和动画。控件由 Jetpack Compose 或 ArkUI 承载，部分组件模拟 iOS 外观。需要原生样式时，参见 [Android 后端](ANDROID-ZH.md)和 [SwiftArkUI](../specs/swiftarkui.md)。

## 图形、资源与文本排版

### 文字为什么会换行？

Windows 用 DirectWrite 测量文字，Linux 用 Pango。即使字号相同，字体回退和字宽也可能不同。请在目标系统上检查换行、截断和基线对齐，尤其是同一行混用多种原生控件时。

`Text` 和 `AttributedString` 能保留分段字体、颜色、链接及装饰，但双向文字混排支持有限。

### 哪些效果会不同？

| 功能 | 当前行为 |
| --- | --- |
| SVG | 支持矢量路径、填充和描边。任意 `<text>`、`<filter>` 和内嵌位图无法直接解析 |
| 圆角 | `.continuous` 和 `.circular` 都使用圆弧 |
| 裁剪 | 矢量绘制可用自定义路径，原生控件只按矩形视口裁剪 |
| 阴影和模糊 | 桌面用多次盒式滤波近似高斯模糊，Web 用 CSS，移动端将 `.blur` 交给平台 |
| 颜色 | `.saturation` 和 `.grayscale` 修改显式颜色，不处理合成后的整张图像 |

## 布局、状态与事件

### 滚动和布局

- `ViewThatFits` 先计算所有候选视图，再选出要显示的分支。避免在候选视图的 `body` 中执行昂贵操作。
- `ScrollViewReader` 直接跳到指定 ID，没有平滑滚动动画。
- 在 `ScrollView` 中，惰性堆栈和网格可按可见范围计算 `ForEach` 内容。原生列表可直接复用行。用 Release 构建评估滚动性能。

### 状态归谁所有？

| 场景 | 行为 |
| --- | --- |
| 两个窗口显示同一个视图 | 每个渲染根节点独立保存 `@State` 和 `@SceneStorage` |
| 多个窗口观察同一个模型 | `@Observable` 或 `ObservableObject` 变化时，所有观察者都会刷新 |
| 跨启动保存设置 | `@AppStorage` 写入 `UserDefaults` |
| 自定义属性包装器 | 运行时通过反射注入直接存储的属性，无法完整追踪嵌套的 `DynamicProperty` |

### 输入和弹层

`.hidden()` 保留布局空间，但不绘制也不响应点击。子视图的 `.disabled(false)` 可以重新启用被父视图禁用的内容。Linux 对物理键盘布局的字符映射仍不完整。

桌面和 Web 的弹层都能越过滚动区域，点击外部或按 Escape 可以关闭。**能否越过窗口边界取决于平台。**

- **Windows** 的 `.popover`、`Menu` 和 `.contextMenu` 可越过宿主窗口，并根据屏幕可用空间翻转方向。`.sheet`、`.alert` 和 `.confirmationDialog` 留在窗口内。
- **Linux 和 Web** 的弹层留在宿主窗口内。单独创建的窗口或面板有自己的边界。

## 生命周期、场景与兼容垫片

### 视图与窗口

- 视图更新提交后才会触发出现、变化和消失回调。视图卸载或任务 ID 改变时，`.task` 自动取消。
- `TimelineView` 目前只支持 `.animation`，由异步任务计时，不与屏幕刷新同步。间隔范围为 1/240 秒到一天。
- 桌面支持 `WindowGroup`、`Window`、`Settings`、主菜单和菜单栏常驻应用。暂不支持 `DocumentGroup` 和跨启动的窗口状态恢复。

### 系统服务

| 接口 | 平台差异 |
| --- | --- |
| Keychain | Windows 使用凭据管理器。Linux 使用权限为 `0600` 的 XDG 文件 |
| `ServiceManagement` | Windows 管理当前用户的 `Run` 注册表项，Linux 管理 `~/.config/autostart` |
| `JavaScriptCore` | Windows 和 Linux 使用 QuickJS-ng，支持 Swift 与 JS 双向调用，不支持 Objective-C 的 `JSExport` 反射 |
| `QuickLookThumbnailing` | Windows 通过 `IShellItemImageFactory` 生成文件和图标缩略图 |

CrossSwift 是独立项目，与 Apple 无关。
