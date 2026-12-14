# 使用 CrossSwift 构建应用

[CrossSwift](../README-ZH.md) · [English](BUILDING.md) · 简体中文

[Windows](#windows) · [Linux](#linux) · [WebAssembly](#webassembly) · [Android](#android) · [HarmonyOS](#harmonyos) · [测试](#测试)

以下命令都在 CrossSwift 仓库根目录执行。示例使用 [XcodeDemo](../Examples/XcodeDemo/XcodeDemo.xcodeproj)，
这个 macOS 工程也可以用 Apple 的 `xcodebuild` 构建。请先按目标平台准备好环境，首次构建需要联网下载依赖。

## 构建自己的 Xcode 工程

将下方路径换成你的 `.xcodeproj`，或使用 `-workspace path/to/App.xcworkspace` 指定工作区。
先用 `-list` 查看可用的方案，再将目标平台构建命令中的 `XcodeDemo` 换成对应的方案名。
用 `-showBuildSettings` 可以确认目标平台和产物路径。

```bash
swift run crossxcodebuild -list -json -project Examples/XcodeDemo/XcodeDemo.xcodeproj
swift run crossxcodebuild -showBuildSettings -json \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj -scheme XcodeDemo \
  -configuration Release -destination generic/platform=Wasm -derivedDataPath build
```

`crossxcodebuild` 兼容部分 `xcodebuild` 命令。它会读取 `project.pbxproj`、`.xcconfig`、
`Package.resolved` 和 `Info.plist`，适配 SwiftPM 依赖，编译资源目录（`.xcassets`）和
本地化目录（`.xcstrings`）。请对照 [API 兼容性表](COMPAT-ZH.md)和[平台差异](DIVERGENCES-ZH.md)检查项目用到的功能。

- 默认执行 `build`。在命令末尾加上 `clean build` 可清理后重建，加上 `KEY=VALUE` 可覆盖构建设置。
- 使用 `-derivedDataPath build` 时，产物默认位于 `build/Build/Products/<配置名>/<产物名>/`，工程可自行指定输出目录。
- 如果已将 `crossxcodebuild` 加入 `PATH`，可省略 `swift run`。在仓库外执行时，用 `--crossswift-path` 指定 CrossSwift 仓库路径。

## NativeAPI

构建 Windows、Linux 和 HarmonyOS 版本需要 [nativeapi](https://github.com/libnativeapi/nativeapi) 的 Swift 绑定。
首次使用时，可以将它克隆到 CrossSwift 的同级目录。

```bash
git clone https://github.com/libnativeapi/nativeapi.git ../nativeapi
git -C ../nativeapi submodule update --init core
```

如果已有本地仓库，请先初始化它的 `core` 子模块，再将 `NATIVEAPI_SWIFT_PATH` 设为其中
`bindings/swift` 目录的绝对路径。也可以用 CLI 参数 `--nativeapi-path` 指定。
已通过测试的版本见 [CI 配置](../.github/workflows/ci.yml)中的 `NATIVEAPI_REF`。
桌面端由 SwiftPM 直接编译原生源码。

## Windows

安装 Swift 6.4.2 或更高版本、含 C++ 工具的 Visual Studio Build Tools 和 Windows SDK。
准备好 [NativeAPI](#nativeapi) 后，在 PowerShell 中执行以下命令。
如果 Git 将符号链接检出成了文本文件，准备脚本会修复这些链接。使用自定义路径时请调整第一行。

```powershell
$env:NATIVEAPI_SWIFT_PATH = (Resolve-Path ../nativeapi/bindings/swift).Path
& "$env:NATIVEAPI_SWIFT_PATH/scripts/prepare-windows.ps1"
swift build --build-system native
swift test --build-system native
swift run --build-system native Counter --smoke
```

```powershell
swift run --build-system native crossxcodebuild `
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj `
  -scheme XcodeDemo -configuration Release `
  -derivedDataPath build
```

产物包括 `XcodeDemo.exe`、运行时 DLL、`Resources/` 和应用图标。
如果 MSVC 标准库提示随工具链提供的 Clang 版本过低，请参考 [Windows CI 的编译参数](../.github/workflows/ci.yml)。
Swift 6.3.1 存在已知的 [Foundation 链接问题](https://github.com/swiftlang/swift/issues/88132)。

## Linux

安装 Swift 6.0 或更高版本并准备好 [NativeAPI](#nativeapi)。
以下命令适用于 Ubuntu。安装 GTK 4 开发包后，请在桌面会话中运行窗口启动测试。

```bash
sudo apt-get install build-essential pkg-config libgtk-4-dev libsqlite3-dev libx11-dev libxi-dev
swift run Counter --smoke
```

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -derivedDataPath build
```

产物包括 `XcodeDemo` 可执行文件、`lib/` 下的共享库、`Resources/`、`.desktop` 启动器和 `hicolor` 图标。
无桌面环境时请参考 [CI 配置](../.github/workflows/ci.yml)中的 Xvfb 命令。

## WebAssembly

在 macOS 或 Linux 上使用 Swift.org 发布的 Swift 6.4.2 工具链，并安装 Node.js 和 npm。
首次使用时安装配套的 SDK，确认列表中有 `swift-6.4.2-RELEASE_wasm`。

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/wasm-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_wasm.artifactbundle.tar.gz \
  --checksum 83baca83553f8c443cda7b84800912e6e709c3acd2e7ebf277794ca5836c0da5
swift sdk list
```

按照 [README 快速开始](../README-ZH.md#在浏览器中试跑-xcodedemo)启动开发服务器。
如果 8000 端口已被占用，可在命令末尾加上 `--port 8080`。
如果安装了多个工具链，可将 `SWIFT_TOOLCHAIN_BIN` 设为对应版本的 Swift.org `swift` 可执行文件所在的目录。

要构建发布版，请执行以下命令并打开 [127.0.0.1:8000](http://127.0.0.1:8000)。只有本地 HTTP 服务需要 Python 3。

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Wasm \
  -derivedDataPath build
python3 -m http.server 8000 --bind 127.0.0.1 --directory build/Build/Products/Release/XcodeDemo
```

部署时请复制整个 `XcodeDemo/` 目录，包括 `index.html`、`app/` 和 `Resources/`。
独立 SwiftPM 工程可依赖 `SwiftUI` 产物和 JavaScriptKit 的 `PackageToJS` 插件，
运行 `CROSS_SWIFTUI_WEB=1 swift package --swift-sdk <id> js`，并参考 [HTML 宿主模板](../Web/index.html)。

### 浏览器多窗口

如果相邻的 `../nativeapi/bindings/swift` 包含带 Web 窗口宿主的 core 子模块，
`crossxcodebuild` 会自动将宿主打包进应用。也可以用 `--nativeapi-path` 指定 Swift 绑定目录。
没有宿主时，Web 应用仍以单窗口模式启动。

```bash
swift run crossxcodebuild \
  -project Examples/WindowScenes/WindowScenes.xcodeproj \
  -scheme WindowScenes -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

在 [WindowScenes 示例](../Examples/WindowScenes/WindowScenes/WindowScenesApp.swift) 中，
点击两次 **New document**，每个文档的计数独立。再次点击 **Open inspector** 会激活已有窗口。
`dismissWindow()` 关闭调用它的窗口，`dismissWindow(id:)` 可从主窗口关闭检查器。
窗口都在同一页面内。资源热重载会刷新所有窗口，重新加载 WASM 模块时只恢复主窗口。

### 嵌入网页

部署整个产物目录，保留 `crossswift.js`、`app/node_modules` 和 `Resources`。
将应用直接挂载到页面中的空容器。每个文档同时运行一个 Swift 应用，主窗口和子窗口
共享同一个 Wasm 实例，都在容器内活动。启动时容器的宽度和高度都应大于零。
保留 import map，并将导入路径指向部署目录。

```html
<div id="app" style="position:relative;height:480px;overflow:hidden"></div>
<script type="importmap">
  {"imports":{"@bjorn3/browser_wasi_shim":"./app/node_modules/@bjorn3/browser_wasi_shim/dist/index.js"}}
</script>
<script type="module">
  import { startApp } from "./crossswift.js"
  const app = await startApp({ root: document.getElementById("app"), embedded: true })
  // Call app.unmount() when removing the container.
</script>
```

`embedded: true` 会保留宿主网页的标题。移除容器前调用 `app.unmount()` 释放窗口和监听器。
资源路径以 `crossswift.js` 为基准。启动模块会自动识别 NativeAPI 窗口导入。
可以通过 `module` 传入自定义 Wasm 地址（包括 `.wasm.gz`）或已编译的
`WebAssembly.Module`。`windowMode` 默认为 `"auto"`，指定 `"desktop"` 或
`"single"` 时会校验构建是否匹配。如有其他运行时依赖，请在 `startApp` 前初始化。

设置 `windowMode: "desktop"` 可让第一个窗口也浮动，并让窗口外的点击传给宿主页面。
使用 `initialWindow` 指定启动场景，调用 `app.openWindow(id)` 打开或激活命名窗口。
关闭最后一个窗口时会触发 `onEmpty`，宿主可在该回调中卸载应用。

在 `Window` 或 `WindowGroup` 上使用 `.windowStyle(.hiddenTitleBar)`，即可用应用的工具栏替代系统标题栏。
拖动顶部空白区域可以移动窗口，双击可最大化或还原，右键可打开窗口操作菜单。
按钮、输入框和链接保留原有交互。

安装 Playwright 和 Chrome 后，用 `node Tests/WebBackend/embed.cjs <WindowScenes产物目录>`
验证自定义挂载和多窗口。

## Android

在 macOS 或 Linux 上安装 Swift.org 发布的 Swift 6.4.2、JDK 17、Android SDK 和 NDK，
以及配套的 Swift SDK for Android。自定义安装路径时请设置 `ANDROID_HOME` 和 `ANDROID_NDK_HOME`。

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/android-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_android.artifactbundle.tar.gz \
  --checksum 4d6ad63ea74becd58e123ff58b1b48c3be5ec0db0dff0ea5abe37ac007dd3233
```

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Android \
  -derivedDataPath build
```

输出目录中应有 Gradle 工程和 `XcodeDemo.apk`。如果只生成了工程，请检查 `PATH` 中是否有 `java`，
并确认构建工具能找到 Android SDK。加上 `ANDROID_ABIS=arm64-v8a,x86_64` 可同时构建两种架构。
Material 3 和 iOS Liquid Glass 风格的配置见 [Android 指南](ANDROID-ZH.md)。

## HarmonyOS

在 macOS 或 Linux 上准备好 [NativeAPI](#nativeapi) 和 Swift.org 发布的 Swift 6.4.2。
按照 [HarmonyOS CI 任务](../.github/workflows/ci.yml)中的步骤下载并解压 ARM64 Swift Static Linux SDK。
将 `SWIFT_STATIC_LINUX_SDK` 设为解压后的 `.artifactbundle` 目录。

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=HarmonyOS \
  -derivedDataPath build
```

`runtime/` 中包含 Swift 目标文件和静态库，`AppScope/` 和 `entry/` 中是 ArkUI Stage 模型工程。
检测到 DevEco Studio 后，构建工具会调用 `ohpm` 和 `hvigorw` 生成未签名的 `XcodeDemo.hap`。
如果安装目录不是 `/Applications/DevEco-Studio.app/Contents`，请设置 `DEVECO_STUDIO_HOME`。

## 测试

在 macOS（Swift 6.0 及以上）或配置好的 Linux 上执行以下命令。Windows 请使用上方的 [PowerShell 命令](#windows)。

```bash
swift build
swift test
swift run Counter
```

在 macOS 上，[Counter](../Examples/Counter) 使用 Apple 原生 SwiftUI。
同级目录中有 [NativeAPI](#nativeapi) 时，还会启用 AppKit 和 UIKit 相关测试。
在 Windows 和 Linux 上，`Counter --smoke` 会打开 CrossSwift 窗口并在三秒后退出。去掉 `--smoke` 即可手动操作。

为兼容已有 SwiftPM 依赖，[Package.swift](../Package.swift) 沿用 `CrossSwiftUI` 包名。
模块划分、渲染流程和无界面测试见[架构文档](ARCHITECTURE-ZH.md)。
