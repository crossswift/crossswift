# Known divergences from Apple SwiftUI

English | [简体中文](./DIVERGENCES-ZH.md)

Check [API coverage](COMPAT.md) first. Even when an app compiles, window behavior, text layout, and state lifetimes can vary by platform.

## Platforms and controls

**Windows and Linux require programmatic UIKit.** Rewrite storyboard and XIB screens in code. Core Animation GPU compositing, multi-touch physics, and UIKit Dynamics are unavailable.

| Platform | UI backend | What to check |
| --- | --- | --- |
| macOS | Apple SwiftUI and AppKit | Test again on each target platform. |
| Windows | NativeAPI and WinUI 3 | Fonts, shortcuts, and popups near screen edges |
| Linux | NativeAPI and GTK 4 | Fonts, keyboard layouts, and popups near window edges |

On desktop, `UIWindowScene` and `UIWindow` map to native windows. `CrossUIKit` handles `NSLayoutConstraint` and `UIStackView` layout. See the [desktop backend](ARCHITECTURE.md#desktop-backend-windows-and-linux-via-nativeapi).

## Browser and mobile hosts

**`CrossAppKit` and `MenuBarExtra` are unavailable on WebAssembly, Android, and HarmonyOS.**

### Browser

- `WindowGroup` mounts in `#swiftui-root` by default. The container sets the layout size and the window title sets `document.title`. [Embed the app](BUILDING.md#embed-an-app) to choose a container and keep the page title.
- HTML controls follow browser text metrics and scrollbar settings. `openURL` opens a tab. The color scheme follows `prefers-color-scheme`.
- Deploy the full product directory. `web-manifest.json` references images, vectors, and localized strings.

### Android and HarmonyOS

With `import SwiftUI`, Swift computes state and layout. The platform UI thread renders updates and animations through Compose or ArkUI. Some controls mimic iOS. For native styles, see [Android UI frameworks](ANDROID.md#android-ui-frameworks) and [SwiftArkUI](../Sources/SwiftArkUI/README.md).

## Drawing, assets and text

### Why does text wrap differently?

Windows uses DirectWrite and Linux uses Pango. Font fallback and glyph widths vary even at the same point size. Check wrapping, truncation, and baseline alignment on each target, especially in rows mixing native controls.

`Text` and `AttributedString` preserve per-run fonts, colors, links, and decorations. Mixed right-to-left and left-to-right paragraphs have limited support.

### Which effects differ?

| Feature | Behavior |
| --- | --- |
| SVG | Paths, fills, and strokes work. Arbitrary `<text>`, `<filter>`, and embedded bitmaps are unsupported. |
| Corners | `.continuous` and `.circular` both use circular arcs. |
| Clipping | Vector drawing accepts custom paths. Native controls clip to rectangular viewports. |
| Shadows and blur | Desktop uses three box filters to approximate Gaussian blur. Web uses CSS. Mobile forwards `.blur` to the platform. |
| Color | `.saturation` and `.grayscale` affect explicit colors before compositing. |

## Layout, state and events

### Scrolling and layout

- `ViewThatFits` evaluates every candidate before choosing one. Keep each `body` inexpensive.
- `ScrollViewReader` jumps to the requested ID without animation.
- Inside `ScrollView`, lazy stacks and grids can evaluate `ForEach` items near the viewport. The threshold varies by container and backend. Native lists can recycle rows directly. Benchmark Release builds.

### Who owns state?

| Scenario | Behavior |
| --- | --- |
| Same view in two windows | Each renderer root owns its `@State` and `@SceneStorage`. |
| Shared model | Changes to `@Observable` or `ObservableObject` refresh all observing renderers. |
| Preferences across launches | `@AppStorage` writes to `UserDefaults`. |
| Custom wrappers | Reflection installs directly stored wrappers. Nested `DynamicProperty` tracking is incomplete. |

### Input and popups

`.hidden()` preserves layout space and disables drawing and hit testing. A child can override a disabled parent with `.disabled(false)`. Linux keyboard layout mapping is incomplete.

Desktop and web popups appear above scroll clipping. Click outside or press Escape to dismiss them.

- **Windows** · `.popover`, `Menu`, and `.contextMenu` can cross window bounds and flip at screen edges. `.sheet`, `.alert`, and `.confirmationDialog` stay inside the window.
- **Linux and web** · Presentations stay inside the host window. Separate windows and panels have their own bounds.

## Lifecycle, scenes and compatibility shims

### Views and windows

- Appearance, change, and disappearance callbacks run after rendering. `.task` cancels when the view disappears or its task ID changes.
- `TimelineView` supports only `.animation`. An async task schedules updates between 1/240 second and one day, independently of display refresh.
- Desktop supports `WindowGroup`, `Window`, `Settings`, main menus, and menu-bar apps. `DocumentGroup` and scene restoration across launches are unavailable.

### System services

| API | Platform behavior |
| --- | --- |
| Keychain | Windows uses Credential Manager. Linux uses an XDG file with `0600` permissions. |
| `ServiceManagement` | Windows manages the current user's `Run` registry entries. Linux uses `~/.config/autostart`. |
| `JavaScriptCore` | QuickJS-ng bridges Swift and JS on Windows and Linux without Objective-C `JSExport` reflection. |
| `QuickLookThumbnailing` | Windows generates file and icon thumbnails via `IShellItemImageFactory`. |

CrossSwift is an independent project unaffiliated with Apple.
