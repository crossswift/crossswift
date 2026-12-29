import Foundation
import ImageIO
import UIParity

/// Load a directory of desktop charts or the exported attachments of one Apple test run.
/// Use the scale reported by the host, never resize the incoming PNGs.
@main
struct AnalyzeShapes {
  private static let usage = """
    Usage: AnalyzeShapes <capture-dir> <output-dir> <platform> <os-version> <display-scale> [geometry-scale]
           AnalyzeShapes check <measurement-dir>
           AnalyzeShapes compare <reference-dir> <actual-dir> <output.csv>
    Example: AnalyzeShapes raw measurements Windows 10.0.26300 1.5
    """

  static func main() {
    do {
      try analyze(Array(CommandLine.arguments.dropFirst()))
    } catch {
      FileHandle.standardError.write(Data("AnalyzeShapes: \(error)\n".utf8))
      exit(2)
    }
  }

  private struct Export: Decodable {
    struct Attachment: Decodable {
      let suggestedHumanReadableName: String
      let exportedFileName: String
    }
    let attachments: [Attachment]
  }

  private static func analyze(_ args: [String]) throws {
    if args.count == 2 && args[0] == "check" {
      let checks = try shapeChecks(in: args[1])
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      FileHandle.standardOutput.write(try encoder.encode(checks) + Data([0x0A]))
      if checks.contains(where: { !$0.passed }) { exit(1) }
      return
    }
    if args.count == 4 && args[0] == "compare" {
      try compare(reference: args[1], actual: args[2], path: args[3])
      return
    }
    guard (5...6).contains(args.count), let display = Double(args[4]), display > 0, display <= 16,
      let geometry = Double(args.count == 6 ? args[5] : "1"), (1...3).contains(geometry)
    else {
      throw ShapePage.SampleError(description: usage)
    }
    let scale = display * geometry
    let input = URL(fileURLWithPath: args[0], isDirectory: true)
    let output = URL(fileURLWithPath: args[1], isDirectory: true)
    let files = FileManager.default
    let manifest = input.appendingPathComponent("manifest.json")
    var names: [String: URL] = [:]
    if files.fileExists(atPath: manifest.path) {
      let exports = try JSONDecoder().decode([Export].self, from: Data(contentsOf: manifest))
      for entry in exports.flatMap(\.attachments) where entry.exportedFileName.hasSuffix(".png") {
        let file = input.appendingPathComponent(entry.exportedFileName)
        guard file.standardizedFileURL.deletingLastPathComponent() == input.standardizedFileURL,
          let label = entry.suggestedHumanReadableName.split(separator: "_").first
        else { continue }
        let name = String(label)
        if name.hasPrefix("corners-") || name.hasPrefix("paint-") {
          guard names.updateValue(file, forKey: name) == nil else {
            throw ShapePage.SampleError(description: "Ambiguous capture \(name)")
          }
        }
      }
    }

    try files.createDirectory(at: output, withIntermediateDirectories: true)
    func load(_ name: String) throws -> (Data, CGImage) {
      let url = names[name] ?? input.appendingPathComponent(name + ".png")
      let png = try Data(contentsOf: url)
      guard let source = CGImageSourceCreateWithData(png as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { throw ShapePage.SampleError(description: "Unreadable image \(url.lastPathComponent)") }
      return (png, image)
    }

    var rows = [ShapePage.header]
    var black: PixelShape.RGB?
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    for page in ShapePage.allCases {
      let scaleFile = input.appendingPathComponent(page.rawValue + "-scale.json")
      if files.fileExists(atPath: scaleFile.path) {
        let declared = try JSONDecoder().decode([String: Double].self, from: Data(contentsOf: scaleFile))
        guard declared["displayScale"] == display, declared["geometryScale"] == geometry else {
          throw ShapePage.SampleError(description: "Host scale does not match \(scaleFile.lastPathComponent)")
        }
      }
      var first: ParityReport?
      var firstImage: CGImage?
      for suffix in ["screen-0", "screen-1", "screen-2", "offscreen"] {
        let name = page.rawValue + "-" + suffix
        let offscreen = suffix == "offscreen"
        if offscreen && names[name] == nil
          && !files.fileExists(atPath: input.appendingPathComponent(name + ".png").path)
        { continue }
        let (data, image) = try load(name)
        var report = try page.report(
          image: image, scale: scale, source: offscreen ? .offscreen : .screenshot,
          platform: args[2], version: args[3])
        report.inputs?["displayScale"] = display
        report.inputs?["geometryScale"] = geometry
        if let first, let firstImage, !offscreen {
          let diff = try PixelMeasurements.difference(reference: firstImage, actual: image)
          guard first == report, diff.isIdentical else {
            throw ShapePage.SampleError(description: "Unstable \(name): \(diff.changedPixels) changed pixels")
          }
        }
        if first == nil || offscreen {
          if !offscreen {
            if page == .paint {
              black = report.probes["rectangle/black"]?.shape?.ink
              guard let blue = report.probes["rectangle/blue"]?.shape?.ink, blue.blue > blue.red else {
                throw ShapePage.SampleError(description: "Missing blue swatch in \(name)")
              }
            } else if report.probes.values.contains(where: { $0.shape?.ink != black }) {
              throw ShapePage.SampleError(description: "Unexpected fill in monochrome corner chart")
            }
            rows += try page.csv(report, displayScale: display, geometryScale: geometry)
            first = report
            firstImage = image
          }
          let pairs = try page.differences(in: image, scale: scale)
          try encoder.encode(pairs).write(
            to: output.appendingPathComponent(name + "-pairs.json"), options: .atomic)
        }
        try data.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
        try report.jsonData().write(to: output.appendingPathComponent(name + ".json"), options: .atomic)
        print("\(args[2]) \(name) · \(image.width)×\(image.height) · \(report.probes.count) measurements")
      }
    }
    try (rows.joined(separator: "\n") + "\n").write(
      to: output.appendingPathComponent("measurements.csv"), atomically: true, encoding: .utf8)
  }

  static func chart(_ page: ShapePage, in root: String) throws -> (ParityReport, CGImage) {
    let base = URL(fileURLWithPath: root).appendingPathComponent(page.rawValue + "-screen-0")
    let report = try JSONDecoder().decode(
      ParityReport.self, from: Data(contentsOf: base.appendingPathExtension("json")))
    try report.validate()
    guard let source = CGImageSourceCreateWithURL(base.appendingPathExtension("png") as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
      report.scene == "shapes/" + page.rawValue, report.imageSource == .screenshot,
      report.canvasSize == ShapePage.size,
      Double(image.width) == ShapePage.size.width * report.scale,
      Double(image.height) == ShapePage.size.height * report.scale
    else { throw ShapePage.SampleError(description: "Incompatible capture at \(base.path)") }
    return (report, image)
  }

  /// Emit one row per cell. Require the original captures and consistent scene metadata.
  private static func compare(reference: String, actual: String, path: String) throws {
    var rows = ["chart,id,widthPx,heightPx,changedPixels,maxChannelDelta,meanMaxChannelDelta"]
    for page in ShapePage.allCases {
      let (a, left) = try chart(page, in: reference)
      let (b, right) = try chart(page, in: actual)
      guard a.scale == b.scale else { throw ParityError.imageSizeMismatch }
      guard a.appearance == b.appearance, a.framework == b.framework else {
        throw ShapePage.SampleError(description: "Appearance or UI framework mismatch")
      }
      let w = ShapePage.cell.width * a.scale
      let h = ShapePage.cell.height * a.scale
      for (i, sample) in page.samples.enumerated() {
        let rect = CGRect(x: Double(i % 4) * w, y: Double(i / 4) * h, width: w, height: h)
        let diff = try PixelMeasurements.difference(
          reference: left, actual: right, referenceRegion: rect, actualRegion: rect)
        rows.append([
          page.rawValue, sample.id, String(diff.width), String(diff.height),
          String(diff.changedPixels), String(diff.maximumChannelDelta), String(diff.meanMaximumChannelDelta),
        ].joined(separator: ","))
      }
    }
    try (rows.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
  }
}
