# SwiftCompose

Build Jetpack Compose Material 3 screens in Swift. Swift handles state and events. Android handles layout, gestures, animation, and accessibility.

[Gallery](../../Examples/SwiftComposeGallery/) · [Android setup](../../docs/BUILDING.md#android) · [中文设计说明](../../specs/swiftcompose.md)

## Start with a counter

In a multiplatform app target, save this as `Entry.Android.swift`.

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

Keep `count` outside the render closure so taps update the same counter. Each mount gets its own state. Return one root element.

The [Gallery root](../../Examples/SwiftComposeGallery/Sources/App/SwiftComposeGalleryApp.swift) shows how to share state across `Scaffold` and navigation.

## Build the Android Gallery

After setup, run from the repository root.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftComposeGallery/SwiftComposeGallery.xcodeproj \
  -scheme SwiftComposeGallery -configuration Debug \
  -destination generic/platform=Android \
  -derivedDataPath build/compose build
```

**Output** · Gradle project and `SwiftComposeGallery.apk` in `build/compose/Build/Products/Debug/SwiftComposeGallery/`.

Run the [device checks](../../Examples/SwiftComposeGallery/README.md#interaction-checks) for navigation, input, and lifecycle events.

## Work with native controls

- **Layout.** Combine `ComposeElement`, `@ComposeBuilder`, and `ComposeModifier`. Sizes and spacing use dp.
- **Scrolling.** Use a stable, session-unique key like `LazyColumn(scrollKey: "catalog")`. Direct children of `Scaffold` also restore the collapsing app bar.
- **Dates.** `DatePicker` appears inline unless you set a nonempty `dialogLabel`. Dates use seconds at midnight UTC. Cancel preserves the value.

## Test and extend

Test the [runtime](Runtime/) and [generated API](Generated/Components.swift) without the Android SDK.

```sh
swift test --filter 'SwiftComposeTests|NativeGalleryTests'
node Tools/UICodegen/generate.mjs --check
```

To add a binding to the [JNI host](Android/), edit the [manifest and templates](../../Tools/UICodegen/compose/).

1. Run `node Tools/UICodegen/generate.mjs`.
2. Run `node --test Tools/UICodegen/tests/*.test.mjs`.
3. Commit both Swift and Kotlin outputs to keep the [bridge schema](../../specs/ui-bridge.md) in sync.
