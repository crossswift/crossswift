# Compatibility

English | [简体中文](./COMPAT-ZH.md)

Find a symbol, then check its status and limits.

- `supported` covers the API described in the row.
- `partial` means some behavior is missing or varies by platform.
- `missing` means the API is unavailable.

`COMPATTests` checks implemented symbols against the source. For runtime behavior, see [known differences](DIVERGENCES.md) and the [Android backend](ANDROID.md).

## Core SwiftUI views, state & modifiers

| Symbol | Status | Behavior and limits |
|---|---|---|
| `View` | supported | value views with a `Body` |
| `View.body` | supported | recursively evaluated to primitives |
| `@ViewBuilder` | supported | 0–10 expressions, conditions, switches, loops |
| `EmptyView` | supported | no content |
| `AnyView` | supported | type erasure |
| `Group` | supported | transparent grouping |
| `ViewModifier` | partial | scoped environment and state with limited nested `DynamicProperty` support |
| `VStack(alignment:spacing:)` | supported | vertical stack |
| `HStack(alignment:spacing:)` | supported | horizontal stack |
| `Spacer` | supported | consumes leftover main-axis space while enforcing `minLength` |
| `Text` | partial | native metrics, wrapping, ellipsis, `.xcstrings`, and styled runs |
| `Button(_:action:)` | supported | native button handle and activation |
| `Button(action:label:)` | partial | custom labels with `ButtonStyle`. Unstyled labels become plain text |
| `ButtonStyle` | partial | `plain`, `bordered`, `borderedProminent`, `borderless`, `link`, custom visuals, native activation, and `isPressed` |
| `Color` | partial | RGB/opacity, dynamic light/dark closures, `.xcassets` colorsets, `Color(nsColor:)`, and semantic colors |
| `Font` | partial | families, text styles, sizes, and weights 100–900 via DirectWrite or Pango |
| `Rectangle` | partial | fill/strokeBorder |
| `RoundedRectangle` | partial | circular arcs for both corner styles |
| `Shape` | partial | custom `Path`, `Circle`, `Ellipse`, `Capsule`, `UnevenRoundedRectangle`, `AnyShape`, and general multi-segment `trim` |
| `ShapeStyle` | partial | colors, hierarchical styles, `Material`, `Glass`, gradients, and `AnyShapeStyle` |
| `Edge` | supported | individual edges and `Edge.Set` for padding |
| `Alignment` | partial | frame and layer alignment |

### State and environment

| Symbol | Status | Behavior and limits |
|---|---|---|
| `@State` | partial | per root, keyed by view path, type, and property position |
| `@AppStorage` | partial | `UserDefaults` for primitives, `URL`, `Data`, and `RawRepresentable` |
| `@SceneStorage` | partial | per-renderer-root scoped scene storage |
| `@Binding` | supported | get/set pair and constant bindings |
| `@Bindable`, `@Observable` | supported | two-way bindings and `Observation` tracking across renderers |
| `@Environment` | partial | scoped values and `@Observable` objects retained by callbacks |
| `@FocusedValue`, `@FocusedObject` | partial | publish and read values and objects in the focused scope |
| `EnvironmentKey` | supported | custom keys with default values |
| `@Entry` | supported | macro generating `EnvironmentKey` and `EnvironmentValues` accessors |
| `EnvironmentValues` | partial | custom values, `font`, `colorScheme`, `locale`, `openURL`, `openWindow`, `dismissWindow`, `dismiss`, `refresh`, and `accessibilityReduceMotion` |
| `@FocusState` | partial | native button and editor focus with `Bool` or optional bindings |

### Layout and appearance modifiers

| Symbol | Status | Behavior and limits |
|---|---|---|
| `.padding(_:)` | supported | uniform, `EdgeInsets`, and `Edge.Set` overloads |
| `.frame(width:height:alignment:)` | partial | ordered frames with alignment, min/max, and infinity |
| `.layoutPriority` | supported | stack expansion and compression by priority |
| `.background(_:)` | partial | colors, `ShapeStyle`s, materials, and view builder layers |
| `.overlay` | partial | view layers and shapes aligned without affecting base size |
| `.foregroundColor(_:)` | partial | inherited `Text` and template vector color |
| `.foregroundStyle` | partial | `Color`, hierarchical styles, and `ShapeStyle`s |
| `.font` | partial | `Text`, controls, and styled button labels |
| `.lineLimit` | partial | head/tail ellipsis and wrapping, with limited rich-text support |
| `.lineSpacing` | partial | spacing between lines |
| `.opacity` | partial | offscreen group compositing on Windows and Linux, including `.compositingGroup` |
| `.clipShape` | partial | path clipping for vectors, rectangular clipping for native controls |
| `.mask` | partial | alpha view masking on desktop |
| `.contentShape` | partial | shape hit testing and rounded Windows button hit areas |
| `.shadow` | partial | desktop blur for rounded rectangles and circles |
| `.animation` | partial | cubic Bézier timing for opacity, rotation, scale, offset, color, and size |

### Interaction and identity

| Symbol | Status | Behavior and limits |
|---|---|---|
| `.hidden()` | supported | hides visuals and hit testing while preserving layout space |
| `.disabled(_:)` | partial | inherited unless a child sets `false` |
| `.onTapGesture(perform:)` | partial | button actions and hit-tested host content |
| `.onHover` | partial | control/host hover and ancestor delivery |
| `.focused` | partial | `Bool` and optional bindings without focus scopes |
| `.help` | partial | native button tooltips |
| `.id(_:)` | partial | diff identity and explicit state scope |

### Apps and windows

| Symbol | Status | Behavior and limits |
|---|---|---|
| `App` | supported | `CrossSwiftUI` entry point on non-Apple targets |
| `Scene` | partial | `@SceneBuilder` for windows, settings, `MenuBarExtra`, and menu commands |
| `WindowGroup`, `Window`, `Settings` | partial | desktop and hosted web support `defaultSize`, `OpenWindowAction`, and `DismissWindowAction`. Main menus require desktop |
| `MenuBarExtra` | partial | desktop tray item with `.menu` and `.window` panels via `NSStatusItem` |
| `@main` | supported | `App.main()` runner |
| `Preview` (`#Preview`) | supported | freestanding preview macro accepted across non-Apple builds |
| `SwiftUI` module | supported | facade for non-Apple targets |

## Controls, containers, navigation & graphics

| Symbol | Status | Behavior and limits |
|---|---|---|
| `ZStack` | supported | ordered layers with alignment and `zIndex` |
| `Divider` | supported | axis-aware separator line and menu separator |
| `Label` | partial | title + icon with `LabelStyle` (`titleAndIcon`, `iconOnly`, `titleOnly`) |
| `LabeledContent` | supported | aligned label and value row |
| `Toggle` | partial | `switch`, `checkbox`, and `button` styles with native mobile controls |
| `Slider` | partial | continuous or stepped values with native mobile sliders |
| `Stepper` | partial | increment/decrement buttons or value binding |
| `Picker` | partial | `segmented`, `menu`, `inline`, and `radioGroup` styles |
| `Menu` | partial | native popup on Windows, overlay on Linux/web, iOS 27 style on mobile |
| `ProgressView` | partial | determinate linear bar and indeterminate spinner |
| `ControlGroup` | partial | grouped horizontal control container |

### Forms, lists and navigation

| Symbol | Status | Behavior and limits |
|---|---|---|
| `Form`, `Section` | partial | grouped and columns form layouts with headers and footers |
| `List` | partial | scrollable selectable rows (`plain`, `inset`, `insetGrouped`, `sidebar`) |
| `NavigationStack`, `NavigationLink`, `NavigationPath` | partial | value and path navigation with `.navigationDestination(for:)`, Android `NavHost`, and ArkUI `Navigation` |
| `NavigationSplitView` | partial | two- and three-column split layouts with sidebar visibility toggle |
| `TabView` | partial | tabbed container with selection binding and tab item labels/icons |
| `DisclosureGroup` | supported | collapsible container with bound or internal expansion state |
| `Gauge` | partial | linear capacity and accessory circular gauges with min/max/current value labels |
| `DatePicker` | partial | compact popover calendar + time adjuster and `.graphical` calendar styles |
| `ColorPicker` | partial | color swatch popover with palette presets and RGB/alpha sliders |
| `AsyncImage` | partial | async URL loading with disk cache and `AsyncImagePhase` transitions |
| `Table`, `TableColumn` | partial | multi-column sortable tables with single/multi-row selection |
| `ShareLink` | partial | share/copy button invoking host pasteboard or open-URL fallback |
| `.fileImporter`, `.fileExporter` | partial | native OS file open/save dialogs via `NativeAPI.FileDialog` on desktop |
| `.redacted`, `.refreshable`, `.swipeActions` | partial | placeholder redaction, async `RefreshAction`, and trailing/leading row actions |
| `.navigationTitle`, `.toolbar` | partial | navigation bar header and `ToolbarItem` / `ToolbarItemGroup` |
| `.searchable` | partial | bound search bar filtering |
| `ContentUnavailableView` | supported | centered icon, title, description, and actions placeholder |
| `Link` | partial | scoped `OpenURLAction` via desktop browser, Android intent, or `window.open` |

### Scrolling and layout

| Symbol | Status | Behavior and limits |
|---|---|---|
| `ForEach` | partial | state by data ID and viewport loading in lazy containers |
| `ScrollView` | partial | wheel and touch scrolling on both axes, viewport clipping, and scroll geometry |
| `LazyVStack`, `LazyHStack` | partial | viewport-based `ForEach` loading for large lists |
| `Grid` | partial | shared columns across `GridRow` children |
| `LazyVGrid`, `LazyHGrid` | partial | fixed, flexible, and adaptive tracks with viewport loading |
| `GeometryReader` | partial | proposal-driven children, local/global/named frames |
| `Layout` | partial | `sizeThatFits`/`placeSubviews`, axis-flexibility probing, and `AnyLayout` |

### Drawing and images

| Symbol | Status | Behavior and limits |
|---|---|---|
| `Path` | partial | lines, curves, arcs, rounded rectangles, closed paths, and multi-segment `trimmedPath(from:to:)` |
| `Canvas` | partial | fills, `StrokeStyle`, affine transforms, opacity, gradients, text, images, `drawLayer`, and clipping |
| `LinearGradient`, `RadialGradient`, `AngularGradient` | supported | explicit stops and linear, radial, and conic gradients on all targets |
| `Image` | partial | bundled symbols, asset catalogs, PDF, bitmaps, and SVG paths with fill, stroke, and `renderingMode` |

### Text input, data and lifecycle

| Symbol | Status | Behavior and limits |
|---|---|---|
| `TextField` | partial | native editing, binding, selection, IME, and transparent Windows backgrounds |
| `SecureField` | partial | native password editor |
| `TextEditor` | partial | multiline native text editor |
| `ObservableObject` | partial | cross-renderer updates via `objectWillChange` and `@Published` |
| `StateObject` | partial | lazy retained object, scoped by mounted identity |
| `ObservedObject` | partial | object and writable-key-path bindings |
| `EnvironmentObject` | partial | scoped object lookup |
| `.onAppear`, `.onDisappear` | partial | post-mount and removal lifecycle callbacks |
| `.onChange` | partial | `Equatable` value comparison after rendering |
| `.task` | partial | cancellable main-actor task, restarted by `id` |

### Gestures, presentations and animation

| Symbol | Status | Behavior and limits |
|---|---|---|
| `.gesture`, `.highPriorityGesture`, `.simultaneousGesture` | partial | drag, tap, spatial tap, timed long press, priority, and simultaneous recognition |
| `.onDrag`, `.onDrop`, `DropDelegate` | partial | in-window drag sessions with preview overlay, `DropInfo`, `DropProposal`, `NSItemProvider` text/URL payloads, Escape/blur cancellation |
| `.onKeyPress` | partial | ancestor routing, dead-key handling on Windows, basic layout mapping on Linux |
| `.keyboardShortcut` | partial | scoped shortcuts. Control also triggers Command shortcuts on Windows and Linux |
| `.popover` | partial | native popup on Windows, overlay on Linux/web. Supports edge flipping, outside click, Escape, and `presentationBackgroundInteraction` |
| `.sheet` | partial | modal card on desktop/web and bottom sheet on mobile |
| `.confirmationDialog` | partial | modal action sheet with destructive/cancel roles |
| `.contextMenu` | partial | secondary click opens a Windows popup or Linux/web overlay. Selection dismisses it |
| `withAnimation` | partial | animates synchronous changes to properties, colors, transitions, and layout |
| `.transition` | partial | animated insertion and removal transitions (`.opacity`, `.scale`, `.slide`, `.move`, `.push`, `.offset`, `.combined`, `.asymmetric`) |
| `.accessibilityLabel`, `.accessibilityValue` | partial | names, descriptions, and roles on native controls. Decorative views retain only metadata |
| `.border` | supported | shape overlay |
| `.cornerRadius` | partial | circular clipping geometry |

## Additional portable, AppKit & UIKit hosting APIs

| Symbol | Status | Behavior and limits |
|---|---|---|
| `ViewThatFits` | partial | evaluates all candidates, picks the first fit or the last child |
| `TimelineView(.animation(...))` | partial | pausable task with configurable interval, independent of display refresh |
| `ScrollViewReader`, `ScrollViewProxy.scrollTo` | partial | IDs, anchors, axis limits, DOM/Compose sync, and repeat requests |
| `transformPreference`, `overlayPreferenceValue` | partial | child reduction, ordered transforms, and `Equatable` overlay updates |
| `LocalizedStringKey`, `LocalizedStringResource` | partial | `.xcstrings` lookup and interpolation via `XCStringsCatalog` |
| `OpenURLAction`, `Text(AttributedString)` | partial | scoped `openURL`, fonts, colors, links, underlines, and strikethroughs |
| `Text.kerning` | partial | tracking metadata retained on plain and concatenated runs |
| `ButtonRole` | partial | cancel shortcut and destructive styling |
| `alert(_:isPresented:actions:message:)` | partial | centered panel on desktop/web, iOS 27 style on mobile |
| `saturation`, `grayscale` | partial | adjusts explicit foreground, background, and border colors before compositing |
| `blur`, `brightness`, `contrast` | partial | three-pass box blur and pixel filters on desktop, CSS on web, platform blur on mobile |
| `LongPressGesture` | supported | timed duration and maximum-distance cancellation recognizer |
| `background(_:in:)` | supported | fills the supplied shape behind the content |
| `FocusState.Binding.wrappedValue` | supported | reads and writes the retained focus value |
| `textSelection`, `accessibilityIdentifier` | partial | metadata only. Drawn text lacks native selection |

### AppKit and UIKit interoperability

| Symbol | Status | Behavior and limits |
|---|---|---|
| `NSHostingView`, `NSHostingController` | partial | embeds SwiftUI in AppKit windows, panels, and split views |
| `NSViewRepresentable` | partial | mounts and updates AppKit views inside SwiftUI |
| `NSApplicationDelegateAdaptor` | supported | installs an AppKit delegate from `App` on Windows and Linux |
| `UIKit` | partial | `CrossUIKit` facade on Windows and Linux |
| `QuartzCore` | partial | `CALayer`, `CAShapeLayer`, `CAGradientLayer`, `CATextLayer`, `CAAnimation`, `CATransaction`, `CADisplayLink` shim |
| `UIHostingController`, `_UIHostingView`, `UIHostingConfiguration` | partial | embeds SwiftUI in UIKit windows, views, and cells |
| `UIViewRepresentable`, `UIViewControllerRepresentable` | partial | mounts and updates UIKit views and controllers inside SwiftUI |
| `UIApplicationDelegateAdaptor` | supported | installs a UIKit delegate from `App` on Windows and Linux |
| `UIApplication`, `UIWindowScene`, `UIWindow` | partial | `@main` delegate, scene sessions, native windows, and `--smoke` |
| `UIView`, `UIStackView`, `NSLayoutConstraint` | partial | top-left coordinates, `autoresizingMask`, stacks, and iterative anchor solving |
| `UIViewController`, `UINavigationController`, `UITabBarController`, `UIAlertController` | partial | lifecycle hooks, navigation, tabs, diffable table and collection data, and native alerts |
| `UITraitCollection`, `UIColor`, `UIFont`, `UIFontMetrics` | supported | light/dark traits, asset colors, iOS semantic colors, and Dynamic Type |
| `UIImage`, `UIGraphicsImageRenderer`, `UIBezierPath` | partial | SF Symbols, asset lookup, tinting, and offscreen PNG rendering |
| `UIPasteboard`, `UIScreen`, `UIDevice` | partial | clipboard access, display metrics, and device information |

### System services

| Symbol | Status | Behavior and limits |
|---|---|---|
| `JSContext`, `JSValue`, `JSVirtualMachine` | partial | QuickJS-ng on desktop with `sourceURL`, exceptions, Promise microtasks, and Swift/JS value and closure bridging |
| `QLThumbnailGenerator` | partial | Windows file and icon thumbnails via `IShellItemImageFactory` |

## Not implemented

| Symbol | Status | Behavior and limits |
|---|---|---|
| `DocumentGroup` | missing | document-based multi-window lifecycle and undo/file-wrapper management |
| Full decorative accessibility tree | missing | custom UI Automation and AT-SPI providers for drawn shapes and focus scopes |
| GPU shader effects (`.colorEffect` / `.distortionEffect`) | missing | Metal shader modifiers on non-Apple backends |

CrossSwift is an independent project unaffiliated with Apple.
