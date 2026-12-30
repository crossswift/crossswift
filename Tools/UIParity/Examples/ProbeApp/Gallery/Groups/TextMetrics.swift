import SwiftUI

/// Atomic desktop text metrics page measuring genuine SwiftUI `Text` size and weight
/// progressions with the shared sample string `"Hgx 18"` across 16 single-variable cells.
/// Light and dark appearances share this single template and view implementation.
enum GalleryTextMetricsGroup: GalleryGroup {
  static let groupID = "content"
  static let sampleText = "Hgx 18"

  static let templates: [GalleryPageTemplate] = [
    desktopTextMetricsTemplate,
  ]

  private static let typographyPlanIDs = ["desktop/text-labels/typography/default"]

  private static let samples: [TextMetricSample] = [
    // Cells 1...8: size ramp at regular weight (9, 11, 12, 13, 14, 15, 17, 20 pt)
    TextMetricSample(ramp: .size, pointSize: 9, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 11, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 12, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 13, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 14, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 15, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 17, weight: .regular),
    TextMetricSample(ramp: .size, pointSize: 20, weight: .regular),
    // Cells 9...16: weight ramp at 13 pt (paired with cell 4's 13 pt regular baseline)
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .ultraLight),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .thin),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .light),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .medium),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .semibold),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .bold),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .heavy),
    TextMetricSample(ramp: .weight, pointSize: 13, weight: .black),
  ]

  private static let desktopTextMetricsTemplate = GalleryPageTemplate(
    slug: "desktop-text-metrics",
    title: "Desktop Text Metrics",
    platform: .desktop,
    category: .content,
    specimens: samples.map(makeSpecimen)
  )

  private static func makeSpecimen(_ sample: TextMetricSample) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: "text",
      styleName: sample.styleName,
      initialValueDescription: sample.initialValueDescription
    ) { _ in
      AnyView(TextMetricsSpecimenView(sample: sample))
    }
    return GallerySpecimen(
      id: sample.specimenID,
      platform: .desktop,
      category: .content,
      variant: sample.variant,
      state: sample.state,
      title: sample.title,
      summary: sample.summary,
      planIDs: typographyPlanIDs,
      control: .custom(spec)
    )
  }
}

// MARK: - Atomic Text Metric Models

private enum TextMetricRamp: String, Sendable {
  case size
  case weight

  var summaryLabel: String {
    switch self {
    case .size: "size ramp"
    case .weight: "weight ramp"
    }
  }
}

private enum TextMetricWeight: String, Sendable {
  case ultraLight
  case thin
  case light
  case regular
  case medium
  case semibold
  case bold
  case heavy
  case black

  var fontWeight: Font.Weight {
    switch self {
    case .ultraLight: .ultraLight
    case .thin: .thin
    case .light: .light
    case .regular: .regular
    case .medium: .medium
    case .semibold: .semibold
    case .bold: .bold
    case .heavy: .heavy
    case .black: .black
    }
  }
}

private struct TextMetricSample: Sendable {
  let ramp: TextMetricRamp
  let pointSize: Int
  let weight: TextMetricWeight

  var specimenID: String {
    "desktop.text.metrics.\(ramp.rawValue).\(pointSize)pt.\(weight.rawValue)"
  }

  var variant: String {
    "text.metrics.\(ramp.rawValue)"
  }

  var state: String {
    "\(pointSize)pt.\(weight.rawValue)"
  }

  var title: String {
    "\(pointSize)pt \(weight.rawValue)"
  }

  var styleName: String {
    "system;size:\(pointSize)pt;weight:\(weight.rawValue)"
  }

  var initialValueDescription: String {
    "System \(pointSize)pt \(weight.rawValue)"
  }

  var summary: String {
    "Desktop atomic Text (\"\(GalleryTextMetricsGroup.sampleText)\") at \(pointSize)pt system \(weight.rawValue) weight (\(ramp.summaryLabel))"
  }
}

// MARK: - Specimen View

private struct TextMetricsSpecimenView: View {
  let sample: TextMetricSample

  nonisolated init(sample: TextMetricSample) {
    self.sample = sample
  }

  var body: some View {
    Text(verbatim: GalleryTextMetricsGroup.sampleText)
      .font(.system(size: CGFloat(sample.pointSize), weight: sample.weight.fontWeight))
      .foregroundStyle(.primary)
      .lineLimit(1)
  }
}
