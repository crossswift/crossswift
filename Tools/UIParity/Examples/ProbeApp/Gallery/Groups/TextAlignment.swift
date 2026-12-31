import SwiftUI

/// Atomic desktop Text alignment, baseline, script, wrapping, spacing, kerning, truncation,
/// and font-design specimens (3 templates, 48 specimens total).
/// Light and dark appearances share these templates with default `.primary` foreground and no
/// fixed cell backgrounds.
enum GalleryTextAlignmentGroup: GalleryGroup {
  static let groupID = "content"

  static let templates: [GalleryPageTemplate] = [
    desktopTextAlignmentTemplate,
    desktopTextWrappingTemplate,
    desktopTextTailTemplate,
  ]

  private static let typographyPlanIDs = ["desktop/text-labels/typography/default"]
  private static let alignmentSampleText = "Hgx 18"

  // Keep each capped example next to its unbounded reference.
  private static let desktopTextTailTemplate = GalleryPageTemplate(
    slug: "desktop-text-tail",
    title: "Desktop Multiline Truncation",
    platform: .desktop,
    category: .content,
    specimens: TailSample.allCases.flatMap { sample in
      [nil, 2].map { limit in
        let state = limit == nil ? "full" : "twoLines"
        return TextAlignmentRow(
          id: "desktop.text.tail.\(sample.rawValue).\(state)",
          variant: "text.tail.\(sample.rawValue)",
          state: state,
          title: "\(sample.rawValue) / \(state)",
          summary: "124pt multiline tail, \(sample.rawValue), \(state)",
          styleName: "13pt;width:124;tail:\(state)",
          kind: .tail(sample, limit)
        ).build(planIDs: typographyPlanIDs)
      }
    }
  )

  // MARK: - Template 1: Desktop Text Alignment (16 cells)

  private static let desktopTextAlignmentTemplate = GalleryPageTemplate(
    slug: "desktop-text-alignment",
    title: "Desktop Text Alignment",
    platform: .desktop,
    category: .content,
    specimens: makeAlignmentSpecimens()
  )

  private static func makeAlignmentSpecimens() -> [GallerySpecimen] {
    let frameAlignedRows: [TextAlignmentRow] = FrameAlignmentPreset.allCases.map { preset in
      TextAlignmentRow(
        id: "desktop.text.alignment.frame.\(preset.token)",
        variant: "text.alignment.frame",
        state: preset.token,
        title: preset.title,
        summary: "13pt regular \"\(alignmentSampleText)\" in 120x60pt frame with .\(preset.token) alignment",
        styleName: "13pt.regular;frame:120x60;align:\(preset.token)",
        kind: .frameAlignment(preset)
      )
    }

    let atomicRows: [TextAlignmentRow] = [
      TextAlignmentRow(
        id: "desktop.text.alignment.baseline.firstMixedSize",
        variant: "text.alignment.baseline",
        state: "firstTextBaseline",
        title: "First Baseline",
        summary: "Mixed-size HStack(alignment: .firstTextBaseline, spacing: 6) with 11pt regular \"Hgx 18\" and 24pt regular \"Hgx\"",
        styleName: "11pt+24pt.regular;hstack:firstTextBaseline;spacing:6",
        kind: .mixedSizeBaseline(.first)
      ),
      TextAlignmentRow(
        id: "desktop.text.alignment.baseline.lastMixedSize",
        variant: "text.alignment.baseline",
        state: "lastTextBaseline",
        title: "Last Baseline",
        summary: "Mixed-size HStack(alignment: .lastTextBaseline, spacing: 6) with 11pt regular \"Hgx 18\" and 24pt regular \"Hgx\"",
        styleName: "11pt+24pt.regular;hstack:lastTextBaseline;spacing:6",
        kind: .mixedSizeBaseline(.last)
      ),
      TextAlignmentRow(
        id: "desktop.text.alignment.baseline.twoLineComparison",
        variant: "text.alignment.baseline",
        state: "twoLineFirstVsLast",
        title: "Two-Line Baselines",
        summary: "Side-by-side 13pt regular 2-line baseline comparison: left HStack(.firstTextBaseline) vs right HStack(.lastTextBaseline) pairing \"Hg\" with \"Hgx\\n18\"",
        styleName: "13pt.regular;twoLine:firstVsLastBaseline;spacing:4/16",
        kind: .twoLineBaselineComparison
      ),
      TextAlignmentRow(
        id: "desktop.text.alignment.line.noDescender",
        variant: "text.alignment.lineMetrics",
        state: "noDescender",
        title: "No Descender",
        summary: "Single-line 13pt regular text without descenders: \"HXM 18\"",
        styleName: "13pt.regular;singleLine;noDescender",
        kind: .singleLine("HXM 18")
      ),
      TextAlignmentRow(
        id: "desktop.text.alignment.line.withDescender",
        variant: "text.alignment.lineMetrics",
        state: "withDescender",
        title: "With Descender",
        summary: "Single-line 13pt regular text with descenders: \"Hgypq 18\"",
        styleName: "13pt.regular;singleLine;withDescender",
        kind: .singleLine("Hgypq 18")
      ),
      TextAlignmentRow(
        id: "desktop.text.alignment.script.chinese",
        variant: "text.alignment.script",
        state: "chinese",
        title: "Pure Chinese",
        summary: "Single-line 13pt regular pure Chinese text: \"中文排版测试\"",
        styleName: "13pt.regular;singleLine;script:cjk",
        kind: .singleLine("中文排版测试")
      ),
      TextAlignmentRow(
        id: "desktop.text.alignment.script.cjkLatin",
        variant: "text.alignment.script",
        state: "cjkLatin",
        title: "CJK + Latin",
        summary: "Single-line 13pt regular mixed CJK and Latin text: \"中文 Hgx 18\"",
        styleName: "13pt.regular;singleLine;script:cjk+latin",
        kind: .singleLine("中文 Hgx 18")
      ),
    ]

    return (frameAlignedRows + atomicRows).map { $0.build(planIDs: typographyPlanIDs) }
  }

  // MARK: - Template 2: Desktop Text Wrapping (16 cells)

  private static let desktopTextWrappingTemplate = GalleryPageTemplate(
    slug: "desktop-text-wrapping",
    title: "Desktop Text Wrapping",
    platform: .desktop,
    category: .content,
    specimens: makeWrappingSpecimens()
  )

  private static func makeWrappingSpecimens() -> [GallerySpecimen] {
    let multilineRows: [TextAlignmentRow] = MultilineAlignmentPreset.allCases.map { preset in
      TextAlignmentRow(
        id: "desktop.text.wrapping.multiline.\(preset.token)",
        variant: "text.wrapping.multilineAlignment",
        state: preset.token,
        title: "Multiline \(preset.title)",
        summary: "13pt regular explicit 3-line \"Hg\\nHgx 18\\nHgx 18 aligned\" in 124pt width with .multilineTextAlignment(.\(preset.token))",
        styleName: "13pt.regular;width:124;multilineTextAlignment:\(preset.token)",
        kind: .multilineAlignment(preset)
      )
    }

    let lineSpacingValues: [(token: String, label: String, value: CGFloat)] = [
      ("0pt", "0pt", 0),
      ("2pt", "2pt", 2),
      ("5pt", "5pt", 5),
    ]
    let lineSpacingRows: [TextAlignmentRow] = lineSpacingValues.map { item in
      TextAlignmentRow(
        id: "desktop.text.wrapping.lineSpacing.\(item.token)",
        variant: "text.wrapping.lineSpacing",
        state: item.token,
        title: "Line Spacing \(item.label)",
        summary: "13pt regular explicit 3-line \"Line one Hgx\\nLine two 18\\nLine three\" in 124pt width with .lineSpacing(\(item.label))",
        styleName: "13pt.regular;width:124;lineSpacing:\(item.label)",
        kind: .lineSpacing(item.value)
      )
    }

    let kerningValues: [(token: String, label: String, value: CGFloat)] = [
      ("neg0_5", "-0.5pt", -0.5),
      ("0", "0pt", 0),
      ("2", "2.0pt", 2.0),
    ]
    let kerningRows: [TextAlignmentRow] = kerningValues.map { item in
      TextAlignmentRow(
        id: "desktop.text.wrapping.kerning.\(item.token)",
        variant: "text.wrapping.kerning",
        state: item.token,
        title: "Kerning \(item.label)",
        summary: "13pt regular 2-line \"Hgx 18 text\\nAlpha beta\" in 124pt width with .kerning(\(item.label))",
        styleName: "13pt.regular;width:124;kerning:\(item.label)",
        kind: .kerning(item.value)
      )
    }

    let truncationRows: [TextAlignmentRow] = TruncationPreset.allCases.map { preset in
      TextAlignmentRow(
        id: "desktop.text.wrapping.truncation.\(preset.token)",
        variant: "text.wrapping.truncation",
        state: preset.token,
        title: "Truncate \(preset.title)",
        summary: "13pt regular \"Alpha beta gamma delta 18\" in 124pt width with .lineLimit(1) and .truncationMode(.\(preset.token))",
        styleName: "13pt.regular;width:124;lineLimit:1;truncationMode:\(preset.token)",
        kind: .truncation(preset)
      )
    }

    let wrapLimitRows: [TextAlignmentRow] = [
      TextAlignmentRow(
        id: "desktop.text.wrapping.wrap.unlimited",
        variant: "text.wrapping.lineLimit",
        state: "unlimited",
        title: "Auto Wrap",
        summary: "13pt regular \"Pack one two three four five six seven eight\" in 124pt width with .lineLimit(nil) automatic wrapping",
        styleName: "13pt.regular;width:124;lineLimit:nil",
        kind: .autoWrap(lineLimit: nil)
      ),
      TextAlignmentRow(
        id: "desktop.text.wrapping.wrap.lineLimit2",
        variant: "text.wrapping.lineLimit",
        state: "lineLimit2",
        title: "Line Limit 2",
        summary: "13pt regular \"Pack one two three four five six seven eight\" in 124pt width with .lineLimit(2)",
        styleName: "13pt.regular;width:124;lineLimit:2",
        kind: .autoWrap(lineLimit: 2)
      ),
    ]

    let fontDesignRows: [TextAlignmentRow] = FontDesignPreset.allCases.map { preset in
      TextAlignmentRow(
        id: "desktop.text.wrapping.design.\(preset.token)",
        variant: "text.wrapping.fontDesign",
        state: preset.token,
        title: preset.title,
        summary: "13pt regular \(preset.summaryDesign) \"iiil1 1118\\nWWWM8 0088\" in 124pt width",
        styleName: "13pt.regular;width:124;design:\(preset.token)",
        kind: .fontDesign(preset)
      )
    }

    return (
      multilineRows
        + lineSpacingRows
        + kerningRows
        + truncationRows
        + wrapLimitRows
        + fontDesignRows
    ).map { $0.build(planIDs: typographyPlanIDs) }
  }
}

// MARK: - Composable Models

private struct TextAlignmentRow: Sendable {
  let id: String
  let variant: String
  let state: String
  let title: String
  let summary: String
  let styleName: String
  let kind: TextAlignmentSpecimenKind

  func build(planIDs: [String]) -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(
      controlKind: "text",
      styleName: styleName
    ) { _ in
      AnyView(TextAlignmentSpecimenView(kind: viewKind))
    }
    return GallerySpecimen(
      id: id,
      platform: .desktop,
      category: .content,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      planIDs: planIDs,
      control: .custom(spec)
    )
  }
}

private enum FrameAlignmentPreset: CaseIterable, Sendable {
  case topLeading
  case top
  case topTrailing
  case leading
  case center
  case trailing
  case bottomLeading
  case bottom
  case bottomTrailing

  var token: String {
    switch self {
    case .topLeading: "topLeading"
    case .top: "top"
    case .topTrailing: "topTrailing"
    case .leading: "leading"
    case .center: "center"
    case .trailing: "trailing"
    case .bottomLeading: "bottomLeading"
    case .bottom: "bottom"
    case .bottomTrailing: "bottomTrailing"
    }
  }

  var title: String {
    switch self {
    case .topLeading: "Top Leading"
    case .top: "Top"
    case .topTrailing: "Top Trailing"
    case .leading: "Leading"
    case .center: "Center"
    case .trailing: "Trailing"
    case .bottomLeading: "Bottom Leading"
    case .bottom: "Bottom"
    case .bottomTrailing: "Bottom Trailing"
    }
  }

  var swiftUIValue: Alignment {
    switch self {
    case .topLeading: .topLeading
    case .top: .top
    case .topTrailing: .topTrailing
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    case .bottomLeading: .bottomLeading
    case .bottom: .bottom
    case .bottomTrailing: .bottomTrailing
    }
  }
}

private enum BaselineAlignmentPreset: Sendable {
  case first
  case last

  var swiftUIValue: VerticalAlignment {
    switch self {
    case .first: .firstTextBaseline
    case .last: .lastTextBaseline
    }
  }
}

private enum MultilineAlignmentPreset: CaseIterable, Sendable {
  case leading
  case center
  case trailing

  var token: String {
    switch self {
    case .leading: "leading"
    case .center: "center"
    case .trailing: "trailing"
    }
  }

  var title: String {
    switch self {
    case .leading: "Leading"
    case .center: "Center"
    case .trailing: "Trailing"
    }
  }

  var swiftUIValue: TextAlignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}

private enum TruncationPreset: CaseIterable, Sendable {
  case head
  case middle
  case tail

  var token: String {
    switch self {
    case .head: "head"
    case .middle: "middle"
    case .tail: "tail"
    }
  }

  var title: String {
    switch self {
    case .head: "Head"
    case .middle: "Middle"
    case .tail: "Tail"
    }
  }

  var swiftUIValue: Text.TruncationMode {
    switch self {
    case .head: .head
    case .middle: .middle
    case .tail: .tail
    }
  }
}

private enum FontDesignPreset: CaseIterable, Sendable {
  case proportional
  case monospaced

  var token: String {
    switch self {
    case .proportional: "default"
    case .monospaced: "monospaced"
    }
  }

  var title: String {
    switch self {
    case .proportional: "System Default"
    case .monospaced: "Monospaced"
    }
  }

  var summaryDesign: String {
    switch self {
    case .proportional: "system default proportional font (design: .default)"
    case .monospaced: "monospaced font (design: .monospaced)"
    }
  }

  var swiftUIValue: Font.Design {
    switch self {
    case .proportional: .default
    case .monospaced: .monospaced
    }
  }
}

private enum TailSample: String, CaseIterable, Sendable {
  case rich, hardBreak, blank, crlf, mixedSize, mixedDesign, fallback, styledBreak

  var label: Text {
    switch self {
    case .rich:
      return Text(verbatim: "Pack one two three ")
        + Text(verbatim: "four five six seven eight").foregroundColor(.blue).bold()
    case .hardBreak:
      return Text(verbatim: "Header\nAlpha beta\nGamma")
    case .blank:
      return Text(verbatim: "Header\n\nFooter")
    case .crlf:
      return Text(verbatim: "First\r\nSecond\r\nThird")
    case .mixedSize:
      return Text(verbatim: "Small text\n")
        + Text(verbatim: "Large label").font(.system(size: 18, weight: .bold))
        + Text(verbatim: "\nSmall again")
    case .mixedDesign:
      return Text(verbatim: "Proportional\n")
        + Text(verbatim: "Mono 12345 67 89").font(.system(size: 13, design: .monospaced))
    case .fallback:
      return Text(verbatim: "Hello 世界\n字体 ABC 中文\nTail")
    case .styledBreak:
      return Text(verbatim: "Heading\n").bold()
        + Text(verbatim: "Blue italic ").foregroundColor(.blue).italic()
        + Text(verbatim: "\nHidden")
    }
  }
}

private enum TextAlignmentSpecimenKind: Sendable {
  case frameAlignment(FrameAlignmentPreset)
  case mixedSizeBaseline(BaselineAlignmentPreset)
  case twoLineBaselineComparison
  case singleLine(String)
  case multilineAlignment(MultilineAlignmentPreset)
  case lineSpacing(CGFloat)
  case kerning(CGFloat)
  case truncation(TruncationPreset)
  case autoWrap(lineLimit: Int?)
  case tail(TailSample, Int?)
  case fontDesign(FontDesignPreset)
}

// MARK: - Specimen View

private struct TextAlignmentSpecimenView: View {
  private static let alignmentBoxSize = CGSize(width: 120, height: 60)
  private static let wrappingWidth: CGFloat = 124

  let kind: TextAlignmentSpecimenKind

  nonisolated init(kind: TextAlignmentSpecimenKind) {
    self.kind = kind
  }

  private var standardFont: Font {
    .system(size: 13, weight: .regular)
  }

  var body: some View {
    switch kind {
    case .frameAlignment(let preset):
      Text(verbatim: "Hgx 18")
        .font(standardFont)
        .frame(
          width: Self.alignmentBoxSize.width,
          height: Self.alignmentBoxSize.height,
          alignment: preset.swiftUIValue
        )

    case .mixedSizeBaseline(let baseline):
      HStack(alignment: baseline.swiftUIValue, spacing: 6) {
        Text(verbatim: "Hgx 18")
          .font(.system(size: 11, weight: .regular))
          .lineLimit(1)
        Text(verbatim: "Hgx")
          .font(.system(size: 24, weight: .regular))
          .lineLimit(1)
      }

    case .twoLineBaselineComparison:
      HStack(alignment: .center, spacing: 16) {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text(verbatim: "Hg")
            .font(standardFont)
            .lineLimit(1)
          Text(verbatim: "Hgx\n18")
            .font(standardFont)
            .multilineTextAlignment(.leading)
        }
        HStack(alignment: .lastTextBaseline, spacing: 4) {
          Text(verbatim: "Hg")
            .font(standardFont)
            .lineLimit(1)
          Text(verbatim: "Hgx\n18")
            .font(standardFont)
            .multilineTextAlignment(.leading)
        }
      }

    case .singleLine(let text):
      Text(verbatim: text)
        .font(standardFont)
        .lineLimit(1)

    case .multilineAlignment(let preset):
      Text(verbatim: "Hg\nHgx 18\nHgx 18 aligned")
        .font(standardFont)
        .multilineTextAlignment(preset.swiftUIValue)
        .frame(width: Self.wrappingWidth, alignment: .center)

    case .lineSpacing(let spacing):
      Text(verbatim: "Line one Hgx\nLine two 18\nLine three")
        .font(standardFont)
        .lineSpacing(spacing)
        .multilineTextAlignment(.leading)
        .frame(width: Self.wrappingWidth, alignment: .leading)

    case .kerning(let amount):
      Text(verbatim: "Hgx 18 text\nAlpha beta")
        .font(standardFont)
        .kerning(amount)
        .multilineTextAlignment(.leading)
        .frame(width: Self.wrappingWidth, alignment: .leading)

    case .truncation(let preset):
      Text(verbatim: "Alpha beta gamma delta 18")
        .font(standardFont)
        .lineLimit(1)
        .truncationMode(preset.swiftUIValue)
        .frame(width: Self.wrappingWidth, alignment: .leading)

    case .tail(let sample, let limit):
      sample.label
        .font(standardFont)
        .multilineTextAlignment(.leading)
        .lineLimit(limit)
        .truncationMode(.tail)
        .frame(width: Self.wrappingWidth, alignment: .leading)

    case .autoWrap(let limit):
      Text(verbatim: "Pack one two three four five six seven eight")
        .font(standardFont)
        .multilineTextAlignment(.leading)
        .lineLimit(limit)
        .frame(width: Self.wrappingWidth, alignment: .leading)

    case .fontDesign(let preset):
      Text(verbatim: "iiil1 1118\nWWWM8 0088")
        .font(.system(size: 13, weight: .regular, design: preset.swiftUIValue))
        .multilineTextAlignment(.leading)
        .frame(width: Self.wrappingWidth, alignment: .leading)
    }
  }
}
