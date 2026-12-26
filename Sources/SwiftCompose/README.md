# SwiftCompose

Build Android screens in Swift with Jetpack Compose and Material 3. Swift owns the
screen state and event handlers. The Android host uses Kotlin to render native
controls, including their layout, gestures, animations and accessibility.

[Gallery](../../Examples/SwiftComposeGallery/) · [Android setup](../../docs/BUILDING.md#android) · [中文设计说明](../../specs/swiftcompose.md)

## Start with a counter

Add this file to the app target. In a project with multiple platform entries,
name it `Entry.Android.swift`. CrossXcodeBuild selects the Android entry and
connects the host to `makeComposeSession()`.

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

The factory creates a counter for each mount. After a tap, the host dispatches
the event and renders the session again. Keep state outside the render closure
so the count survives that render. Return one root element, such as `Column`.

For a larger screen, see how the [Gallery root](../../Examples/SwiftComposeGallery/Sources/App/SwiftComposeGalleryApp.swift)
combines a `Scaffold`, app bar and navigation with a shared model.

## Build the Android Gallery

Follow [Android setup](../../docs/BUILDING.md#android) for the Swift SDK,
Android SDK and NDK, and JDK. Run from the CrossSwift repository root.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftComposeGallery/SwiftComposeGallery.xcodeproj \
  -scheme SwiftComposeGallery -configuration Debug \
  -destination generic/platform=Android \
  -derivedDataPath build/compose build
```

The Gradle project and `SwiftComposeGallery.apk` are under
`build/compose/Build/Products/Debug/SwiftComposeGallery/`. See the
[device checks](../../Examples/SwiftComposeGallery/README.md#interaction-checks)
for navigation, text input and lifecycle tests.

## Work with native controls

- Use `ComposeElement`, `@ComposeBuilder` and `ComposeModifier` for reusable
  components. Width, height and spacing use dp.
- Use `LazyColumn(scrollKey: "catalog")` with a stable, session-unique key to
  restore a page's scroll position. A list directly inside `Scaffold` also
  restores its collapsing app bar.
- Use `DatePicker` inline or pass a nonempty `dialogLabel` for a Material date
  dialog. The callback receives the selected calendar day as UTC midnight in
  seconds. Cancelling the dialog leaves the value unchanged.

## Test and extend

The [Swift runtime](Runtime/) and [generated API](Generated/Components.swift)
can be tested without an Android SDK. The [Android host](Android/) contains
the Swift entry, JNI bindings and Kotlin renderer.

```sh
swift test --filter 'SwiftComposeTests|NativeGalleryTests'
node Tools/UICodegen/generate.mjs --check
```

For a new binding, update the [Compose manifest and templates](../../Tools/UICodegen/compose/),
then run `node Tools/UICodegen/generate.mjs` and `node --test Tools/UICodegen/tests/*.test.mjs`.
Commit the generated Swift and Kotlin files together so both sides use the same
[bridge schema](../../specs/ui-bridge.md).
