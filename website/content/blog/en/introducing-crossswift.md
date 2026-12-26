---
title: "Introducing CrossSwift: SwiftUI Apps for Windows, Linux, Web, Android, and HarmonyOS"
description: "Keep import SwiftUI and your existing .xcodeproj while targeting native WinUI 3, GTK 4, WebAssembly, Jetpack Compose, and ArkUI."
date: "2026-12-20"
author: "CrossSwift Team"
tags: [announcement, swiftui, cross-platform]
---

Building an app with SwiftUI on macOS and iOS is fast and ergonomic, but bringing that same Swift codebase to Windows, Linux, the browser, Android, and HarmonyOS has traditionally meant maintaining parallel UI projects in different languages.

**CrossSwift** pairs an Apple framework compatibility layer with `crossxcodebuild`, a command-line tool that reads your existing `.xcodeproj` and `.xcworkspace` files, compiles your Swift sources, and bundles your `.xcassets` and `.xcstrings` resources for five non-Apple targets — while leaving macOS and iOS builds untouched on Apple's native SDKs.

## One runtime, five native hosts

At the center of CrossSwift is `CrossSwiftUIRuntime`, a platform-independent Swift engine for view evaluation, `@State` / `@Observable` tracking, environment propagation, layout, and retained native-control reconciliation. Each target mounts that runtime onto its native platform host:

| Target | Native Host | Output |
| --- | --- | --- |
| **Windows** | WinUI 3 via NativeAPI | Native `.exe`, runtime DLLs, and resources |
| **Linux** | GTK 4 via NativeAPI | Native GTK 4 app with desktop launcher and icons |
| **WebAssembly** | HTML/DOM & SVG via JavaScriptKit | Static site with hot-reload dev server |
| **Android** | Jetpack Compose via JNI | Gradle project and `.apk` |
| **HarmonyOS** | ArkUI Stage host via N-API | ArkTS project and `.hap` (with DevEco Studio) |

## Try it in your browser in minutes

With Swift 6.4.2, the matching WebAssembly SDK, and Node.js installed on macOS or Linux, you can run `XcodeDemo` directly in the browser — no NativeAPI checkout required:

```bash
git clone https://github.com/crossswift/crossswift.git
cd crossswift
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

Open `http://127.0.0.1:8000` and edit `ContentView.swift` to see live hot reload in action.

## Beyond SwiftUI

Real-world Apple apps rarely import SwiftUI alone. CrossSwift ships **49 Apple framework shims** (including `CrossFoundation`, `Combine`, `CoreGraphics`, `CryptoKit`, `Security`, and `UniformTypeIdentifiers`), plus desktop `CrossAppKit` and programmatic `CrossUIKit` so existing codebases can move incrementally.

Check the [Building guide](/docs/building) and [API Compatibility table](/docs/compatibility) to see what your project can build today.
