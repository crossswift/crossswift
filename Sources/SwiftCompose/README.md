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

When building primitive `ComposeElement` trees directly (as above), keep `var count = 0` outside the render closure so taps update the same variable for that session. For reusable stateful UI, conform to `SwiftCompose.View` and use `@SwiftCompose.State` / `@SwiftCompose.Binding` so the session manages per-mount storage, sibling/branch/key isolation, and async refresh scheduling automatically. Always return one root element.

The [Gallery root](../../Examples/SwiftComposeGallery/Sources/App/SwiftComposeGalleryApp.swift) shows how to share state across `Scaffold` and navigation.

## Android system colours

Read `ComposeSystemTheme.current` in a view body to follow the current
session's night mode and Material dynamic colours. The Android host supplies
both palettes on Android 12 and newer. Keep a fallback colour for older
devices and for previews without an Android host.

```swift
let theme = ComposeSystemTheme.current
let colors = theme?.isDark == true ? theme?.dark : theme?.light
Text("Welcome", color: colors?[.primary] ?? 0xFF526482)
```

Changes to the system theme refresh the current session. An Activity recreated
for a colour change retains the Swift view state. A fresh launch starts a new
session.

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

- **Composition & state lifecycle.** Compose reusable views with `SwiftCompose.View`, `@SwiftCompose.ViewBuilder`, `@SwiftCompose.State`, and `@SwiftCompose.Binding` (`var body: some View`), or build trees directly with `ComposeElement`, `@ComposeBuilder`, and `ComposeModifier`. Sizes and spacing use dp. Session-managed `@State` slots are keyed by logical component path (parent, slot, branch, key, sibling position), view type, and property index with a monotonic mount generation. Unmounted slots are pruned after a committed render pass so remounting starts fresh from the initial value and stale events, bindings, or callbacks cannot mutate the new mount. `beginNewSessionEpoch()` preserves mounted `@State` across host resyncs; `close()` clears all state permanently.
- **Async updates & shared view values.** Registered component/modifier event handlers (such as `Button`, `TextField`, `Switch`, and `.clickable`) capture their mount scope, keeping the same `@State`-bearing view struct value isolated even when reused across roots, siblings, or remounts. `$state` (`Binding`) obtained inside `body` or a registered event handler is bound directly to its `(session, slot, generation)` and can be read or written safely from any thread; external writes coalesce into a single refresh callback (`setRefreshHandler` / `renderIfNeeded`, dispatched via JNI onto Android's main `Looper`), while synchronous `dispatchEventAndRender` commits without a duplicate async refresh. A raw escaping closure that captures `self` directly (without registering as an event handler or capturing `$state`) works across threads only while that view value has a single mount; once the same view struct value is reused across multiple roots, sibling positions, or remounted generations, out-of-scope raw escaping closures become safe no-ops instead of hijacking another mount or mutating the initial value—capture `$state` (`Binding`) for stored/async external callbacks and register UI actions through component or modifier handlers.
- **Typography.** `Text("Wi-Fi", typography: .titleMedium)` selects a Material 3 style. Omit the role to inherit the surrounding text style. Explicit `fontSize` and `fontWeight` override the selected style. Set `useSystemTypography: true` on `Theme` to use Android's role-specific fonts where available and settings-style sizing for large app bars and search fields. Missing fonts fall back to the inherited Material family. This option defaults to `false` and works independently of dynamic colors.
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
