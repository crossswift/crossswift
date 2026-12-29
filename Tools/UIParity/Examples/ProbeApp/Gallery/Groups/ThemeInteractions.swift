import SwiftUI

/// Interactive Mobile Theme (`mobile/theme/*`) specimens registered under `GalleryCompositionGroup`
/// (macOS 13 / iOS 16 / Swift 6 / CrossSwiftUIRuntime), grounded in `MobileUIGallery/ThemeTabView`.
extension GalleryCompositionGroup {
  static let themeInteractionTemplates: [GalleryPageTemplate] = [
    GalleryPageTemplate(
      slug: "mobile-composition-theme-interactions",
      title: "Mobile Theme Interactions",
      platform: .mobile,
      category: .composition,
      specimens: mobileThemeInteractionRows.map { $0.build() }
    )
  ]

  private static let mobileThemeInteractionRows: [ThemeSpecRow] = [
    .init("theme.accentDensity.interactive", "interactive", "Accent & Density", "ThemeTabView 4 accent swatches paired with Comfortable/Compact segmented Density picker, live active token, row spacing, and Reset", .accentDensity(.blue, .comfortable), status: ThemeAccentDensityView.statusText(accent: .blue, density: .comfortable), plans: ["mobile/theme/accent-density/coral-compact"]),
    .init("theme.accentDensity.coralCompact", "coralCompact", "Coral Compact", "ThemeTabView Accent & Density pre-configured to Coral (#F26657) and Compact density, interactively restorable to Blue and Comfortable", .accentDensity(.coral, .compact), status: ThemeAccentDensityView.statusText(accent: .coral, density: .compact)),
    .init("theme.appearance.overrideScheme", "interactive", "Appearance Override", "ThemeTabView Appearance segmented picker (System/Light/Dark) applying scoped colorScheme override to 4 surface swatches and footer style readout with Reset", .appearanceOverride(.system), status: ThemeAppearanceOverrideView.initialStatus(for: .system), plans: ["mobile/theme/appearance/override-scheme"]),
    .init("theme.appearance.overrideDark", "darkOverride", "Appearance Dark", "ThemeTabView Appearance picker initialized to Dark override showing dark surface swatches and Dark footer readout, restorable to System or Light", .appearanceOverride(.dark), status: ThemeAppearanceOverrideView.initialStatus(for: .dark)),
    .init("theme.appearance.overrideLight", "lightOverride", "Appearance Light", "ThemeTabView Appearance picker initialized to Light override showing light surface swatches and Light footer readout, restorable to System or Dark", .appearanceOverride(.light), status: ThemeAppearanceOverrideView.initialStatus(for: .light)),
    .init("theme.semanticDensity.interactive", "interactive", "Semantic & Density", "ThemeTabView Semantic Token Preview rows updating live Accent Tint swatch, Sample pill, and Comfortable/Compact row padding with Reset", .semanticDensity(.blue, .comfortable), status: ThemeSemanticDensityView.statusText(accent: .blue, density: .comfortable)),
  ]
}

// MARK: - Spec Row, Theme Data Models & Shared Chrome

private struct ThemeSpecRow: Sendable {
  let suffix, state, title, summary: String; let kind: ThemeInteractionKind; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: ThemeInteractionKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.kind = kind; self.status = status; self.plans = plans
  }
  func build() -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let spec = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) {
      AnyView(ThemeInteractionHostView(kind: viewKind, status: $0))
    }
    return GallerySpecimen(
      id: "mobile.composition.\(suffix)", platform: .mobile, category: .composition,
      variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec)
    )
  }
}

private enum ThemeInteractionKind: Sendable {
  case accentDensity(ThemeAccentPreset, ThemeDensityOption)
  case appearanceOverride(ThemeAppearanceOption)
  case semanticDensity(ThemeAccentPreset, ThemeDensityOption)
  var meta: (kind: String, variant: String) {
    switch self {
    case .accentDensity: ("themePanel", "theme.accentDensity")
    case .appearanceOverride: ("themePanel", "theme.appearance.override")
    case .semanticDensity: ("themePanel", "theme.semanticDensity")
    }
  }
}

private enum ThemeAccentPreset: String, CaseIterable, Identifiable, Hashable, Sendable {
  case blue, indigo, mint, coral
  var id: String { rawValue }
  var title: String { switch self { case .blue: "Blue"; case .indigo: "Indigo"; case .mint: "Mint"; case .coral: "Coral" } }
  var hexLabel: String { switch self { case .blue: "System Blue"; case .indigo: "System Indigo"; case .mint: "System Mint"; case .coral: "#F26657" } }
  var color: Color { switch self { case .blue: .blue; case .indigo: .indigo; case .mint: .mint; case .coral: Color(red: 0.95, green: 0.40, blue: 0.34) } }
}

private enum ThemeDensityOption: String, CaseIterable, Identifiable, Hashable, Sendable {
  case comfortable, compact
  var id: String { rawValue }
  var title: String { self == .compact ? "Compact" : "Comfortable" }
  var segmentTitle: String { self == .compact ? "Compact" : "Comfort" }
  var rowSpacing: CGFloat { self == .compact ? 0.5 : 2.5 }
  var previewVerticalPadding: CGFloat { self == .compact ? 0.5 : 2.5 }
  var tokenRowPadding: CGFloat { self == .compact ? 1 : 4 }
}

private enum ThemeAppearanceOption: String, CaseIterable, Identifiable, Hashable, Sendable {
  case system, light, dark
  var id: String { rawValue }
  var title: String { switch self { case .system: "System"; case .light: "Light"; case .dark: "Dark" } }
  var segmentTitle: String { switch self { case .system: "Sys"; case .light: "Light"; case .dark: "Dark" } }
  var colorScheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

private struct ThemeSurfacePalette: Sendable {
  let colorScheme: ColorScheme
  var groupedBackdrop: Color { colorScheme == .dark ? Color(white: 0.04) : Color(red: 0.949, green: 0.949, blue: 0.969) }
  var cardBackground: Color { colorScheme == .dark ? Color(white: 0.11) : Color.white }
  var elevatedBackground: Color { colorScheme == .dark ? Color(white: 0.16) : Color(red: 0.965, green: 0.967, blue: 0.98) }
  var containerBackground: Color { colorScheme == .dark ? Color(white: 0.12) : Color(red: 0.955, green: 0.958, blue: 0.975) }
  var hairlineBorder: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }
}

@MainActor private enum ThemeChrome {
  static func pill(_ title: String, _ tint: Color) -> some View {
    Text(verbatim: title).font(.system(size: 7.5, weight: .semibold)).foregroundStyle(tint).lineLimit(1)
      .padding(.horizontal, 4.5).padding(.vertical, 1).background(tint.opacity(0.14), in: Capsule())
  }

  static func card<V: View>(_ surface: ThemeSurfacePalette, vPad: CGFloat = 4, @ViewBuilder _ content: () -> V) -> some View {
    content().padding(.horizontal, 5).padding(.vertical, vPad).frame(width: 144, alignment: .leading)
      .background(surface.containerBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
      .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(surface.hairlineBorder, lineWidth: 1).allowsHitTesting(false) }
  }
}

private struct ThemeSwatchRow: View {
  let selected: ThemeAccentPreset; let size: CGFloat; let spacing: CGFloat; let onSelect: (ThemeAccentPreset) -> Void
  var body: some View {
    HStack(spacing: spacing) {
      ForEach(ThemeAccentPreset.allCases) { preset in
        let isSelected = preset == selected
        Button { onSelect(preset) } label: {
          ZStack {
            Circle().fill(preset.color.gradient).frame(width: size, height: size)
            if isSelected { Image(systemName: "checkmark").font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(Color.white) }
          }
          .padding(1.5).overlay { Circle().strokeBorder(isSelected ? preset.color : .clear, lineWidth: 1.2) }
        }
        .buttonStyle(.plain).accessibilityLabel("\(preset.title) accent").accessibilityIdentifier("swatch:accent.\(preset.rawValue)")
      }
    }
  }
}

private struct ThemeResetButton: View {
  let tint: Color; let isDefault: Bool; let surface: ThemeSurfacePalette; let size: CGFloat; let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: "arrow.counterclockwise").font(.system(size: size * 0.5, weight: .semibold))
        .foregroundStyle(isDefault ? Color.secondary : tint).frame(width: size, height: size)
        .background(surface.elevatedBackground, in: Circle())
        .overlay { Circle().strokeBorder(surface.hairlineBorder, lineWidth: 0.8) }
    }
    .buttonStyle(.plain).accessibilityLabel("Reset").accessibilityIdentifier("button:Reset")
  }
}

private struct ThemeInteractionHostView: View {
  let kind: ThemeInteractionKind; let status: Binding<String>?
  nonisolated init(kind: ThemeInteractionKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View {
    switch kind {
    case .accentDensity(let accent, let density): ThemeAccentDensityView(initialAccent: accent, initialDensity: density, status: status)
    case .appearanceOverride(let option): ThemeAppearanceOverrideView(initialAppearance: option, status: status)
    case .semanticDensity(let accent, let density): ThemeSemanticDensityView(initialAccent: accent, initialDensity: density, status: status)
    }
  }
}

// MARK: - 1. Accent & Density (`mobile/theme/accent-density/coral-compact`)

private struct ThemeAccentDensityView: View {
  let status: Binding<String>?; @State private var accent: ThemeAccentPreset; @State private var density: ThemeDensityOption
  @Environment(\.colorScheme) private var colorScheme

  nonisolated init(initialAccent: ThemeAccentPreset, initialDensity: ThemeDensityOption, status: Binding<String>?) {
    self.status = status; self._accent = State(initialValue: initialAccent); self._density = State(initialValue: initialDensity)
  }

  nonisolated static func statusText(accent: ThemeAccentPreset, density: ThemeDensityOption, prefix: String = "Accent") -> String {
    "\(prefix): \(accent.title) (\(accent.hexLabel)) · Density: \(density.title)"
  }

  var body: some View {
    let surface = ThemeSurfacePalette(colorScheme: colorScheme)
    let accentState = $accent, densityState = $density, out = status
    let densityBind = Binding<ThemeDensityOption>(
      get: { densityState.wrappedValue },
      set: { next in densityState.wrappedValue = next; out?.wrappedValue = Self.statusText(accent: accentState.wrappedValue, density: next) }
    )

    ThemeChrome.card(surface, vPad: 3) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 4) {
          ThemeSwatchRow(selected: accent, size: 14, spacing: 5) { preset in
            accent = preset; status?.wrappedValue = Self.statusText(accent: preset, density: density)
          }
          Spacer(minLength: 2)
          ThemeResetButton(tint: accent.color, isDefault: accent == .blue && density == .comfortable, surface: surface, size: 16) {
            accent = .blue; density = .comfortable
            status?.wrappedValue = Self.statusText(accent: .blue, density: .comfortable, prefix: "Reset")
          }
        }

        Picker(selection: densityBind) {
          ForEach(ThemeDensityOption.allCases) { option in Text(verbatim: option.segmentTitle).tag(option) }
        } label: { Text("Density") }
          .pickerStyle(.segmented).labelsHidden().controlSize(.mini).tint(accent.color)
          .accessibilityLabel("Density").accessibilityIdentifier("picker:Density")

        VStack(alignment: .leading, spacing: density.rowSpacing) {
          HStack(spacing: 4) {
            Circle().fill(accent.color).frame(width: 6, height: 6)
            Text("Headline").font(.system(size: 8.5, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 2)
            ThemeChrome.pill(accent.hexLabel, accent.color)
          }
          HStack(spacing: 4) {
            Text("120.0 Hz · 99.4%").font(.system(size: 7.5)).monospacedDigit().foregroundStyle(Color.secondary).lineLimit(1)
            Spacer(minLength: 2)
            Text(verbatim: density.title).font(.system(size: 7.5, weight: .medium)).foregroundStyle(Color.secondary).lineLimit(1)
          }
        }
        .padding(.horizontal, 4).padding(.vertical, density.previewVerticalPadding)
        .background(surface.elevatedBackground, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
      }
    }
  }
}

// MARK: - 2. Appearance Scheme Override (`mobile/theme/appearance/override-scheme`)

private struct ThemeAppearanceOverrideView: View {
  let status: Binding<String>?; @State private var selection: ThemeAppearanceOption
  @Environment(\.colorScheme) private var inheritedScheme

  nonisolated init(initialAppearance: ThemeAppearanceOption, status: Binding<String>?) {
    self.status = status; self._selection = State(initialValue: initialAppearance)
  }

  nonisolated static func initialStatus(for option: ThemeAppearanceOption) -> String {
    switch option { case .system: "Appearance: System"; case .light: "Appearance: Light · Effective: Light"; case .dark: "Appearance: Dark · Effective: Dark" }
  }

  nonisolated static func statusText(selection: ThemeAppearanceOption, effective: ColorScheme, prefix: String = "Appearance") -> String {
    "\(prefix): \(selection.title) · Effective: \(effective == .dark ? "Dark" : "Light")"
  }

  var body: some View {
    let resolvedScheme = selection.colorScheme ?? inheritedScheme
    let modeState = $selection, hostScheme = inheritedScheme, out = status
    let modeBind = Binding<ThemeAppearanceOption>(
      get: { modeState.wrappedValue },
      set: { next in modeState.wrappedValue = next; out?.wrappedValue = Self.statusText(selection: next, effective: next.colorScheme ?? hostScheme) }
    )

    ThemeAppearanceOverrideCard(selection: selection, modeBinding: modeBind) {
      selection = .system
      status?.wrappedValue = Self.statusText(selection: .system, effective: inheritedScheme, prefix: "Reset")
    }
    .environment(\.colorScheme, resolvedScheme)
  }
}

private struct ThemeAppearanceOverrideCard: View {
  let selection: ThemeAppearanceOption; let modeBinding: Binding<ThemeAppearanceOption>; let onReset: () -> Void
  @Environment(\.colorScheme) private var effectiveScheme

  var body: some View {
    let surface = ThemeSurfacePalette(colorScheme: effectiveScheme)
    let effectiveTitle = effectiveScheme == .dark ? "Dark" : "Light"
    let swatches: [(String, Color)] = [("Bg", surface.groupedBackdrop), ("Card", surface.cardBackground), ("Elev", surface.elevatedBackground), ("Tint", .blue)]

    ThemeChrome.card(surface) {
      VStack(alignment: .leading, spacing: 3) {
        Picker(selection: modeBinding) {
          ForEach(ThemeAppearanceOption.allCases) { option in Text(verbatim: option.segmentTitle).tag(option) }
        } label: { Text("Appearance") }
          .pickerStyle(.segmented).labelsHidden().controlSize(.mini)
          .accessibilityLabel("Appearance").accessibilityIdentifier("picker:Appearance")

        HStack(spacing: 4) {
          ForEach(0..<swatches.count, id: \.self) { index in
            VStack(spacing: 1) {
              RoundedRectangle(cornerRadius: 4, style: .continuous).fill(swatches[index].1).frame(height: 15)
                .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(surface.hairlineBorder, lineWidth: 1) }
              Text(verbatim: swatches[index].0).font(.system(size: 7)).foregroundStyle(Color.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity)
          }
        }

        HStack(spacing: 4) {
          Text(verbatim: "Style: \(effectiveTitle) · \(selection.title)").font(.system(size: 7.5, weight: .medium)).foregroundStyle(Color.secondary).lineLimit(1)
          Spacer(minLength: 2)
          ThemeResetButton(tint: .blue, isDefault: selection == .system, surface: surface, size: 14, action: onReset)
        }
      }
    }
  }
}

// MARK: - 3. Semantic Token Preview + Live Density

private struct ThemeSemanticDensityView: View {
  let status: Binding<String>?; @State private var accent: ThemeAccentPreset; @State private var density: ThemeDensityOption
  @Environment(\.colorScheme) private var colorScheme

  nonisolated init(initialAccent: ThemeAccentPreset, initialDensity: ThemeDensityOption, status: Binding<String>?) {
    self.status = status; self._accent = State(initialValue: initialAccent); self._density = State(initialValue: initialDensity)
  }

  nonisolated static func statusText(accent: ThemeAccentPreset, density: ThemeDensityOption, prefix: String = "Tokens") -> String {
    "\(prefix): \(accent.title) (\(accent.hexLabel)) · \(density.title)"
  }

  var body: some View {
    let surface = ThemeSurfacePalette(colorScheme: colorScheme), isCompact = density == .compact

    ThemeChrome.card(surface) {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 4) {
          ThemeSwatchRow(selected: accent, size: 12, spacing: 4) { preset in
            accent = preset; status?.wrappedValue = Self.statusText(accent: preset, density: density)
          }
          Spacer(minLength: 2)
          Button {
            density = isCompact ? .comfortable : .compact; status?.wrappedValue = Self.statusText(accent: accent, density: density)
          } label: {
            Text(verbatim: isCompact ? "Compact" : "Comfy").font(.system(size: 7.5, weight: .semibold))
              .foregroundStyle(isCompact ? Color.white : accent.color).padding(.horizontal, 4.5).padding(.vertical, 2)
              .background(isCompact ? accent.color : accent.color.opacity(0.14), in: Capsule())
          }
          .buttonStyle(.plain).accessibilityLabel("Toggle Density")
          ThemeResetButton(tint: accent.color, isDefault: accent == .blue && density == .comfortable, surface: surface, size: 15) {
            accent = .blue; density = .comfortable; status?.wrappedValue = Self.statusText(accent: .blue, density: .comfortable, prefix: "Reset")
          }
        }

        VStack(spacing: 0) {
          tokenRow(name: "Accent Tint", tint: accent.color); Divider(); tokenRow(name: "Success", tint: .green)
        }
        .padding(.horizontal, 5).background(surface.elevatedBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      }
    }
  }

  private func tokenRow(name: String, tint: Color) -> some View {
    HStack(spacing: 5) {
      Circle().fill(tint.gradient).frame(width: 11, height: 11)
      Text(verbatim: name).font(.system(size: 8.5, weight: .medium)).lineLimit(1)
      Spacer(minLength: 2)
      ThemeChrome.pill("Sample", tint)
    }.padding(.vertical, density.tokenRowPadding)
  }
}
