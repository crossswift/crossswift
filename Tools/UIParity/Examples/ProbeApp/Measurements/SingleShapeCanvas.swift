import SwiftUI
import UIParity

/// Keep one immutable raster for a sweep of a chart. A second ImageRenderer pass
/// may differ at the edges, even at the same scale and origin.
struct ShapeChartSnapshot {
  let page: ShapePage
  let scale: Double
  let image: CGImage

  @MainActor
  init(page: ShapePage, scale: Double) throws {
    let renderer = ImageRenderer(content: ShapeChart(page: page).environment(\.displayScale, scale))
    renderer.scale = scale
    guard let image = renderer.cgImage else {
      throw ShapePage.SampleError(description: "Could not render the chart.")
    }
    self.page = page
    self.scale = scale
    self.image = image
  }
}

/// Preview one cell. Measure the corresponding crop of the complete chart so the
/// renderer sees the original position, canvas size and compositing context.
struct SingleShapeCanvas: View {
  let sample: ShapeSample
  private let page: ShapePage
  private let origin: CGPoint

  init(page: ShapePage, index: Int) {
    self.page = page
    sample = page.samples[index]
    origin = CGPoint(
      x: Double(index % 4) * ShapePage.cell.width, y: Double(index / 4) * ShapePage.cell.height)
  }

  var body: some View {
    ShapeSpecimen(sample: sample)
      .parityProbe("shape")
      .frame(width: ShapePage.cell.width, height: ShapePage.cell.height)
      .background(Color.white)
      .environment(\.colorScheme, .light)
  }

  @discardableResult
  func measure(_ chart: ShapeChartSnapshot, into report: inout ParityReport) throws -> CGImage {
    let rect = CGRect(origin: origin, size: ShapePage.cell)
      .applying(CGAffineTransform(scaleX: report.scale, y: report.scale))
    guard chart.page == page, chart.scale == report.scale, report.imageSource == .offscreen,
      rect == rect.integral, let image = chart.image.cropping(to: rect)
    else {
      throw ShapePage.SampleError(description: "Incompatible chart for \(sample.id).")
    }
    try report.measureShape(
      "shape", in: image, kind: sample.kind, paint: sample.layer, margin: Int(ceil(report.scale * 5)))
    report.inputs = [
      "widthPt": ShapeSample.size.width, "heightPt": ShapeSample.size.height,
      "chartOriginXPt": origin.x, "chartOriginYPt": origin.y,
      "lineWidthPt": sample.paint.lineWidth, "paint/" + sample.paint.rawValue: 1,
    ]
    if sample.kind == .roundedRectangle {
      report.inputs?["radiusPt"] = sample.radius
      report.inputs?["continuous"] = sample.form == .continuous ? 1 : 0
    }
    return image
  }
}
