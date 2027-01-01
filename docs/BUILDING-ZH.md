# 使用 CrossSwift 构建应用

[CrossSwift](../README-ZH.md) · [English](BUILDING.md) · 简体中文

[Windows](#windows) · [Linux](#linux) · [WebAssembly](#webassembly) · [Android](#android) · [HarmonyOS](#harmonyos) · [测试](#测试)

在 CrossSwift 仓库根目录执行命令。首次构建需要联网。想直接运行 [XcodeDemo](../Examples/XcodeDemo/XcodeDemo.xcodeproj)，请跳到目标平台。

## 构建自己的 Xcode 工程

1. 将 `-project` 后的路径换成你的 `.xcodeproj`。工作区用 `-workspace path/to/App.xcworkspace`。
2. 用 `-list` 查找方案名，把 `-scheme` 后的 `XcodeDemo` 换成该名称。
3. 用 `-showBuildSettings` 核对平台和输出目录。

```bash
swift run crossxcodebuild -list -json -project Examples/XcodeDemo/XcodeDemo.xcodeproj
swift run crossxcodebuild -showBuildSettings -json \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj -scheme XcodeDemo \
  -configuration Release -destination generic/platform=Wasm -derivedDataPath build
```

`crossxcodebuild` 支持部分 `xcodebuild` 命令。迁移前请核对 [API 兼容性](COMPAT-ZH.md)和[平台差异](DIVERGENCES-ZH.md)。

| 需求 | 做法 |
| --- | --- |
| 清理后重建 | 在命令末尾加 `clean build`，默认只执行 `build` |
| 覆盖构建设置 | 追加 `KEY=VALUE` |
| 找到产物 | 指定 `-derivedDataPath build` 后，默认输出到 `build/Build/Products/<配置名>/<产物名>/` |
| 在仓库外构建 | 将 `crossxcodebuild` 加入 `PATH`，省略 `swift run`，用 `--crossswift-path` 指定仓库路径 |

### 应用标识

CrossSwift 优先使用工程的 `PRODUCT_BUNDLE_IDENTIFIER`。HarmonyOS 直接用它作为 `bundleName`，Android 将它转换为合法的 `applicationId`。工程未指定标识时，默认使用 `dev.crossswift.app.<name>`。

普通示例使用 `dev.crossswift.examples.<name>`。四个 Gallery 使用 `dev.crossswift.examples.gallery.<desktop|mobile|compose|arkui>`。Android 运行时的包名固定为 `dev.crossswift.swiftui` 和 `dev.crossswift.compose`，与应用标识相互独立。

## NativeAPI

Windows、Linux 和 HarmonyOS 需要 [NativeAPI](https://github.com/libnativeapi/nativeapi) 的 Swift 绑定。首次使用时，将仓库克隆到 CrossSwift 的同级目录。

```bash
git clone https://github.com/libnativeapi/nativeapi.git ../nativeapi
git -C ../nativeapi submodule update --init core
```

已有仓库只需初始化 `core` 子模块。若仓库不在同级目录，用 `NATIVEAPI_SWIFT_PATH` 或 `--nativeapi-path` 指定 `bindings/swift` 的绝对路径。已验证的版本见 [CI 配置](../.github/workflows/ci.yml)中的 `NATIVEAPI_REF`。

## Windows 和 Linux 上的 Foundation

有包依赖的应用默认使用完整 Foundation。要启用 FoundationEssentials，在应用目标上设置 `CROSS_SWIFTUI_DESKTOP_FOUNDATION = essentials`，确保 CLI 和包都支持此模式。环境变量 `CROSS_SWIFTUI_FOUNDATION=full` 可切回完整版。

- **依赖**　确认各个包能脱离 AppKit 和 FoundationNetworking 运行。精简模式使用独立的 SwiftPM 构建目录，并定义 `CROSS_SWIFTUI_ESSENTIALS`。
- **日期**　Linux 需安装 ICU 才能显示本地化的月份和星期名。缺少 ICU 时只提供有限的公历格式。
- **偏好设置**　`UserDefaults` 依次按套件名、包标识符、可执行文件名确定存储域。属性列表放在 Windows 本地应用数据目录或 Linux 的 `XDG_CONFIG_HOME`（默认 `~/.config`）。只有文件不存在时才读旧版 JSON，读不出的属性列表会原样保留。

在 Linux 上运行 `bash Tests/DesktopEssentials/check-linux.sh` 可对比两种模式。

## Windows

**准备**　Swift 6.4.2 或更高版本、含 C++ 工具的 Visual Studio Build Tools、Windows SDK 和 [NativeAPI](#nativeapi)。

在 PowerShell 中运行测试。若使用自定义路径，请修改第一行。准备脚本会修复 Git 检出成文本的符号链接。

```powershell
$env:NATIVEAPI_SWIFT_PATH = (Resolve-Path ../nativeapi/bindings/swift).Path
& "$env:NATIVEAPI_SWIFT_PATH/scripts/prepare-windows.ps1"
swift build --build-system native
swift test --build-system native
swift run --build-system native Counter --smoke
```

测试通过后，构建 Release 版本。

```powershell
swift run --build-system native crossxcodebuild `
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj `
  -scheme XcodeDemo -configuration Release `
  -derivedDataPath build
```

**产物**　`XcodeDemo.exe`、运行时 DLL、`Resources/` 和应用图标。

**排错**　如果 MSVC 标准库提示随工具链提供的 Clang 版本过低，请参考 [Windows CI 的编译参数](../.github/workflows/ci.yml)。
Swift 6.3.1 存在已知的 [Foundation 链接问题](https://github.com/swiftlang/swift/issues/88132)。

## Linux

**准备**　Swift 6.0 或更高版本和 [NativeAPI](#nativeapi)。以下以 Ubuntu 为例。

安装依赖后，在桌面会话中测试窗口。无桌面环境时，参考 [CI 配置](../.github/workflows/ci.yml)中的 Xvfb 命令。

```bash
sudo apt-get install build-essential pkg-config libgtk-4-dev libsqlite3-dev libx11-dev libxi-dev
swift run Counter --smoke
```

构建 Release 版本。

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -derivedDataPath build
```

**产物**　`XcodeDemo` 可执行文件、`lib/` 下的共享库、`Resources/`、`.desktop` 启动器和 `hicolor` 图标。

## WebAssembly

**准备**　macOS 或 Linux、Swift.org 的 Swift 6.4.2、Node.js 和 npm。

### 安装 SDK

安装后用 `swift sdk list` 确认存在 `swift-6.4.2-RELEASE_wasm`。

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/wasm-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_wasm.artifactbundle.tar.gz \
  --checksum 83baca83553f8c443cda7b84800912e6e709c3acd2e7ebf277794ca5836c0da5
swift sdk list
```

### 本地开发

按[快速开始](../README-ZH.md#在浏览器中试跑-xcodedemo)启动开发服务器。端口冲突时加 `--port 8080`。装有多个工具链时，用 `SWIFT_TOOLCHAIN_BIN` 指定 Swift.org 的 `swift` 所在目录。

### 发布静态站点

运行以下命令，打开 [127.0.0.1:8000](http://127.0.0.1:8000) 预览。只有本地预览需要 Python 3。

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

保留 `crossswift.js`、`app/` 和 `Resources/` 目录即可。`crossxcodebuild` 默认已将 WASI shim 打包为 `app/wasi-shim/` 下的相对路径 ES 模块，无需额外的打包器或 `<script type="importmap">`。启动前先初始化其他依赖，确保空容器宽高大于零。

每个页面运行一个 Swift 应用。所有窗口在容器内共享同一个 Wasm 实例。

```html
<div id="app" style="position:relative;height:480px;overflow:hidden"></div>
<script type="module">
  import { startApp } from "./crossswift.js"
  const app = await startApp({ root: document.getElementById("app"), embedded: true })
  // Call app.unmount() when removing the container.
</script>
```

`embedded: true` 保留网页标题。移除容器前调用 `app.unmount()` 释放窗口和监听器。

| 选项 | 用途 |
| --- | --- |
| `module` | 传入 Wasm 地址（含 `.wasm.gz` / `.wasm.zst`）或 `WebAssembly.Module`。资源路径相对 `crossswift.js` 解析 |
| `windowMode` | 默认 `"auto"`。指定 `"desktop"` 或 `"single"` 会校验构建是否匹配 |
| `initialWindow` | 指定启动场景。之后用 `app.openWindow(id)` 打开或激活窗口 |
| `onEmpty` | 最后一个窗口关闭时触发，可在回调里卸载应用 |

`"desktop"` 模式下，首个窗口也可浮动，窗口外的点击交给网页处理。用 `.windowStyle(.hiddenTitleBar)` 隐藏标题栏后，拖动顶部空白区域可移动窗口，双击可最大化或还原，右键可打开窗口菜单。

**重复启动**　从 `crossswift.js` 导入 `prepareApp`，保存 `const prepared = await prepareApp({ module, windowMode, signal })`。每次先卸载旧实例，再调用 `await prepared.mount({ root, embedded: true, initialWindow, signal })`，即可复用编译后的模块和清单。每次挂载都会创建新的 WASI 状态和窗口。构建或资源变化后需重新准备。

**压缩**　传入 `--compress gzip` 或 `--compress zstd`（或设置 `CROSS_SWIFTUI_WASM_COMPRESS=zstd`）可生成内容哈希命名的 `.wasm.gz` / `.wasm.zst` 产物并自动更新 `app/instantiate.js`。`crossswift.js` 内建流式解压，使用 `--compress zstd` 时会自动随应用打包 `app/fzstd.mjs` 及其许可证。

**目标平台覆盖**　可在 `.xcodeproj` 同级放置 `crossswift.overrides.json`（或传入 `--overrides <file>`、`--override-package <name>=<path>`、`--exclude-source <pattern>`、`--include-source <path>`、`--replace-entry <file>`），按目标平台声明式覆盖 SwiftPM 包路径、排除原生源文件或替换 `@main` 入口，无需克隆和修改 `project.pbxproj`。

安装 Playwright 和 Chrome 后，用 `node Tests/WebBackend/embed.cjs <WindowScenes产物目录>`
验证自定义挂载和多窗口。

## Android

**准备**　macOS 或 Linux、Swift.org 的 Swift 6.4.2、JDK 17、Android SDK 和 NDK r30 或更高版本。非默认路径需设置 `ANDROID_HOME` 和 `ANDROID_NDK_HOME`。

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/android-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_android.artifactbundle.tar.gz \
  --checksum 4d6ad63ea74becd58e123ff58b1b48c3be5ec0db0dff0ea5abe37ac007dd3233
```

构建 Release 版本。

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Android \
  -derivedDataPath build
```

**产物**　Gradle 工程和 `XcodeDemo.apk`。只生成工程时，检查 `PATH` 中的 `java` 和 Android SDK 路径。

同时构建两种架构可加 `ANDROID_ABIS=arm64-v8a,x86_64`。界面框架选择见 [Android 指南](ANDROID-ZH.md)。

## HarmonyOS

**准备**　macOS 或 Linux、[NativeAPI](#nativeapi) 和 Swift.org 的 Swift 6.4.2。

按照 [HarmonyOS CI 任务](../.github/workflows/ci.yml)中的步骤下载并解压 ARM64 Swift Static Linux SDK。
将 `SWIFT_STATIC_LINUX_SDK` 设为解压后的 `.artifactbundle` 目录。

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=HarmonyOS \
  -derivedDataPath build
```

**产物**　`runtime/` 中包含 Swift 目标文件和静态库，`AppScope/` 和 `entry/` 中是 ArkUI Stage 模型工程。
检测到 DevEco Studio 后，构建工具会调用 `ohpm` 和 `hvigorw` 生成未签名的 `XcodeDemo.hap`。
如果安装目录不是 `/Applications/DevEco-Studio.app/Contents`，请设置 `DEVECO_STUDIO_HOME`。

## Rust UniFFI

`crossxcodebuild uniffi` 可为 Apple、Linux、Windows 和 Android 目标构建 Rust UniFFI 库、生成 Swift 绑定，并按需暂存、嵌入和签名产物。传入 `--json`（隐含 `--dry-run`）可安全预览执行计划，不运行外部工具也不写入文件。

```bash
swift run crossxcodebuild uniffi \
  --manifest-path path/to/Cargo.toml \
  --crate-name demo_ffi \
  --target macos-arm64 \
  --json
```

- **Swift 绑定**　添加 `--generate-swift --swift-out <dir> --ffi-out <dir>` 生成 `.swift`、C 头文件和 `module.modulemap`。通过 `--bindgen-bin <file>` 或 `--bindgen-cargo-bin <name>` 指定与 crate 的 UniFFI 版本匹配的 `uniffi-bindgen`，可用 `--host-library <file>` 复用已有的宿主 `cdylib`。
- **暂存与嵌入**　传入 `--stage-dir <dir>` 汇总构建产物（`macos-universal` 和 `ios-sim-universal` 的 `lipo` 合并必需此项）。传入 `--embed-dir <dir>` 将 `cdylib` 产物复制到应用目录（如 `Frameworks` 或 Android `jniLibs`）。
- **签名与限制**　签名默认关闭，仅在显式传入 `--sign-identity <id>` 时执行（临时签名用 `-`），可配合 `--hardened-runtime` 和 `--strip`。签名要求指定 `--stage-dir` 或 `--embed-dir`，且仅适用于 Apple 的 `cdylib` 产物。iOS 目标仅支持 `staticlib`，Android 目标仅支持 `cdylib`，`--embed-dir` 不接受静态库。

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

[SwiftPM 主包](../Package.swift) 名为 `CrossSwift`，平台后端模块名为 `CrossSwiftUI`。
模块划分、渲染流程和无界面测试见[架构文档](ARCHITECTURE-ZH.md)。
