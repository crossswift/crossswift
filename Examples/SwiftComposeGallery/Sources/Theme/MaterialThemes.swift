import SwiftCompose

// BEGIN DAZZUI GALLERY ASSETS (material-themes) — DO NOT EDIT
/// Curated Material 3 color scheme presets, each with full 29-role Light & Dark
/// tonal palettes applied live via `Theme`.
public enum MaterialThemePreset: Int, CaseIterable, Equatable, Sendable {
  case indigo = 0
  case sage = 1
  case terracotta = 2
  case slate = 3

  public var title: String {
    switch self {
    case .indigo: return "Indigo"
    case .sage: return "Sage"
    case .terracotta: return "Terracotta"
    case .slate: return "Slate"
    }
  }

  public var subtitle: String {
    switch self {
    case .indigo: return "Expressive indigo & cool tonal surfaces"
    case .sage: return "Botanical emerald & mineral neutrals"
    case .terracotta: return "Warm clay sienna & sunlit parchment"
    case .slate: return "Editorial blue-slate & neutral ink"
    }
  }

  public func palette(dark: Bool) -> MaterialColorPalette {
    switch (self, dark) {
    case (.indigo, false):
      return MaterialColorPalette(
        darkTheme: false,
        primary: 0xFF4355B9,
        onPrimary: 0xFFFFFFFF,
        primaryContainer: 0xFFDEE0FF,
        onPrimaryContainer: 0xFF00105C,
        secondary: 0xFF5B5D72,
        onSecondary: 0xFFFFFFFF,
        secondaryContainer: 0xFFE0E1F9,
        onSecondaryContainer: 0xFF181A2C,
        tertiary: 0xFF77536D,
        onTertiary: 0xFFFFFFFF,
        tertiaryContainer: 0xFFFFD7F1,
        onTertiaryContainer: 0xFF2D1228,
        error: 0xFFBA1A1A,
        onError: 0xFFFFFFFF,
        errorContainer: 0xFFFFDAD6,
        onErrorContainer: 0xFF410002,
        background: 0xFFFBF8FF,
        onBackground: 0xFF1B1B21,
        surface: 0xFFFBF8FF,
        onSurface: 0xFF1B1B21,
        surfaceVariant: 0xFFE3E1EC,
        onSurfaceVariant: 0xFF46464F,
        surfaceContainerLowest: 0xFFFFFFFF,
        surfaceContainerLow: 0xFFF4F2FA,
        surfaceContainer: 0xFFEEECF4,
        surfaceContainerHigh: 0xFFE8E6EE,
        surfaceContainerHighest: 0xFFE3E1E9,
        outline: 0xFF767680,
        outlineVariant: 0xFFC7C5D0,
        inverseSurface: 0xFF303036,
        inverseOnSurface: 0xFFF2EFF7,
        inversePrimary: 0xFFBAC3FF
      )
    case (.indigo, true):
      return MaterialColorPalette(
        darkTheme: true,
        primary: 0xFFBAC3FF,
        onPrimary: 0xFF0A218A,
        primaryContainer: 0xFF293CA0,
        onPrimaryContainer: 0xFFDEE0FF,
        secondary: 0xFFC4C5DD,
        onSecondary: 0xFF2D2F42,
        secondaryContainer: 0xFF434659,
        onSecondaryContainer: 0xFFE0E1F9,
        tertiary: 0xFFE6B9D7,
        onTertiary: 0xFF45263D,
        tertiaryContainer: 0xFF5D3C55,
        onTertiaryContainer: 0xFFFFD7F1,
        error: 0xFFFFB4AB,
        onError: 0xFF690005,
        errorContainer: 0xFF93000A,
        onErrorContainer: 0xFFFFDAD6,
        background: 0xFF121318,
        onBackground: 0xFFE3E1E9,
        surface: 0xFF121318,
        onSurface: 0xFFE3E1E9,
        surfaceVariant: 0xFF46464F,
        onSurfaceVariant: 0xFFC7C5D0,
        surfaceContainerLowest: 0xFF0D0E13,
        surfaceContainerLow: 0xFF1B1B21,
        surfaceContainer: 0xFF1F1F25,
        surfaceContainerHigh: 0xFF29292F,
        surfaceContainerHighest: 0xFF34343A,
        outline: 0xFF90909A,
        outlineVariant: 0xFF46464F,
        inverseSurface: 0xFFE3E1E9,
        inverseOnSurface: 0xFF303036,
        inversePrimary: 0xFF4355B9
      )
    case (.sage, false):
      return MaterialColorPalette(
        darkTheme: false,
        primary: 0xFF356847,
        onPrimary: 0xFFFFFFFF,
        primaryContainer: 0xFFB7F0C5,
        onPrimaryContainer: 0xFF00210E,
        secondary: 0xFF506354,
        onSecondary: 0xFFFFFFFF,
        secondaryContainer: 0xFFD3E8D5,
        onSecondaryContainer: 0xFF0E1F13,
        tertiary: 0xFF3B6471,
        onTertiary: 0xFFFFFFFF,
        tertiaryContainer: 0xFFBEEAF8,
        onTertiaryContainer: 0xFF001F27,
        error: 0xFFBA1A1A,
        onError: 0xFFFFFFFF,
        errorContainer: 0xFFFFDAD6,
        onErrorContainer: 0xFF410002,
        background: 0xFFF7FBF4,
        onBackground: 0xFF181D19,
        surface: 0xFFF7FBF4,
        onSurface: 0xFF181D19,
        surfaceVariant: 0xFFDCE5DB,
        onSurfaceVariant: 0xFF414942,
        surfaceContainerLowest: 0xFFFFFFFF,
        surfaceContainerLow: 0xFFF1F5EE,
        surfaceContainer: 0xFFEBEFE8,
        surfaceContainerHigh: 0xFFE5EAE3,
        surfaceContainerHighest: 0xFFE0E4DD,
        outline: 0xFF717971,
        outlineVariant: 0xFFC0C9BF,
        inverseSurface: 0xFF2D322D,
        inverseOnSurface: 0xFFEEF2EB,
        inversePrimary: 0xFF9CD4AA
      )
    case (.sage, true):
      return MaterialColorPalette(
        darkTheme: true,
        primary: 0xFF9CD4AA,
        onPrimary: 0xFF00391C,
        primaryContainer: 0xFF1B5030,
        onPrimaryContainer: 0xFFB7F0C5,
        secondary: 0xFFB7CCB9,
        onSecondary: 0xFF233427,
        secondaryContainer: 0xFF394B3D,
        onSecondaryContainer: 0xFFD3E8D5,
        tertiary: 0xFFA2CDDC,
        onTertiary: 0xFF033642,
        tertiaryContainer: 0xFF224C59,
        onTertiaryContainer: 0xFFBEEAF8,
        error: 0xFFFFB4AB,
        onError: 0xFF690005,
        errorContainer: 0xFF93000A,
        onErrorContainer: 0xFFFFDAD6,
        background: 0xFF101511,
        onBackground: 0xFFE0E4DD,
        surface: 0xFF101511,
        onSurface: 0xFFE0E4DD,
        surfaceVariant: 0xFF414942,
        onSurfaceVariant: 0xFFC0C9BF,
        surfaceContainerLowest: 0xFF0B0F0C,
        surfaceContainerLow: 0xFF181D19,
        surfaceContainer: 0xFF1C211D,
        surfaceContainerHigh: 0xFF262B27,
        surfaceContainerHighest: 0xFF313632,
        outline: 0xFF8B938A,
        outlineVariant: 0xFF414942,
        inverseSurface: 0xFFE0E4DD,
        inverseOnSurface: 0xFF2D322D,
        inversePrimary: 0xFF356847
      )
    case (.terracotta, false):
      return MaterialColorPalette(
        darkTheme: false,
        primary: 0xFF9A4523,
        onPrimary: 0xFFFFFFFF,
        primaryContainer: 0xFFFFDBD0,
        onPrimaryContainer: 0xFF3A0B00,
        secondary: 0xFF77574B,
        onSecondary: 0xFFFFFFFF,
        secondaryContainer: 0xFFFFDBD0,
        onSecondaryContainer: 0xFF2C150D,
        tertiary: 0xFF6A5E2F,
        onTertiary: 0xFFFFFFFF,
        tertiaryContainer: 0xFFF3E2A7,
        onTertiaryContainer: 0xFF221B00,
        error: 0xFFBA1A1A,
        onError: 0xFFFFFFFF,
        errorContainer: 0xFFFFDAD6,
        onErrorContainer: 0xFF410002,
        background: 0xFFFFF8F6,
        onBackground: 0xFF231916,
        surface: 0xFFFFF8F6,
        onSurface: 0xFF231916,
        surfaceVariant: 0xFFF5DDD6,
        onSurfaceVariant: 0xFF53433E,
        surfaceContainerLowest: 0xFFFFFFFF,
        surfaceContainerLow: 0xFFFFF1EC,
        surfaceContainer: 0xFFFCEAE4,
        surfaceContainerHigh: 0xFFF6E4DE,
        surfaceContainerHighest: 0xFFF0DFD9,
        outline: 0xFF85736D,
        outlineVariant: 0xFFD8C2BA,
        inverseSurface: 0xFF392E2B,
        inverseOnSurface: 0xFFFFEDE7,
        inversePrimary: 0xFFFFB59D
      )
    case (.terracotta, true):
      return MaterialColorPalette(
        darkTheme: true,
        primary: 0xFFFFB59D,
        onPrimary: 0xFF5C1900,
        primaryContainer: 0xFF7B2F0E,
        onPrimaryContainer: 0xFFFFDBD0,
        secondary: 0xFFE7BDB0,
        onSecondary: 0xFF442A20,
        secondaryContainer: 0xFF5D4036,
        onSecondaryContainer: 0xFFFFDBD0,
        tertiary: 0xFFD6C68E,
        onTertiary: 0xFF393005,
        tertiaryContainer: 0xFF51461A,
        onTertiaryContainer: 0xFFF3E2A7,
        error: 0xFFFFB4AB,
        onError: 0xFF690005,
        errorContainer: 0xFF93000A,
        onErrorContainer: 0xFFFFDAD6,
        background: 0xFF1A110F,
        onBackground: 0xFFF0DFD9,
        surface: 0xFF1A110F,
        onSurface: 0xFFF0DFD9,
        surfaceVariant: 0xFF53433E,
        onSurfaceVariant: 0xFFD8C2BA,
        surfaceContainerLowest: 0xFF140C0A,
        surfaceContainerLow: 0xFF231916,
        surfaceContainer: 0xFF271D1A,
        surfaceContainerHigh: 0xFF322824,
        surfaceContainerHighest: 0xFF3D322F,
        outline: 0xFFA08D86,
        outlineVariant: 0xFF53433E,
        inverseSurface: 0xFFF0DFD9,
        inverseOnSurface: 0xFF392E2B,
        inversePrimary: 0xFF9A4523
      )
    case (.slate, false):
      return MaterialColorPalette(
        darkTheme: false,
        primary: 0xFF3B6073,
        onPrimary: 0xFFFFFFFF,
        primaryContainer: 0xFFBEE9FF,
        onPrimaryContainer: 0xFF001F2A,
        secondary: 0xFF4E616B,
        onSecondary: 0xFFFFFFFF,
        secondaryContainer: 0xFFD1E6F1,
        onSecondaryContainer: 0xFF091E26,
        tertiary: 0xFF5E5A7D,
        onTertiary: 0xFFFFFFFF,
        tertiaryContainer: 0xFFE4DFFF,
        onTertiaryContainer: 0xFF1B1736,
        error: 0xFFBA1A1A,
        onError: 0xFFFFFFFF,
        errorContainer: 0xFFFFDAD6,
        onErrorContainer: 0xFF410002,
        background: 0xFFF7FAFC,
        onBackground: 0xFF181C1E,
        surface: 0xFFF7FAFC,
        onSurface: 0xFF181C1E,
        surfaceVariant: 0xFFDCE4E8,
        onSurfaceVariant: 0xFF40484C,
        surfaceContainerLowest: 0xFFFFFFFF,
        surfaceContainerLow: 0xFFF1F4F7,
        surfaceContainer: 0xFFEBEEF1,
        surfaceContainerHigh: 0xFFE5E9EC,
        surfaceContainerHighest: 0xFFE0E3E6,
        outline: 0xFF70787D,
        outlineVariant: 0xFFC0C8CC,
        inverseSurface: 0xFF2D3133,
        inverseOnSurface: 0xFFEEF1F4,
        inversePrimary: 0xFFA3CDDF
      )
    case (.slate, true):
      return MaterialColorPalette(
        darkTheme: true,
        primary: 0xFFA3CDDF,
        onPrimary: 0xFF043544,
        primaryContainer: 0xFF22495A,
        onPrimaryContainer: 0xFFBEE9FF,
        secondary: 0xFFB5CAD5,
        onSecondary: 0xFF20333C,
        secondaryContainer: 0xFF364953,
        onSecondaryContainer: 0xFFD1E6F1,
        tertiary: 0xFFC8C2EA,
        onTertiary: 0xFF302D4C,
        tertiaryContainer: 0xFF464364,
        onTertiaryContainer: 0xFFE4DFFF,
        error: 0xFFFFB4AB,
        onError: 0xFF690005,
        errorContainer: 0xFF93000A,
        onErrorContainer: 0xFFFFDAD6,
        background: 0xFF101416,
        onBackground: 0xFFE0E3E6,
        surface: 0xFF101416,
        onSurface: 0xFFE0E3E6,
        surfaceVariant: 0xFF40484C,
        onSurfaceVariant: 0xFFC0C8CC,
        surfaceContainerLowest: 0xFF0B0F11,
        surfaceContainerLow: 0xFF181C1E,
        surfaceContainer: 0xFF1C2023,
        surfaceContainerHigh: 0xFF262A2D,
        surfaceContainerHighest: 0xFF313538,
        outline: 0xFF8A9296,
        outlineVariant: 0xFF40484C,
        inverseSurface: 0xFFE0E3E6,
        inverseOnSurface: 0xFF2D3133,
        inversePrimary: 0xFF3B6073
      )
    }
  }
}

public struct MaterialColorPalette: Equatable, Sendable {
  public let darkTheme: Bool
  public let primary: UInt32
  public let onPrimary: UInt32
  public let primaryContainer: UInt32
  public let onPrimaryContainer: UInt32
  public let secondary: UInt32
  public let onSecondary: UInt32
  public let secondaryContainer: UInt32
  public let onSecondaryContainer: UInt32
  public let tertiary: UInt32
  public let onTertiary: UInt32
  public let tertiaryContainer: UInt32
  public let onTertiaryContainer: UInt32
  public let error: UInt32
  public let onError: UInt32
  public let errorContainer: UInt32
  public let onErrorContainer: UInt32
  public let background: UInt32
  public let onBackground: UInt32
  public let surface: UInt32
  public let onSurface: UInt32
  public let surfaceVariant: UInt32
  public let onSurfaceVariant: UInt32
  public let surfaceContainerLowest: UInt32
  public let surfaceContainerLow: UInt32
  public let surfaceContainer: UInt32
  public let surfaceContainerHigh: UInt32
  public let surfaceContainerHighest: UInt32
  public let outline: UInt32
  public let outlineVariant: UInt32
  public let inverseSurface: UInt32
  public let inverseOnSurface: UInt32
  public let inversePrimary: UInt32
}
// END DAZZUI GALLERY ASSETS (material-themes)

extension MaterialColorPalette {
  public func wrap(
    modifier: ComposeModifier = .empty.fillMaxSize(),
    @ComposeBuilder content: @escaping () -> any ComposeElement
  ) -> Theme {
    Theme(
      darkTheme: darkTheme,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      secondary: secondary,
      onSecondary: onSecondary,
      secondaryContainer: secondaryContainer,
      onSecondaryContainer: onSecondaryContainer,
      tertiary: tertiary,
      onTertiary: onTertiary,
      tertiaryContainer: tertiaryContainer,
      onTertiaryContainer: onTertiaryContainer,
      error: error,
      onError: onError,
      errorContainer: errorContainer,
      onErrorContainer: onErrorContainer,
      background: background,
      onBackground: onBackground,
      surface: surface,
      onSurface: onSurface,
      surfaceVariant: surfaceVariant,
      onSurfaceVariant: onSurfaceVariant,
      surfaceContainerLowest: surfaceContainerLowest,
      surfaceContainerLow: surfaceContainerLow,
      surfaceContainer: surfaceContainer,
      surfaceContainerHigh: surfaceContainerHigh,
      surfaceContainerHighest: surfaceContainerHighest,
      outline: outline,
      outlineVariant: outlineVariant,
      modifier: modifier,
      content: content
    )
  }
}
