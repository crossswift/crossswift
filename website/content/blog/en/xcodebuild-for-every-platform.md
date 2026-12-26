---
title: "Building Unmodified Xcode Projects Across Desktop, Mobile, and WebAssembly"
description: "How crossxcodebuild reads project.pbxproj, .xcconfig, SwiftPM packages, .xcassets, and .xcstrings to deliver native builds on every target."
date: "2026-12-25"
author: "CrossSwift Team"
tags: [crossxcodebuild, xcode, guide]
---

Most cross-platform toolkits ask you to abandon `.xcodeproj` and adopt a brand-new build system. **`crossxcodebuild`** takes the opposite approach: keep your Xcode project as the single source of truth.

## Familiar flags, cross-platform destinations

`crossxcodebuild` implements a practical subset of Apple's `xcodebuild` CLI:

```bash
# Inspect schemes in JSON
crossxcodebuild -list -json -project MyApp.xcodeproj

# Check resolved build settings for WebAssembly
crossxcodebuild -showBuildSettings -json \
  -project MyApp.xcodeproj -scheme MyApp \
  -configuration Release -destination generic/platform=Wasm \
  -derivedDataPath build
```

Under the hood, `CrossXcodeBuild` parses `project.pbxproj`, `.xcconfig`, `Package.resolved`, and `Info.plist`, adapts SwiftPM dependencies for the active target, and compiles `.xcassets` image/color sets and `.xcstrings` localization catalogs into platform-ready resources.

## Switching targets with `-destination`

- **Windows**: produces `<ProductName>.exe`, runtime DLLs, `Resources/`, and the app icon.
- **Linux**: stages a native GTK 4 executable, desktop launcher, and icon assets.
- **WebAssembly (`generic/platform=Wasm`)**: builds a static browser bundle or runs a live-reloading `dev` server.
- **Android (`generic/platform=Android`)**: cross-compiles native `.so` libraries and builds a Gradle Jetpack Compose APK.
- **HarmonyOS (`generic/platform=HarmonyOS`)**: generates an ArkUI Stage project and builds a `.hap` when DevEco Studio is available.

See the [Building documentation](/docs/building) and [Agent Skills](/docs/skills) for complete setup instructions and CI tips.
