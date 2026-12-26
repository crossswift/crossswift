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

Keep `count` outside the render closure so taps update the same counter. Each mount gets its own state. Return one root element.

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

- **Layout.** Combine `ArkUIElement`, `@ArkUIBuilder`, and `ArkUIModifier`. Sizes and spacing use vp.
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
