/// Environment writes are value copies scoped to evaluating a subtree.

public enum ScenePhase: Int, Comparable, Hashable, Sendable {
  case background = 0
  case inactive = 1
  case active = 2

  public static func < (lhs: ScenePhase, rhs: ScenePhase) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

private struct _ScenePhaseKey: EnvironmentKey {
  static let defaultValue: ScenePhase = .active
}

private struct _SymbolRenderingModeKey: EnvironmentKey {
  static let defaultValue: SymbolRenderingMode? = nil
}

public enum UserInterfaceSizeClass: Hashable, Sendable {
  case compact
  case regular

  /// Resolves dynamic iOS 27 / macOS 27 horizontal and vertical size classes
  /// for the given viewport dimensions in logical points.
  package static func resolve(
    for viewportSize: Size,
    drawsDesktopControls: Bool
  ) -> (horizontal: UserInterfaceSizeClass, vertical: UserInterfaceSizeClass) {
    if drawsDesktopControls {
      return (.regular, .regular)
    }
    guard viewportSize.width > 0, viewportSize.height > 0 else {
      #if os(Android) || os(iOS) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
        return (.compact, .regular)
      #else
        return (.regular, .regular)
      #endif
    }
    let vertical: UserInterfaceSizeClass = viewportSize.height < 500 ? .compact : .regular
    let horizontalThreshold: Double = vertical == .compact ? 850 : 672
    let horizontal: UserInterfaceSizeClass =
      viewportSize.width >= horizontalThreshold ? .regular : .compact
    return (horizontal, vertical)
  }
}

private struct _HorizontalSizeClassKey: EnvironmentKey {
  #if os(Android) || os(iOS) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    static let defaultValue: UserInterfaceSizeClass? = .compact
  #else
    static let defaultValue: UserInterfaceSizeClass? = .regular
  #endif
}

private struct _VerticalSizeClassKey: EnvironmentKey {
  static let defaultValue: UserInterfaceSizeClass? = .regular
}

extension EnvironmentValues {
  public var scenePhase: ScenePhase {
    get { self[_ScenePhaseKey.self] }
    set { self[_ScenePhaseKey.self] = newValue }
  }

  public var symbolRenderingMode: SymbolRenderingMode? {
    get { self[_SymbolRenderingModeKey.self] }
    set { self[_SymbolRenderingModeKey.self] = newValue }
  }

  public var horizontalSizeClass: UserInterfaceSizeClass? {
    get { self[_HorizontalSizeClassKey.self] }
    set { self[_HorizontalSizeClassKey.self] = newValue }
  }

  public var verticalSizeClass: UserInterfaceSizeClass? {
    get { self[_VerticalSizeClassKey.self] }
    set { self[_VerticalSizeClassKey.self] = newValue }
  }
}

public protocol EnvironmentKey {
  associatedtype Value
  static var defaultValue: Value { get }
}

@attached(accessor)
@attached(peer, names: prefixed(__Key_))
public macro Entry() = #externalMacro(module: "CrossSwiftUIRuntimeMacros", type: "EntryMacro")

@attached(accessor)
public macro _EntryDefaultValue() =
  #externalMacro(module: "CrossSwiftUIRuntimeMacros", type: "EntryDefaultValueMacro")

@freestanding(declaration)
public macro Preview<V: View>(
  _ name: String? = nil,
  @ViewBuilder body: @escaping () -> V
) = #externalMacro(module: "CrossSwiftUIRuntimeMacros", type: "PreviewMacro")

@attached(peer)
public macro Previewable() =
  #externalMacro(module: "CrossSwiftUIRuntimeMacros", type: "PreviewableMacro")
public enum ColorScheme: Sendable { case light, dark }
public struct EnvironmentValues {
  /// The Windows/Linux host composes macOS-style controls from layout primitives.
  /// Preserve native editing, scrolling and row recycling independently of appearance.
  package private(set) var drawsDesktopControls = false
  private var configuredAppearance: CrossSwiftUIAppearance? = nil
  package var desktopWindowTitle: String?
  // Only decorations drawn inside the requested desktop window count toward
  // the split view's title bar and outer sidebar gutter.
  package var desktopFrameInsets: EdgeInsets = .zero
  var desktopSidebarInset: Double = 0
  var controlActiveStateStorage: ControlActiveState = .key
  package var desktopWindowActive: Bool {
    get { controlActiveStateStorage != .inactive }
    set {
      if newValue {
        if controlActiveStateStorage == .inactive {
          controlActiveStateStorage = .key
        }
      } else {
        controlActiveStateStorage = .inactive
      }
    }
  }
  var inactiveDesktopControls: Bool { drawsDesktopControls && !desktopWindowActive }

  var inactiveSelection: Color {
    colorScheme == .dark ? Color(hex: 0x4A494B) : Color(hex: 0xD4D4D4)
  }

  /// The active SwiftUI appearance target driving desktop vs mobile control selection.
  ///
  /// Assigning a target updates `drawsDesktopControls` and disables desktop
  /// native button/menu control substitution so `.iOS27` keeps SwiftUI styling.
  public var crossSwiftUIAppearance: CrossSwiftUIAppearance {
    get { configuredAppearance ?? (drawsDesktopControls ? .macOS27 : .iOS27) }
    set { configureAppearance(newValue) }
  }

  /// True only when `.iOS27` appearance has been explicitly configured on this
  /// environment, preserving unconfigured historical platform defaults.
  package var usesConfiguredIOS27Appearance: Bool {
    configuredAppearance == .iOS27 && !drawsDesktopControls
  }

  /// Explicitly configures the SwiftUI appearance target on this environment.
  public mutating func configureAppearance(_ appearance: CrossSwiftUIAppearance) {
    applyAppearance(appearance, disablesNativeControlOverrides: true)
  }

  /// Resolves the appearance target from `processEnvironment` (honoring
  /// `CROSS_SWIFTUI_APPEARANCE`) with `defaultAppearance` as fallback, and
  /// applies it to this environment.
  @discardableResult
  public mutating func configureAppearance(
    default defaultAppearance: CrossSwiftUIAppearance,
    processEnvironment: [String: String] = ProcessInfo.processInfo.environment
  ) -> CrossSwiftUIAppearance {
    configureHostAppearance(
      default: defaultAppearance,
      processEnvironment: processEnvironment,
      disablesNativeControlOverrides: true
    )
  }

  @discardableResult
  package mutating func configureHostAppearance(
    default defaultAppearance: CrossSwiftUIAppearance,
    processEnvironment: [String: String] = ProcessInfo.processInfo.environment,
    disablesNativeControlOverrides: Bool = true
  ) -> CrossSwiftUIAppearance {
    let resolved = CrossSwiftUIAppearance.resolve(
      default: defaultAppearance,
      environment: processEnvironment
    )
    applyAppearance(
      resolved,
      disablesNativeControlOverrides: disablesNativeControlOverrides
    )
    return resolved
  }

  private mutating func applyAppearance(
    _ appearance: CrossSwiftUIAppearance,
    disablesNativeControlOverrides: Bool
  ) {
    if disablesNativeControlOverrides || appearance.drawsDesktopControls {
      drawsDesktopControls = false
      usesNativeDefaultButton = false
      usesNativeMenuPicker = false
    }
    configuredAppearance = appearance
    drawsDesktopControls = appearance.drawsDesktopControls
  }

  package mutating func configureDesktopControls() {
    configureAppearance(.macOS27)
  }

  private(set) var viewportHeight: Double = 0

  /// Populates dynamic horizontal and vertical size classes from the active
  /// viewport size unless explicitly overridden in this environment.
  package mutating func applyViewportSize(_ size: Size) {
    viewportHeight = size.height
    let resolved = UserInterfaceSizeClass.resolve(
      for: size,
      drawsDesktopControls: drawsDesktopControls
    )
    if values[ObjectIdentifier(_HorizontalSizeClassKey.self)] == nil {
      self[_HorizontalSizeClassKey.self] = resolved.horizontal
    }
    if values[ObjectIdentifier(_VerticalSizeClassKey.self)] == nil {
      self[_VerticalSizeClassKey.self] = resolved.vertical
    }
  }

  var objects: [ObjectIdentifier: AnyObject] = [:]
  private var values: [ObjectIdentifier: Any] = [:]
  public var foregroundColor: Color?
  public var isEnabled: Bool
  public var layoutDirection: LayoutDirection = .leftToRight
  public var colorScheme: ColorScheme = .light
  // Untinted switches use the system green. Explicit blue must remain distinguishable.
  private(set) var explicitTint: Color?
  public var tint: Color {
    get { explicitTint ?? .blue }
    set { explicitTint = newValue }
  }
  public var locale: Locale {
    get { self[LocaleKey.self] }
    set { self[LocaleKey.self] = newValue }
  }
  package var explicitLocale: Locale? {
    values[ObjectIdentifier(LocaleKey.self)] as? Locale
  }
  public var openURL: OpenURLAction {
    get { self[OpenURLKey.self] }
    set { self[OpenURLKey.self] = newValue }
  }
  public var font: Font? = nil
  public var fontResolutionContext: Font.Context { Font.Context() }
  public var accessibilityReduceMotion = false
  public var accessibilityReduceTransparency: Bool {
    get { self[AccessibilityReduceTransparencyKey.self] }
    set { self[AccessibilityReduceTransparencyKey.self] = newValue }
  }
  public var accessibilityDifferentiateWithoutColor: Bool {
    get { self[AccessibilityDifferentiateWithoutColorKey.self] }
    set { self[AccessibilityDifferentiateWithoutColorKey.self] = newValue }
  }
  public var colorSchemeContrast: ColorSchemeContrast {
    get { self[ColorSchemeContrastKey.self] }
    set { self[ColorSchemeContrastKey.self] = newValue }
  }
  public var dynamicTypeSize: DynamicTypeSize {
    get { self[DynamicTypeSizeKey.self] }
    set { self[DynamicTypeSizeKey.self] = newValue }
  }
  public var legibilityWeight: LegibilityWeight? {
    get { self[LegibilityWeightKey.self] }
    set { self[LegibilityWeightKey.self] = newValue }
  }
  public var textCase: Text.Case? {
    get { self[TextCaseKey.self] }
    set { self[TextCaseKey.self] = newValue }
  }
  var hasFocusedEditor = false
  public var safeAreaInsets: EdgeInsets = .zero

  /// Internal plumbing from `List(selection:)` to `ForEach` virtual rows; tracked
  /// lazily via `EvaluationGraph.recordVirtualRowDecoratorRead()` rather than
  /// invalidating every `Equatable` row inside a static `List`.
  var nativeVirtualRowDecorator: NativeVirtualRowDecoratorBox? = nil
  public init(foregroundColor: Color? = nil, isEnabled: Bool = true) {
    self.foregroundColor = foregroundColor
    self.isEnabled = isEnabled
  }
  public subscript<K: EnvironmentKey>(_ key: K.Type) -> K.Value {
    get { values[ObjectIdentifier(key)] as? K.Value ?? K.defaultValue }
    set {
      if let opt = newValue as? any _OptionalEnvironmentValue, opt._isNilValue,
        let defOpt = K.defaultValue as? any _OptionalEnvironmentValue, defOpt._isNilValue
      {
        values.removeValue(forKey: ObjectIdentifier(key))
      } else {
        values[ObjectIdentifier(key)] = newValue
      }
    }
  }
  public static let `default` = EnvironmentValues()
  package static var current = EnvironmentValues()

  /// Returns true when every entry in `self` matches `other` so an `Equatable`
  /// view can soundly skip re-evaluation when its inputs and environment match.
  func isEquivalent(to other: EnvironmentValues) -> Bool {
    guard drawsDesktopControls == other.drawsDesktopControls,
      configuredAppearance == other.configuredAppearance,
      desktopWindowTitle == other.desktopWindowTitle,
      desktopFrameInsets == other.desktopFrameInsets,
      desktopSidebarInset == other.desktopSidebarInset,
      controlActiveStateStorage == other.controlActiveStateStorage,
      foregroundColor == other.foregroundColor,
      isEnabled == other.isEnabled,
      layoutDirection == other.layoutDirection,
      colorScheme == other.colorScheme,
      explicitTint == other.explicitTint,
      font == other.font,
      accessibilityReduceMotion == other.accessibilityReduceMotion,
      hasFocusedEditor == other.hasFocusedEditor,
      safeAreaInsets == other.safeAreaInsets,
      objects.count == other.objects.count,
      values.count == other.values.count
    else { return false }
    for (key, lhs) in objects {
      guard let rhs = other.objects[key], lhs === rhs else { return false }
    }
    for (key, lhs) in values {
      guard let rhs = other.values[key], Self.valuesEqual(lhs, rhs) else { return false }
    }
    return true
  }

  private static func valuesEqual(_ lhs: Any, _ rhs: Any) -> Bool {
    if lhs is any Equatable {
      return existentialEquals(lhs, rhs)
    }
    if let lhsOpt = lhs as? any _OptionalEnvironmentValue,
      let rhsOpt = rhs as? any _OptionalEnvironmentValue
    {
      guard type(of: lhs) == type(of: rhs) else { return false }
      if lhsOpt._isNilValue && rhsOpt._isNilValue { return true }
      if lhsOpt._isNilValue != rhsOpt._isNilValue { return false }
      if let lObj = lhsOpt._unwrappedObject, let rObj = rhsOpt._unwrappedObject {
        return lObj === rObj
      }
      return false
    }
    if type(of: lhs) is AnyClass, type(of: rhs) is AnyClass {
      return (lhs as AnyObject) === (rhs as AnyObject)
    }
    return false
  }
}
private protocol _OptionalEnvironmentValue {
  var _isNilValue: Bool { get }
  var _unwrappedObject: AnyObject? { get }
}
extension Optional: _OptionalEnvironmentValue {
  var _isNilValue: Bool { self == nil }
  var _unwrappedObject: AnyObject? {
    guard let wrapped = self, type(of: wrapped) is AnyClass else { return nil }
    return wrapped as AnyObject
  }
}
@propertyWrapper public struct Environment<Value>: _EnvironmentProperty, @unchecked Sendable {
  private final class Storage { var value: Value? }
  private enum Source {
    case keyPath(KeyPath<EnvironmentValues, Value>)
    case resolver((EnvironmentValues) -> Value)
  }
  private let storage = Storage()
  private let source: Source

  nonisolated public init(_ keyPath: KeyPath<EnvironmentValues, Value>) {
    self.source = .keyPath(keyPath)
  }

  nonisolated public init(_ objectType: Value.Type) where Value: AnyObject & Observable {
    self.source = .resolver { env in
      guard let object = env.objects[ObjectIdentifier(Value.self)] as? Value else {
        preconditionFailure("No Observable object of type \(Value.self) found in environment.")
      }
      return object
    }
  }

  nonisolated public init<T: AnyObject & Observable>(_ objectType: T.Type) where Value == T? {
    self.source = .resolver { env in
      env.objects[ObjectIdentifier(T.self)] as? T
    }
  }

  private func read(from env: EnvironmentValues) -> Value {
    switch source {
    case .keyPath(let kp): return env[keyPath: kp]
    case .resolver(let fn): return fn(env)
    }
  }

  public var wrappedValue: Value { storage.value ?? read(from: EnvironmentValues.current) }
  func installEnvironment() { storage.value = read(from: EnvironmentValues.current) }
}
struct EnvironmentView<Content: View, Value>: View, _PrimitiveView {
  typealias Body = Never
  nonisolated(unsafe) let content: Content
  nonisolated(unsafe) let keyPath: WritableKeyPath<EnvironmentValues, Value>
  nonisolated(unsafe) let value: Value
  nonisolated init(content: Content, keyPath: WritableKeyPath<EnvironmentValues, Value>, value: Value) {
    self.content = content
    self.keyPath = keyPath
    self.value = value
  }
  var body: Never { fatalError("EnvironmentView is primitive") }
  func _makeElement(path: ViewPath) -> Element {
    let saved = EnvironmentValues.current
    var scoped = saved
    scoped[keyPath: keyPath] = value
    EnvironmentValues.current = scoped
    defer { EnvironmentValues.current = saved }
    var element = _render(content, path: path)
    if keyPath == \EnvironmentValues.colorScheme, let scheme = value as? ColorScheme {
      element.props.colorSchemeOverride = scheme
      element.markExternallyTransformedIfEvaluated()
    }
    return element
  }
}
struct TransformEnvironmentView<Content: View, Value>: View, _PrimitiveView {
  typealias Body = Never
  nonisolated(unsafe) let content: Content
  nonisolated(unsafe) let keyPath: WritableKeyPath<EnvironmentValues, Value>
  nonisolated(unsafe) let transform: (inout Value) -> Void
  nonisolated init(
    content: Content,
    keyPath: WritableKeyPath<EnvironmentValues, Value>,
    transform: @escaping (inout Value) -> Void
  ) {
    self.content = content
    self.keyPath = keyPath
    self.transform = transform
  }
  var body: Never { fatalError("TransformEnvironmentView is primitive") }
  func _makeElement(path: ViewPath) -> Element {
    let saved = EnvironmentValues.current
    var scoped = saved
    transform(&scoped[keyPath: keyPath])
    EnvironmentValues.current = scoped
    defer { EnvironmentValues.current = saved }
    var element = _render(content, path: path)
    if keyPath == \EnvironmentValues.colorScheme,
      let scheme = scoped[keyPath: keyPath] as? ColorScheme
    {
      element.props.colorSchemeOverride = scheme
      element.markExternallyTransformedIfEvaluated()
    }
    return element
  }
}
extension View {
  nonisolated public func environment<Value>(
    _ keyPath: WritableKeyPath<EnvironmentValues, Value>, _ value: Value
  ) -> some View {
    EnvironmentView(content: self, keyPath: keyPath, value: value)
  }

  nonisolated public func transformEnvironment<V>(
    _ keyPath: WritableKeyPath<EnvironmentValues, V>,
    transform: @escaping (inout V) -> Void
  ) -> some View {
    TransformEnvironmentView(content: self, keyPath: keyPath, transform: transform)
  }
}

/// Stable reference identity for closure-backed environment actions so cached
/// `EnvironmentValues` snapshots preserve `isEquivalent(to:)` across renders.
final class _EnvActionToken: Equatable, @unchecked Sendable {
  static func == (lhs: _EnvActionToken, rhs: _EnvActionToken) -> Bool { lhs === rhs }
}

public struct OpenURLAction: Equatable {
  public enum Result { case handled, discarded, systemAction }
  let action: (URL) -> Result
  private let token = _EnvActionToken()

  public init(handler: @escaping (URL) -> Result) { action = handler }

  public static func == (lhs: OpenURLAction, rhs: OpenURLAction) -> Bool {
    lhs.token == rhs.token
  }

  @discardableResult public func callAsFunction(_ url: URL) -> Result { action(url) }
}

private enum LocaleKey: EnvironmentKey {
  static var defaultValue: Locale { .current }
}

private enum OpenURLKey: EnvironmentKey {
  static let defaultValue = OpenURLAction { _ in .systemAction }
}

public enum ColorSchemeContrast: Hashable, Sendable {
  case standard
  case increased
}

public enum LegibilityWeight: Hashable, Sendable {
  case regular
  case bold
}

private enum AccessibilityReduceTransparencyKey: EnvironmentKey {
  static let defaultValue = false
}

private enum AccessibilityDifferentiateWithoutColorKey: EnvironmentKey {
  static let defaultValue = false
}

private enum ColorSchemeContrastKey: EnvironmentKey {
  static let defaultValue = ColorSchemeContrast.standard
}

private enum DynamicTypeSizeKey: EnvironmentKey {
  static let defaultValue = DynamicTypeSize.large
}

private enum LegibilityWeightKey: EnvironmentKey {
  static let defaultValue: LegibilityWeight? = nil
}

private enum TextCaseKey: EnvironmentKey {
  static let defaultValue: Text.Case? = nil
}
