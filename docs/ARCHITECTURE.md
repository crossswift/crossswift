# Architecture

English | [简体中文](./ARCHITECTURE-ZH.md)

`crossxcodebuild` builds an Xcode project for the target platform. At runtime, Swift computes UI changes and the platform backend updates the controls.

Take a counter. Tapping **+** changes `@State`. The runtime reevaluates the views that read the count, finds the existing text node, and tells the backend to update its value.

## Modules and boundaries

| Stage | Responsibility |
| --- | --- |
| Build | [CrossXcodeBuild](../Sources/CrossXcodeBuild) reads projects and workspaces, resolves dependencies, compiles resources, and selects a host. |
| Import | [Facades](../Sources/Facades) provides `import SwiftUI` on non-Apple platforms and AppKit, UIKit, and Cocoa on desktop. |
| Core | [CrossUICore](../Sources/CrossUICore) defines the zero-dependency `View`, `ViewBuilder`, `State`, and `Binding` primitives shared by `CrossSwiftUIRuntime`, `CrossUIBridge`, `SwiftCompose`, and `SwiftArkUI`. |
| Evaluate | [CrossSwiftUIRuntime](../Sources/CrossSwiftUIRuntime) manages state, the element tree, and layout independently of platform UI frameworks. |
| Display | [CrossSwiftUI](../Sources/CrossSwiftUI) connects windows, event loops, and controls. |

macOS and iOS apps use Apple's SDKs. macOS also runs the build tools and runtime tests.

### Platform backends

- **macOS (when NativeAPI is available)** provides [Apple host adapters](../Sources/CrossSwiftUI/Apple) (`CrossHostedWindow` delegating to `NativeAPI.HostedWindow`, and `DockIconPolicy` backed by `NativeAPI.Application.setDockIconVisible(_:)`) without duplicating AppKit hosting or altering Apple SwiftUI behavior.
- **Windows and Linux** share a [desktop backend](../Sources/CrossSwiftUI/Desktop). NativeAPI calls WinUI 3 on Windows and GTK 4 on Linux.
- **WebAssembly** uses [JavaScriptKit](../Sources/CrossSwiftUI/Web) to update the DOM, SVG, and CSS.
- **Android** sends layout snapshots to Jetpack Compose over [JNI](ANDROID.md).
- **HarmonyOS** sends them to an [ArkTS host](../Sources/CrossSwiftUI/Harmony).

For native mobile layouts, use [SwiftCompose](../Sources/SwiftCompose/README.md) or [SwiftArkUI](../Sources/SwiftArkUI/README.md). The platform measures and places controls. Both expose `View`, `ViewBuilder`, `State`, and `Binding` from `CrossUICore` and use [CrossUIBridge](../specs/ui-bridge.md) for logical component state, node identity, sessions, async refresh coalescing, and events.

### Compatibility layers

`CrossAppKit` and `CrossUIKit` connect views and windows to the desktop. `CrossFoundation` and [AppleShims](../Sources/AppleShims) supply missing framework APIs. Check [API coverage](COMPAT.md) for limits.

## Render pass

Follow one update through [Renderer.swift](../Sources/CrossSwiftUIRuntime/Renderer.swift).

1. **Restore state** by view path, type, and property position.
2. **Evaluate views.** Run `body` and modifiers, track state reads, and reuse unaffected branches.
3. **Prepare nodes.** Preserve IDs and tags. Pass colors, opacity, and interaction settings down the tree.
4. **Lay out content.** Measure and place views. Move presentations above scroll clipping.
5. **Compare trees.** Match children under each parent. Reuse the `NodeID` of each match.
6. **Apply changes.** Refresh callbacks, send insertions, removals, moves, and property updates to the backend, then call `didRender(root)`.

Reused controls look up the latest callback by `NodeID`. Writes during rendering trigger a later update.

## Desktop backend (Windows and Linux via NativeAPI)

[NativeAPIViewBackend](../Sources/CrossSwiftUI/Desktop/NativeAPIViewBackend.swift) drives native controls from Swift without a separate C++ host.

| Investigating | Where to look |
| --- | --- |
| Size | `NativeAPILeafMeasurer` reads native text metrics and intrinsic control sizes. |
| Position | `LayoutEngine` computes frames. `View.setFrames` applies them in batches. |
| Scrolling | `VirtualList` recycles rows as the viewport moves. Benchmark Release builds. |
| Popups | `AnchoredPopupBridge` converts window coordinates to screen coordinates and chooses an edge. |

See [known differences](DIVERGENCES.md) for window bounds, keyboard input, and popup behavior.

## State, layout and testing

### Do windows share state?

Each renderer root owns its `@State`, `@SceneStorage`, and view lifecycle. Two windows observing the same model both refresh when it changes. Explicit `.id` values and `ForEach` data IDs determine which local state survives an update.

### When does layout change?

Changes to text, fonts, constraints, alignment, or child identity trigger remeasurement. Scrolling alone can reuse a subtree. Backgrounds and overlays leave the base view's size unchanged.

### How do I test a change?

- Runtime tests use fixed text metrics and run without a window.
- `ArchitectureGovernanceTests` checks module boundaries and bilingual API status. `COMPATTests` checks [documented symbols](COMPAT.md) against the source.
- Run [`Counter --smoke`](BUILDING.md#tests) on Windows or Linux to test the native window and event loop. The window closes after three seconds.

CrossSwift is an independent project unaffiliated with Apple.
