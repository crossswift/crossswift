import CrossSwiftUIRuntime
import NativeAPI

/// `Sendable` mirror of `NativeAPI.SystemColorSource` indicating how a semantic
/// color entry was resolved by the active platform backend.
public enum DesktopSystemColorSource: CInt, Equatable, Hashable, Sendable {
  case missing = 0
  case native = 1
  case highContrast = 2
  case derived = 3
  case systemFallback = 4

  public init(_ source: NativeAPI.SystemColorSource) {
    switch source {
    case .missing: self = .missing
    case .native: self = .native
    case .highContrast: self = .highContrast
    case .derived: self = .derived
    case .systemFallback: self = .systemFallback
    }
  }
}

/// `Sendable` mirror of `NativeAPI.SystemColorBackend` identifying which toolkit
/// backend sampled semantic system colors.
public enum DesktopSystemColorBackend: CInt, Equatable, Hashable, Sendable {
  case auto = 0
  case native = 1
  case winUi3 = 2

  public init(_ backend: NativeAPI.SystemColorBackend) {
    switch backend {
    case .auto: self = .auto
    case .native: self = .native
    case .winUi3: self = .winUi3
    }
  }

  public var nativeBackend: NativeAPI.SystemColorBackend {
    switch self {
    case .auto: return .auto
    case .native: return .native
    case .winUi3: return .winUi3
    }
  }
}

/// `Sendable` mirror of `NativeAPI.SystemColorChangeReason`.
public enum DesktopSystemColorChangeReason: CInt, Equatable, Hashable, Sendable {
  case unknown = 0
  case theme = 1
  case accentColor = 2
  case highContrast = 3
  case windowActivation = 4
  case windowAppearance = 5

  public init(_ reason: NativeAPI.SystemColorChangeReason) {
    switch reason {
    case .unknown: self = .unknown
    case .theme: self = .theme
    case .accentColor: self = .accentColor
    case .highContrast: self = .highContrast
    case .windowActivation: self = .windowActivation
    case .windowAppearance: self = .windowAppearance
    }
  }
}

/// Immutable, `Equatable`, `Sendable` mirror of `NativeAPI.SystemColorEntry`
/// storing straight-alpha 8-bit sRGB channels and provenance.
public struct DesktopSystemColorEntry: Equatable, Hashable, Sendable {
  public var available: Bool
  public var red: UInt8
  public var green: UInt8
  public var blue: UInt8
  public var alpha: UInt8
  public var source: DesktopSystemColorSource

  public init(
    available: Bool,
    red: UInt8,
    green: UInt8,
    blue: UInt8,
    alpha: UInt8,
    source: DesktopSystemColorSource
  ) {
    self.available = available
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
    self.source = source
  }

  public init(_ entry: NativeAPI.SystemColorEntry) {
    self.init(
      available: entry.available,
      red: entry.color.r,
      green: entry.color.g,
      blue: entry.color.b,
      alpha: entry.color.a,
      source: DesktopSystemColorSource(entry.source)
    )
  }

  public static let missing = DesktopSystemColorEntry(
    available: false,
    red: 0,
    green: 0,
    blue: 0,
    alpha: 0,
    source: .missing
  )

  public var nativeColor: NativeAPI.Color {
    NativeAPI.Color(r: red, g: green, b: blue, a: alpha)
  }

  public var swiftUIColor: CrossSwiftUIRuntime.Color {
    CrossSwiftUIRuntime.Color(
      red: Double(red) / 255.0,
      green: Double(green) / 255.0,
      blue: Double(blue) / 255.0,
      opacity: Double(alpha) / 255.0
    )
  }
}

/// Immutable, `Equatable`, `Sendable` mirror of `NativeAPI.SystemColorsSnapshot`
/// suitable for storage in `EnvironmentValues` and change-deduplication across
/// renders.
public struct DesktopSystemAppearanceSnapshot: Equatable, Hashable, Sendable {
  public var valid: Bool
  public var windowId: NativeAPI.WindowId
  public var backend: DesktopSystemColorBackend
  public var isSRGB: Bool
  public var effectiveColorScheme: CrossSwiftUIRuntime.ColorScheme?
  public var highContrast: Bool
  public var windowActive: Bool
  public var perWindowAppearanceSupported: Bool

  public var primaryText: DesktopSystemColorEntry
  public var secondaryText: DesktopSystemColorEntry
  public var disabledText: DesktopSystemColorEntry
  public var windowBackground: DesktopSystemColorEntry
  public var controlBackground: DesktopSystemColorEntry
  public var separator: DesktopSystemColorEntry
  public var accent: DesktopSystemColorEntry
  public var selectedBackground: DesktopSystemColorEntry
  public var selectedText: DesktopSystemColorEntry
  public var unfocusedSelectedBackground: DesktopSystemColorEntry
  public var unfocusedSelectedText: DesktopSystemColorEntry
  public var focusRing: DesktopSystemColorEntry

  public init(
    valid: Bool,
    windowId: NativeAPI.WindowId,
    backend: DesktopSystemColorBackend,
    isSRGB: Bool,
    effectiveColorScheme: CrossSwiftUIRuntime.ColorScheme?,
    highContrast: Bool,
    windowActive: Bool,
    perWindowAppearanceSupported: Bool,
    primaryText: DesktopSystemColorEntry = .missing,
    secondaryText: DesktopSystemColorEntry = .missing,
    disabledText: DesktopSystemColorEntry = .missing,
    windowBackground: DesktopSystemColorEntry = .missing,
    controlBackground: DesktopSystemColorEntry = .missing,
    separator: DesktopSystemColorEntry = .missing,
    accent: DesktopSystemColorEntry = .missing,
    selectedBackground: DesktopSystemColorEntry = .missing,
    selectedText: DesktopSystemColorEntry = .missing,
    unfocusedSelectedBackground: DesktopSystemColorEntry = .missing,
    unfocusedSelectedText: DesktopSystemColorEntry = .missing,
    focusRing: DesktopSystemColorEntry = .missing
  ) {
    self.valid = valid
    self.windowId = windowId
    self.backend = backend
    self.isSRGB = isSRGB
    self.effectiveColorScheme = effectiveColorScheme
    self.highContrast = highContrast
    self.windowActive = windowActive
    self.perWindowAppearanceSupported = perWindowAppearanceSupported
    self.primaryText = primaryText
    self.secondaryText = secondaryText
    self.disabledText = disabledText
    self.windowBackground = windowBackground
    self.controlBackground = controlBackground
    self.separator = separator
    self.accent = accent
    self.selectedBackground = selectedBackground
    self.selectedText = selectedText
    self.unfocusedSelectedBackground = unfocusedSelectedBackground
    self.unfocusedSelectedText = unfocusedSelectedText
    self.focusRing = focusRing
  }

  public init(_ snapshot: NativeAPI.SystemColorsSnapshot) {
    let scheme: CrossSwiftUIRuntime.ColorScheme?
    switch snapshot.effectiveBrightness {
    case .light: scheme = .light
    case .dark: scheme = .dark
    case .system: scheme = nil
    }
    self.init(
      valid: snapshot.valid,
      windowId: snapshot.windowId,
      backend: DesktopSystemColorBackend(snapshot.backend),
      isSRGB: snapshot.colorSpace == .srgb,
      effectiveColorScheme: scheme,
      highContrast: snapshot.highContrast,
      windowActive: snapshot.windowActive,
      perWindowAppearanceSupported: snapshot.perWindowAppearanceSupported,
      primaryText: DesktopSystemColorEntry(snapshot.primaryText),
      secondaryText: DesktopSystemColorEntry(snapshot.secondaryText),
      disabledText: DesktopSystemColorEntry(snapshot.disabledText),
      windowBackground: DesktopSystemColorEntry(snapshot.windowBackground),
      controlBackground: DesktopSystemColorEntry(snapshot.controlBackground),
      separator: DesktopSystemColorEntry(snapshot.separator),
      accent: DesktopSystemColorEntry(snapshot.accent),
      selectedBackground: DesktopSystemColorEntry(snapshot.selectedBackground),
      selectedText: DesktopSystemColorEntry(snapshot.selectedText),
      unfocusedSelectedBackground: DesktopSystemColorEntry(snapshot.unfocusedSelectedBackground),
      unfocusedSelectedText: DesktopSystemColorEntry(snapshot.unfocusedSelectedText),
      focusRing: DesktopSystemColorEntry(snapshot.focusRing)
    )
  }

  public var colorSchemeContrast: CrossSwiftUIRuntime.ColorSchemeContrast {
    highContrast ? .increased : .standard
  }

  public func entry(for role: NativeAPI.SystemColorRole) -> DesktopSystemColorEntry {
    switch role {
    case .primaryText: return primaryText
    case .secondaryText: return secondaryText
    case .disabledText: return disabledText
    case .windowBackground: return windowBackground
    case .controlBackground: return controlBackground
    case .separator: return separator
    case .accent: return accent
    case .selectedBackground: return selectedBackground
    case .selectedText: return selectedText
    case .unfocusedSelectedBackground: return unfocusedSelectedBackground
    case .unfocusedSelectedText: return unfocusedSelectedText
    case .focusRing: return focusRing
    }
  }
}

/// Injectable abstraction over `NativeAPI.Window` for deterministic unit tests
/// of snapshot resolution, activation fallback, and observation lifecycle.
internal protocol DesktopSystemAppearanceWindowTarget: AnyObject {
  var id: NativeAPI.WindowId { get }
  var isKeyWindow: Bool { get }
  var isFocused: Bool { get }
  var appearanceBackend: NativeAPI.SystemColorBackend { get }
  static func isKeyWindowSupported() -> Bool
}

extension NativeAPI.Window: DesktopSystemAppearanceWindowTarget {
  internal var appearanceBackend: NativeAPI.SystemColorBackend {
    guard let content = contentView else { return .auto }
    return content.backend == .winUi3 ? .winUi3 : .native
  }
}

/// Injectable abstraction over `NativeAPI.SystemColors.shared`.
internal protocol DesktopSystemColorsProviding: AnyObject {
  func isSupported() -> Bool
  func isBackendSupported(_ backend: NativeAPI.SystemColorBackend) -> Bool
  func isPerWindowAppearanceSupported(_ backend: NativeAPI.SystemColorBackend) -> Bool
  func getSystemSnapshot(backend: NativeAPI.SystemColorBackend) -> NativeAPI.SystemColorsSnapshot
  func getWindowSnapshot(
    window: (any DesktopSystemAppearanceWindowTarget)?,
    backend: NativeAPI.SystemColorBackend
  ) -> NativeAPI.SystemColorsSnapshot
  func observeWindow(
    _ window: (any DesktopSystemAppearanceWindowTarget)?,
    backend: NativeAPI.SystemColorBackend
  ) -> Bool
  func unobserveWindow(_ windowId: NativeAPI.WindowId) -> Bool
  func isObservingWindow(_ windowId: NativeAPI.WindowId) -> Bool
  func refresh() -> Bool
  func refreshWindow(
    _ window: (any DesktopSystemAppearanceWindowTarget)?,
    backend: NativeAPI.SystemColorBackend
  ) -> Bool
  func addListener(
    _ callback: @escaping (NativeAPI.SystemColorsEvent) -> Void
  ) -> NativeAPI.ListenerId
  func removeListener(_ listenerId: NativeAPI.ListenerId) -> Bool
}

/// Production provider delegating directly to `NativeAPI.SystemColors.shared`.
internal final class LiveNativeAPISystemColorsProvider: DesktopSystemColorsProviding, Sendable {
  static let shared = LiveNativeAPISystemColorsProvider()
  private init() {}

  func isSupported() -> Bool {
    NativeAPI.SystemColors.shared.isSupported()
  }

  func isBackendSupported(_ backend: NativeAPI.SystemColorBackend) -> Bool {
    NativeAPI.SystemColors.shared.isBackendSupported(backend)
  }

  func isPerWindowAppearanceSupported(_ backend: NativeAPI.SystemColorBackend) -> Bool {
    NativeAPI.SystemColors.shared.isPerWindowAppearanceSupported(backend)
  }

  func getSystemSnapshot(backend: NativeAPI.SystemColorBackend) -> NativeAPI.SystemColorsSnapshot {
    NativeAPI.SystemColors.shared.getSystemSnapshot(backend)
  }

  func getWindowSnapshot(
    window: (any DesktopSystemAppearanceWindowTarget)?,
    backend: NativeAPI.SystemColorBackend
  ) -> NativeAPI.SystemColorsSnapshot {
    NativeAPI.SystemColors.shared.getWindowSnapshot(window as? NativeAPI.Window, backend: backend)
  }

  func observeWindow(
    _ window: (any DesktopSystemAppearanceWindowTarget)?,
    backend: NativeAPI.SystemColorBackend
  ) -> Bool {
    NativeAPI.SystemColors.shared.observeWindow(window as? NativeAPI.Window, backend: backend)
  }

  func unobserveWindow(_ windowId: NativeAPI.WindowId) -> Bool {
    NativeAPI.SystemColors.shared.unobserveWindow(windowId)
  }

  func isObservingWindow(_ windowId: NativeAPI.WindowId) -> Bool {
    NativeAPI.SystemColors.shared.isObservingWindow(windowId)
  }

  func refresh() -> Bool {
    NativeAPI.SystemColors.shared.refresh()
  }

  func refreshWindow(
    _ window: (any DesktopSystemAppearanceWindowTarget)?,
    backend: NativeAPI.SystemColorBackend
  ) -> Bool {
    NativeAPI.SystemColors.shared.refreshWindow(window as? NativeAPI.Window, backend: backend)
  }

  func addListener(
    _ callback: @escaping (NativeAPI.SystemColorsEvent) -> Void
  ) -> NativeAPI.ListenerId {
    NativeAPI.SystemColors.shared.addListener(callback)
  }

  func removeListener(_ listenerId: NativeAPI.ListenerId) -> Bool {
    NativeAPI.SystemColors.shared.removeListener(listenerId)
  }
}

/// Centralized desktop system appearance queries and palette resolution backed
/// by `NativeAPI.SystemColors`, while strictly preserving explicit `macOS27`
/// emulation palette overrides.
internal enum NativeAPISystemAppearance {
  /// Maps a mounted `NativeAPI.View`'s backend to the matching `SystemColorBackend`.
  static func preferredBackend(for view: NativeAPI.View) -> NativeAPI.SystemColorBackend {
    view.backend == .winUi3 ? .winUi3 : .native
  }

  /// Maps a window's active content view backend to `SystemColorBackend`.
  static func preferredBackend(
    for window: any DesktopSystemAppearanceWindowTarget
  ) -> NativeAPI.SystemColorBackend {
    window.appearanceBackend
  }

  /// Resolves a live `NativeAPI.SystemColors` snapshot for `window`, returning
  /// `nil` when system color queries are unsupported or yield an invalid snapshot.
  static func snapshot(
    for window: any DesktopSystemAppearanceWindowTarget,
    backend: NativeAPI.SystemColorBackend? = nil,
    provider: any DesktopSystemColorsProviding = LiveNativeAPISystemColorsProvider.shared
  ) -> DesktopSystemAppearanceSnapshot? {
    guard provider.isSupported() else { return nil }
    let resolvedBackend = backend ?? preferredBackend(for: window)
    guard provider.isBackendSupported(resolvedBackend) else { return nil }
    let raw = provider.getWindowSnapshot(window: window, backend: resolvedBackend)
    guard raw.valid else { return nil }
    return DesktopSystemAppearanceSnapshot(raw)
  }

  /// Resolves a system-level `NativeAPI.SystemColors` snapshot.
  static func systemSnapshot(
    backend: NativeAPI.SystemColorBackend = .auto,
    provider: any DesktopSystemColorsProviding = LiveNativeAPISystemColorsProvider.shared
  ) -> DesktopSystemAppearanceSnapshot? {
    guard provider.isSupported(), provider.isBackendSupported(backend) else { return nil }
    let raw = provider.getSystemSnapshot(backend: backend)
    guard raw.valid else { return nil }
    return DesktopSystemAppearanceSnapshot(raw)
  }

  /// Legacy window activation check used only when `NativeAPI.SystemColors`
  /// cannot supply a valid window snapshot.
  static func fallbackWindowActive(
    for window: any DesktopSystemAppearanceWindowTarget
  ) -> Bool {
    type(of: window).isKeyWindowSupported() ? window.isKeyWindow : window.isFocused
  }

  /// Resolves whether a desktop window is active, preferring the `SystemColors`
  /// window snapshot and falling back to key/focused window queries when absent.
  static func resolvedWindowActive(
    snapshot: DesktopSystemAppearanceSnapshot?,
    fallbackWindow: (any DesktopSystemAppearanceWindowTarget)? = nil
  ) -> Bool {
    if let snapshot, snapshot.valid {
      return snapshot.windowActive
    }
    if let fallbackWindow {
      return fallbackWindowActive(for: fallbackWindow)
    }
    return true
  }

  /// Converts an optional SwiftUI `ColorScheme` to `NativeAPI.Brightness`.
  static func nativeBrightness(
    for scheme: CrossSwiftUIRuntime.ColorScheme?,
    defaultToLightWhenNil: Bool
  ) -> NativeAPI.Brightness {
    switch scheme {
    case .dark: return .dark
    case .light: return .light
    case nil: return defaultToLightWhenNil ? .light : .system
    }
  }

  /// Explicit `macOS27` emulation palette overrides (matching CrossSwiftUI's
  /// measured macOS 27 sRGB desktop palette). Roles returning `nil` have no
  /// explicit emulation override and fall through to `NativeAPI.SystemColors`.
  static func macOS27PaletteColor(
    for role: NativeAPI.SystemColorRole,
    scheme: CrossSwiftUIRuntime.ColorScheme
  ) -> NativeAPI.Color? {
    switch role {
    case .primaryText:
      return scheme == .dark
        ? NativeAPI.Color(r: 245, g: 245, b: 247, a: 255)
        : NativeAPI.Color(r: 29, g: 29, b: 31, a: 255)
    case .secondaryText:
      return scheme == .dark
        ? NativeAPI.Color(r: 255, g: 255, b: 255, a: 0x8C)
        : NativeAPI.Color(r: 0, g: 0, b: 0, a: 0x7F)
    case .disabledText:
      let primary =
        scheme == .dark
        ? NativeAPI.Color(r: 245, g: 245, b: 247, a: 92)
        : NativeAPI.Color(r: 29, g: 29, b: 31, a: 92)
      return primary
    case .windowBackground:
      return scheme == .dark
        ? NativeAPI.Color(r: 30, g: 30, b: 30, a: 255)
        : NativeAPI.Color(r: 255, g: 255, b: 255, a: 255)
    case .accent:
      return scheme == .dark
        ? NativeAPI.Color(r: 0x00, g: 0x91, b: 0xFF, a: 255)
        : NativeAPI.Color(r: 0x00, g: 0x88, b: 0xFF, a: 255)
    case .unfocusedSelectedBackground:
      return scheme == .dark
        ? NativeAPI.Color(r: 0x4A, g: 0x49, b: 0x4B, a: 255)
        : NativeAPI.Color(r: 0xD4, g: 0xD4, b: 0xD4, a: 255)
    case .controlBackground,
      .separator,
      .selectedBackground,
      .selectedText,
      .unfocusedSelectedText,
      .focusRing:
      return nil
    }
  }

  /// Resolves a semantic color role for the active `CrossSwiftUIAppearance` and
  /// `ColorScheme`.
  ///
  /// When `appearance == .macOS27`, explicit `macOS27` emulation palette
  /// overrides always take precedence over host OS colors so macOS 27 parity
  /// visuals are never clobbered by Win32/GTK themes. Roles without an explicit
  /// override (and all roles when `appearance != .macOS27`) consult the live
  /// `NativeAPI.SystemColors` snapshot first before falling back to defaults.
  static func resolveColor(
    role: NativeAPI.SystemColorRole,
    appearance: CrossSwiftUIAppearance,
    scheme: CrossSwiftUIRuntime.ColorScheme,
    snapshot: DesktopSystemAppearanceSnapshot?
  ) -> NativeAPI.Color? {
    if appearance == .macOS27, let override = macOS27PaletteColor(for: role, scheme: scheme) {
      return override
    }
    if let snapshot, snapshot.valid {
      let entry = snapshot.entry(for: role)
      if entry.available {
        return entry.nativeColor
      }
    }
    return macOS27PaletteColor(for: role, scheme: scheme)
  }

  /// Default primary text color for unstyled desktop labels/chrome.
  static func defaultPrimaryTextColor(
    appearance: CrossSwiftUIAppearance,
    scheme: CrossSwiftUIRuntime.ColorScheme?,
    snapshot: DesktopSystemAppearanceSnapshot?
  ) -> NativeAPI.Color {
    let effectiveScheme = effectivePaletteScheme(
      appearance: appearance,
      explicitScheme: scheme,
      snapshot: snapshot
    )
    return resolveColor(
      role: .primaryText,
      appearance: appearance,
      scheme: effectiveScheme,
      snapshot: snapshot
    )
      ?? (effectiveScheme == .dark
        ? NativeAPI.Color(r: 245, g: 245, b: 247, a: 255)
        : NativeAPI.Color(r: 29, g: 29, b: 31, a: 255))
  }

  /// Default text field foreground color, honoring enabled/disabled state.
  static func defaultTextFieldTextColor(
    appearance: CrossSwiftUIAppearance,
    scheme: CrossSwiftUIRuntime.ColorScheme?,
    enabled: Bool,
    snapshot: DesktopSystemAppearanceSnapshot?
  ) -> NativeAPI.Color {
    let effectiveScheme = effectivePaletteScheme(
      appearance: appearance,
      explicitScheme: scheme,
      snapshot: snapshot
    )
    if !enabled {
      if let disabled = resolveColor(
        role: .disabledText,
        appearance: appearance,
        scheme: effectiveScheme,
        snapshot: snapshot
      ) {
        return disabled
      }
      let base = defaultPrimaryTextColor(
        appearance: appearance,
        scheme: effectiveScheme,
        snapshot: snapshot
      )
      return NativeAPI.Color(r: base.r, g: base.g, b: base.b, a: 92)
    }
    return defaultPrimaryTextColor(
      appearance: appearance,
      scheme: effectiveScheme,
      snapshot: snapshot
    )
  }

  /// Default opaque window surface background color.
  static func defaultWindowBackgroundColor(
    appearance: CrossSwiftUIAppearance,
    scheme: CrossSwiftUIRuntime.ColorScheme?,
    snapshot: DesktopSystemAppearanceSnapshot?
  ) -> NativeAPI.Color {
    let effectiveScheme = effectivePaletteScheme(
      appearance: appearance,
      explicitScheme: scheme,
      snapshot: snapshot
    )
    return resolveColor(
      role: .windowBackground,
      appearance: appearance,
      scheme: effectiveScheme,
      snapshot: snapshot
    )
      ?? (effectiveScheme == .dark
        ? NativeAPI.Color(r: 30, g: 30, b: 30, a: 255)
        : NativeAPI.Color(r: 255, g: 255, b: 255, a: 255))
  }

  /// Default desktop title bar background and foreground colors when an
  /// explicit color scheme is applied to a standard-chrome window.
  static func defaultTitleBarColors(
    appearance: CrossSwiftUIAppearance,
    scheme: CrossSwiftUIRuntime.ColorScheme,
    snapshot: DesktopSystemAppearanceSnapshot?
  ) -> (background: NativeAPI.Color, foreground: NativeAPI.Color) {
    let foreground = defaultPrimaryTextColor(
      appearance: appearance,
      scheme: scheme,
      snapshot: snapshot
    )
    if appearance == .macOS27 {
      let surface = CrossSwiftUIRuntime.Color.desktopToolbarBackground.resolved(in: scheme)
      return (nativeColor(surface), foreground)
    }
    let background = defaultWindowBackgroundColor(
      appearance: appearance,
      scheme: scheme,
      snapshot: snapshot
    )
    return (background, foreground)
  }

  private static func effectivePaletteScheme(
    appearance: CrossSwiftUIAppearance,
    explicitScheme: CrossSwiftUIRuntime.ColorScheme?,
    snapshot: DesktopSystemAppearanceSnapshot?
  ) -> CrossSwiftUIRuntime.ColorScheme {
    if let explicitScheme {
      return explicitScheme
    }
    if appearance == .macOS27 {
      return .light
    }
    return snapshot?.effectiveColorScheme ?? .light
  }

  private static func nativeColor(_ color: CrossSwiftUIRuntime.Color) -> NativeAPI.Color {
    func byte(_ v: Double) -> UInt8 {
      UInt8(max(0, min(255, (v * 255.0).rounded())))
    }
    return NativeAPI.Color(
      r: byte(color.red),
      g: byte(color.green),
      b: byte(color.blue),
      a: byte(color.opacity)
    )
  }
}

/// Manages `NativeAPI.SystemColors` window observation and listener lifecycle
/// for a single desktop window with idempotent, Swift-6-safe teardown.
@MainActor
internal final class NativeAPISystemAppearanceObserver {
  private final class TeardownState: @unchecked Sendable {
    private let lock = NSLock()
    private let provider: any DesktopSystemColorsProviding
    private var listenerId: NativeAPI.ListenerId?
    private var observedWindowId: NativeAPI.WindowId?
    private var active = false

    init(provider: any DesktopSystemColorsProviding) {
      self.provider = provider
    }

    var isObserving: Bool {
      lock.lock()
      defer { lock.unlock() }
      return active
    }

    func activate(listenerId: NativeAPI.ListenerId?, observedWindowId: NativeAPI.WindowId) {
      lock.lock()
      self.listenerId = listenerId
      self.observedWindowId = observedWindowId
      self.active = true
      lock.unlock()
    }

    func stop() {
      lock.lock()
      guard active || listenerId != nil || observedWindowId != nil else {
        lock.unlock()
        return
      }
      let listenerToRemove = listenerId
      let windowToUnobserve = observedWindowId
      listenerId = nil
      observedWindowId = nil
      active = false
      lock.unlock()

      if let listenerToRemove {
        _ = provider.removeListener(listenerToRemove)
      }
      if let windowToUnobserve {
        _ = provider.unobserveWindow(windowToUnobserve)
      }
    }

    deinit {
      stop()
    }
  }

  private weak var window: (any DesktopSystemAppearanceWindowTarget)?
  private let provider: any DesktopSystemColorsProviding
  private let teardown: TeardownState

  let windowId: NativeAPI.WindowId
  let backend: NativeAPI.SystemColorBackend
  private(set) var snapshot: DesktopSystemAppearanceSnapshot?
  var onSnapshotChanged:
    (@MainActor (DesktopSystemAppearanceSnapshot, DesktopSystemColorChangeReason) -> Void)?

  var isObserving: Bool {
    teardown.isObserving
  }

  init(
    window: any DesktopSystemAppearanceWindowTarget,
    backend: NativeAPI.SystemColorBackend? = nil,
    provider: any DesktopSystemColorsProviding = LiveNativeAPISystemColorsProvider.shared,
    onSnapshotChanged:
      (@MainActor (DesktopSystemAppearanceSnapshot, DesktopSystemColorChangeReason) -> Void)? = nil
  ) {
    let resolvedBackend = backend ?? NativeAPISystemAppearance.preferredBackend(for: window)
    self.window = window
    self.provider = provider
    self.teardown = TeardownState(provider: provider)
    self.windowId = window.id
    self.backend = resolvedBackend
    self.onSnapshotChanged = onSnapshotChanged
    self.snapshot = NativeAPISystemAppearance.snapshot(
      for: window,
      backend: resolvedBackend,
      provider: provider
    )
    startObserving(window)
  }

  private func startObserving(_ window: any DesktopSystemAppearanceWindowTarget) {
    guard windowId != 0,
      provider.isSupported(),
      provider.isBackendSupported(backend)
    else {
      return
    }
    guard provider.observeWindow(window, backend: backend) else {
      return
    }
    let id = provider.addListener { [weak self] event in
      MainActor.assumeIsolated {
        self?.handleEvent(event)
      }
    }
    let validListenerId: NativeAPI.ListenerId? = id != 0 ? id : nil
    teardown.activate(listenerId: validListenerId, observedWindowId: windowId)
  }

  private func handleEvent(_ event: NativeAPI.SystemColorsEvent) {
    guard teardown.isObserving else { return }
    switch event {
    case .changed(let eventWindowId, let reason, let rawSnapshot):
      guard eventWindowId == windowId, rawSnapshot.valid else { return }
      let next = DesktopSystemAppearanceSnapshot(rawSnapshot)
      guard next != snapshot else { return }
      snapshot = next
      onSnapshotChanged?(next, DesktopSystemColorChangeReason(reason))
    }
  }

  /// Refreshes the observed window's `NativeAPI.SystemColors` snapshot on demand
  /// (e.g. immediately after applying a brightness override) and returns the
  /// latest valid snapshot.
  @discardableResult
  func refresh() -> DesktopSystemAppearanceSnapshot? {
    guard let window, provider.isSupported(), provider.isBackendSupported(backend) else {
      return snapshot
    }
    _ = provider.refreshWindow(window, backend: backend)
    let raw = provider.getWindowSnapshot(window: window, backend: backend)
    guard raw.valid else { return snapshot }
    let next = DesktopSystemAppearanceSnapshot(raw)
    snapshot = next
    return next
  }

  /// Reconciles an external `WindowEvent` activation update with the cached
  /// snapshot so window activation stays consistent even before or without a
  /// separate `SystemColors` activation callback.
  @discardableResult
  func reconcileWindowActive(_ active: Bool) -> Bool {
    guard var current = snapshot, current.valid, current.windowActive != active else {
      return false
    }
    current.windowActive = active
    snapshot = current
    return true
  }

  /// Detaches the `SystemColors` listener and stops observing the window.
  /// Idempotent and safe to call from `deinit` or window-close handlers.
  nonisolated func stop() {
    teardown.stop()
  }

  /// Stops observation and clears any retained change callback on `@MainActor`.
  func invalidate() {
    onSnapshotChanged = nil
    teardown.stop()
  }

  deinit {
    teardown.stop()
  }
}
