import SwiftUI

/// Diagnostic mobile page calibrating how explicit `.tint(...)` and `role: .destructive`
/// affect natural-width `.buttonStyle(.bordered)` `Button("Sample")` fills across 8
/// configurations in enabled and disabled states (16 specimens total), over a grouped-panel
/// backdrop rectangle (`#FFFFFF` light / `#1C1C1E` dark).
/// Light and dark appearances share this single template and view implementation.
enum GalleryButtonTintsGroup: GalleryGroup {
  static let groupID = "buttons"

  static let templates: [GalleryPageTemplate] = [
    mobileButtonsTintsTemplate,
  ]

  private static let mobileButtonsTintsTemplate = GalleryPageTemplate(
    slug: "mobile-buttons-tints",
    title: "Mobile Button Tints",
    platform: .mobile,
    category: .buttons,
    specimens: ButtonTintPreset.allCases.flatMap { preset in
      [
        makeSpecimen(preset: preset, isEnabled: true),
        makeSpecimen(preset: preset, isEnabled: false),
      ]
    }
  )

  private static func makeSpecimen(
    preset: ButtonTintPreset,
    isEnabled: Bool
  ) -> GallerySpecimen {
    let stateToken = isEnabled ? "enabled" : "disabled"
    let initialStatus = isEnabled
      ? "\(preset.statusPrefix) · Taps: 0"
      : preset.statusPrefix
    let spec = GalleryCustomControlSpec(
      controlKind: "button",
      styleName: preset.styleName,
      roleName: preset.role?.rawValue,
      initialValueDescription: initialStatus
    ) { status in
      AnyView(ButtonTintSpecimenView(preset: preset, status: status))
    }
    return GallerySpecimen(
      id: "mobile.buttons.tints.\(preset.idSegment).\(stateToken)",
      platform: .mobile,
      category: .buttons,
      variant: "bordered.tint.\(preset.idSegment)",
      state: stateToken,
      title: "Sample",
      summary: "Bordered mobile button (Sample), \(preset.summaryDetail), \(stateToken), over 144x76pt grouped-panel backdrop (#FFFFFF light / #1C1C1E dark)",
      isEnabled: isEnabled,
      tint: preset.tint,
      planIDs: [],
      control: .custom(spec)
    )
  }
}

// MARK: - Tint & Role Calibration Presets

private enum ButtonTintPreset: CaseIterable, Sendable {
  case `default`
  case destructive
  case blue
  case red
  case green
  case orange
  case purple
  case destructiveRed

  var idSegment: String {
    switch self {
    case .default: "default"
    case .destructive: "destructive"
    case .blue: "blue"
    case .red: "red"
    case .green: "green"
    case .orange: "orange"
    case .purple: "purple"
    case .destructiveRed: "destructiveRed"
    }
  }

  var role: GalleryButtonRoleKind? {
    switch self {
    case .destructive, .destructiveRed:
      .destructive
    case .default, .blue, .red, .green, .orange, .purple:
      nil
    }
  }

  var tint: GalleryTint? {
    switch self {
    case .default, .destructive: nil
    case .blue: .blue
    case .red, .destructiveRed: .red
    case .green: .green
    case .orange: .orange
    case .purple: .purple
    }
  }

  var styleName: String {
    switch self {
    case .default: "bordered;tint:none;panel:grouped(#FFFFFF/#1C1C1E)"
    case .destructive: "bordered;role:destructive;tint:none;panel:grouped(#FFFFFF/#1C1C1E)"
    case .blue: "bordered;tint:blue;panel:grouped(#FFFFFF/#1C1C1E)"
    case .red: "bordered;tint:red;panel:grouped(#FFFFFF/#1C1C1E)"
    case .green: "bordered;tint:green;panel:grouped(#FFFFFF/#1C1C1E)"
    case .orange: "bordered;tint:orange;panel:grouped(#FFFFFF/#1C1C1E)"
    case .purple: "bordered;tint:purple;panel:grouped(#FFFFFF/#1C1C1E)"
    case .destructiveRed: "bordered;role:destructive;tint:red;panel:grouped(#FFFFFF/#1C1C1E)"
    }
  }

  var statusPrefix: String {
    switch self {
    case .default: "Tint: none · Panel: grouped"
    case .destructive: "Role: destructive · Tint: none · Panel: grouped"
    case .blue: "Tint: blue · Panel: grouped"
    case .red: "Tint: red · Panel: grouped"
    case .green: "Tint: green · Panel: grouped"
    case .orange: "Tint: orange · Panel: grouped"
    case .purple: "Tint: purple · Panel: grouped"
    case .destructiveRed: "Role: destructive · Tint: red · Panel: grouped"
    }
  }

  var summaryDetail: String {
    switch self {
    case .default: "default role without .tint"
    case .destructive: "destructive role without .tint"
    case .blue: "explicit .tint(.blue)"
    case .red: "explicit .tint(.red)"
    case .green: "explicit .tint(.green)"
    case .orange: "explicit .tint(.orange)"
    case .purple: "explicit .tint(.purple)"
    case .destructiveRed: "destructive role with explicit .tint(.red)"
    }
  }
}

// MARK: - Specimen View

private struct ButtonTintSpecimenView: View {
  private static let backdropSize = CGSize(width: 144, height: 76)
  private static let lightPanelSRGB = Color(.sRGB, red: 1.0, green: 1.0, blue: 1.0)
  private static let darkPanelSRGB = Color(
    .sRGB,
    red: 28.0 / 255.0,
    green: 28.0 / 255.0,
    blue: 30.0 / 255.0
  )

  let preset: ButtonTintPreset
  let status: Binding<String>?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.isEnabled) private var isEnabled
  @State private var tapCount = 0

  nonisolated init(preset: ButtonTintPreset, status: Binding<String>?) {
    self.preset = preset
    self.status = status
  }

  private var panelColor: Color {
    colorScheme == .dark ? Self.darkPanelSRGB : Self.lightPanelSRGB
  }

  var body: some View {
    ZStack {
      Rectangle()
        .fill(panelColor)
        .frame(width: Self.backdropSize.width, height: Self.backdropSize.height)
      tintedButton
    }
    .frame(width: Self.backdropSize.width, height: Self.backdropSize.height)
  }

  @ViewBuilder
  private var tintedButton: some View {
    if let tint = preset.tint {
      borderedButton
        .tint(tint.color)
    } else {
      borderedButton
    }
  }

  @ViewBuilder
  private var borderedButton: some View {
    if preset.role == .destructive {
      Button("Sample", role: .destructive) {
        handleTap()
      }
      .buttonStyle(.bordered)
    } else {
      Button("Sample") {
        handleTap()
      }
      .buttonStyle(.bordered)
    }
  }

  private func handleTap() {
    guard isEnabled else { return }
    let nextCount = tapCount + 1
    tapCount = nextCount
    status?.wrappedValue = "\(preset.statusPrefix) · Taps: \(nextCount)"
  }
}
