import Foundation
import CoreGraphics
import UIParity

extension ShapeSample {
  var kind: PixelShape.Kind {
    switch form {
    case .rectangle: .rectangle
    case .circular, .continuous: .roundedRectangle
    case .circle: .circle
    }
  }

  var layer: PixelShape.Paint { paint.lineWidth > 0 ? .stroke : .fill }
}

extension ShapePage {
  struct SampleError: Error, CustomStringConvertible {
    let description: String
  }

  // These frames are sampling guides, not measured layout or path parameters.
  // The only shape inputs to the analyzer are the class and the paint mode.
  func report(
    image: CGImage, scale: Double, source: ParityImageSource, platform: String? = nil,
    version: String = ProcessInfo.processInfo.operatingSystemVersionString
  ) throws -> ParityReport {
    let samples = self.samples
    var frames: [String: CGRect] = [:]
    for (i, sample) in samples.enumerated() {
      let cell = Self.cell
      let size = ShapeSample.size
      frames[sample.id] = CGRect(
        x: Double(i % 4) * cell.width + (cell.width - size.width) / 2,
        y: Double(i / 4) * cell.height + (cell.height - size.height) / 2,
        width: size.width, height: size.height)
    }
    var report = try ParityReport(
      scene: "shapes/" + rawValue, platform: platform, systemVersion: version,
      appearance: "light", imageSource: source, scale: scale,
      canvasSize: Self.size, frames: frames)
    report.inputs = ["widthPt": ShapeSample.size.width, "heightPt": ShapeSample.size.height]
    for sample in samples {
      let ink = report.probes["rectangle/black"]?.shape?.ink ?? .black
      do {
        try report.measureShape(
          sample.id, in: image, kind: sample.kind, paint: sample.layer,
          margin: Int(ceil(scale * 5)), strokeInk: ink)
      } catch {
        throw SampleError(description: "\(rawValue)/\(sample.id): \(error)")
      }
    }
    try report.validate()
    return report
  }
}
