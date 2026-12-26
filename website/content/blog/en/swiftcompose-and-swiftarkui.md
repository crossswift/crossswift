---
title: "Native Android and HarmonyOS UI in Swift with SwiftCompose and SwiftArkUI"
description: "When you want platform-native Material 3 or ArkUI components while keeping Swift state and business logic, reach for SwiftCompose and SwiftArkUI."
date: "2026-12-23"
author: "CrossSwift Team"
tags: [android, harmonyos, swiftcompose, swiftarkui]
---

CrossSwift's `SwiftUI` facade targets iOS 27 on mobile and macOS 27 on desktop so you can share one declarative UI across platforms. Sometimes, however, a mobile screen should feel 100% native to Android Material 3 or HarmonyOS ArkUI — using the host's own layout, gestures, animations, and accessibility tree.

That is why CrossSwift includes **SwiftCompose** and **SwiftArkUI**.

## Shared Swift state, native platform components

Both frameworks share `CrossUIBridge` for stable `NodeID` identity, session lifecycle, and event encoding, while letting Kotlin (Jetpack Compose) or ArkTS (ArkUI) render native controls directly:

- **`SwiftCompose`** (`Entry.Android.swift`): write declarative `@ComposeBuilder` trees with Material 3 `Scaffold`, `LazyColumn`, `DatePicker`, navigation, and `ComposeModifier` in Swift.
- **`SwiftArkUI`** (`Entry.Harmony.swift`): write declarative `@ArkUIBuilder` trees with native ArkUI `Tabs`, `Navigation`, `List`, sheets, and `ArkUIModifier` in Swift.

## A counter in SwiftCompose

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

`CrossXcodeBuild` automatically detects the target imports and platform entry files, generating the JNI or N-API entry point and Gradle or Stage host project.

Read the full [SwiftCompose guide](/docs/swiftcompose) and [SwiftArkUI guide](/docs/swiftarkui) to explore the galleries and test suites.
