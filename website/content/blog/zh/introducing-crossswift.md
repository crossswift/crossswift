---
title: "认识 CrossSwift：让 SwiftUI 应用运行在 Windows、Linux、浏览器、Android 和 HarmonyOS"
description: "保留 import SwiftUI 与现有 .xcodeproj，面向 WinUI 3、GTK 4、WebAssembly、Jetpack Compose 与 ArkUI 原生构建。"
date: "2026-12-20"
author: "CrossSwift Team"
tags: [发布公告, SwiftUI, 跨平台]
---

在 macOS 和 iOS 上使用 SwiftUI 开发应用非常高效，但要把同一套 Swift 代码带到 Windows、Linux、浏览器、Android 和 HarmonyOS，过去往往意味着必须用不同语言维护多套界面工程。

**CrossSwift** 提供了一套 Apple 框架兼容层以及命令行工具 `crossxcodebuild`。它可以直接读取现有的 `.xcodeproj` 和 `.xcworkspace`，编译 Swift 源码并打包 `.xcassets` 资源与 `.xcstrings` 多语言文件，同时让你在 macOS 和 iOS 上继续使用 Apple 原生 SDK。

## 一套运行时，五大原生宿主

CrossSwift 的核心是平台无关的 `CrossSwiftUIRuntime`，负责视图求值、`@State` / `@Observable` 状态追踪、环境传递、布局引擎以及原生控件树的增量协调。各目标平台在此之上接入各自的原生宿主：

| 目标平台 | 原生宿主 | 构建产物 |
| --- | --- | --- |
| **Windows** | 基于 NativeAPI 的 WinUI 3 | 原生 `.exe`、运行时 DLL 与资源目录 |
| **Linux** | 基于 NativeAPI 的 GTK 4 | GTK 4 应用、桌面启动器与图标 |
| **WebAssembly** | 基于 JavaScriptKit 的 HTML/DOM 与 SVG | 支持热重载开发服务器的静态站点 |
| **Android** | 基于 JNI 的 Jetpack Compose | Gradle 工程与 `.apk` |
| **HarmonyOS** | 基于 N-API 的 ArkUI Stage 宿主 | ArkTS 工程，配合 DevEco Studio 生成 `.hap` |

## 几分钟内在浏览器体验

在 macOS 或 Linux 上安装 Swift 6.4.2、对应版本的 WebAssembly SDK 与 Node.js 后，无需拉取 `nativeapi` 即可直接试跑 `XcodeDemo`：

```bash
git clone https://github.com/crossswift/crossswift.git
cd crossswift
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

打开 `http://127.0.0.1:8000`，修改 `ContentView.swift` 即可体验热重载。

## 不止于 SwiftUI

真实应用通常还依赖其他 Apple 系统框架。CrossSwift 内置了 **49 个系统框架垫片**（涵盖 `CrossFoundation`、`Combine`、`CoreGraphics`、`CryptoKit`、`Security`、`UniformTypeIdentifiers` 等），并在桌面端提供 `CrossAppKit` 与代码式 `CrossUIKit`，帮助现有工程渐进式迁移。

欢迎查阅[构建与目标平台指南](/zh/docs/building)和[API 兼容性表](/zh/docs/compatibility)进一步了解。
