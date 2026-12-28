# Android 后端

[English](./ANDROID.md) | 简体中文

已有 SwiftUI 工程可以直接构建 APK。要在现有 Android 应用里嵌入 SwiftUI，也可以把 Swift 代码编译成动态库，交给 Kotlin 加载。

先按 [Android 构建指南](BUILDING-ZH.md#android)准备工具链。Swift 6.4.2 需要 Android NDK r30 或更高版本。

## 包依赖图与构建方式

### 从 Xcode 工程生成 APK

在 CrossSwift 仓库根目录执行以下命令。换成自己的工程时，修改 `-project` 和 `-scheme`。

```bash
swift run crossxcodebuild \
  -project Examples/MobileUIGallery/MobileUIGallery.xcodeproj \
  -scheme MobileUIGallery \
  -configuration Release \
  -destination generic/platform=Android \
  -derivedDataPath build clean build
```

`AndroidBuilder` 默认编译 `arm64-v8a`，打包动态库和资源，生成 `MainActivity.kt`，再调用 Gradle 输出 `<ProductName>.apk`。

需要同时支持模拟器时，可加 `ANDROID_ABIS=arm64-v8a,x86_64`。API 级别和 SDK 路径见[构建选项](../skills/xcodebuild/references/platforms.md)。

Debug 构建使用调试证书。Release 不再自动使用调试证书，未提供签名配置时会输出未签名 APK。分发前请使用正式密钥签名。本机调试可将上面的配置改为 `-configuration Debug`。

### AndroidLiquidGlass

SwiftUI 控件默认使用内置材质。要启用可选模块，在应用 Target 的构建设置中指定 `ANDROID_LIQUID_GLASS=YES`，或将它加在上面命令最后的 `build` 前。无需修改 SwiftUI 代码。省略该设置或设为 `NO` 时，构建不会引入该模块及其依赖。

启用时需要安装 Android SDK Platform 37.1，默认最低 API 级别从 23 提升到 31。若显式指定 `ANDROID_API_LEVEL`，其值必须至少为 31。API 31–32 的设备及未启用硬件加速的视图仍使用内置材质。

`Sources/AndroidLiquidGlass/src/main` 是基于 Glasmio Core 和 Glass 的独立 Compose 库，负责背景采样、折射、拖动和回弹。原生 Compose 项目可调用 `rememberGlassBackdrop()`，把返回值的 `source` 应用到页面上，再将同一个背景传给同级的 `LiquidGlassTabBar` 和 `liquidGlassNavigationSurface`。分段选择器 `LiquidGlassSegmentedControl`、开关 `LiquidGlassToggle` 和滑块 `LiquidGlassSlider` 直接采样各自的轨道，无需页面背景。

CrossSwiftUI 提供 `GlassRenderer` 接口、Swift 状态绑定、图标和文字。构建器只在启用时把 `integration/CrossSwiftUI` 中的适配器编入应用。SwiftCompose 宿主不使用该设置。

支持标签栏与导航栏、底部与键盘工具栏、各位置搜索框、带边框按钮、控件组、开关、按钮式 Toggle、复选框、滑块、步进器、菜单、上下文菜单、分段／菜单／滚轮选择器、日期与时间选择器、警告框、确认对话框、浮层、Sheet、带边框输入框、进度指示器、角标和折叠组标题。无边框按钮与输入框保留透明样式。

可用 `.buttonStyle(.glass)` 或 `.buttonStyle(.glassProminent)` 显式指定玻璃按钮。悬浮按钮可使用 plain 样式，在标签上添加 `.glassEffect(.regular.interactive(), in: Circle())`。[Gallery 验收说明](../Tests/Android/LiquidGlass/README.md) 包含着色、透明、融合与形变示例。

### 接入现有 Gradle 工程

1. 设置 `CROSS_SWIFTUI_ANDROID=1`，让 SwiftPM 跳过桌面和 Web 依赖。
2. 使用[官方 Swift SDK for Android][swift-sdk]，将依赖 `CrossSwiftUI` 和 `CSwiftUIAndroid` 的应用编译为动态库。
3. 在 Kotlin `Activity` 中用 `SwiftUIComposeHost` 挂载 `AndroidHost`。在 `onDestroy` 中关闭宿主，释放 Swift 渲染器。

## Android UI 框架

| 目标 | 导入 | 布局与外观 |
| --- | --- | --- |
| 复用 SwiftUI 界面 | `import SwiftUI` | Swift 计算布局，交互参照 iOS 27 |
| 使用 Android 原生组件 | `import SwiftCompose` | Jetpack Compose 负责布局，使用 Material 3 |

选择 [SwiftCompose](../specs/swiftcompose.md) 时，在 `Entry.Android.swift` 中定义 `makeComposeSession() -> ComposeSession`。构建工具会生成 JNI 入口和 Gradle 工程。

用 [SwiftComposeGallery](../Examples/SwiftComposeGallery) 验证配置：

```sh
swift run crossxcodebuild \
  -project Examples/SwiftComposeGallery/SwiftComposeGallery.xcodeproj \
  -scheme SwiftComposeGallery -configuration Debug \
  -destination generic/platform=Android -derivedDataPath build build
```

## 支持能力与宿主集成

以点击 SwiftUI 按钮为例，一次更新经过三步。

1. **接收事件。** Compose 通过 JNI 把点击交给 Swift。文本输入、滚动和返回键也走这条路径。
2. **计算界面。** `CrossSwiftUIRuntime` 读取状态并计算布局。Compose 用 `TextMeasurer` 测量文字，把结果传回 Swift。
3. **更新控件。** `AndroidHost` 将布局快照送到 Android 主线程。Compose 按 `NodeID` 复用控件。同一宿主内的重组会保留 `@State`。

`.task`、`Timer` 和 `AsyncImage` 等异步更新由 `CSwiftUIAndroid` 通知主线程。动画由 `Choreographer` 驱动。系统主题同步到 `colorScheme`，`openURL` 使用 `ACTION_VIEW`。

控件支持范围见 [API 兼容性表](COMPAT-ZH.md)，渲染限制见[已知差异](DIVERGENCES-ZH.md)。

CrossSwift 是独立项目，与 Apple 无关。

[swift-sdk]: https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html
