// Appearance-driven macOS 27 desktop NavigationSplitView surface colors.
//
// Surface tokens use explicit sRGB channel values verified against
// sRGB-converted macOS 27 captures rather than device-space ICC profiles,
// preserving iOS 27, unconfigured defaults, light mode surfaces, and explicit
// application colors.

extension EnvironmentValues {
  /// True when explicit `.macOS27` desktop appearance is active on this
  /// environment, keeping `.iOS27` and unconfigured platform defaults intact.
  var usesConfiguredMacOS27SplitView: Bool {
    drawsDesktopControls && crossSwiftUIAppearance == .macOS27
  }
}

enum DesktopSplitViewPalette {
  private static func sRGBDynamic(
    light: (r: Double, g: Double, b: Double, a: Double),
    dark: (r: Double, g: Double, b: Double, a: Double)
  ) -> Color {
    Color { scheme in
      scheme == .dark ? dark : light
    }
  }

  private static func sRGBChannel(_ byte: UInt8) -> Double {
    Double(byte) / 255.0
  }

  private static func sRGBTuple(
    hex: UInt32,
    alpha: Double = 1.0
  ) -> (r: Double, g: Double, b: Double, a: Double) {
    (
      r: sRGBChannel(UInt8((hex >> 16) & 0xFF)),
      g: sRGBChannel(UInt8((hex >> 8) & 0xFF)),
      b: sRGBChannel(UInt8(hex & 0xFF)),
      a: alpha
    )
  }

  /// macOS 27 desktop split detail pane surface:
  /// - Light: `#FFFFFF` (unchanged).
  /// - Dark: `#242123` (36, 33, 35 in sRGB).
  static let detailBackground = sRGBDynamic(
    light: sRGBTuple(hex: 0xFFFFFF),
    dark: sRGBTuple(hex: 0x242123)
  )

  /// macOS 27 desktop split sidebar surface when the window is active:
  /// - Light: existing `(0.933, 0.925, 0.933)` (`#EEECEE`).
  /// - Dark: `#2A262A` (42, 38, 42 in sRGB).
  static let activeSidebarBackground = sRGBDynamic(
    light: (r: 0.933, g: 0.925, b: 0.933, a: 1.0),
    dark: sRGBTuple(hex: 0x2A262A)
  )

  /// macOS 27 desktop split sidebar surface when the window is inactive:
  /// - Light: existing `(0.953, 0.949, 0.953)` (`#F3F2F3`).
  /// - Dark: `#2A262A` (42, 38, 42 in sRGB).
  static let inactiveSidebarBackground = sRGBDynamic(
    light: (r: 0.953, g: 0.949, b: 0.953, a: 1.0),
    dark: sRGBTuple(hex: 0x2A262A)
  )

  /// Non-desktop (iOS 27 and unconfigured) split detail surface, preserved unchanged.
  static let fallbackDetailBackground = sRGBDynamic(
    light: (r: 0.965, g: 0.965, b: 0.973, a: 1.0),
    dark: (r: 0.105, g: 0.105, b: 0.12, a: 1.0)
  )

  /// Non-desktop (iOS 27 and unconfigured) split sidebar surface, preserved unchanged.
  static let fallbackSidebarBackground = sRGBDynamic(
    light: (r: 0.945, g: 0.945, b: 0.96, a: 1.0),
    dark: (r: 0.13, g: 0.13, b: 0.145, a: 1.0)
  )

  static func detailBackground(forDesktop: Bool) -> Color {
    forDesktop ? detailBackground : fallbackDetailBackground
  }

  static func sidebarBackground(forDesktop: Bool, isWindowActive: Bool) -> Color {
    guard forDesktop else { return fallbackSidebarBackground }
    return isWindowActive ? activeSidebarBackground : inactiveSidebarBackground
  }
}
