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
