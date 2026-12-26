---
title: "用 SwiftCompose 与 SwiftArkUI 编写原生 Android 和鸿蒙界面"
description: "在保留 Swift 状态与业务逻辑的同时，直接调用 Android Material 3 与鸿蒙 ArkUI 原生组件。"
date: "2026-12-23"
author: "CrossSwift Team"
tags: [Android, HarmonyOS, SwiftCompose, SwiftArkUI]
---

CrossSwift 的 `SwiftUI` 门面在移动端参照 iOS 27、在桌面端参照 macOS 27，非常适合跨平台复用一套界面代码。但在部分场景下，你可能希望 Android 页面完全采用原生 Material 3 交互，或者希望鸿蒙页面直接使用原生 ArkUI 控件与无障碍能力。

为此，CrossSwift 提供了 **SwiftCompose** 与 **SwiftArkUI**。

## 共享 Swift 状态，渲染原生宿主控件

两者底层共享 `CrossUIBridge`，统一处理节点 `NodeID`、会话生命周期与事件编码，由 Kotlin（Jetpack Compose）或 ArkTS（ArkUI）负责原生布局、手势、动画与无障碍：

- **`SwiftCompose`**（`Entry.Android.swift`）：使用 `@ComposeBuilder` 与 `ComposeModifier` 在 Swift 中编排 `Scaffold`、`LazyColumn`、`DatePicker` 等 Material 3 组件。
- **`SwiftArkUI`**（`Entry.Harmony.swift`）：使用 `@ArkUIBuilder` 与 `ArkUIModifier` 在 Swift 中编排 `Tabs`、`Navigation`、`List`、弹窗等鸿蒙原生组件。

## SwiftCompose 计数器示例

```swift
import SwiftCompose

func makeComposeSession() -> ComposeSession {
  var count = 0
  return ComposeSession {
    Column(verticalSpacing: 12, modifier: .empty.padding(16)) {
      Text("Count: \(count)")
      Button("Add one") { count += 1 }
    }
  }
}
```

`CrossXcodeBuild` 会根据目标平台与源文件的 `import` 自动识别宿主类型，生成对应的 JNI / N-API 入口与 Gradle / Stage 工程。

欢迎阅读完整的 [SwiftCompose 说明](/zh/docs/swiftcompose) 和 [SwiftArkUI 说明](/zh/docs/swiftarkui)。
