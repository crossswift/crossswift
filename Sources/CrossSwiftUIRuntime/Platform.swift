/// Identifies the runtime platform for cross-platform applications built with CrossSwift.
///
/// Use `Platform.current` to branch on host platform conventions (such as keyboard
/// shortcut labels and modifier symbols) without scattering `#if os(...)` and
/// `#if CROSS_SWIFTUI_HARMONY` checks across application code.
public enum Platform: String, CaseIterable, Hashable, Codable, Sendable {
  case macOS
  case iOS
  case windows
  case linux
  case android
  case harmony
  case browser

  /// The platform this binary was compiled for.
  public static var current: Platform {
    #if os(macOS)
      return .macOS
    #elseif os(iOS)
      return .iOS
    #elseif os(Windows)
      return .windows
    #elseif os(Android)
      return .android
    #elseif CROSS_SWIFTUI_HARMONY
      return .harmony
    #elseif os(WASI) || arch(wasm32)
      return .browser
    #elseif os(Linux)
      return .linux
    #else
      return .linux
    #endif
  }

  /// Whether the current compiled runtime is a desktop form factor.
  ///
  /// Unlike `Platform.isDesktop` on an arbitrary enum value, this also accounts
  /// for `CROSS_SWIFTUI_HARMONY_DESKTOP` when running on HarmonyOS Desktop.
  public static var isCurrentDesktop: Bool {
    #if CROSS_SWIFTUI_HARMONY_DESKTOP
      return true
    #else
      return current.isDesktop
    #endif
  }

  /// Human-readable platform name.
  public var displayName: String {
    switch self {
    case .macOS: return "macOS"
    case .iOS: return "iOS"
    case .windows: return "Windows"
    case .linux: return "Linux"
    case .android: return "Android"
    case .harmony: return "HarmonyOS"
    case .browser: return "Browser"
    }
  }

  /// `true` for Apple platforms (`.macOS` and `.iOS`).
  public var isApple: Bool {
    self == .macOS || self == .iOS
  }

  /// `true` for desktop platforms (`.macOS`, `.windows`, `.linux`).
  public var isDesktop: Bool {
    switch self {
    case .macOS, .windows, .linux:
      return true
    case .iOS, .android, .harmony, .browser:
      return false
    }
  }

  /// `true` for mobile platforms (`.iOS`, `.android`, `.harmony`).
  public var isMobile: Bool {
    switch self {
    case .iOS, .android, .harmony:
      return true
    case .macOS, .windows, .linux, .browser:
      return false
    }
  }

  /// `true` when running in a web browser (`.browser`).
  public var isWeb: Bool {
    self == .browser
  }

  /// `true` when the platform uses Command (`⌘`) as its primary shortcut modifier.
  public var usesCommandKey: Bool {
    isApple
  }

  /// Primary command modifier symbol (`"⌘"` on Apple platforms, `"Ctrl+"` elsewhere).
  public var primaryModifierSymbol: String {
    usesCommandKey ? "⌘" : "Ctrl+"
  }

  /// Secondary/alternate modifier symbol (`"⌥"` on Apple platforms, `"Alt+"` elsewhere).
  public var secondaryModifierSymbol: String {
    usesCommandKey ? "⌥" : "Alt+"
  }

  /// Shift modifier symbol (`"⇧"` on Apple platforms, `"Shift+"` elsewhere).
  public var shiftModifierSymbol: String {
    usesCommandKey ? "⇧" : "Shift+"
  }

  /// Control modifier symbol (`"⌃"` on Apple platforms, `"Ctrl+"` elsewhere).
  public var controlModifierSymbol: String {
    usesCommandKey ? "⌃" : "Ctrl+"
  }

  /// Formats a keyboard shortcut label using this platform's modifier conventions.
  ///
  /// - Parameters:
  ///   - key: The key cap label (for example `"K"`, `"P"`, `","`, `"↩"`).
  ///   - shift: Whether Shift is part of the shortcut.
  ///   - option: Whether Option/Alt is part of the shortcut.
  ///   - control: Whether Control is part of the shortcut (in addition to Command on Apple).
  /// - Returns: A display string such as `"⌘K"` / `"⇧⌘P"` on Apple or `"Ctrl+K"` / `"Ctrl+Shift+P"` elsewhere.
  public func shortcutLabel(
    _ key: String,
    shift: Bool = false,
    option: Bool = false,
    control: Bool = false
  ) -> String {
    let normalizedKey = key.count == 1 ? key.uppercased() : key
    if usesCommandKey {
      var result = ""
      if control { result += "⌃" }
      if option { result += "⌥" }
      if shift { result += "⇧" }
      result += "⌘"
      result += normalizedKey
      return result
    }
    var parts: [String] = ["Ctrl"]
    if option { parts.append("Alt") }
    if shift { parts.append("Shift") }
    parts.append(normalizedKey)
    return parts.joined(separator: "+")
  }

  /// Primary command modifier symbol for `Platform.current`.
  public static var primaryModifierSymbol: String {
    current.primaryModifierSymbol
  }

  /// Formats a keyboard shortcut label for `Platform.current`.
  public static func shortcutLabel(
    _ key: String,
    shift: Bool = false,
    option: Bool = false,
    control: Bool = false
  ) -> String {
    current.shortcutLabel(key, shift: shift, option: option, control: control)
  }

  /// Desktop interaction capabilities for `Platform.current`.
  public static var interactionCapabilities: InteractionCapabilities {
    InteractionCapabilities.current
  }
}

/// Portable desktop interaction capabilities supported by the current runtime.
public struct InteractionCapabilities: Equatable, Hashable, Sendable {
  public let isDesktop: Bool
  public let supportsKeyPress: Bool
  public let supportsDirectionalMoveCommands: Bool
  public let supportsEscapeCommand: Bool
  public let supportsKeyboardShortcuts: Bool
  public let supportsPointerHover: Bool
  public let supportsDropDestination: Bool

  public init(
    isDesktop: Bool,
    supportsKeyPress: Bool,
    supportsDirectionalMoveCommands: Bool,
    supportsEscapeCommand: Bool,
    supportsKeyboardShortcuts: Bool,
    supportsPointerHover: Bool,
    supportsDropDestination: Bool
  ) {
    self.isDesktop = isDesktop
    self.supportsKeyPress = supportsKeyPress
    self.supportsDirectionalMoveCommands = supportsDirectionalMoveCommands
    self.supportsEscapeCommand = supportsEscapeCommand
    self.supportsKeyboardShortcuts = supportsKeyboardShortcuts
    self.supportsPointerHover = supportsPointerHover
    self.supportsDropDestination = supportsDropDestination
  }

  /// Capabilities supported by the current CrossSwift runtime.
  ///
  /// Only advertises input paths backed by real runtime dispatch; stubbed
  /// modifiers such as `dropDestination` and pointer hover are reported as
  /// unsupported.
  public static var current: InteractionCapabilities {
    let desktop = Platform.isCurrentDesktop
    return InteractionCapabilities(
      isDesktop: desktop,
      supportsKeyPress: desktop,
      supportsDirectionalMoveCommands: desktop,
      supportsEscapeCommand: desktop,
      supportsKeyboardShortcuts: desktop,
      supportsPointerHover: false,
      supportsDropDestination: false
    )
  }
}

/// Portable directional navigation command for keyboard-driven controls.
public enum DirectionalMoveCommand: Hashable, Sendable {
  case up
  case down
  case left
  case right
}

extension View {
  /// Registers a portable directional navigation handler backed by runtime
  /// keyboard dispatch (`onMoveCommand`).
  public func onDirectionalMoveCommand(
    perform action: @escaping (DirectionalMoveCommand) -> Void
  ) -> some View {
    onMoveCommand { direction in
      switch direction {
      case .up: action(.up)
      case .down: action(.down)
      case .left: action(.left)
      case .right: action(.right)
      }
    }
  }

  /// Registers a portable Escape/cancel command handler backed by runtime
  /// keyboard dispatch (`onExitCommand`).
  public func onEscapeCommand(
    perform action: @escaping () -> Void
  ) -> some View {
    onExitCommand(perform: action)
  }
}
