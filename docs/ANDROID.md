# Android backend

English | [简体中文](./ANDROID-ZH.md)

Build an APK from your Xcode project or embed SwiftUI in an existing Android app as a shared library.

Follow the [Android setup guide](BUILDING.md#android) first. Swift 6.4.2 requires Android NDK r30 or newer.

## Package graph & build workflows

### Build an APK from Xcode sources

Run this from the CrossSwift repository root. For your own app, replace `-project` and `-scheme`.

```bash
swift run crossxcodebuild \
  -project Examples/MobileUIGallery/MobileUIGallery.xcodeproj \
  -scheme MobileUIGallery \
  -configuration Release \
  -destination generic/platform=Android \
  -derivedDataPath build clean build
```

`AndroidBuilder` compiles for `arm64-v8a`, bundles native libraries and resources, generates `MainActivity.kt`, and runs Gradle to produce `<ProductName>.apk`.

Add `ANDROID_ABIS=arm64-v8a,x86_64` for x86_64 emulators. See [build settings](../skills/xcodebuild/references/platforms.md) for the API level and SDK path.

Debug uses the Android debug certificate. Release produces an unsigned APK unless signing is configured. Sign it with your distribution key before installing or distributing it. For local testing use `-configuration Debug` above.

### AndroidLiquidGlass

SwiftUI controls use the built-in material by default. To enable the optional Android library, set `ANDROID_LIQUID_GLASS=YES` on the app target or add it before the final `build` above. No SwiftUI changes are required. Omit the setting or use `NO` to exclude the library and its dependencies.

Install Android SDK Platform 37.1 for enabled builds. The default minimum API level rises from 23 to 31. An explicit `ANDROID_API_LEVEL` must be at least 31. Devices running API 31–32 and views without hardware acceleration keep the built-in material.

`Sources/AndroidLiquidGlass/src/main` is an independent Compose library built on Glasmio Core and Glass. It owns backdrop capture, refraction, dragging and spring animations. In a native Compose app, call `rememberGlassBackdrop()`, apply its `source` modifier to the page and pass the same backdrop to sibling controls using `LiquidGlassTabBar` or `liquidGlassNavigationSurface`. The `LiquidGlassSegmentedControl`, `LiquidGlassToggle` and `LiquidGlassSlider` controls sample their own tracks and need no page backdrop.

CrossSwiftUI supplies the `GlassRenderer` interface, Swift state bindings, icons and labels. The builder compiles the adapter from `integration/CrossSwiftUI` into the application only when enabled. The SwiftCompose host ignores this setting.

The library covers tab and navigation bars, bottom and keyboard toolbars, search fields, bordered buttons, control groups, switches, button toggles, checkboxes, sliders, steppers, menus, context menus, segmented, menu and wheel pickers, date and time pickers, alerts, confirmation dialogs, popovers, sheets, framed editors, progress indicators, badges and disclosure headers. Plain buttons and unframed editors retain their transparent style.

Use `.buttonStyle(.glass)` or `.buttonStyle(.glassProminent)` for explicit glass buttons. To build a floating action, apply `.glassEffect(.regular.interactive(), in: Circle())` to a plain button label. The [Gallery checks](../Tests/Android/LiquidGlass/README.md) demonstrate a tinted capsule, clear lens, merging and transitions.

### Embed SwiftUI in a Gradle project

1. Set `CROSS_SWIFTUI_ANDROID=1` to exclude desktop and web dependencies from SwiftPM.
2. Use the [Swift SDK for Android][swift-sdk] to build a shared library with `CrossSwiftUI` and `CSwiftUIAndroid`.
3. Mount `AndroidHost` with `SwiftUIComposeHost` in your Kotlin activity. Close the host in `onDestroy` to release the renderer.

## Android UI frameworks

| Goal | Import | Layout and style |
| --- | --- | --- |
| Reuse SwiftUI views | `import SwiftUI` | Swift layout with iOS 27 interactions |
| Use native Android controls | `import SwiftCompose` | Jetpack Compose layout with Material 3 |

For [SwiftCompose](../Sources/SwiftCompose/README.md), define `makeComposeSession() -> ComposeSession` in `Entry.Android.swift`. CrossXcodeBuild generates the JNI entry and Gradle project.

Build [SwiftComposeGallery](../Examples/SwiftComposeGallery) to check your setup.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftComposeGallery/SwiftComposeGallery.xcodeproj \
  -scheme SwiftComposeGallery -configuration Debug \
  -destination generic/platform=Android -derivedDataPath build build
```

## Capabilities & host integration

A SwiftUI button tap takes three steps.

1. **Handle input.** Compose sends the tap to Swift through JNI. Text edits, scrolling, and back events follow the same route.
2. **Compute layout.** `CrossSwiftUIRuntime` reads state and calculates frames using text metrics from Compose's `TextMeasurer`.
3. **Update controls.** `AndroidHost` sends the snapshot to the main thread. Compose reuses controls by `NodeID`. Each host retains its `@State` across recompositions.

`CSwiftUIAndroid` forwards async updates to the main thread. `Choreographer` drives animations. The system theme sets `colorScheme`, and `openURL` launches an `ACTION_VIEW` intent.

Check [API coverage](COMPAT.md) and [rendering differences](DIVERGENCES.md) before porting.

CrossSwift is an independent project unaffiliated with Apple.

[swift-sdk]: https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html
