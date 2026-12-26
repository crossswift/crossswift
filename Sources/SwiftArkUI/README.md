# SwiftArkUI

Build HarmonyOS screens in Swift with native ArkUI components. Swift owns the
screen state and event handlers. The HarmonyOS host uses ArkTS to render the
controls and lets ArkUI handle layout, gestures, animations and accessibility.

[Gallery](../../Examples/SwiftArkUIGallery/) · [HarmonyOS setup](../../docs/BUILDING.md#harmonyos) · [中文设计说明](../../specs/swiftarkui.md)

## Start with a counter

Add this file to the app target. In a project with multiple platform entries,
name it `Entry.Harmony.swift`. CrossXcodeBuild selects the HarmonyOS entry and
connects the host to `makeArkUISession()`.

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

The factory creates a counter for each mount. After a tap, the host dispatches
the event and renders the session again. Keep state outside the render closure
so the count survives that render. Return one root element, such as `Column`.

For a larger screen, see how the [Gallery root](../../Examples/SwiftArkUIGallery/Sources/App/SwiftArkUIGalleryApp.swift)
combines `Tabs`, `Navigation` and sheets with a shared model.

## Build the HarmonyOS Gallery

Follow [HarmonyOS setup](../../docs/BUILDING.md#harmonyos) for the Swift
toolchain, static SDK and DevEco Studio. Run from the CrossSwift repository root.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftArkUIGallery/SwiftArkUIGallery.xcodeproj \
  -scheme SwiftArkUIGallery -configuration Debug \
  -destination generic/platform=HarmonyOS \
  -derivedDataPath build/arkui build
```

Find the Stage project and Swift runtime under
`build/arkui/Build/Products/Debug/SwiftArkUIGallery/`. With DevEco Studio
available, the build also assembles `SwiftArkUIGallery.hap`. See the
[device checks](../../Examples/SwiftArkUIGallery/README.md#interaction-checks)
for navigation, text input and lifecycle tests.

## Work with native controls

- Use `ArkUIElement`, `@ArkUIBuilder` and `ArkUIModifier` for reusable
  components. Width, height and spacing use vp.
- Use `List(scrollKey: "catalog")` with a stable, session-unique key to restore
  the list offset after returning from a detail page.
- Use `DatePicker` inline or pass a nonempty `dialogLabel` to open the system
  date dialog. Swift uses seconds at UTC midnight. The host maps the year,
  month and day to the local picker and sends changes back on confirmation.

## Test and extend

The [Swift runtime](Runtime/) and [generated API](Generated/Components.swift)
can be tested without the HarmonyOS SDK. The [HarmonyOS host](Harmony/)
contains the Swift entry, N-API bindings and ArkTS renderer.

```sh
swift test --filter 'SwiftArkUITests|NativeGalleryTests'
node Tools/UICodegen/generate.mjs --check
```

For a new binding, update the [ArkUI manifest and templates](../../Tools/UICodegen/arkui/),
then run `node Tools/UICodegen/generate.mjs` and `node --test Tools/UICodegen/tests/*.test.mjs`.
Commit the generated Swift and ArkTS files together so both sides use the same
[bridge schema](../../specs/ui-bridge.md).
