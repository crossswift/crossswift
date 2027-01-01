import SwiftArkUI

// BEGIN DAZZUI GALLERY ASSETS (arkui-themes) — DO NOT EDIT
/// Curated HarmonyOS Design color scheme presets with paired Light and Dark
/// `WithTheme` (`CustomColors`) palettes.
public enum ArkUIThemePreset: Int, CaseIterable, Equatable {
  case harmonyBlue = 0
  case jadeTeal = 1
  case amberCoral = 2
  case neutralSlate = 3

  public var displayName: String {
    switch self {
    case .harmonyBlue: return "Harmony Blue"
    case .jadeTeal: return "Jade Teal"
    case .amberCoral: return "Amber Coral"
    case .neutralSlate: return "Neutral Slate"
    }
  }

  public var subtitle: String {
    switch self {
    case .harmonyBlue: return "Signature HarmonyOS electric azure"
    case .jadeTeal: return "Calm mineral emerald & crisp cyan"
    case .amberCoral: return "Warm terracotta accent with soft sand"
    case .neutralSlate: return "High-contrast monochrome studio"
    }
  }

  public func palette(darkMode: Bool) -> ArkUIPalette {
    switch (self, darkMode) {
    // MARK: - Harmony Blue
    case (.harmonyBlue, false):
      return ArkUIPalette(
        darkMode: false,
        brand: 0xFF0A59F7,
        brandSoft: 0xFFE8F0FF,
        warning: 0xFFED6F21,
        alert: 0xFFE84026,
        confirm: 0xFF2E9E5B,
        fontPrimary: 0xFF182431,
        fontSecondary: 0xFF5A6572,
        fontTertiary: 0xFF86909C,
        fontEmphasize: 0xFF0A59F7,
        fontOnPrimary: 0xFFFFFFFF,
        iconPrimary: 0xFF182431,
        iconSecondary: 0xFF5A6572,
        iconEmphasize: 0xFF0A59F7,
        iconOnPrimary: 0xFFFFFFFF,
        backgroundPrimary: 0xFFF2F4F8,
        backgroundSecondary: 0xFFE7ECF3,
        backgroundTertiary: 0xFFDCE3EE,
        compBackgroundPrimary: 0xFFFFFFFF,
        compBackgroundSecondary: 0xFFE5EAF2,
        compBackgroundTertiary: 0xFFD6DEE9,
        compDivider: 0x24182431
      )
    case (.harmonyBlue, true):
      return ArkUIPalette(
        darkMode: true,
        brand: 0xFF4C8DFF,
        brandSoft: 0xFF182A4A,
        warning: 0xFFFF9640,
        alert: 0xFFFF614A,
        confirm: 0xFF4CD180,
        fontPrimary: 0xFFF2F5FA,
        fontSecondary: 0xFFAAB4C4,
        fontTertiary: 0xFF7C8698,
        fontEmphasize: 0xFF69A1FF,
        fontOnPrimary: 0xFFFFFFFF,
        iconPrimary: 0xFFF2F5FA,
        iconSecondary: 0xFFAAB4C4,
        iconEmphasize: 0xFF69A1FF,
        iconOnPrimary: 0xFFFFFFFF,
        backgroundPrimary: 0xFF0B0E14,
        backgroundSecondary: 0xFF141923,
        backgroundTertiary: 0xFF1C2330,
        compBackgroundPrimary: 0xFF1A202B,
        compBackgroundSecondary: 0xFF12161F,
        compBackgroundTertiary: 0xFF283140,
        compDivider: 0x38FFFFFF
      )

    // MARK: - Jade Teal
    case (.jadeTeal, false):
      return ArkUIPalette(
        darkMode: false,
        brand: 0xFF008677,
        brandSoft: 0xFFE2F5F2,
        warning: 0xFFE67A19,
        alert: 0xFFE04532,
        confirm: 0xFF1E9E63,
        fontPrimary: 0xFF152624,
        fontSecondary: 0xFF526663,
        fontTertiary: 0xFF7D918E,
        fontEmphasize: 0xFF008677,
        fontOnPrimary: 0xFFFFFFFF,
        iconPrimary: 0xFF152624,
        iconSecondary: 0xFF526663,
        iconEmphasize: 0xFF008677,
        iconOnPrimary: 0xFFFFFFFF,
        backgroundPrimary: 0xFFF1F6F5,
        backgroundSecondary: 0xFFE4EEEC,
        backgroundTertiary: 0xFFD6E5E2,
        compBackgroundPrimary: 0xFFFFFFFF,
        compBackgroundSecondary: 0xFFE2ECEA,
        compBackgroundTertiary: 0xFFD2E1DE,
        compDivider: 0x24152624
      )
    case (.jadeTeal, true):
      return ArkUIPalette(
        darkMode: true,
        brand: 0xFF26C9B6,
        brandSoft: 0xFF133330,
        warning: 0xFFFF9B47,
        alert: 0xFFFF6652,
        confirm: 0xFF47D68A,
        fontPrimary: 0xFFF0F7F6,
        fontSecondary: 0xFFA2B8B5,
        fontTertiary: 0xFF738B88,
        fontEmphasize: 0xFF42DEC9,
        fontOnPrimary: 0xFF06201D,
        iconPrimary: 0xFFF0F7F6,
        iconSecondary: 0xFFA2B8B5,
        iconEmphasize: 0xFF42DEC9,
        iconOnPrimary: 0xFF06201D,
        backgroundPrimary: 0xFF0A1110,
        backgroundSecondary: 0xFF121D1C,
        backgroundTertiary: 0xFF1A2827,
        compBackgroundPrimary: 0xFF182524,
        compBackgroundSecondary: 0xFF101918,
        compBackgroundTertiary: 0xFF243634,
        compDivider: 0x38FFFFFF
      )

    // MARK: - Amber Coral
    case (.amberCoral, false):
      return ArkUIPalette(
        darkMode: false,
        brand: 0xFFD6531A,
        brandSoft: 0xFFFDECE4,
        warning: 0xFFE68A19,
        alert: 0xFFD9362B,
        confirm: 0xFF2B965C,
        fontPrimary: 0xFF291D18,
        fontSecondary: 0xFF6B5952,
        fontTertiary: 0xFF96837B,
        fontEmphasize: 0xFFD6531A,
        fontOnPrimary: 0xFFFFFFFF,
        iconPrimary: 0xFF291D18,
        iconSecondary: 0xFF6B5952,
        iconEmphasize: 0xFFD6531A,
        iconOnPrimary: 0xFFFFFFFF,
        backgroundPrimary: 0xFFF8F4F1,
        backgroundSecondary: 0xFFEFE8E3,
        backgroundTertiary: 0xFFE5DCD5,
        compBackgroundPrimary: 0xFFFFFFFF,
        compBackgroundSecondary: 0xFFEDE5DF,
        compBackgroundTertiary: 0xFFE0D5CD,
        compDivider: 0x24291D18
      )
    case (.amberCoral, true):
      return ArkUIPalette(
        darkMode: true,
        brand: 0xFFFF824C,
        brandSoft: 0xFF3D2216,
        warning: 0xFFFFB047,
        alert: 0xFFFF6154,
        confirm: 0xFF4CD180,
        fontPrimary: 0xFFFAF4F0,
        fontSecondary: 0xFFC2B2AA,
        fontTertiary: 0xFF8F7F77,
        fontEmphasize: 0xFFFF986B,
        fontOnPrimary: 0xFF240F05,
        iconPrimary: 0xFFFAF4F0,
        iconSecondary: 0xFFC2B2AA,
        iconEmphasize: 0xFFFF986B,
        iconOnPrimary: 0xFF240F05,
        backgroundPrimary: 0xFF120D0B,
        backgroundSecondary: 0xFF1D1613,
        backgroundTertiary: 0xFF29201C,
        compBackgroundPrimary: 0xFF241C18,
        compBackgroundSecondary: 0xFF17110F,
        compBackgroundTertiary: 0xFF352A24,
        compDivider: 0x38FFFFFF
      )

    // MARK: - Neutral Slate
    case (.neutralSlate, false):
      return ArkUIPalette(
        darkMode: false,
        brand: 0xFF334155,
        brandSoft: 0xFFE7ECF2,
        warning: 0xFFD97706,
        alert: 0xFFDC2626,
        confirm: 0xFF16A34A,
        fontPrimary: 0xFF111827,
        fontSecondary: 0xFF525C6B,
        fontTertiary: 0xFF828C9B,
        fontEmphasize: 0xFF334155,
        fontOnPrimary: 0xFFFFFFFF,
        iconPrimary: 0xFF111827,
        iconSecondary: 0xFF525C6B,
        iconEmphasize: 0xFF334155,
        iconOnPrimary: 0xFFFFFFFF,
        backgroundPrimary: 0xFFF3F4F6,
        backgroundSecondary: 0xFFE8EAEE,
        backgroundTertiary: 0xFFDCDFE5,
        compBackgroundPrimary: 0xFFFFFFFF,
        compBackgroundSecondary: 0xFFE6E8ED,
        compBackgroundTertiary: 0xFFD7DBE2,
        compDivider: 0x24111827
      )
    case (.neutralSlate, true):
      return ArkUIPalette(
        darkMode: true,
        brand: 0xFF94A8C4,
        brandSoft: 0xFF222A36,
        warning: 0xFFF59E0B,
        alert: 0xFFF87171,
        confirm: 0xFF4ADE80,
        fontPrimary: 0xFFF3F4F6,
        fontSecondary: 0xFFAEB5C0,
        fontTertiary: 0xFF7E8694,
        fontEmphasize: 0xFFB0C2DB,
        fontOnPrimary: 0xFF0E131B,
        iconPrimary: 0xFFF3F4F6,
        iconSecondary: 0xFFAEB5C0,
        iconEmphasize: 0xFFB0C2DB,
        iconOnPrimary: 0xFF0E131B,
        backgroundPrimary: 0xFF0C0E12,
        backgroundSecondary: 0xFF15181F,
        backgroundTertiary: 0xFF20242D,
        compBackgroundPrimary: 0xFF1C2028,
        compBackgroundSecondary: 0xFF13161C,
        compBackgroundTertiary: 0xFF2B303B,
        compDivider: 0x38FFFFFF
      )
    }
  }
}

/// Complete HarmonyOS `CustomColors` token set passed into `Theme` (`WithTheme`).
public struct ArkUIPalette {
  public let darkMode: Bool
  public let brand: UInt32
  public let brandSoft: UInt32
  public let warning: UInt32
  public let alert: UInt32
  public let confirm: UInt32
  public let fontPrimary: UInt32
  public let fontSecondary: UInt32
  public let fontTertiary: UInt32
  public let fontEmphasize: UInt32
  public let fontOnPrimary: UInt32
  public let iconPrimary: UInt32
  public let iconSecondary: UInt32
  public let iconEmphasize: UInt32
  public let iconOnPrimary: UInt32
  public let backgroundPrimary: UInt32
  public let backgroundSecondary: UInt32
  public let backgroundTertiary: UInt32
  public let compBackgroundPrimary: UInt32
  public let compBackgroundSecondary: UInt32
  public let compBackgroundTertiary: UInt32
  public let compDivider: UInt32

  public var alertSoft: UInt32 {
    darkMode ? 0xFF3A1A18 : 0xFFFEECEB
  }

  public var confirmSoft: UInt32 {
    darkMode ? 0xFF133322 : 0xFFE6F7EE
  }

  public var warningSoft: UInt32 {
    darkMode ? 0xFF382410 : 0xFFFFF3E6
  }

  public var onConfirm: UInt32 {
    darkMode ? 0xFF062010 : 0xFFFFFFFF
  }

  public var onWarning: UInt32 {
    darkMode ? 0xFF261204 : 0xFFFFFFFF
  }

  public var onAlert: UInt32 {
    darkMode ? 0xFF290805 : 0xFFFFFFFF
  }
}
// END DAZZUI GALLERY ASSETS (arkui-themes)

extension ArkUIPalette {
  public func makeTheme(@ArkUIBuilder content: @escaping () -> any ArkUIElement) -> Theme {
    Theme(
      darkMode: darkMode,
      brand: brand,
      warning: warning,
      alert: alert,
      confirm: confirm,
      fontPrimary: fontPrimary,
      fontSecondary: fontSecondary,
      fontTertiary: fontTertiary,
      fontEmphasize: fontEmphasize,
      fontOnPrimary: fontOnPrimary,
      iconPrimary: iconPrimary,
      iconSecondary: iconSecondary,
      iconEmphasize: iconEmphasize,
      iconOnPrimary: iconOnPrimary,
      backgroundPrimary: backgroundPrimary,
      backgroundSecondary: backgroundSecondary,
      backgroundTertiary: backgroundTertiary,
      compBackgroundPrimary: compBackgroundPrimary,
      compBackgroundSecondary: compBackgroundSecondary,
      compBackgroundTertiary: compBackgroundTertiary,
      compDivider: compDivider,
      content: content
    )
  }

  /// Pure-Swift uppercase `#RRGGBB` / `#AARRGGBB` formatter (zero Foundation).
  public static func hexString(_ argb: UInt32) -> String {
    let digits: [Character] = [
      "0", "1", "2", "3", "4", "5", "6", "7",
      "8", "9", "A", "B", "C", "D", "E", "F",
    ]
    let alpha = (argb >> 24) & 0xFF
    var out = "#"
    if alpha != 0xFF {
      out.append(digits[Int((alpha >> 4) & 0xF)])
      out.append(digits[Int(alpha & 0xF)])
    }
    for shift in [20, 16, 12, 8, 4, 0] {
      out.append(digits[Int((argb >> UInt32(shift)) & 0xF)])
    }
    return out
  }
}
