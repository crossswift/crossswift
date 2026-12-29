import SwiftUI

/// Visuals group: genuine SwiftUI Shapes, Path, trim stroke, Canvas, Gradients, Materials,
/// and elevation/surface effects grounded in DesktopUIGallery and MobileUIGallery (excluding liquid glass).
enum GalleryVisualsGroup: GalleryGroup {
  static let groupID = "visuals"

  static let templates: [GalleryPageTemplate] = [
    page("desktop-visuals-shapes", "Desktop Shapes & Canvas", .desktop, desktopShapeRows),
    page("desktop-visuals-surfaces", "Desktop Gradients & Materials", .desktop, desktopSurfaceRows),
    page("mobile-visuals", "Mobile Visuals", .mobile, mobileVisualRows),
    desktopVisualAdjustmentsTemplate,
  ] + colorCompositingTemplates

  // MARK: - Page Data

  private static let desktopShapeRows: [VisualSpecRow] = {
    let base = ["desktop/shapes-canvas/primitives/default"]
    return [
      .init("shape.rectangle", "rectangle", "Rectangle", "Blue filled Rectangle (56x40)", .primitive(.rectangle), plans: base),
      .init("shape.rounded", "rounded", "Rounded", "Indigo filled RoundedRectangle with 10pt corner radius", .primitive(.rounded), plans: base),
      .init("shape.circle", "circle", "Circle", "Teal filled Circle (44x44)", .primitive(.circle), plans: base),
      .init("shape.capsule", "capsule", "Capsule", "Orange filled Capsule (64x34)", .primitive(.capsule), plans: base),
      .init("shape.ellipse", "ellipse", "Ellipse", "Pink filled Ellipse (64x36)", .primitive(.ellipse), plans: base),
      .init("shape.uneven", "uneven", "Uneven", "Purple UnevenRoundedRectangle with alternating 16pt/4pt radii", .primitive(.uneven), plans: base),
      .init("shape.diamond", "diamond", "Diamond", "Green custom Path DiamondShape (46x46)", .primitive(.diamond), plans: base),
      .init("trimRing.default", "trim72", "Trim 72%", "Circular trimmed blue stroke ring at 72% (tap cycles)", .trimRing(0), status: "Trim: 72%", plans: base),
      .init("trimRing.quarter", "trim25", "Trim 25%", "Circular trimmed blue stroke ring at 25% (tap cycles)", .trimRing(1), status: "Trim: 25%"),
      .init("canvas.bars", "default", "Canvas", "Immediate-mode Canvas rendering 8 rounded color bars", .canvasBars, status: "Canvas: 8 bars", plans: base),
    ]
  }()

  private static let desktopSurfaceRows: [VisualSpecRow] = {
    let base = ["desktop/gradients-materials/surfaces/default"]
    return [
      .init("gradient.linear", "default", "Linear", "LinearGradient (.blue, .purple, .pink) clipped to 12pt rounded rect", .gradient(.linear), plans: base),
      .init("gradient.radial", "default", "Radial", "RadialGradient (.yellow, .orange, .red) clipped to 12pt rounded rect", .gradient(.radial), plans: base),
      .init("gradient.angular", "default", "Angular", "AngularGradient 6-stop sweep clipped to 12pt rounded rect", .gradient(.angular), plans: base),
      .init("material.ultraThin", "ultraThin", "Ultra Thin", "Ultra-thin Material card over vibrant blue-purple gradient backdrop", .materialCard(.ultraThin), status: "Material: Ultra Thin", plans: base),
      .init("material.regular", "regular", "Regular", "Regular Material card over vibrant blue-purple gradient backdrop", .materialCard(.regular), status: "Material: Regular", plans: base),
      .init("material.thick", "thick", "Thick", "Thick Material card over vibrant blue-purple gradient backdrop", .materialCard(.thick), status: "Material: Thick", plans: base),
      .init("effect.elevated", "default", "Elevated", "Indigo rounded card with 8pt shadow and 0.90 opacity (tap toggles)", .elevatedCard(false), status: "Shadow 8pt · α 0.90", plans: base),
      .init("effect.translucent", "translucent", "Translucent", "Indigo rounded card with 10pt shadow and 0.40 opacity (tap toggles)", .elevatedCard(true), status: "Shadow 10pt · α 0.40"),
    ]
  }()

  private static let mobileVisualRows: [VisualSpecRow] = {
    let theme = ["mobile/theme/sections/default"], motion = ["mobile/motion/layout/portrait-default"]
    return [
      .init("surface.backdrop", "backdrop", "Backdrop", "Mobile adaptive grouped backdrop surface swatch with hairline border", .mobileSurface(.backdrop), plans: theme),
      .init("surface.card", "card", "Card", "Mobile adaptive card surface swatch with hairline border", .mobileSurface(.card), plans: theme),
      .init("surface.elevated", "elevated", "Elevated", "Mobile adaptive elevated surface swatch with hairline border", .mobileSurface(.elevated), plans: theme),
      .init("accent.selected", "selected", "Blue", "Selected mobile blue gradient accent circle with ring and checkmark", .mobileAccent(.blue, true), status: "Accent: Blue (Selected)", plans: theme),
      .init("accent.unselected", "unselected", "Coral", "Unselected mobile coral gradient accent circle (tap toggles)", .mobileAccent(.coral, false), status: "Accent: Coral (Unselected)", plans: theme),
      .init("material.stickyHeader", "regular", "Sticky Header", "Mobile .regularMaterial section header bar with 0.5pt hairline divider", .mobileStickyHeader, plans: motion),
      .init("effect.gradientOrb", "default", "Gradient Orb", "Mobile blue .gradient continuous rounded tile with tinted shadow", .mobileGradientOrb, status: "Orb: Blue", plans: motion),
    ]
  }()

  private static func page(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ rows: [VisualSpecRow]) -> GalleryPageTemplate {
    GalleryPageTemplate(slug: slug, title: title, platform: platform, category: .visuals, specimens: rows.map { $0.build(for: platform) })
  }
}

// MARK: - Composable Models

private struct VisualSpecRow: Sendable {
  let suffix, state, title, summary: String
  let kind: VisualKind, status: String?, plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: VisualKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let custom = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) {
      AnyView(VisualSpecimenView(kind: viewKind, status: $0))
    }
    return GallerySpecimen(
      id: "\(platform.rawValue).visuals.\(suffix)", platform: platform, category: .visuals,
      variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(custom)
    )
  }
}

private enum PrimitiveShapeKind: Sendable { case rectangle, rounded, circle, capsule, ellipse, uneven, diamond }
private enum VisualGradientKind: Sendable { case linear, radial, angular }

private enum VisualMaterialKind: String, CaseIterable, Sendable {
  case ultraThin = "Ultra Thin", regular = "Regular", thick = "Thick"
  var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

private enum MobileSurfaceKind: String, Sendable {
  case backdrop = "Backdrop", card = "Card", elevated = "Elevated"
  func color(for s: ColorScheme) -> Color {
    switch self {
    case .backdrop: s == .dark ? Color(white: 0.04) : Color(red: 0.949, green: 0.949, blue: 0.969)
    case .card: s == .dark ? Color(white: 0.11) : .white
    case .elevated: s == .dark ? Color(white: 0.16) : Color(red: 0.965, green: 0.967, blue: 0.98)
    }
  }
}
private enum MobileAccentPreset: String, CaseIterable, Sendable {
  case blue = "Blue", indigo = "Indigo", mint = "Mint", coral = "Coral"
  var color: Color {
    switch self {
    case .blue: .blue
    case .indigo: .indigo
    case .mint: .mint
    case .coral: Color(red: 0.95, green: 0.40, blue: 0.34)
    }
  }
}
private enum VisualKind: Sendable {
  case primitive(PrimitiveShapeKind), trimRing(Int), canvasBars
  case gradient(VisualGradientKind), materialCard(VisualMaterialKind), elevatedCard(Bool)
  case mobileSurface(MobileSurfaceKind), mobileAccent(MobileAccentPreset, Bool), mobileStickyHeader, mobileGradientOrb

  var meta: (kind: String, variant: String) {
    switch self {
    case .primitive(.diamond): ("shape", "shape.customPath")
    case .primitive: ("shape", "shape.builtIn")
    case .trimRing: ("shape", "shape.trimRing")
    case .canvasBars: ("canvas", "canvas.bars")
    case .gradient(.linear): ("gradient", "gradient.linear")
    case .gradient(.radial): ("gradient", "gradient.radial")
    case .gradient(.angular): ("gradient", "gradient.angular")
    case .materialCard: ("material", "material.backdrop")
    case .elevatedCard: ("effect", "effect.shadowOpacity")
    case .mobileSurface: ("surface", "surface.swatch")
    case .mobileAccent: ("gradient", "accent.swatch")
    case .mobileStickyHeader: ("material", "material.header")
    case .mobileGradientOrb: ("effect", "effect.gradientShadow")
    }
  }

  var initialStep: Int {
    switch self {
    case .trimRing(let i): i
    case .materialCard(let m): m.index
    case .elevatedCard(let t): t ? 1 : 0
    case .mobileAccent(_, let s): s ? 1 : 0
    default: 0
    }
  }
}
private struct DiamondShape: Shape {
  nonisolated func path(in r: CGRect) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
    p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.midY))
    p.closeSubpath(); return p
  }
}

private struct UnevenFallbackShape: Shape {
  let topLeading, bottomLeading, bottomTrailing, topTrailing: CGFloat
  nonisolated func path(in r: CGRect) -> Path {
    let cap = min(r.width, r.height) / 2
    let tl = min(topLeading, cap), tr = min(topTrailing, cap), br = min(bottomTrailing, cap), bl = min(bottomLeading, cap)
    var p = Path()
    p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
    for (c, rad, s, e) in [
      (CGPoint(x: r.maxX - tr, y: r.minY + tr), tr, -90.0, 0.0), (CGPoint(x: r.maxX - br, y: r.maxY - br), br, 0.0, 90.0),
      (CGPoint(x: r.minX + bl, y: r.maxY - bl), bl, 90.0, 180.0), (CGPoint(x: r.minX + tl, y: r.minY + tl), tl, 180.0, 270.0),
    ] { p.addArc(center: c, radius: rad, startAngle: .degrees(s), endAngle: .degrees(e), clockwise: false) }
    p.closeSubpath(); return p
  }
}

// MARK: - Specimen View

private struct VisualSpecimenView: View {
  private static let trimPresets: [Double] = [0.72, 0.25, 0.50, 1.0]
  private static let canvasHeights: [CGFloat] = [0.35, 0.58, 0.44, 0.82, 0.68, 0.92, 0.54, 0.76]
  private static let canvasColors: [Color] = [.blue, .indigo, .purple, .pink, .orange, .teal, .cyan, .green]
  private static let backdropColors: [Color] = [Color(red: 0.12, green: 0.44, blue: 0.96), Color(red: 0.62, green: 0.24, blue: 0.88)]

  let kind: VisualKind, status: Binding<String>?
  @State private var step: Int
  @Environment(\.colorScheme) private var colorScheme
  nonisolated init(kind: VisualKind, status: Binding<String>?) {
    self.kind = kind; self.status = status; self._step = State(initialValue: kind.initialStep)
  }
  private var hairline: Color { colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06) }
  var body: some View {
    switch kind {
    case .primitive(let s): primitiveShapeView(s)
    case .trimRing: trimRingView
    case .canvasBars: canvasBarsView
    case .gradient(let g): gradientTileView(g)
    case .materialCard: materialCardView
    case .elevatedCard: elevatedCardView
    case .mobileSurface(let s): mobileSurfaceSwatchView(s)
    case .mobileAccent(let p, _): mobileAccentSwatchView(p)
    case .mobileStickyHeader: mobileStickyHeaderView
    case .mobileGradientOrb: mobileGradientOrbView
    }
  }
  private func tapButton<V: View>(_ action: @escaping () -> Void, @ViewBuilder label: () -> V) -> some View {
    Button(action: action, label: label).buttonStyle(.plain)
  }
  @ViewBuilder private func primitiveShapeView(_ shape: PrimitiveShapeKind) -> some View {
    switch shape {
    case .rectangle: Rectangle().fill(Color.blue).frame(width: 56, height: 40)
    case .rounded: RoundedRectangle(cornerRadius: 10).fill(Color.indigo).frame(width: 56, height: 40)
    case .circle: Circle().fill(Color.teal).frame(width: 44, height: 44)
    case .capsule: Capsule().fill(Color.orange).frame(width: 64, height: 34)
    case .ellipse: Ellipse().fill(Color.pink).frame(width: 64, height: 36)
    case .diamond: DiamondShape().fill(Color.green).frame(width: 46, height: 46)
    case .uneven:
      Group {
        if #available(macOS 14.0, iOS 17.0, *) {
          UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 4).fill(Color.purple)
        } else {
          UnevenFallbackShape(topLeading: 16, bottomLeading: 4, bottomTrailing: 16, topTrailing: 4).fill(Color.purple)
        }
      }.frame(width: 56, height: 40)
    }
  }

  private var trimRingView: some View {
    let progress = Self.trimPresets[step % Self.trimPresets.count]
    return tapButton({
      step = (step + 1) % Self.trimPresets.count
      status?.wrappedValue = "Trim: \(Int((Self.trimPresets[step] * 100).rounded()))%"
    }) {
      ZStack {
        Circle().stroke(Color.gray.opacity(0.25), lineWidth: 7)
        Circle().trim(from: 0, to: CGFloat(progress))
          .stroke(Color.blue, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
        Text(verbatim: "\(Int((progress * 100).rounded()))%").font(.system(size: 13, weight: .bold)).monospacedDigit()
      }.frame(width: 58, height: 58)
    }
  }

  private var canvasBarsView: some View {
    let shift = step % Self.canvasHeights.count
    return tapButton({
      step = (step + 1) % Self.canvasHeights.count
      status?.wrappedValue = step == 0 ? "Canvas: 8 bars" : "Canvas: 8 bars (shift \(step))"
    }) {
      Canvas { context, size in
        let barCount = Self.canvasHeights.count, gap: CGFloat = 4
        let barWidth = max(6, (size.width - gap * CGFloat(barCount + 1)) / CGFloat(barCount))
        for i in 0..<barCount {
          let idx = (i + shift) % barCount, h = max(8, (size.height - 12) * Self.canvasHeights[idx])
          let rect = CGRect(x: gap + CGFloat(i) * (barWidth + gap), y: size.height - h - 6, width: barWidth, height: h)
          context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Self.canvasColors[idx]))
        }
      }.frame(width: 132, height: 64).background(Color.gray.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
  }
  @ViewBuilder private func gradientTileView(_ grad: VisualGradientKind) -> some View {
    Group {
      switch grad {
      case .linear: LinearGradient(colors: [.blue, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
      case .radial: RadialGradient(colors: [.yellow, .orange, .red], center: .center, startRadius: 4, endRadius: 72)
      case .angular: AngularGradient(colors: [.blue, .teal, .green, .orange, .pink, .blue], center: .center)
      }
    }.frame(width: 128, height: 60).clipShape(RoundedRectangle(cornerRadius: 12))
  }
  private var materialCardView: some View {
    let all = VisualMaterialKind.allCases, active = all[step % all.count]
    let card = VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: active.rawValue).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
      Text(verbatim: "Material surface").font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
    }.padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
    return tapButton({ step = (step + 1) % all.count; status?.wrappedValue = "Material: \(all[step].rawValue)" }) {
      Group {
        switch active {
        case .ultraThin: card.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        case .regular: card.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        case .thick: card.background(.thickMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
      }
      .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.4), lineWidth: 1) }
      .padding(7).frame(width: 136, height: 66)
      .background(LinearGradient(colors: Self.backdropColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                  in: RoundedRectangle(cornerRadius: 14))
    }
  }
  private var elevatedCardView: some View {
    let translucent = step % 2 == 1
    let radius: CGFloat = translucent ? 10 : 8
    let yOffset = radius * 0.4
    let alpha: Double = translucent ? 0.40 : 0.90
    return tapButton({ step = (step + 1) % 2; status?.wrappedValue = step == 1 ? "Shadow 10pt · α 0.40" : "Shadow 8pt · α 0.90" }) {
      VStack(spacing: 1) {
        Text(verbatim: "Elevated Card").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1)
        Text(verbatim: "\(Int(radius))pt · α \(translucent ? "0.40" : "0.90")")
          .font(.system(size: 8.5)).foregroundStyle(Color.white.opacity(0.85)).monospacedDigit().lineLimit(1)
      }
      .frame(width: 88, height: 28).background(Color.indigo, in: RoundedRectangle(cornerRadius: 9))
      .opacity(alpha).shadow(color: Color.black.opacity(0.28), radius: radius, x: 0, y: yOffset)
      .padding(.bottom, yOffset * 2)
    }
  }
  private func mobileSurfaceSwatchView(_ surface: MobileSurfaceKind) -> some View {
    VStack(spacing: 4) {
      RoundedRectangle(cornerRadius: 10, style: .continuous).fill(surface.color(for: colorScheme)).frame(width: 96, height: 36)
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hairline, lineWidth: 1) }
      Text(verbatim: surface.rawValue).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    }
  }
  private func mobileAccentSwatchView(_ preset: MobileAccentPreset) -> some View {
    let selected = step % 2 == 1
    return tapButton({ step = (step + 1) % 2; status?.wrappedValue = "Accent: \(preset.rawValue) (\(step == 1 ? "Selected" : "Unselected"))" }) {
      VStack(spacing: 4) {
        ZStack {
          Circle().fill(preset.color.gradient).frame(width: 36, height: 36)
          if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) }
        }.padding(3).overlay { Circle().strokeBorder(selected ? preset.color : .clear, lineWidth: 2) }
        Text(verbatim: preset.rawValue).font(.caption.weight(selected ? .semibold : .regular))
          .foregroundStyle(selected ? .primary : .secondary).lineLimit(1)
      }
    }
  }
  private var mobileStickyHeaderView: some View {
    ZStack(alignment: .top) {
      LinearGradient(colors: [Color.blue.opacity(0.35), Color.indigo.opacity(0.22), MobileSurfaceKind.backdrop.color(for: colorScheme)],
                     startPoint: .topLeading, endPoint: .bottomTrailing)
      HStack(spacing: 6) {
        Text(verbatim: "Adaptive").font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
        Spacer(minLength: 4)
        Text(verbatim: "Grid").font(.caption2.weight(.semibold)).foregroundStyle(Color.blue)
          .padding(.horizontal, 7).padding(.vertical, 2).background(Color.blue.opacity(0.14), in: Capsule())
      }
      .padding(.horizontal, 10).padding(.vertical, 7).background(.regularMaterial)
      .overlay(alignment: .bottom) { Rectangle().fill(hairline).frame(height: 0.5) }
    }
    .frame(width: 136, height: 58).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hairline, lineWidth: 1) }
  }
  private var mobileGradientOrbView: some View {
    let all = MobileAccentPreset.allCases, preset = all[step % all.count]
    let radius: CGFloat = 8, yOffset: CGFloat = 4
    return tapButton({ step = (step + 1) % all.count; status?.wrappedValue = "Orb: \(all[step].rawValue)" }) {
      VStack(spacing: 2) {
        Image(systemName: "hand.tap").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
        Text(verbatim: "Drag / Pinch").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
      }
      .frame(width: 84, height: 32)
      .background(preset.color.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      .shadow(color: preset.color.opacity(0.28), radius: radius, x: 0, y: yOffset)
      .padding(.bottom, yOffset * 2)
    }
  }
}
