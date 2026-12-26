# Android backend

**Unofficial; not affiliated with Apple.**

English | [简体中文](./ANDROID-ZH.md)

SwiftUI view and app sources compile for Android against CrossSwift's `SwiftUI`
facade (`CrossSwiftUIRuntime` + `CrossSwiftUI`). `CrossSwiftUIRuntime` owns view
evaluation, `@State` / `@Observable` tracking, layout, and `NodeID` identity in
Swift, while `CrossSwiftUI` (`Sources/CrossSwiftUI/Android`, `AndroidHost` +
`CSwiftUIAndroid`) bridges layout snapshots and user interactions over JNI to
Jetpack Compose (`SwiftUIComposeHost` and `AndroidStyleRenderers`).

```text
SwiftUI view → CrossSwiftUIRuntime → CrossSwiftUI (AndroidHost) → JNI → SwiftUIComposeHost (Compose)
                     ↑                                                        │
                     └──────── taps, text, selection, scroll & back ──────────┘
```

## Package graph & build workflows

Because SwiftPM evaluates `Package.swift` on the build host, Android builds
select an isolated SwiftPM graph with `CROSS_SWIFTUI_ANDROID=1` (building
`CrossSwiftUIRuntime`, `CrossSwiftUIRuntimeMacros`, `CSwiftUIAndroid`, `CrossSwiftUI`,
and `SwiftUI` without desktop `NativeAPI` or WebAssembly dependencies) using the
[official Swift SDK for Android][swift-sdk].

Two build workflows are supported:

1. **Unmodified `.xcodeproj` via `CrossXcodeBuild` (`crossxcodebuild`)**:
   `AndroidBuilder` cross-compiles the app target for `arm64-v8a` (and optional
   `x86_64`), strips native `.so` binaries, bundles `libc++_shared.so` and
   compiled `.xcassets` / `.xcstrings` resources, generates a Jetpack Compose
   `MainActivity.kt` wired to `_crossSwiftAndroidCreate`, and invokes Gradle to
   stage `<ProductName>.apk`:
   ```bash
   swift run crossxcodebuild \
     -project Examples/Galleries/SwiftUI/SwiftUIGallery.xcodeproj \
     -scheme SwiftUIGallery \
     -configuration Release \
     -destination generic/platform=Android \
     -derivedDataPath build clean build
   ```
2. **Standalone Gradle integration**:
   Embed `AndroidHost` inside a custom Kotlin Activity by building a dynamic
   Swift library against `CROSS_SWIFTUI_ANDROID=1`, `CrossSwiftUI`, and
   `CSwiftUIAndroid`, and hosting it in Jetpack Compose with `SwiftUIComposeHost`.

## Rendering model (`SwiftUI` vs `SwiftCompose`)

Per [`specs/mobile-toolkits.md`](../specs/mobile-toolkits.md), CrossSwift separates mobile rendering into two orthogonal channels:

- **`SwiftUI` channel (iOS 1:1 replication, default)**: `SwiftUIComposeHost` always renders faithful iOS 1:1 UI/UX on Android — translucent Liquid Glass bars, grouped inset lists, capsule switches/sliders/segmented controls/steppers, sheets, action sheets, and alerts — while preserving native Android OS plumbing (edge-to-edge safe areas, system bar luminance sync, IME editing/composition, accessibility, system back gesture, clipboard/URL intents, and vector icon rendering).
- **`SwiftCompose` channel (native Android Material 3)**: Apps and cross-platform component libraries targeting native Android Material 3 controls, layout, typography, ripples, and motion can build directly through `crossxcodebuild` by setting `CROSS_MOBILE_TOOLKIT=compose` (or `CROSS_MOBILE_TOOLKIT=auto` when project sources directly import `SwiftCompose`). `crossxcodebuild` stages `CrossNativeToolkitCore`, `SwiftCompose`, `SwiftComposeAndroid`, pure-Swift local SwiftPM dependencies, and the generated Kotlin Material 3 Gradle host (`GeneratedComposeDispatcher.kt` + `SwiftComposeBridge.kt` + `MainActivity.kt`) with zero hand-written Gradle files in the app repository:
  ```bash
  swift run crossxcodebuild \
    -project /path/to/Example.xcodeproj \
    -scheme Example \
    -configuration Debug \
    -destination generic/platform=Android \
    -derivedDataPath build \
    CROSS_MOBILE_TOOLKIT=compose \
    build
  ```
  (See also the [SwiftCompose gallery](../Examples/Galleries/SwiftCompose) and `CROSS_MOBILE_TOOLKIT=arkui` for native HarmonyOS ArkUI builds.)

> **Deprecated settings**: `ANDROID_UI_STYLE` and `ANDROID_STYLE_SWITCHER` are deprecated and ignored (non-iOS / enabled values emit a build warning to stderr). The `SwiftUI` channel always renders iOS 1:1 without a runtime style switcher.

## Capabilities & host integration

- **Typography & layout**: Compose `TextMeasurer` measures fonts using the active
  density so `CrossSwiftUIRuntime`'s layout frames match Compose text rendering; a
  custom Compose `Layout` positions children in pixel coordinates while keying
  composables by `NodeID`.
- **Controls & containers**: `Text`, `Button` (plain, bordered, prominent, and
  custom `ButtonStyle` hit areas), `TextField`, `SecureField`, multiline
  `TextEditor`, keyboard submit (`onSubmit`), `Toggle`, `Slider`, `Stepper`,
  `Picker`, `Menu`, `ProgressView`, `List`, `Form`, `Section`, `ScrollView`
  (vertical/horizontal plus `ScrollViewProxy.scrollTo`), `NavigationStack` /
  `NavigationPath`, `NavigationLink`, `TabView`, `DisclosureGroup`, `Gauge`,
  `DatePicker`, `ColorPicker`, `AsyncImage`, `Table`, `.sheet`,
  `.confirmationDialog`, and `.alert`.
- **Graphics, animations & assets**: shapes, rounded corners, borders,
  `graphicsLayer` rotation/scale transforms, drop shadows, custom vector clip
  paths, `.blur`, true linear/radial/angular gradients, raster images from
  bundled `Resources/`, and multi-layer vector paths (SF Symbols, `.xcassets`
  imagesets, and PDF/SVG vectors).
- **Async updates, animations & host integration**: `CSwiftUIAndroid` provides a
  thread-safe `JavaVM` bridge (`scheduleAsyncRender` and `openURL`) so `.task`,
  `Timer`, `AsyncImage`, and `@Observable` mutations push snapshots back to the
  Android main `Looper` automatically, while a `Choreographer` frame loop
  drives active `CrossSwiftUIRuntime` animations. System dark mode (`isSystemInDarkTheme`)
  synchronizes `EnvironmentValues.colorScheme`, `OpenURLAction` launches
  `ACTION_VIEW` intents, and `AndroidHost` releases the Swift `Renderer` from
  `Activity.onDestroy` (`AutoCloseable`). `@State` is scoped to the mounted host
  instance across recompositions.

See [`skills/xcodebuild/references/platforms.md`](../skills/xcodebuild/references/platforms.md)
for all Android build settings (`ANDROID_ABIS`, `ANDROID_API_LEVEL`,
`SWIFT_ANDROID_SDK`) and
[DIVERGENCES.md](DIVERGENCES.md) for runtime behavioral limits.

[swift-sdk]: https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html
