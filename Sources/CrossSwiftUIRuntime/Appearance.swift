/// Configurable SwiftUI visual appearance target decoupled from the host OS.
///
/// Hosts configure their platform default (`.macOS27` on Windows/Linux desktop
/// and Harmony desktop; `.iOS27` on Harmony phone) and honor the
/// `CROSS_SWIFTUI_APPEARANCE` process environment variable without mutable
/// global settings or OS branches inside shared SwiftUI views.
public enum CrossSwiftUIAppearance: String, CaseIterable, Equatable, Hashable, Sendable {
  case macOS27 = "macOS27"
  case iOS27 = "iOS27"

  /// Process environment variable that overrides a host's default appearance.
  public static let environmentVariable = "CROSS_SWIFTUI_APPEARANCE"

  /// Whether this appearance target selects macOS 27 desktop control metrics and chrome.
  public var drawsDesktopControls: Bool {
    switch self {
    case .macOS27: return true
    case .iOS27: return false
    }
  }

  /// Parses an explicit appearance name (`"macOS27"` or `"iOS27"`), ignoring
  /// surrounding whitespace and letter case. Returns `nil` when empty or unknown.
  public static func parse(_ rawValue: String?) -> CrossSwiftUIAppearance? {
    guard let rawValue else { return nil }
    var slice = rawValue[...]
    while let first = slice.first, first.isWhitespace {
      slice = slice.dropFirst()
    }
    while let last = slice.last, last.isWhitespace {
      slice = slice.dropLast()
    }
    switch slice.lowercased() {
    case "macos27": return .macOS27
    case "ios27": return .iOS27
    default: return nil
    }
  }

  /// Resolves the appearance target from `environment[environmentVariable]`,
  /// falling back to `defaultAppearance` when unset or invalid.
  public static func resolve(
    default defaultAppearance: CrossSwiftUIAppearance,
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> CrossSwiftUIAppearance {
    parse(environment[environmentVariable]) ?? defaultAppearance
  }
}

extension View {
  /// Explicitly selects the SwiftUI appearance target for this view subtree.
  nonisolated public func crossSwiftUIAppearance(_ appearance: CrossSwiftUIAppearance) -> some View {
    environment(\.crossSwiftUIAppearance, appearance)
  }
}
