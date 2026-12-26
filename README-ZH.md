# CrossSwift

[English](README.md) · 简体中文

**让 SwiftUI 应用在 Windows、Linux、浏览器、Android 和 HarmonyOS 上运行。**

用 `crossxcodebuild` 直接构建现有的 `.xcodeproj` 或 `.xcworkspace`。保留 `import SwiftUI`，继续用 Apple SDK 构建 macOS 和 iOS 版本。

## UI 框架

- **复用现有界面**　[SwiftUI](specs/swiftui.md) 在移动端参照 iOS 27，在桌面端参照 macOS 27。
- **使用原生组件**　Android 选 [SwiftCompose](specs/swiftcompose.md)，鸿蒙选 [SwiftArkUI](specs/swiftarkui.md)。

## 选择目标平台

| 目标平台 | 构建环境 | 构建产物 |
| --- | --- | --- |
| [Windows](docs/BUILDING-ZH.md#windows) | Windows | 原生 `.exe`、运行时 DLL 和资源文件 |
| [Linux](docs/BUILDING-ZH.md#linux) | Linux | GTK 4 应用、桌面启动器和图标 |
| [WebAssembly](docs/BUILDING-ZH.md#webassembly) | macOS 或 Linux | 使用 HTML 控件的静态站点 |
| [Android](docs/BUILDING-ZH.md#android) | macOS 或 Linux | Jetpack Compose 工程和 APK |
| [HarmonyOS](docs/BUILDING-ZH.md#harmonyos) | macOS 或 Linux | ArkUI 工程，安装 DevEco Studio 后还可生成 HAP |

Windows 和 Linux 支持部分 AppKit API 和纯代码 UIKit 界面，暂不支持 Storyboard 和 XIB。
迁移前请查看 [API 兼容性表](docs/COMPAT-ZH.md)和[已知差异](docs/DIVERGENCES-ZH.md)。

## 在浏览器中试跑 XcodeDemo

在 macOS 或 Linux 上安装 Swift.org 的 Swift 6.4.2、[配套 WebAssembly SDK](docs/BUILDING-ZH.md#webassembly)、Node.js 和 npm。单窗口示例无需 `nativeapi`。

```bash
git clone https://github.com/crossswift/crossswift.git
cd crossswift
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

1. 打开 [127.0.0.1:8000](http://127.0.0.1:8000)，点击清单最后一项。剩余步骤应从 1 变为 0。
2. 修改 [ContentView.swift](Examples/XcodeDemo/XcodeDemo/ContentView.swift)，观察页面热重载。
3. 按 Ctrl+C 停止服务。

## 接下来可以试试

- **构建**　[自己的 Xcode 工程](docs/BUILDING-ZH.md#构建自己的-xcode-工程) · [SwiftPM 计数器](docs/BUILDING-ZH.md#测试) · [编程助手技能](skills/README-ZH.md)
- **桌面示例**　[组件库](Examples/DesktopUIGallery) · [在 UIKit 中嵌入 SwiftUI](Examples/UIKitDemo)
- **移动示例**　[SwiftUI](Examples/MobileUIGallery) · [SwiftCompose](Examples/SwiftComposeGallery) · [SwiftArkUI](Examples/SwiftArkUIGallery)
- **实现原理**　[架构设计](docs/ARCHITECTURE-ZH.md) · [Android 后端](docs/ANDROID-ZH.md)

CrossSwift 是独立项目，与 Apple 无关。采用 [MIT 许可证](LICENSE)。
