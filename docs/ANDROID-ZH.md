# Android 后端

**非官方实现；与 Apple 无关。**

[English](./ANDROID.md) | 简体中文

SwiftUI 视图与应用源码可直接针对 CrossSwift 的 `SwiftUI` 门面模块（`CrossSwiftUIRuntime` + `CrossSwiftUI`）交叉编译为 Android 原生库。`CrossSwiftUIRuntime` 在 Swift 侧负责视图求值、`@State` / `@Observable` 状态追踪、布局计算与 `NodeID` 身份维护；`CrossSwiftUI`（`Sources/CrossSwiftUI/Android`，`AndroidHost` + `CSwiftUIAndroid`）则通过 JNI 将布局快照与用户交互桥接至 Jetpack Compose（`SwiftUIComposeHost` 与 `AndroidStyleRenderers`）。

```text
SwiftUI 视图 → CrossSwiftUIRuntime → CrossSwiftUI (AndroidHost) → JNI → SwiftUIComposeHost (Compose)
                     ↑                                                        │
                     └───────── 点击、文本输入、选择、滚动与返回键 ──────────────┘
```

## 包依赖图与构建方式

由于 SwiftPM 在构建宿主机上求值 `Package.swift`，Android 构建通过 `CROSS_SWIFTUI_ANDROID=1` 选择独立的 SwiftPM 依赖图（仅构建 `CrossSwiftUIRuntime`、`CrossSwiftUIRuntimeMacros`、`CSwiftUIAndroid`、`CrossSwiftUI` 与 `SwiftUI`，不解析桌面端 `NativeAPI` 或 WebAssembly 依赖），并配合 [官方 Swift SDK for Android][swift-sdk] 交叉编译。

支持以下两种构建工作流：

1. **通过 `CrossXcodeBuild`（`crossxcodebuild`）直接构建未修改的 `.xcodeproj`**：
   `AndroidBuilder` 会自动为 `arm64-v8a`（及可选 `x86_64`）交叉编译应用 Target，裁剪原生 `.so` 符号，打包 `libc++_shared.so` 与编译后的 `.xcassets` / `.xcstrings` 资源，生成接入 `_crossSwiftAndroidCreate` 的 Jetpack Compose `MainActivity.kt`，并调用 Gradle 产出 `<ProductName>.apk`：
   ```bash
   swift run crossxcodebuild \
     -project Examples/Galleries/SwiftUI/SwiftUIGallery.xcodeproj \
     -scheme SwiftUIGallery \
     -configuration Release \
     -destination generic/platform=Android \
     -derivedDataPath build clean build
   ```
2. **独立 Gradle 工程集成**：
   使用 `CROSS_SWIFTUI_ANDROID=1`、`CrossSwiftUI` 与 `CSwiftUIAndroid` 编译动态库，并在自定义 Kotlin `Activity` 中通过 `SwiftUIComposeHost` 嵌入 `AndroidHost`。

## 渲染通道分工（`SwiftUI` 与 `SwiftCompose`）

遵循 [`specs/mobile-toolkits.md`](../specs/mobile-toolkits.md)，CrossSwift 在 Android 上采用正交双通道架构：

- **`SwiftUI` 通道（iOS 1:1 复刻，默认）**：`SwiftUIComposeHost` 始终在 Android 上忠实复刻 iOS 1:1 的视觉、几何与交互体验（包括半透明玻璃导航栏/标签栏、内嵌分组列表、胶囊开关/滑块/分段/步进器、底部卡片、操作表与弹窗），同时完整保留 Android 原生系统底座能力（边到边安全区、系统栏前景亮度同步、输入法 IME 组合输入与选区、无障碍语义、系统返回手势、剪贴板/外部 URL 跳转与矢量图标绘制）。
- **`SwiftCompose` 通道（地道原生 Android Material 3）**：需要原生 Android Material 3 组件、原生布局、排版、涟漪反馈与动效的应用或跨平台组件库，可通过 `crossxcodebuild` 直接传入 `CROSS_MOBILE_TOOLKIT=compose`（或在源码直接 `import SwiftCompose` 时传入 `CROSS_MOBILE_TOOLKIT=auto`）一键构建 APK，无需在应用仓库手写任何 Gradle 脚手架。`crossxcodebuild` 会自动编排 `CrossNativeToolkitCore`、`SwiftCompose`、`SwiftComposeAndroid`、纯 Swift 本地 SwiftPM 依赖以及 Material 3 Gradle 宿主工程（`GeneratedComposeDispatcher.kt` + `SwiftComposeBridge.kt` + `MainActivity.kt`）：
  ```bash
  swift run crossxcodebuild \
    -project /path/to/Example.xcodeproj \
    -scheme Example \
    -configuration Debug \
    -destination generic/platform=Android \
    -derivedDataPath build \
    CROSS_MOBILE_TOOLKIT=compose \
    build
  ```
  （另见 [SwiftCompose 示例工程](../Examples/Galleries/SwiftCompose)，HarmonyOS 原生 ArkUI 通道对应 `CROSS_MOBILE_TOOLKIT=arkui`。）

> **废弃配置说明**：`ANDROID_UI_STYLE` 与 `ANDROID_STYLE_SWITCHER` 已标记废弃并忽略（设置为非 `ios` 或启用值时会在构建期向 `stderr` 输出废弃警告）。`SwiftUI` 通道不再提供运行时风格切换按钮，固定按 iOS 1:1 渲染。

## 支持能力与宿主集成

- **排版测量与布局**：Compose 侧通过 `TextMeasurer` 按当前屏幕密度测量真实字体尺寸并回传给 `CrossSwiftUIRuntime`，确保 Swift 布局框与 Compose 文本渲染一致；自定义 Compose `Layout` 按像素坐标放置子节点并以 `NodeID` 作为键值复用组合项。
- **控件与容器**：支持 `Text`、`Button`（`plain`、`bordered`、`borderedProminent` 及自定义 `ButtonStyle` 点击热区）、`TextField`、`SecureField`、多行 `TextEditor`、键盘提交（`onSubmit`）、`Toggle`、`Slider`、`Stepper`、`Picker`、`Menu`、`ProgressView`、`List`、`Form`、`Section`、`ScrollView`（纵向/横向及 `ScrollViewProxy.scrollTo`）、`NavigationStack` / `NavigationPath`、`NavigationLink`、`TabView`、`DisclosureGroup`、`Gauge`、`DatePicker`、`ColorPicker`、`AsyncImage`、`Table`、`.sheet`、`.confirmationDialog` 与 `.alert`。
- **图形、动画与资源**：支持几何形状、圆角、边框、`graphicsLayer` 旋转/缩放变换、投影阴影、自定义矢量裁剪路径、`.blur`、线性/径向/角度渐变、打包在 `Resources/` 中的位图，以及多层矢量路径（SF Symbols、`.xcassets` 图像集与 PDF/SVG 矢量图）。
- **异步更新、动画与宿主集成**：`CSwiftUIAndroid` 提供线程安全的 `JavaVM` 桥接（`scheduleAsyncRender` 与 `openURL`），使 `.task`、`Timer`、`AsyncImage` 与 `@Observable` 变更能够自动向 Android 主线程 `Looper` 推送最新快照，并由 `Choreographer` 帧循环驱动 `CrossSwiftUIRuntime` 动画。系统深浅色模式（`isSystemInDarkTheme`）实时同步至 `EnvironmentValues.colorScheme`，`OpenURLAction` 拉起系统 `ACTION_VIEW` Intent，`AndroidHost` 在 `Activity.onDestroy`（`AutoCloseable`）时释放底层 Swift `Renderer`。`@State` 状态在当前挂载宿主实例生命周期内跨 Compose 重组保持。

完整的 Android 构建设置（`ANDROID_ABIS`、`ANDROID_API_LEVEL`、`SWIFT_ANDROID_SDK`）请参见 [`skills/xcodebuild/references/platforms.md`](../skills/xcodebuild/references/platforms.md)，运行时行为边界请参见 [DIVERGENCES-ZH.md](DIVERGENCES-ZH.md)。

[swift-sdk]: https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html
