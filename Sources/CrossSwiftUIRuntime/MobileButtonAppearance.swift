/// Capsule sizes for generic mobile chrome. DesktopButtonMetrics owns macOS
/// measurements, and IOS27ButtonMetrics owns explicitly configured iOS 27 chrome.
struct MobileButtonMetrics {
  let horizontal: CGFloat
  let vertical: CGFloat
  let height: CGFloat
  let font: Font
  var radius: CGFloat { height / 2 }

  init(_ size: ControlSize) {
    switch size {
    case .mini: (horizontal, vertical, height, font) = (8, 2, 20, .caption2)
    case .small: (horizontal, vertical, height, font) = (10, 3, 24, .caption)
    case .regular: (horizontal, vertical, height, font) = (14, 6, 34, .body)
    case .large: (horizontal, vertical, height, font) = (18, 10, 44, .body)
    case .extraLarge: (horizontal, vertical, height, font) = (22, 12, 52, .title3)
    }
  }
}

/// Capsule button metrics for explicitly configured iOS 27 mobile chrome,
/// calibrated against native iOS 27 simulator measurements.
struct IOS27ButtonMetrics {
  let horizontal: CGFloat
  let vertical: CGFloat
  let height: CGFloat
  let font: Font
  var radius: CGFloat { height / 2 }

  init(_ size: ControlSize) {
    switch size {
    case .mini, .small:
      (horizontal, vertical, height, font) = (10, 4, 28, .system(size: 15))
    case .regular:
      (horizontal, vertical, height, font) = (12, 7, 34, .system(size: 17))
    case .large:
      (horizontal, vertical, height, font) = (20, 15, 50, .system(size: 17))
    case .extraLarge:
      (horizontal, vertical, height, font) = (24, 17, 56, .system(size: 17))
    }
  }
}

/// Dynamic iOS 27 button palette shared across mobile hosts and appearance overrides.
enum MobileButtonPalette {
  private static func dynamicHex(
    light: UInt32,
    dark: UInt32,
    lightOpacity: Double,
    darkOpacity: Double
  ) -> Color {
    Color { scheme in
      let isDark = scheme == .dark
      let hex = isDark ? dark : light
      let r = Double((hex >> 16) & 0xFF) / 255.0
      let g = Double((hex >> 8) & 0xFF) / 255.0
      let b = Double(hex & 0xFF) / 255.0
      let a = isDark ? darkOpacity : lightOpacity
      return (r: r, g: g, b: b, a: a)
    }
  }

  private static func dynamicHex(light: UInt32, dark: UInt32, opacity: Double = 1.0) -> Color {
    dynamicHex(light: light, dark: dark, lightOpacity: opacity, darkOpacity: opacity)
  }

  static let blue = dynamicHex(light: 0x0088FF, dark: 0x0091FF)
  static let destructive = dynamicHex(light: 0xFF383C, dark: 0xFF4245)
  static let green = dynamicHex(light: 0x34C759, dark: 0x30D158)
  static let orange = dynamicHex(light: 0xFF8D28, dark: 0xFF9230)
  static let yellow = dynamicHex(light: 0xFFCC00, dark: 0xFFD600)
  static let purple = dynamicHex(light: 0xCB30E0, dark: 0xDB34F2)
  static let pink = dynamicHex(light: 0xFF2D55, dark: 0xFF375F)
  static let cyan = dynamicHex(light: 0x00C0E8, dark: 0x3CD3FE)
  static let mint = dynamicHex(light: 0x00C8B3, dark: 0x00DAC3)
  static let teal = dynamicHex(light: 0x00C3D0, dark: 0x00D2E0)
  static let indigo = dynamicHex(light: 0x6155F5, dark: 0x6D7CFF)
  static let brown = dynamicHex(light: 0xAC7F5E, dark: 0xB78A66)
  static let gray = dynamicHex(light: 0x8E8E93, dark: 0x98989D)

  /// Neutral secondary system fill (`#E9E9EB` over white, `#262629` over black).
  static let borderedFillResting = dynamicHex(
    light: 0x787880,
    dark: 0x787880,
    lightOpacity: 0.16,
    darkOpacity: 0.32
  )

  static let borderedFillPressed = dynamicHex(
    light: 0x787880,
    dark: 0x787880,
    lightOpacity: 0.24,
    darkOpacity: 0.44
  )

  /// Disabled ink over canvas (`#C5C5C7` over white, `#464649` over black).
  static let borderlessDisabledForeground = dynamicHex(
    light: 0x3C3C43,
    dark: 0xEBEBF5,
    opacity: 0.30
  )

  /// Disabled ink over capsule fill (`#C2C2C5` light, `#525257` dark).
  static let filledDisabledForeground = dynamicHex(
    light: 0x3C3C43,
    dark: 0xEBEBF5,
    opacity: 0.225
  )

  static func borderedFill(enabled: Bool, pressed: Bool) -> Color {
    enabled && pressed ? borderedFillPressed : borderedFillResting
  }

  static func borderedFill(
    enabled: Bool,
    pressed: Bool,
    role: ButtonRole? = nil,
    explicitTint: Color?
  ) -> Color {
    guard enabled, let explicitTint else {
      return borderedFill(enabled: enabled, pressed: pressed)
    }
    return tintedBorderedFill(accent: accent(role: role, tint: explicitTint), pressed: pressed)
  }

  private static func tintedBorderedFill(accent: Color, pressed: Bool) -> Color {
    let darkResting = accent == destructive ? 0.20 : 0.25
    return Color { scheme in
      let base = accent.resolved(in: scheme)
      let resting = scheme == .dark ? darkResting : 0.18
      let alpha = resting + (pressed ? (scheme == .dark ? 0.12 : 0.10) : 0.0)
      return (r: base.red, g: base.green, b: base.blue, a: base.opacity * alpha)
    }
  }

  /// Maps semantic system colors to their iOS 27 swatches while preserving
  /// explicit RGB or custom dynamic colors unchanged.
  static func tint(_ color: Color) -> Color {
    switch color {
    case .blue, .accentColor: return blue
    case .red: return destructive
    case .green: return green
    case .orange: return orange
    case .yellow: return yellow
    case .purple: return purple
    case .pink: return pink
    case .cyan: return cyan
    case .mint: return mint
    case .teal: return teal
    case .indigo: return indigo
    case .brown: return brown
    case .gray: return gray
    default: return color
    }
  }

  static func accent(role: ButtonRole?, tint: Color) -> Color {
    role == .destructive ? destructive : Self.tint(tint)
  }

  static func nativeButtonForeground(role: ButtonRole?, in environment: EnvironmentValues) -> Color {
    if !environment.isEnabled {
      return borderlessDisabledForeground
    }
    return accent(role: role, tint: environment.tint)
  }
}
