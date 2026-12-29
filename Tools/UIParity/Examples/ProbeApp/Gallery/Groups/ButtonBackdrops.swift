import SwiftUI

/// Diagnostic desktop page testing genuine `Button("Sample") {}.buttonStyle(.bordered)`
/// in enabled and disabled states over 8 explicit sRGB backdrops (16 specimens total).
/// Light and dark appearances share this single template and view implementation.
enum GalleryButtonBackdropsGroup: GalleryGroup {
  static let groupID = "buttons"

  static let templates: [GalleryPageTemplate] = [
    desktopButtonsBackdropsTemplate,
  ]

  private static let desktopButtonsBackdropsTemplate = GalleryPageTemplate(
    slug: "desktop-buttons-backdrops",
    title: "Desktop Button Backdrops",
    platform: .desktop,
    category: .buttons,
    specimens: ButtonBackdropPreset.allCases.flatMap { backdrop in
      [
        makeSpecimen(backdrop: backdrop, isEnabled: true),
        makeSpecimen(backdrop: backdrop, isEnabled: false),
      ]
    }
  )

  private static func makeSpecimen(
    backdrop: ButtonBackdropPreset,
    isEnabled: Bool
  ) -> GallerySpecimen {
    let stateToken = isEnabled ? "enabled" : "disabled"
    let initialStatus = isEnabled
      ? "Backdrop: sRGB \(backdrop.hex) (144x76pt) · Taps: 0"
      : "Backdrop: sRGB \(backdrop.hex) (144x76pt)"
    let spec = GalleryCustomControlSpec(
      controlKind: "button",
      styleName: "bordered;backdrop:sRGB(\(backdrop.hex))",
      initialValueDescription: initialStatus
    ) { status in
      AnyView(ButtonBackdropSpecimenView(backdrop: backdrop, status: status))
    }
    return GallerySpecimen(
      id: "desktop.buttons.backdrops.\(backdrop.idSegment).\(stateToken)",
      platform: .desktop,
      category: .buttons,
      variant: "bordered.backdrop.\(backdrop.idSegment)",
      state: stateToken,
      title: "Sample",
      summary: "Bordered desktop button (Sample), \(stateToken), over fixed 144x76pt sRGB \(backdrop.summaryDetail)",
      isEnabled: isEnabled,
      planIDs: [],
      control: .custom(spec)
    )
  }
}

// MARK: - Explicit sRGB Backdrop Presets

private enum ButtonBackdropPreset: CaseIterable, Sendable {
  case white
  case grayF6
  case grayF3F2F3
  case midGray80
  case darkPane242123
  case darkCard2C2B2D
  case black
  case chromatic4080C0

  var idSegment: String {
    switch self {
    case .white: "white"
    case .grayF6: "grayF6"
    case .grayF3F2F3: "grayF3F2F3"
    case .midGray80: "midGray80"
    case .darkPane242123: "darkPane242123"
    case .darkCard2C2B2D: "darkCard2C2B2D"
    case .black: "black"
    case .chromatic4080C0: "chromatic4080C0"
    }
  }

  var hex: String {
    switch self {
    case .white: "#FFFFFF"
    case .grayF6: "#F6F6F6"
    case .grayF3F2F3: "#F3F2F3"
    case .midGray80: "#808080"
    case .darkPane242123: "#242123"
    case .darkCard2C2B2D: "#2C2B2D"
    case .black: "#000000"
    case .chromatic4080C0: "#4080C0"
    }
  }

  var summaryDetail: String {
    switch self {
    case .white: "#FFFFFF (255,255,255 pure white)"
    case .grayF6: "#F6F6F6 (246,246,246 light gray)"
    case .grayF3F2F3: "#F3F2F3 (243,242,243 macOS light pane)"
    case .midGray80: "#808080 (128,128,128 mid gray)"
    case .darkPane242123: "#242123 (36,33,35 desktop dark pane)"
    case .darkCard2C2B2D: "#2C2B2D (44,43,45 elevated dark surface)"
    case .black: "#000000 (0,0,0 pure black)"
    case .chromatic4080C0: "#4080C0 (64,128,192 chromatic steel blue)"
    }
  }

  var color: Color {
    switch self {
    case .white: Self.whiteSRGB
    case .grayF6: Self.grayF6SRGB
    case .grayF3F2F3: Self.grayF3F2F3SRGB
    case .midGray80: Self.midGray80SRGB
    case .darkPane242123: Self.darkPane242123SRGB
    case .darkCard2C2B2D: Self.darkCard2C2B2DSRGB
    case .black: Self.blackSRGB
    case .chromatic4080C0: Self.chromatic4080C0SRGB
    }
  }

  private static let whiteSRGB = Color(.sRGB, red: 1.0, green: 1.0, blue: 1.0)
  private static let grayF6SRGB = Color(
    .sRGB,
    red: 246.0 / 255.0,
    green: 246.0 / 255.0,
    blue: 246.0 / 255.0
  )
  private static let grayF3F2F3SRGB = Color(
    .sRGB,
    red: 243.0 / 255.0,
    green: 242.0 / 255.0,
    blue: 243.0 / 255.0
  )
  private static let midGray80SRGB = Color(
    .sRGB,
    red: 128.0 / 255.0,
    green: 128.0 / 255.0,
    blue: 128.0 / 255.0
  )
  private static let darkPane242123SRGB = Color(
    .sRGB,
    red: 36.0 / 255.0,
    green: 33.0 / 255.0,
    blue: 35.0 / 255.0
  )
  private static let darkCard2C2B2DSRGB = Color(
    .sRGB,
    red: 44.0 / 255.0,
    green: 43.0 / 255.0,
    blue: 45.0 / 255.0
  )
  private static let blackSRGB = Color(.sRGB, red: 0.0, green: 0.0, blue: 0.0)
  private static let chromatic4080C0SRGB = Color(
    .sRGB,
    red: 64.0 / 255.0,
    green: 128.0 / 255.0,
    blue: 192.0 / 255.0
  )
}

// MARK: - Specimen View

private struct ButtonBackdropSpecimenView: View {
  private static let backdropSize = CGSize(width: 144, height: 76)

  let backdrop: ButtonBackdropPreset
  let status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var tapCount = 0

  nonisolated init(backdrop: ButtonBackdropPreset, status: Binding<String>?) {
    self.backdrop = backdrop
    self.status = status
  }

  var body: some View {
    ZStack {
      Rectangle()
        .fill(backdrop.color)
        .frame(width: Self.backdropSize.width, height: Self.backdropSize.height)
      Button("Sample") {
        guard isEnabled else { return }
        let nextCount = tapCount + 1
        tapCount = nextCount
        status?.wrappedValue = "Backdrop: sRGB \(backdrop.hex) (144x76pt) · Taps: \(nextCount)"
      }
      .buttonStyle(.bordered)
    }
    .frame(width: Self.backdropSize.width, height: Self.backdropSize.height)
  }
}
