#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
private enum UsesNativeVirtualizationKey: EnvironmentKey {
  static let defaultValue: Bool = false
}

private enum SupportsNativeVirtualGridKey: EnvironmentKey {
  static let defaultValue: Bool = true
}

private enum UsesNativeScrollKey: EnvironmentKey {
  static let defaultValue: Bool = false
}

private enum UsesNativeMenuPickerKey: EnvironmentKey {
  static let defaultValue: Bool = true
}

private enum UsesNativeDefaultButtonKey: EnvironmentKey {
  static let defaultValue: Bool = true
}

private enum ScrollContentBackgroundHiddenKey: EnvironmentKey {
  static let defaultValue: Bool = false
}

final class NativeVirtualRowDecoratorBox {
  let decorate: (inout Element) -> Void
  init(_ decorate: @escaping (inout Element) -> Void) {
    self.decorate = decorate
  }
}

extension EnvironmentValues {
  /// When true, `ForEach` inside `LazyVStack`/`LazyHStack`/`LazyVGrid`/`LazyHGrid`
  /// emits a pull-based `.virtualList` data source instead of slicing rows in Swift.
  public var usesNativeVirtualization: Bool {
    get { self[UsesNativeVirtualizationKey.self] }
    set { self[UsesNativeVirtualizationKey.self] = newValue }
  }

  /// Whether the active host's `.virtualList` supports multi-column/multi-row grid lanes.
  /// Hosts whose native `VirtualList` is strictly 1D set this to `false` so `LazyVGrid`
  /// and `LazyHGrid` use `LayoutEngine`'s exact 2D `GridLayout`.
  public var supportsNativeVirtualGrid: Bool {
    get { self[SupportsNativeVirtualGridKey.self] }
    set { self[SupportsNativeVirtualGridKey.self] = newValue }
  }

  /// When true, `ScrollView` delegates scrolling and wheel input directly to the
  /// platform's native scroll container (`ScrollViewer` / `GtkScrolledWindow`).
  public var usesNativeScroll: Bool {
    get { self[UsesNativeScrollKey.self] }
    set { self[UsesNativeScrollKey.self] = newValue }
  }

  /// When true, `Picker` with `.menu` / `.automatic` style maps to a platform-native
  /// picker control (`.picker`). Windows and Linux always compose the trigger
  /// and popover menu and ignore writes to this capability.
  public var usesNativeMenuPicker: Bool {
    get { !drawsDesktopControls && self[UsesNativeMenuPickerKey.self] }
    set { if !drawsDesktopControls { self[UsesNativeMenuPickerKey.self] = newValue } }
  }

  /// When true, plain text `Button("Title")` without an explicit `.buttonStyle(...)`
  /// emits a raw OS push button (`.button`, `isStyledButton == false`). Windows
  /// and Linux always use `DefaultButtonStyle()` and ignore writes to this capability.
  public var usesNativeDefaultButton: Bool {
    get { !drawsDesktopControls && self[UsesNativeDefaultButtonKey.self] }
    set { if !drawsDesktopControls { self[UsesNativeDefaultButtonKey.self] = newValue } }
  }

  /// When true, `.scrollContentBackground(.hidden)` requests suppressing default
  /// editor/scroll chrome (e.g. on `TextEditor`).
  var scrollContentBackgroundHidden: Bool {
    get { self[ScrollContentBackgroundHiddenKey.self] }
    set { self[ScrollContentBackgroundHiddenKey.self] = newValue }
  }
}

/// Pull-based data source attached to `.virtualList` elements when native
/// virtualization is enabled.
///
/// The native recycling container (`ItemsRepeater` on WinUI 3, `GtkListView` on
/// GTK 4) owns the scroll viewport and recycles a small pool of row slots. Swift
/// evaluates only the single row requested by `makeRowElement(at:path:)`.
public final class NativeVirtualListSource {
  public let key: AnyHashable
  public let axis: Axis
  public let spacing: Double
  public let horizontalAlignment: HorizontalAlignment
  public let verticalAlignment: VerticalAlignment
  public let gridLanes: Int
  public let gridMinItemExtent: Double
  public let count: Int
  public let revision: UInt64

  private let itemIDProvider: (Int) -> AnyHashable
  private let rowBuilder: (Int, ViewPath) -> Element
  let capturedEnvironment: EnvironmentValues

  private static var nextRevision: UInt64 = 1

  static func allocateRevision() -> UInt64 {
    defer { nextRevision &+= 1 }
    return nextRevision
  }

  init(
    key: AnyHashable,
    axis: Axis,
    spacing: Double,
    horizontalAlignment: HorizontalAlignment = .center,
    verticalAlignment: VerticalAlignment = .center,
    gridLanes: Int = 0,
    gridMinItemExtent: Double = 0,
    count: Int,
    capturedEnvironment: EnvironmentValues,
    itemID: @escaping (Int) -> AnyHashable,
    makeRowElement: @escaping (Int, ViewPath) -> Element
  ) {
    self.key = key
    self.axis = axis
    self.spacing = spacing
    self.horizontalAlignment = horizontalAlignment
    self.verticalAlignment = verticalAlignment
    self.gridLanes = gridLanes
    self.gridMinItemExtent = gridMinItemExtent
    self.count = count
    self.revision = Self.allocateRevision()
    self.capturedEnvironment = capturedEnvironment
    self.itemIDProvider = itemID
    self.rowBuilder = makeRowElement
  }

  public func itemID(at index: Int) -> AnyHashable {
    itemIDProvider(index)
  }

  func makeRowElement(at index: Int, path: ViewPath) -> Element {
    rowBuilder(index, path)
  }
}
