import Foundation
import CrossSwiftUIRuntime

/// Target desktop icon framing profile controlling output dimensions and visual canvas inset.
public enum DesktopIconProfile: Sendable, Equatable {
  case windows
  case linux

  /// Standard square pixel sizes produced when resampling icons for this platform.
  public var targetSizes: [Int] {
    switch self {
    case .windows:
      return [16, 24, 32, 48, 64, 128, 256]
    case .linux:
      return [16, 32, 48, 64, 128, 256, 512]
    }
  }

  /// Fractional margin applied to each side of the icon canvas for a given output size.
  /// Small sizes use zero inset to maximize legibility in taskbars and titlebars.
  public func insetRatio(forSize size: Int) -> Double {
    switch self {
    case .windows:
      return size <= 32 ? 0.0 : 0.02
    case .linux:
      return size <= 24 ? 0.0 : 0.04
    }
  }

  /// Maximum single-frame pixel dimension allowed for this platform's icon packaging.
  public var maxFrameSize: Int {
    switch self {
    case .windows: return 256
    case .linux: return 512
    }
  }
}

/// Pure-Swift PNG decoder (backed by `CrossImageCodec`), macOS transparent-padding detector,
/// and premultiplied-alpha icon resampler for normalizing macOS `.appiconset` / `.icon`
/// artwork for Windows and Linux.
public enum IconImageProcessor {
  public struct RGBAImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// Straight (non-premultiplied) 8-bit RGBA pixels in row-major order (`width * height * 4`).
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
      self.width = width
      self.height = height
      self.pixels = pixels
    }
  }

  public struct ContentBounds: Sendable, Equatable {
    public let minX: Int
    public let minY: Int
    public let maxX: Int
    public let maxY: Int

    public var width: Int { maxX - minX + 1 }
    public var height: Int { maxY - minY + 1 }
  }

  public struct CropRect: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let size: Double
  }

  /// Alpha threshold (0...255) used to separate visible icon artwork from soft macOS drop shadows.
  public static let defaultAlphaThreshold: UInt8 = 48

  /// Decodes a PNG image (non-interlaced or Adam7 interlaced; color types 0, 2, 3, 4, 6;
  /// bit depths 1, 2, 4, 8, 16) into normalized 8-bit straight RGBA pixels.
  public static func decodePNG(_ data: Data) -> RGBAImage? {
    guard let decoded = CrossImageCodec.decodePNG(data) else { return nil }
    return RGBAImage(width: decoded.width, height: decoded.height, pixels: decoded.rgba)
  }

  /// Finds the inclusive pixel bounding box of artwork whose alpha meets `alphaThreshold`,
  /// falling back to any non-zero alpha if the entire image is very translucent.
  public static func contentBounds(
    in image: RGBAImage,
    alphaThreshold: UInt8 = defaultAlphaThreshold
  ) -> ContentBounds? {
    func scan(threshold: UInt8) -> ContentBounds? {
      var minX = image.width
      var minY = image.height
      var maxX = -1
      var maxY = -1
      for y in 0..<image.height {
        let rowStart = y * image.width * 4
        for x in 0..<image.width {
          if image.pixels[rowStart + x * 4 + 3] >= threshold {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
          }
        }
      }
      guard maxX >= minX, maxY >= minY else { return nil }
      return ContentBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    if let primary = scan(threshold: alphaThreshold) {
      return primary
    }
    return alphaThreshold > 1 ? scan(threshold: 1) : nil
  }

  /// Detects whether an icon has significant surrounding transparent margin (such as the
  /// ~9.8% macOS Big Sur+ squircle padding) and returns the centered square crop rect around
  /// the visible artwork. Returns `nil` for full-bleed artwork so it is never over-cropped.
  public static func detectExcessPaddingCropRect(
    in image: RGBAImage,
    alphaThreshold: UInt8 = defaultAlphaThreshold
  ) -> CropRect? {
    guard image.width > 0, image.height > 0,
          let bounds = contentBounds(in: image, alphaThreshold: alphaThreshold)
    else { return nil }

    let canvasSpan = max(image.width, image.height)
    let contentSpan = max(bounds.width, bounds.height)
    let fillRatio = Double(contentSpan) / Double(canvasSpan)

    // Guard against both already full-bleed icons (>= 90% fill) and tiny sparse marks (< 35%).
    let upperThreshold = canvasSpan < 32 ? 0.85 : 0.90
    guard fillRatio >= 0.35 && fillRatio < upperThreshold else { return nil }

    let leftMargin = bounds.minX
    let rightMargin = image.width - 1 - bounds.maxX
    let topMargin = bounds.minY
    let bottomMargin = image.height - 1 - bounds.maxY
    let minSideMargin = min(min(leftMargin, rightMargin), min(topMargin, bottomMargin))
    let requiredMargin = max(1, Int(floor(Double(canvasSpan) * 0.03)))
    guard minSideMargin >= requiredMargin else { return nil }

    let cropSize = Double(contentSpan)
    let centerX = Double(bounds.minX + bounds.maxX + 1) * 0.5
    let centerY = Double(bounds.minY + bounds.maxY + 1) * 0.5
    return CropRect(
      x: centerX - cropSize * 0.5,
      y: centerY - cropSize * 0.5,
      size: cropSize
    )
  }

  /// Resamples a square region of `image` into a `targetSize × targetSize` RGBA image with the
  /// requested canvas `insetRatio`, using separable area-averaging for downsampling and bilinear
  /// filtering for upsampling in premultiplied alpha space.
  public static func resample(
    image: RGBAImage,
    cropRect: CropRect? = nil,
    targetSize: Int,
    insetRatio: Double
  ) -> RGBAImage {
    precondition(targetSize > 0)
    let srcW = image.width
    let srcH = image.height

    let crop: CropRect
    if let explicit = cropRect {
      crop = explicit
    } else {
      let span = Double(max(srcW, srcH))
      crop = CropRect(
        x: (Double(srcW) - span) * 0.5,
        y: (Double(srcH) - span) * 0.5,
        size: span
      )
    }

    let clampedInset = min(max(insetRatio, 0.0), 0.45)
    let dstMin = Double(targetSize) * clampedInset
    let dstSpan = max(1e-6, Double(targetSize) - 2.0 * dstMin)

    struct AxisSample {
      let src0: Double
      let src1: Double
      let coverage: Double
    }

    let axisSamples: [AxisSample] = (0..<targetSize).map { i in
      let u0 = (Double(i) - dstMin) / dstSpan
      let u1 = (Double(i + 1) - dstMin) / dstSpan
      let cu0 = max(0.0, u0)
      let cu1 = min(1.0, u1)
      guard cu1 > cu0 else {
        return AxisSample(src0: 0, src1: 0, coverage: 0)
      }
      let cov = (cu1 - cu0) / max(1e-9, u1 - u0)
      return AxisSample(
        src0: cu0 * crop.size,
        src1: cu1 * crop.size,
        coverage: cov
      )
    }

    let rowMin = max(0, min(srcH, Int(floor(crop.y)) - 1))
    let rowMax = max(rowMin, min(srcH, Int(ceil(crop.y + crop.size)) + 1))
    let activeRows = max(0, rowMax - rowMin)

    // Pass 1: horizontal resample in premultiplied RGBA (`activeRows × targetSize`).
    var horiz = [Double](repeating: 0, count: activeRows * targetSize * 4)
    if activeRows > 0 {
      for localY in 0..<activeRows {
        let sy = rowMin + localY
        let srcRowBase = sy * srcW * 4
        let dstRowBase = localY * targetSize * 4

        for dx in 0..<targetSize {
          let s = axisSamples[dx]
          guard s.coverage > 0 else { continue }
          let sx0 = crop.x + s.src0
          let sx1 = crop.x + s.src1
          let span = sx1 - sx0

          var r = 0.0
          var g = 0.0
          var b = 0.0
          var a = 0.0

          if span >= 1.0 {
            let ix0 = Int(floor(sx0))
            let ix1 = Int(ceil(sx1)) - 1
            if ix0 <= ix1 {
              for ix in ix0...ix1 {
                let w = min(Double(ix + 1), sx1) - max(Double(ix), sx0)
                guard w > 0 else { continue }
                if ix >= 0 && ix < srcW {
                  let p = srcRowBase + ix * 4
                  let pa = Double(image.pixels[p + 3]) / 255.0
                  if pa > 0 {
                    r += (Double(image.pixels[p]) / 255.0) * pa * w
                    g += (Double(image.pixels[p + 1]) / 255.0) * pa * w
                    b += (Double(image.pixels[p + 2]) / 255.0) * pa * w
                    a += pa * w
                  }
                }
              }
            }
            let inv = s.coverage / span
            r *= inv
            g *= inv
            b *= inv
            a *= inv
          } else {
            let center = (sx0 + sx1) * 0.5 - 0.5
            let ix0 = Int(floor(center))
            let frac = center - Double(ix0)
            let weights: [(Int, Double)] = [(ix0, 1.0 - frac), (ix0 + 1, frac)]
            for (ix, w) in weights where w > 0 {
              if ix >= 0 && ix < srcW {
                let p = srcRowBase + ix * 4
                let pa = Double(image.pixels[p + 3]) / 255.0
                if pa > 0 {
                  r += (Double(image.pixels[p]) / 255.0) * pa * w
                  g += (Double(image.pixels[p + 1]) / 255.0) * pa * w
                  b += (Double(image.pixels[p + 2]) / 255.0) * pa * w
                  a += pa * w
                }
              }
            }
            r *= s.coverage
            g *= s.coverage
            b *= s.coverage
            a *= s.coverage
          }

          let outIdx = dstRowBase + dx * 4
          horiz[outIdx] = r
          horiz[outIdx + 1] = g
          horiz[outIdx + 2] = b
          horiz[outIdx + 3] = a
        }
      }
    }

    // Pass 2: vertical resample + un-premultiply into final 8-bit RGBA.
    var out = [UInt8](repeating: 0, count: targetSize * targetSize * 4)
    for dy in 0..<targetSize {
      let s = axisSamples[dy]
      guard s.coverage > 0, activeRows > 0 else { continue }
      let sy0 = crop.y + s.src0
      let sy1 = crop.y + s.src1
      let span = sy1 - sy0
      let dstRowBase = dy * targetSize * 4

      if span >= 1.0 {
        let iy0 = Int(floor(sy0))
        let iy1 = Int(ceil(sy1)) - 1
        let inv = s.coverage / span
        for dx in 0..<targetSize {
          var r = 0.0
          var g = 0.0
          var b = 0.0
          var a = 0.0
          if iy0 <= iy1 {
            for iy in iy0...iy1 {
              let w = min(Double(iy + 1), sy1) - max(Double(iy), sy0)
              guard w > 0, iy >= rowMin && iy < rowMax else { continue }
              let p = (iy - rowMin) * targetSize * 4 + dx * 4
              r += horiz[p] * w
              g += horiz[p + 1] * w
              b += horiz[p + 2] * w
              a += horiz[p + 3] * w
            }
          }
          writeUnpremultipliedPixel(
            r: r * inv, g: g * inv, b: b * inv, a: a * inv,
            out: &out, idx: dstRowBase + dx * 4
          )
        }
      } else {
        let center = (sy0 + sy1) * 0.5 - 0.5
        let iy0 = Int(floor(center))
        let frac = center - Double(iy0)
        let weights: [(Int, Double)] = [(iy0, 1.0 - frac), (iy0 + 1, frac)]
        for dx in 0..<targetSize {
          var r = 0.0
          var g = 0.0
          var b = 0.0
          var a = 0.0
          for (iy, w) in weights where w > 0 {
            guard iy >= rowMin && iy < rowMax else { continue }
            let p = (iy - rowMin) * targetSize * 4 + dx * 4
            r += horiz[p] * w
            g += horiz[p + 1] * w
            b += horiz[p + 2] * w
            a += horiz[p + 3] * w
          }
          writeUnpremultipliedPixel(
            r: r * s.coverage, g: g * s.coverage, b: b * s.coverage, a: a * s.coverage,
            out: &out, idx: dstRowBase + dx * 4
          )
        }
      }
    }

    return RGBAImage(width: targetSize, height: targetSize, pixels: out)
  }

  /// Normalizes collected PNG icon entries for a desktop platform profile.
  public static func normalizeEntries(
    _ entries: [ICOEncoder.PNGEntry],
    profile: DesktopIconProfile,
    trimPadding: Bool = true
  ) -> [ICOEncoder.PNGEntry] {
    guard !entries.isEmpty else { return [] }
    let squareEntries = entries.filter { $0.width == $0.height }
    let masterEntry =
      (squareEntries.isEmpty ? entries : squareEntries)
      .max(by: { $0.width * $0.height < $1.width * $1.height })!

    guard let masterImage = decodePNG(masterEntry.data) else {
      return entries
    }
    let cropRect = trimPadding ? detectExcessPaddingCropRect(in: masterImage) : nil
    return normalizeDecoded(
      entries: entries,
      squareEntries: squareEntries,
      masterImage: masterImage,
      cropRect: cropRect,
      profile: profile
    )
  }

  /// Normalizes a shared icon set for both Windows and Linux while decoding the master PNG
  /// and computing its padding crop rectangle only once.
  public static func normalizeSharedEntries(
    _ entries: [ICOEncoder.PNGEntry],
    trimPadding: Bool = true
  ) -> (windows: [ICOEncoder.PNGEntry], linux: [ICOEncoder.PNGEntry]) {
    guard !entries.isEmpty else { return ([], []) }
    let squareEntries = entries.filter { $0.width == $0.height }
    let masterEntry =
      (squareEntries.isEmpty ? entries : squareEntries)
      .max(by: { $0.width * $0.height < $1.width * $1.height })!

    guard let masterImage = decodePNG(masterEntry.data) else {
      return (entries, entries)
    }
    let cropRect = trimPadding ? detectExcessPaddingCropRect(in: masterImage) : nil
    let windows = normalizeDecoded(
      entries: entries,
      squareEntries: squareEntries,
      masterImage: masterImage,
      cropRect: cropRect,
      profile: .windows
    )
    let linux = normalizeDecoded(
      entries: entries,
      squareEntries: squareEntries,
      masterImage: masterImage,
      cropRect: cropRect,
      profile: .linux
    )
    return (windows, linux)
  }

  private static func normalizeDecoded(
    entries: [ICOEncoder.PNGEntry],
    squareEntries: [ICOEncoder.PNGEntry],
    masterImage: RGBAImage,
    cropRect: CropRect?,
    profile: DesktopIconProfile
  ) -> [ICOEncoder.PNGEntry] {
    let masterSpan = max(masterImage.width, masterImage.height)
    let desiredSizes = profile.targetSizes.filter { size in
      size <= masterSpan || (masterSpan < 16 && size == 16)
    }
    let effectiveSizes = desiredSizes.isEmpty ? [min(masterSpan, profile.maxFrameSize)] : desiredSizes

    if let cropRect {
      return effectiveSizes.map { size in
        let resampled = resample(
          image: masterImage,
          cropRect: cropRect,
          targetSize: size,
          insetRatio: profile.insetRatio(forSize: size)
        )
        let png = CrossImageCodec.encodePNG(
          rgba: resampled.pixels,
          width: resampled.width,
          height: resampled.height
        )
        return ICOEncoder.PNGEntry(width: size, height: size, data: png)
      }
    }

    var bySize: [Int: ICOEncoder.PNGEntry] = [:]
    for entry in squareEntries where entry.width <= profile.maxFrameSize {
      bySize[entry.width] = entry
    }
    for size in effectiveSizes where bySize[size] == nil {
      let resampled = resample(
        image: masterImage,
        cropRect: nil,
        targetSize: size,
        insetRatio: 0.0
      )
      let png = CrossImageCodec.encodePNG(
        rgba: resampled.pixels,
        width: resampled.width,
        height: resampled.height
      )
      bySize[size] = ICOEncoder.PNGEntry(width: size, height: size, data: png)
    }

    if bySize.isEmpty {
      return entries
    }
    return bySize.keys.sorted().compactMap { bySize[$0] }
  }

  private static func writeUnpremultipliedPixel(
    r: Double,
    g: Double,
    b: Double,
    a: Double,
    out: inout [UInt8],
    idx: Int
  ) {
    let ca = min(1.0, max(0.0, a))
    guard ca > 1e-6 else { return }
    let cr = min(1.0, max(0.0, r / ca))
    let cg = min(1.0, max(0.0, g / ca))
    let cb = min(1.0, max(0.0, b / ca))
    out[idx] = UInt8((cr * 255.0).rounded())
    out[idx + 1] = UInt8((cg * 255.0).rounded())
    out[idx + 2] = UInt8((cb * 255.0).rounded())
    out[idx + 3] = UInt8((ca * 255.0).rounded())
  }
}
