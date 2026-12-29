import SwiftUI

/// Isolated color compositing swatches for tracing DesktopUIGallery `GallerySection` and
/// translucent neutral compositing across explicit sRGB backdrops without text overlays.
extension GalleryVisualsGroup {
  static let desktopColorCompositingTemplate = colorCompositingTemplate(
    slug: "desktop-visuals-compositing",
    title: "Desktop Color Compositing",
    platform: .desktop
  )

  static let mobileColorCompositingTemplate = colorCompositingTemplate(
    slug: "mobile-visuals-compositing",
    title: "Mobile Color Compositing",
    platform: .mobile
  )

  static let colorCompositingTemplates: [GalleryPageTemplate] = [
    desktopColorCompositingTemplate,
    mobileColorCompositingTemplate,
  ]

  // Shared 16-specimen matrix reused by both desktop and mobile templates (no planIDs).
  private static let compositingRows: [ColorCompositingRow] = [
    .init(.grayOpacity08, on: .darkPane),
    .init(.grayOpacity08, on: .white),
    .init(.grayOpacity08, on: .adaptive),
    .init(.srgbGrayOpacity08, on: .darkPane),
    .init(.srgbGrayOpacity08, on: .white),
    .init(.graySolid, on: .darkPane),
    .init(.graySolid, on: .white),
    .init(.primarySolid, on: .adaptive),
    .init(.secondarySolid, on: .adaptive),
    .init(.gallerySection, on: .darkPane),
    .init(.gallerySection, on: .white),
    .init(.gallerySection, on: .adaptive),
    .init(.blackOpacity36, on: .white),
    .init(.whiteOpacity34, on: .darkPane),
    .init(.neutralGray50Alpha50, on: .adaptive),
    .init(.neutralGray50Solid, on: .adaptive),
  ]

  private static func colorCompositingTemplate(
    slug: String,
    title: String,
    platform: GalleryPlatform
  ) -> GalleryPageTemplate {
    GalleryPageTemplate(
      slug: slug,
      title: title,
      platform: platform,
      category: .visuals,
      specimens: compositingRows.map { $0.build(for: platform) }
    )
  }
}

// MARK: - Composable Swatch Matrix

private struct ColorCompositingRow: Sendable {
  let sample: ColorCompositingSample
  let backdrop: ColorCompositingBackdrop

  init(_ sample: ColorCompositingSample, on backdrop: ColorCompositingBackdrop) {
    self.sample = sample
    self.backdrop = backdrop
  }

  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let bg = backdrop
    let fg = sample
    let spec = GalleryCustomControlSpec(
      controlKind: "colorCompositing",
      styleName: "backdrop:\(bg.styleToken);center:\(fg.styleToken)",
      initialValueDescription: "Backdrop: \(bg.shortLabel) (132x70pt) · Center: \(fg.shortLabel) (90x44pt)"
    ) { _ in
      AnyView(ColorCompositingSpecimenView(backdrop: bg, sample: fg))
    }
    return GallerySpecimen(
      id: "\(platform.rawValue).visuals.compositing.\(fg.idSegment).\(bg.rawValue)",
      platform: platform,
      category: .visuals,
      variant: "compositing.\(fg.variantSegment)",
      state: bg.rawValue,
      title: "\(fg.title) / \(bg.shortTitle)",
      summary: "Backdrop 132x70pt \(bg.summaryDetail); center 90x44pt \(fg.summaryDetail); no text",
      planIDs: [],
      control: .custom(spec)
    )
  }
}

private enum ColorCompositingBackdrop: String, Sendable {
  case darkPane
  case white
  case adaptive

  private static let darkPaneSRGB = Color(
    .sRGB,
    red: 36.0 / 255.0,
    green: 33.0 / 255.0,
    blue: 35.0 / 255.0
  )
  private static let whiteSRGB = Color(.sRGB, red: 1.0, green: 1.0, blue: 1.0)

  func color(for scheme: ColorScheme) -> Color {
    switch self {
    case .darkPane: Self.darkPaneSRGB
    case .white: Self.whiteSRGB
    case .adaptive: scheme == .dark ? Self.darkPaneSRGB : Self.whiteSRGB
    }
  }

  var styleToken: String {
    switch self {
    case .darkPane: "sRGB(#242123)"
    case .white: "sRGB(#FFFFFF)"
    case .adaptive: "adaptive(light:#FFFFFF,dark:#242123)"
    }
  }

  var shortTitle: String {
    switch self {
    case .darkPane: "#242123"
    case .white: "#FFFFFF"
    case .adaptive: "Adaptive"
    }
  }

  var shortLabel: String {
    switch self {
    case .darkPane: "sRGB #242123 (36,33,35)"
    case .white: "sRGB #FFFFFF (255,255,255)"
    case .adaptive: "Adaptive sRGB (#FFFFFF light / #242123 dark)"
    }
  }

  var summaryDetail: String {
    switch self {
    case .darkPane: "fixed sRGB #242123 (36/255, 33/255, 35/255 desktop dark pane)"
    case .white: "fixed sRGB #FFFFFF (255/255, 255/255, 255/255 white)"
    case .adaptive: "scheme-adaptive sRGB (#FFFFFF in light, #242123 in dark)"
    }
  }
}

private enum ColorCompositingSample: Sendable {
  case grayOpacity08
  case srgbGrayOpacity08
  case graySolid
  case primarySolid
  case secondarySolid
  case gallerySection
  case blackOpacity36
  case whiteOpacity34
  case neutralGray50Alpha50
  case neutralGray50Solid

  var idSegment: String {
    switch self {
    case .grayOpacity08: "gray08"
    case .srgbGrayOpacity08: "srgbGray08"
    case .graySolid: "gray"
    case .primarySolid: "primary"
    case .secondarySolid: "secondary"
    case .gallerySection: "sectionCard"
    case .blackOpacity36: "black36"
    case .whiteOpacity34: "white34"
    case .neutralGray50Alpha50: "neutralGray50Alpha50"
    case .neutralGray50Solid: "neutralGray50Solid"
    }
  }

  var variantSegment: String {
    switch self {
    case .grayOpacity08: "grayOpacity08"
    case .srgbGrayOpacity08: "srgbGrayOpacity08"
    case .graySolid: "graySolid"
    case .primarySolid: "primarySolid"
    case .secondarySolid: "secondarySolid"
    case .gallerySection: "gallerySection"
    case .blackOpacity36: "blackOpacity36"
    case .whiteOpacity34: "whiteOpacity34"
    case .neutralGray50Alpha50: "neutralGray50Alpha50"
    case .neutralGray50Solid: "neutralGray50Solid"
    }
  }

  var styleToken: String {
    switch self {
    case .grayOpacity08: "rect(Color.gray@0.08)"
    case .srgbGrayOpacity08: "rect(sRGB(#98989D)@0.08)"
    case .graySolid: "rect(Color.gray)"
    case .primarySolid: "rect(Color.primary)"
    case .secondarySolid: "rect(Color.secondary)"
    case .gallerySection: "roundedRect12(Color.gray@0.08+strokeBorder:Color.gray@0.22,1pt)"
    case .blackOpacity36: "rect(Color.black@0.36)"
    case .whiteOpacity34: "rect(Color.white@0.34)"
    case .neutralGray50Alpha50: "rect(sRGB(white:0.5)@0.50)"
    case .neutralGray50Solid: "rect(sRGB(white:0.5)@1.00)"
    }
  }

  var title: String {
    switch self {
    case .grayOpacity08: "Gray 0.08"
    case .srgbGrayOpacity08: "sRGB #98989D 0.08"
    case .graySolid: "Gray Solid"
    case .primarySolid: "Primary"
    case .secondarySolid: "Secondary"
    case .gallerySection: "GallerySection"
    case .blackOpacity36: "Black 0.36"
    case .whiteOpacity34: "White 0.34"
    case .neutralGray50Alpha50: "Neutral 0.5 α0.5"
    case .neutralGray50Solid: "Neutral 0.5 Solid"
    }
  }

  var shortLabel: String {
    switch self {
    case .grayOpacity08: "Color.gray.opacity(0.08) rect"
    case .srgbGrayOpacity08: "sRGB(152,152,157).opacity(0.08) rect"
    case .graySolid: "Color.gray rect"
    case .primarySolid: "Color.primary rect"
    case .secondarySolid: "Color.secondary rect"
    case .gallerySection: "GallerySection RoundedRectangle(r:12) fill 0.08 + border 0.22 1pt"
    case .blackOpacity36: "Color.black.opacity(0.36) rect"
    case .whiteOpacity34: "Color.white.opacity(0.34) rect"
    case .neutralGray50Alpha50: "sRGB(white:0.5).opacity(0.5) rect"
    case .neutralGray50Solid: "sRGB(white:0.5) solid rect"
    }
  }

  var summaryDetail: String {
    switch self {
    case .grayOpacity08:
      "Rectangle filled with native Color.gray.opacity(0.08)"
    case .srgbGrayOpacity08:
      "Rectangle filled with explicit sRGB control Color(.sRGB, red:152/255, green:152/255, blue:157/255).opacity(0.08) (#98989D)"
    case .graySolid:
      "Rectangle filled with solid native Color.gray"
    case .primarySolid:
      "Rectangle filled with native Color.primary"
    case .secondarySolid:
      "Rectangle filled with native Color.secondary"
    case .gallerySection:
      "RoundedRectangle(cornerRadius:12) GallerySection composite (.background(Color.gray.opacity(0.08), in:), .clipShape, .overlay strokeBorder(Color.gray.opacity(0.22), lineWidth:1))"
    case .blackOpacity36:
      "Rectangle filled with Color.black.opacity(0.36)"
    case .whiteOpacity34:
      "Rectangle filled with Color.white.opacity(0.34)"
    case .neutralGray50Alpha50:
      "Rectangle filled with explicit sRGB neutral gray Color(.sRGB, white:0.5).opacity(0.5)"
    case .neutralGray50Solid:
      "Rectangle filled with explicit sRGB neutral gray Color(.sRGB, white:0.5) (opaque 0.5 intensity)"
    }
  }
}

// MARK: - Specimen View

private struct ColorCompositingSpecimenView: View {
  private static let backdropSize = CGSize(width: 132, height: 70)
  private static let sampleSize = CGSize(width: 90, height: 44)
  private static let controlGraySRGB = Color(
    .sRGB,
    red: 152.0 / 255.0,
    green: 152.0 / 255.0,
    blue: 157.0 / 255.0
  )

  let backdrop: ColorCompositingBackdrop
  let sample: ColorCompositingSample
  @Environment(\.colorScheme) private var colorScheme

  nonisolated init(backdrop: ColorCompositingBackdrop, sample: ColorCompositingSample) {
    self.backdrop = backdrop
    self.sample = sample
  }

  var body: some View {
    ZStack {
      Rectangle()
        .fill(backdrop.color(for: colorScheme))
        .frame(width: Self.backdropSize.width, height: Self.backdropSize.height)
      centerSample
    }
    .frame(width: Self.backdropSize.width, height: Self.backdropSize.height)
  }

  @ViewBuilder
  private var centerSample: some View {
    switch sample {
    case .grayOpacity08:
      swatch(Color.gray.opacity(0.08))
    case .srgbGrayOpacity08:
      swatch(Self.controlGraySRGB.opacity(0.08))
    case .graySolid:
      swatch(Color.gray)
    case .primarySolid:
      swatch(Color.primary)
    case .secondarySolid:
      swatch(Color.secondary)
    case .gallerySection:
      Color.clear
        .frame(width: Self.sampleSize.width, height: Self.sampleSize.height)
        .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
          RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Color.gray.opacity(0.22), lineWidth: 1)
        }
    case .blackOpacity36:
      swatch(Color.black.opacity(0.36))
    case .whiteOpacity34:
      swatch(Color.white.opacity(0.34))
    case .neutralGray50Alpha50:
      swatch(Color(.sRGB, white: 0.5).opacity(0.5))
    case .neutralGray50Solid:
      swatch(Color(.sRGB, white: 0.5))
    }
  }

  private func swatch(_ color: Color) -> some View {
    Rectangle()
      .fill(color)
      .frame(width: Self.sampleSize.width, height: Self.sampleSize.height)
  }
}
