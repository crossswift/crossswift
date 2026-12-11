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

/// Pure-Swift PNG decoder, macOS transparent-padding detector, and premultiplied-alpha
/// icon resampler for normalizing macOS `.appiconset` / `.icon` artwork for Windows and Linux.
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
    let bytes = [UInt8](data)
    let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    guard bytes.count >= 33, Array(bytes[0..<8]) == signature else { return nil }

    var width = 0
    var height = 0
    var bitDepth = 0
    var colorType = 0
    var interlaceMethod = 0
    var sawIHDR = false

    var palette: [UInt8] = []
    var trns: [UInt8] = []
    var idat: [UInt8] = []

    var pos = 8
    while pos + 12 <= bytes.count {
      let length = Int(readUInt32BE(bytes, at: pos))
      let typeOffset = pos + 4
      let dataStart = pos + 8
      let dataEnd = dataStart + length
      guard length >= 0, dataEnd + 4 <= bytes.count else { return nil }

      let c0 = bytes[typeOffset]
      let c1 = bytes[typeOffset + 1]
      let c2 = bytes[typeOffset + 2]
      let c3 = bytes[typeOffset + 3]

      if c0 == 0x49 && c1 == 0x48 && c2 == 0x44 && c3 == 0x52 { // IHDR
        guard length == 13 else { return nil }
        width = Int(readUInt32BE(bytes, at: dataStart))
        height = Int(readUInt32BE(bytes, at: dataStart + 4))
        bitDepth = Int(bytes[dataStart + 8])
        colorType = Int(bytes[dataStart + 9])
        let compression = bytes[dataStart + 10]
        let filter = bytes[dataStart + 11]
        interlaceMethod = Int(bytes[dataStart + 12])
        guard width > 0, height > 0, width <= 8192, height <= 8192,
              compression == 0, filter == 0,
              interlaceMethod == 0 || interlaceMethod == 1
        else { return nil }
        sawIHDR = true
      } else if c0 == 0x50 && c1 == 0x4C && c2 == 0x54 && c3 == 0x45 { // PLTE
        palette = Array(bytes[dataStart..<dataEnd])
      } else if c0 == 0x74 && c1 == 0x52 && c2 == 0x4E && c3 == 0x53 { // tRNS
        trns = Array(bytes[dataStart..<dataEnd])
      } else if c0 == 0x49 && c1 == 0x44 && c2 == 0x41 && c3 == 0x54 { // IDAT
        idat.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if c0 == 0x49 && c1 == 0x45 && c2 == 0x4E && c3 == 0x44 { // IEND
        break
      }

      pos = dataEnd + 4
    }

    guard sawIHDR, !idat.isEmpty else { return nil }
    let channels: Int
    switch colorType {
    case 0:
      guard [1, 2, 4, 8, 16].contains(bitDepth) else { return nil }
      channels = 1
    case 2:
      guard [8, 16].contains(bitDepth) else { return nil }
      channels = 3
    case 3:
      guard [1, 2, 4, 8].contains(bitDepth), palette.count >= 3 else { return nil }
      channels = 1
    case 4:
      guard [8, 16].contains(bitDepth) else { return nil }
      channels = 2
    case 6:
      guard [8, 16].contains(bitDepth) else { return nil }
      channels = 4
    default:
      return nil
    }

    guard let raw = ZlibInflater.decompress(idat) else { return nil }

    let bpp = max(1, (channels * bitDepth + 7) / 8)
    var rgba = [UInt8](repeating: 0, count: width * height * 4)

    let trnsGray: UInt16? = (colorType == 0 && trns.count >= 2)
      ? ((UInt16(trns[0]) << 8) | UInt16(trns[1]))
      : nil
    let trnsRGB: (UInt16, UInt16, UInt16)? = (colorType == 2 && trns.count >= 6)
      ? (
        (UInt16(trns[0]) << 8) | UInt16(trns[1]),
        (UInt16(trns[2]) << 8) | UInt16(trns[3]),
        (UInt16(trns[4]) << 8) | UInt16(trns[5])
      )
      : nil

    func decodePass(
      rawOffset: inout Int,
      xStart: Int,
      yStart: Int,
      xStep: Int,
      yStep: Int
    ) -> Bool {
      let passW = (width - xStart + xStep - 1) / xStep
      let passH = (height - yStart + yStep - 1) / yStep
      guard passW > 0, passH > 0 else { return true }

      let rowBytes = (passW * channels * bitDepth + 7) / 8
      guard rawOffset + passH * (1 + rowBytes) <= raw.count else { return false }

      var prevRow = [UInt8](repeating: 0, count: rowBytes)
      var currRow = [UInt8](repeating: 0, count: rowBytes)

      for py in 0..<passH {
        let filterType = raw[rawOffset]
        rawOffset += 1
        guard unfilterRow(
          filterType: filterType,
          src: raw,
          srcOffset: rawOffset,
          prev: prevRow,
          out: &currRow,
          rowBytes: rowBytes,
          bpp: bpp
        ) else {
          return false
        }
        rawOffset += rowBytes

        let dstY = yStart + py * yStep
        for px in 0..<passW {
          let dstX = xStart + px * xStep
          let dstIdx = (dstY * width + dstX) * 4
          writeDecodedPixel(
            row: currRow,
            px: px,
            colorType: colorType,
            bitDepth: bitDepth,
            palette: palette,
            trns: trns,
            trnsGray: trnsGray,
            trnsRGB: trnsRGB,
            out: &rgba,
            dstIdx: dstIdx
          )
        }
        swap(&prevRow, &currRow)
      }
      return true
    }

    var rawOffset = 0
    if interlaceMethod == 0 {
      guard decodePass(rawOffset: &rawOffset, xStart: 0, yStart: 0, xStep: 1, yStep: 1) else {
        return nil
      }
    } else {
      let passes: [(Int, Int, Int, Int)] = [
        (0, 0, 8, 8),
        (4, 0, 8, 8),
        (0, 4, 4, 8),
        (2, 0, 4, 4),
        (0, 2, 2, 4),
        (1, 0, 2, 2),
        (0, 1, 1, 2),
      ]
      for pass in passes {
        guard decodePass(
          rawOffset: &rawOffset,
          xStart: pass.0,
          yStart: pass.1,
          xStep: pass.2,
          yStep: pass.3
        ) else {
          return nil
        }
      }
    }

    return RGBAImage(width: width, height: height, pixels: rgba)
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

    func buildAxisSamples() -> [AxisSample] {
      (0..<targetSize).map { i in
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
    }

    let axisSamples = buildAxisSamples()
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
  ///
  /// - When `trimPadding` is `true` and excess macOS-style transparent padding is detected on
  ///   the highest-resolution source PNG, all target sizes are resampled from that cropped master
  ///   with the platform's inset ratio.
  /// - When no excess padding is detected (or `trimPadding` is `false`, e.g. for an explicit
  ///   platform override), existing valid entries are kept untouched and any missing standard
  ///   sizes (such as 24/48/64 or <=256 frames from a 1024-only catalog) are synthesized from
  ///   the highest-resolution PNG without extra cropping.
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
        let png = IconComposerRenderer.encodeUncompressedPNG(
          width: resampled.width,
          height: resampled.height,
          rgba: resampled.pixels
        )
        return ICOEncoder.PNGEntry(width: size, height: size, data: png)
      }
    }

    // No excess padding detected (or explicit platform override): keep matching existing sizes
    // untouched and synthesize missing standard sizes from the master PNG with zero extra inset.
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
      let png = IconComposerRenderer.encodeUncompressedPNG(
        width: resampled.width,
        height: resampled.height,
        rgba: resampled.pixels
      )
      bySize[size] = ICOEncoder.PNGEntry(width: size, height: size, data: png)
    }

    if bySize.isEmpty {
      return entries
    }
    return bySize.keys.sorted().compactMap { bySize[$0] }
  }

  // MARK: - Private PNG Decoding Helpers

  private static func readUInt32BE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    (UInt32(bytes[offset]) << 24)
      | (UInt32(bytes[offset + 1]) << 16)
      | (UInt32(bytes[offset + 2]) << 8)
      | UInt32(bytes[offset + 3])
  }

  private static func unfilterRow(
    filterType: UInt8,
    src: [UInt8],
    srcOffset: Int,
    prev: [UInt8],
    out: inout [UInt8],
    rowBytes: Int,
    bpp: Int
  ) -> Bool {
    switch filterType {
    case 0: // None
      for i in 0..<rowBytes {
        out[i] = src[srcOffset + i]
      }
    case 1: // Sub
      for i in 0..<rowBytes {
        let a = i >= bpp ? out[i - bpp] : 0
        out[i] = src[srcOffset + i] &+ a
      }
    case 2: // Up
      for i in 0..<rowBytes {
        out[i] = src[srcOffset + i] &+ prev[i]
      }
    case 3: // Average
      for i in 0..<rowBytes {
        let a = i >= bpp ? Int(out[i - bpp]) : 0
        let b = Int(prev[i])
        out[i] = src[srcOffset + i] &+ UInt8((a + b) >> 1)
      }
    case 4: // Paeth
      for i in 0..<rowBytes {
        let a = i >= bpp ? Int(out[i - bpp]) : 0
        let b = Int(prev[i])
        let c = i >= bpp ? Int(prev[i - bpp]) : 0
        out[i] = src[srcOffset + i] &+ paethPredictor(a: a, b: b, c: c)
      }
    default:
      return false
    }
    return true
  }

  private static func paethPredictor(a: Int, b: Int, c: Int) -> UInt8 {
    let p = a + b - c
    let pa = abs(p - a)
    let pb = abs(p - b)
    let pc = abs(p - c)
    if pa <= pb && pa <= pc { return UInt8(a) }
    if pb <= pc { return UInt8(b) }
    return UInt8(c)
  }

  private static func extractSubByteSample(row: [UInt8], px: Int, bitDepth: Int) -> Int {
    let samplesPerByte = 8 / bitDepth
    let byteIdx = px / samplesPerByte
    let bitShift = (samplesPerByte - 1 - (px % samplesPerByte)) * bitDepth
    let mask = (1 << bitDepth) - 1
    return (Int(row[byteIdx]) >> bitShift) & mask
  }

  private static func writeDecodedPixel(
    row: [UInt8],
    px: Int,
    colorType: Int,
    bitDepth: Int,
    palette: [UInt8],
    trns: [UInt8],
    trnsGray: UInt16?,
    trnsRGB: (UInt16, UInt16, UInt16)?,
    out: inout [UInt8],
    dstIdx: Int
  ) {
    switch colorType {
    case 0: // Grayscale
      let rawVal: UInt16
      let g8: UInt8
      if bitDepth == 16 {
        let off = px * 2
        rawVal = (UInt16(row[off]) << 8) | UInt16(row[off + 1])
        g8 = row[off]
      } else if bitDepth == 8 {
        rawVal = UInt16(row[px])
        g8 = row[px]
      } else {
        let sample = extractSubByteSample(row: row, px: px, bitDepth: bitDepth)
        rawVal = UInt16(sample)
        let maxSample = (1 << bitDepth) - 1
        g8 = UInt8((sample * 255 + maxSample / 2) / maxSample)
      }
      out[dstIdx] = g8
      out[dstIdx + 1] = g8
      out[dstIdx + 2] = g8
      out[dstIdx + 3] = (trnsGray != nil && rawVal == trnsGray!) ? 0 : 255

    case 2: // RGB
      if bitDepth == 16 {
        let off = px * 6
        let r16 = (UInt16(row[off]) << 8) | UInt16(row[off + 1])
        let g16 = (UInt16(row[off + 2]) << 8) | UInt16(row[off + 3])
        let b16 = (UInt16(row[off + 4]) << 8) | UInt16(row[off + 5])
        out[dstIdx] = row[off]
        out[dstIdx + 1] = row[off + 2]
        out[dstIdx + 2] = row[off + 4]
        if let key = trnsRGB, key.0 == r16 && key.1 == g16 && key.2 == b16 {
          out[dstIdx + 3] = 0
        } else {
          out[dstIdx + 3] = 255
        }
      } else {
        let off = px * 3
        let r = row[off]
        let g = row[off + 1]
        let b = row[off + 2]
        out[dstIdx] = r
        out[dstIdx + 1] = g
        out[dstIdx + 2] = b
        if let key = trnsRGB,
           key.0 == UInt16(r) && key.1 == UInt16(g) && key.2 == UInt16(b)
        {
          out[dstIdx + 3] = 0
        } else {
          out[dstIdx + 3] = 255
        }
      }

    case 3: // Indexed
      let idx = bitDepth == 8
        ? Int(row[px])
        : extractSubByteSample(row: row, px: px, bitDepth: bitDepth)
      let pOff = idx * 3
      if pOff + 2 < palette.count {
        out[dstIdx] = palette[pOff]
        out[dstIdx + 1] = palette[pOff + 1]
        out[dstIdx + 2] = palette[pOff + 2]
        out[dstIdx + 3] = idx < trns.count ? trns[idx] : 255
      } else {
        out[dstIdx] = 0
        out[dstIdx + 1] = 0
        out[dstIdx + 2] = 0
        out[dstIdx + 3] = 0
      }

    case 4: // Grayscale + Alpha
      if bitDepth == 16 {
        let off = px * 4
        let g = row[off]
        out[dstIdx] = g
        out[dstIdx + 1] = g
        out[dstIdx + 2] = g
        out[dstIdx + 3] = row[off + 2]
      } else {
        let off = px * 2
        let g = row[off]
        out[dstIdx] = g
        out[dstIdx + 1] = g
        out[dstIdx + 2] = g
        out[dstIdx + 3] = row[off + 1]
      }

    case 6: // RGBA
      if bitDepth == 16 {
        let off = px * 8
        out[dstIdx] = row[off]
        out[dstIdx + 1] = row[off + 2]
        out[dstIdx + 2] = row[off + 4]
        out[dstIdx + 3] = row[off + 6]
      } else {
        let off = px * 4
        out[dstIdx] = row[off]
        out[dstIdx + 1] = row[off + 1]
        out[dstIdx + 2] = row[off + 2]
        out[dstIdx + 3] = row[off + 3]
      }

    default:
      break
    }
  }

  private static func writeUnpremultipliedPixel(
    r: Double,
    g: Double,
    b: Double,
    a: Double,
    out: inout [UInt8],
    idx: Int
  ) {
    let clampedA = min(1.0, max(0.0, a))
    if clampedA > 1e-6 {
      let ur = min(1.0, max(0.0, r / clampedA))
      let ug = min(1.0, max(0.0, g / clampedA))
      let ub = min(1.0, max(0.0, b / clampedA))
      out[idx] = UInt8((ur * 255.0).rounded())
      out[idx + 1] = UInt8((ug * 255.0).rounded())
      out[idx + 2] = UInt8((ub * 255.0).rounded())
      out[idx + 3] = UInt8((clampedA * 255.0).rounded())
    }
  }
}
