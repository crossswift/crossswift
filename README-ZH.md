# CrossSwift

[English](README.md) · 简体中文

**让 SwiftUI 应用在 Windows、Linux、浏览器、Android 和 HarmonyOS 上运行。**

CrossSwift 提供 Apple 框架兼容层和命令行工具 `crossxcodebuild`，可以直接读取现有的 `.xcodeproj` 和 `.xcworkspace`，编译 Swift 源码并打包资源和本地化文件。你可以保留 `import SwiftUI`，继续用 Apple SDK 构建 macOS 和 iOS 版本。

## UI 框架

[SwiftUI](specs/swiftui.md) 在移动端参照 iOS 27、在桌面端参照 macOS 27。Android 原生应用可导入 [SwiftCompose](Sources/SwiftCompose/README.md)，鸿蒙原生应用可导入 [SwiftArkUI](Sources/SwiftArkUI/README.md)。CrossXcodeBuild 根据目标平台和源文件依赖生成宿主。

## 选择目标平台

| 目标平台 | 构建环境 | 构建产物 |
| --- | --- | --- |
| [Windows](docs/BUILDING-ZH.md#windows) | Windows | 原生 `.exe`、运行时 DLL 和资源文件 |
| [Linux](docs/BUILDING-ZH.md#linux) | Linux | GTK 4 应用、桌面启动器和图标 |
| [WebAssembly](docs/BUILDING-ZH.md#webassembly) | macOS 或 Linux | 使用 HTML 控件的静态站点 |
| [Android](docs/BUILDING-ZH.md#android) | macOS 或 Linux | Jetpack Compose 工程和 APK |
| [HarmonyOS](docs/BUILDING-ZH.md#harmonyos) | macOS 或 Linux | ArkUI 工程，安装 DevEco Studio 后还可生成 HAP |

Windows 和 Linux 还支持部分 AppKit API 和用代码构建的 UIKit 界面。暂不支持 Storyboard 和 XIB。
迁移前请查看 [API 兼容性表](docs/COMPAT-ZH.md)和[已知差异](docs/DIVERGENCES-ZH.md)。

## 在浏览器中试跑 XcodeDemo

在 macOS 或 Linux 上准备好 Swift.org 发布的 Swift 6.4.2、[对应版本的 WebAssembly SDK](docs/BUILDING-ZH.md#webassembly)、
Node.js 和 npm。构建 Web 版无需下载 `nativeapi`。

```bash
git clone https://github.com/crossswift/crossswift.git
cd crossswift
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

服务器启动后，打开 [127.0.0.1:8000](http://127.0.0.1:8000)，点击清单中的最后一项。剩余步骤应从 1 变为 0。
修改 [ContentView.swift](Examples/XcodeDemo/XcodeDemo/ContentView.swift) 可以体验热重载。按 Ctrl+C 停止服务。

## 接下来可以试试

- [构建自己的 Xcode 工程](docs/BUILDING-ZH.md#构建自己的-xcode-工程)，或[运行 SwiftPM 计数器](docs/BUILDING-ZH.md#测试)。
- 浏览[桌面端](Examples/DesktopUIGallery)和移动端组件示例（[SwiftUI](Examples/MobileUIGallery)、[SwiftCompose](Examples/SwiftComposeGallery) 与 [SwiftArkUI](Examples/SwiftArkUIGallery)），或查看 [UIKitDemo](Examples/UIKitDemo) 如何在 UIKit 中嵌入 SwiftUI。
- 了解[运行时与各平台后端](docs/ARCHITECTURE-ZH.md)、[Android 集成](docs/ANDROID-ZH.md)和[面向编程助手的 CLI 技能](skills/README-ZH.md)。

CrossSwift 是独立的非官方项目，与 Apple 无关。采用 [MIT 许可证](LICENSE)。
