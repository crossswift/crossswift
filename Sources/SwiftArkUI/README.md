# SwiftArkUI

Build ArkUI screens in Swift. Swift handles state and events. HarmonyOS handles layout, gestures, animation, and accessibility.

[Gallery](../../Examples/SwiftArkUIGallery/) · [HarmonyOS setup](../../docs/BUILDING.md#harmonyos) · [中文设计说明](../../specs/swiftarkui.md)

## Start with a counter

In a multiplatform app target, save this as `Entry.Harmony.swift`.

```swift
import SwiftArkUI

func makeArkUISession() -> ArkUISession {
  var count = 0
  return ArkUISession {
    Column(space: 12, modifier: .empty.padding(16)) {
      Text("Count: \(count)")
      Button("Add one") { count += 1 }
    }
  }
}
```

When building primitive `ArkUIElement` trees directly (as above), keep `var count = 0` outside the render closure so taps update the same variable for that session. For reusable stateful UI, conform to `SwiftArkUI.View` and use `@SwiftArkUI.State` / `@SwiftArkUI.Binding` so the session manages per-mount storage, sibling/branch/key isolation, and async refresh scheduling automatically. Always return one root element.

The [Gallery root](../../Examples/SwiftArkUIGallery/Sources/App/SwiftArkUIGalleryApp.swift) shows how to share state across `Tabs`, `Navigation`, and sheets.

## Build the HarmonyOS Gallery

After setup, run from the repository root.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftArkUIGallery/SwiftArkUIGallery.xcodeproj \
  -scheme SwiftArkUIGallery -configuration Debug \
  -destination generic/platform=HarmonyOS \
  -derivedDataPath build/arkui build
```

**Output** · Find the Stage project and Swift runtime in `build/arkui/Build/Products/Debug/SwiftArkUIGallery/`. DevEco Studio also builds `SwiftArkUIGallery.hap`.

Run the [device checks](../../Examples/SwiftArkUIGallery/README.md#interaction-checks) for navigation, input, and lifecycle events.

## Work with native controls

- **Composition & state lifecycle.** Compose reusable views with `SwiftArkUI.View`, `@SwiftArkUI.ViewBuilder`, `@SwiftArkUI.State`, and `@SwiftArkUI.Binding` (`var body: some View`), or build trees directly with `ArkUIElement`, `@ArkUIBuilder`, and `ArkUIModifier`. Sizes and spacing use vp. Session-managed `@State` slots are keyed by logical component path (parent, slot, branch, key, sibling position), view type, and property index with a monotonic mount generation. Unmounted slots are pruned after a committed render pass so remounting starts fresh from the initial value and stale events, bindings, or callbacks cannot mutate the new mount. `beginNewSessionEpoch()` preserves mounted `@State` across host resyncs; `close()` clears all state permanently.
- **Async updates & shared view values.** Registered component/modifier event handlers (such as `Button`, `TextInput`, `Toggle`, and `.onClick`) capture their mount scope, keeping the same `@State`-bearing view struct value isolated even when reused across roots, siblings, or remounts. `$state` (`Binding`) obtained inside `body` or a registered event handler is bound directly to its `(session, slot, generation)` and can be read or written safely from any thread; external writes coalesce into a single refresh callback (`setRefreshHandler` / `renderIfNeeded`, dispatched through N-API `napi_threadsafe_function` onto the ArkTS JS main thread), while synchronous `dispatchEventAndRender` commits without a duplicate async refresh. A raw escaping closure that captures `self` directly (without registering as an event handler or capturing `$state`) works across threads only while that view value has a single mount; once the same view struct value is reused across multiple roots, sibling positions, or remounted generations, out-of-scope raw escaping closures become safe no-ops instead of hijacking another mount or mutating the initial value—capture `$state` (`Binding`) for stored/async external callbacks and register UI actions through component or modifier handlers.
- **Scrolling.** Use a stable, session-unique key like `List(scrollKey: "catalog")` to restore the offset on return.
- **Dates.** `DatePicker` appears inline unless you set a nonempty `dialogLabel`. Dates use seconds at midnight UTC. Cancel preserves the value.

## Test and extend

Test the [runtime](Runtime/) and [generated API](Generated/Components.swift) without the HarmonyOS SDK.

```sh
swift test --filter 'SwiftArkUITests|NativeGalleryTests'
node Tools/UICodegen/generate.mjs --check
```

To add a binding to the [N-API host](Harmony/), edit the [manifest and templates](../../Tools/UICodegen/arkui/).

1. Run `node Tools/UICodegen/generate.mjs`.
2. Run `node --test Tools/UICodegen/tests/*.test.mjs`.
3. Commit both Swift and ArkTS outputs to keep the [bridge schema](../../specs/ui-bridge.md) in sync.
