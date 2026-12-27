/// A snapshot of the host's appearance and Android 12+ dynamic Material colours.
/// Read `current` while building a Compose view. Capture the value if it is
/// needed by a callback outside the render pass.
public struct ComposeSystemTheme: Equatable, Sendable {
  @TaskLocal public static var current: ComposeSystemTheme?

  public enum Role: String, CaseIterable, Sendable {
    case primary, onPrimary, primaryContainer, onPrimaryContainer
    case secondary, onSecondary, secondaryContainer, onSecondaryContainer
    case tertiary, onTertiary, tertiaryContainer, onTertiaryContainer
    case error, onError, errorContainer, onErrorContainer
    case surface, onSurface, onSurfaceVariant, surfaceContainerLowest
    case surfaceContainerLow, surfaceContainer, surfaceContainerHigh, surfaceContainerHighest
    case surfaceVariant, outline, outlineVariant
  }

  public struct Colors: Equatable, Sendable {
    private let values: [Role: UInt32]

    // The bridge sends named ARGB values so reordering roles cannot swap colours.
    fileprivate init?(_ encoded: String) {
      var values: [Role: UInt32] = [:]
      for entry in encoded.split(separator: ",") {
        let pair = entry.split(separator: "=", omittingEmptySubsequences: false)
        guard pair.count == 2, pair[1].count == 8, let role = Role(rawValue: String(pair[0])),
              let color = UInt32(pair[1], radix: 16), values[role] == nil else { return nil }
        values[role] = color
      }
      guard values.count == Role.allCases.count else { return nil }
      self.values = values
    }

    public subscript(_ role: Role) -> UInt32 { values[role]! }
  }

  public let isDark: Bool
  public let light: Colors?
  public let dark: Colors?

  package init(isDark: Bool, light: String, dark: String) {
    self.isDark = isDark
    if let light = Colors(light), let dark = Colors(dark) {
      self.light = light
      self.dark = dark
    } else {
      self.light = nil
      self.dark = nil
    }
  }
}
