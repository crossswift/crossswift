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
}
