import CoreGraphics
import Foundation

/// A frame is in canvas-local points. Sampling regions are in original bitmap pixels.
public struct ParityProbe: Equatable, Codable, Sendable {
  public let frame: CGRect
  public fileprivate(set) var color: PixelColor?
  public fileprivate(set) var colorRegion: CGRect?
  public fileprivate(set) var line: PixelLine?
  public fileprivate(set) var lineRegion: CGRect?
  public fileprivate(set) var shape: PixelShape?
  public fileprivate(set) var shapeRegion: CGRect?
}

public enum ParityError: Error, Equatable, Sendable {
  case unsupportedSchema(Int)
  case invalidMetadata
  case noProbes
  case duplicateProbe(String)
  case missingProbe(String)
  case invalidProbe(String)
  case invalidSampleRegion(String)
  case imageSizeMismatch
}

/// The application supplies the pixels. The SDK never captures the user's screen.
public enum ParityImageSource: String, Codable, Sendable {
  case unspecified, offscreen, screenshot
}

/// A measurement of one named scene. IDs identify instances, not framework types or labels.
public struct ParityReport: Equatable, Codable, Sendable {
  public let schemaVersion: Int
  public let scene: String
  public let framework: String
  public let platform: String
  public let systemVersion: String
  public let appearance: String
  public let imageSource: ParityImageSource
  public let scale: Double
  public let canvasSize: CGSize
  /// Optional experimental inputs, kept separate from observed values. Include units in the keys.
  public var inputs: [String: Double]?
  public private(set) var probes: [String: ParityProbe]

  /// Frames from any adapter must use the same top-left origin, with y increasing downwards.
  public init(
    scene: String, framework: String = "swiftui", platform: String? = nil,
    systemVersion: String = ProcessInfo.processInfo.operatingSystemVersionString,
    appearance: String = "unspecified", imageSource: ParityImageSource = .unspecified,
    scale: Double, canvasSize: CGSize,
    frames: [String: CGRect]
  ) throws {
    schemaVersion = 1
    self.scene = scene
    self.framework = framework
    #if os(iOS)
      self.platform = platform ?? "iOS"
    #else
      self.platform = platform ?? "macOS"
    #endif
    self.systemVersion = systemVersion
    self.appearance = appearance
    self.imageSource = imageSource
    self.scale = scale
    self.canvasSize = canvasSize
    probes = frames.mapValues { ParityProbe(frame: $0) }
    try validate()
  }

  public func validate() throws {
    guard schemaVersion == 1 else { throw ParityError.unsupportedSchema(schemaVersion) }
    guard
      [scene, framework, platform, systemVersion, appearance].allSatisfy({
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }), scale > 0, scale.isFinite, canvasSize.width > 0, canvasSize.height > 0,
      (canvasSize.width * scale).isFinite, (canvasSize.height * scale).isFinite
    else { throw ParityError.invalidMetadata }
    guard !probes.isEmpty else { throw ParityError.noProbes }
    if let inputs, !inputs.allSatisfy({ !$0.key.isEmpty && $0.value.isFinite }) {
      throw ParityError.invalidMetadata
    }
    for (id, probe) in probes {
      let rect = probe.frame
      guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        rect.size.width >= 0, rect.size.height >= 0,
        [rect.origin.x, rect.origin.y, rect.maxX, rect.maxY].allSatisfy(\.isFinite),
        (probe.color != nil) == (probe.colorRegion != nil),
        (probe.line != nil) == (probe.lineRegion != nil),
        (probe.shape != nil) == (probe.shapeRegion != nil)
      else { throw ParityError.invalidProbe(id) }
      if let color = probe.color {
        guard
          [color.red, color.green, color.blue, color.alpha].allSatisfy({ (0...255).contains($0) })
        else { throw ParityError.invalidProbe(id) }
      }
      if let line = probe.line, let region = probe.lineRegion {
        let horizontal = line.axis == .horizontal
        let span = horizontal ? region.height : region.width
        let start = horizontal ? region.minY : region.minX
        guard Double(line.brightness.count) == span, line.thickness > 0, line.thickness <= span,
          line.brightness.allSatisfy({ (0...1).contains($0) }),
          line.center >= start, line.center < start + span
        else { throw ParityError.invalidProbe(id) }
      }
      if let shape = probe.shape, let region = probe.shapeRegion, !shape.isValid(in: region) {
        throw ParityError.invalidProbe(id)
      }
      for region in [probe.colorRegion, probe.lineRegion, probe.shapeRegion].compactMap({ $0 }) {
        guard region.size.width > 0, region.size.height > 0, region.minX >= 0, region.minY >= 0,
          region == region.integral, region.maxX <= (canvasSize.width * scale).rounded(),
          region.maxY <= (canvasSize.height * scale).rounded()
        else { throw ParityError.invalidSampleRegion(id) }
      }
    }
  }

  public func jsonData() throws -> Data {
    try validate()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }

  /// Signed gap in points in the direction of increasing x or y. Negative means overlap
  /// when the two elements are ordered along that axis.
  public func gap(from first: String, to second: String, along axis: PixelMeasurements.Axis) throws
    -> Double
  {
    let a = try frame(for: first)
    let b = try frame(for: second)
    return axis == .horizontal ? b.minX - a.maxX : b.minY - a.maxY
  }

  /// Sample whole pixels inside the probe. The optional inset is in physical pixels.
  public mutating func measureColor(_ id: String, in image: CGImage, inset: Int = 0) throws {
    let bounds = try pixelBounds(id, image: image)
    guard inset >= 0 else { throw ParityError.invalidSampleRegion(id) }
    let region = CGRect(
      x: ceil(bounds.minX) + CGFloat(inset), y: ceil(bounds.minY) + CGFloat(inset),
      width: floor(bounds.maxX) - ceil(bounds.minX) - 2 * CGFloat(inset),
      height: floor(bounds.maxY) - ceil(bounds.minY) - 2 * CGFloat(inset))
    guard region.size.width > 0, region.size.height > 0 else {
      throw ParityError.invalidSampleRegion(id)
    }
    let color = try PixelMeasurements.color(in: image, region: region)
    probes[id]?.color = color
    probes[id]?.colorRegion = region
  }

  /// Extend only across the line. Exclude fractional end pixels along its length.
  public mutating func measureLine(
    _ id: String, in image: CGImage, axis: PixelMeasurements.Axis, margin: Int = 2,
    polarity: PixelMeasurements.Polarity = .darkOnLight
  ) throws {
    let bounds = try pixelBounds(id, image: image)
    guard margin >= 0 else { throw ParityError.invalidSampleRegion(id) }
    let pad = CGFloat(margin)
    let horizontal = axis == .horizontal
    let left = horizontal ? ceil(bounds.minX) : floor(bounds.minX) - pad
    let top = horizontal ? floor(bounds.minY) - pad : ceil(bounds.minY)
    let right = horizontal ? floor(bounds.maxX) : ceil(bounds.maxX) + pad
    let bottom = horizontal ? ceil(bounds.maxY) + pad : floor(bounds.maxY)
    let region = CGRect(x: left, y: top, width: right - left, height: bottom - top)
    let line = try PixelMeasurements.line(in: image, region: region, axis: axis, polarity: polarity)
    probes[id]?.line = line
    probes[id]?.lineRegion = region
  }

  /// Pad the entire frame in physical pixels to include outside strokes and background.
  public mutating func measureShape(
    _ id: String, in image: CGImage, kind: PixelShape.Kind, paint: PixelShape.Paint = .fill,
    margin: Int = 4, strokeInk: PixelShape.RGB = .black
  ) throws {
    let bounds = try pixelBounds(id, image: image)
    guard margin >= 0 else { throw ParityError.invalidSampleRegion(id) }
    let region = bounds.integral.insetBy(dx: -CGFloat(margin), dy: -CGFloat(margin))
    let shape = try PixelMeasurements.shape(
      in: image, region: region, kind: kind, paint: paint, strokeInk: strokeInk)
    probes[id]?.shape = shape
    probes[id]?.shapeRegion = region
  }

  private func frame(for id: String) throws -> CGRect {
    guard let probe = probes[id] else { throw ParityError.missingProbe(id) }
    return probe.frame
  }

  private func pixelBounds(_ id: String, image: CGImage) throws -> CGRect {
    guard (canvasSize.width * scale).rounded() == CGFloat(image.width),
      (canvasSize.height * scale).rounded() == CGFloat(image.height)
    else { throw ParityError.imageSizeMismatch }
    let frame = try frame(for: id)
    guard frame.size.width > 0, frame.size.height > 0 else {
      throw ParityError.invalidSampleRegion(id)
    }
    return frame.applying(CGAffineTransform(scaleX: scale, y: scale))
  }
}
