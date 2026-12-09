import Foundation
import CoreFoundation
import CoreGraphics

#if !os(macOS)
  public final class CGImageSource: @unchecked Sendable {
    public let data: Data?
    public let url: URL?
    public init(data: Data?, url: URL? = nil) {
      self.data = data
      self.url = url
    }
  }
  public final class CGImageDestination: @unchecked Sendable {}

  public let kCGImageSourceShouldCache: CFString = "kCGImageSourceShouldCache"
  public let kCGImageSourceShouldCacheImmediately: CFString = "kCGImageSourceShouldCacheImmediately"
  public let kCGImageSourceCreateThumbnailFromImageAlways: CFString = "kCGImageSourceCreateThumbnailFromImageAlways"
  public let kCGImageSourceCreateThumbnailFromImageIfAbsent: CFString = "kCGImageSourceCreateThumbnailFromImageIfAbsent"
  public let kCGImageSourceThumbnailMaxPixelSize: CFString = "kCGImageSourceThumbnailMaxPixelSize"
  public let kCGImageSourceCreateThumbnailWithTransform: CFString = "kCGImageSourceCreateThumbnailWithTransform"
  public let kCGImagePropertyPixelWidth: CFString = "PixelWidth"
  public let kCGImagePropertyPixelHeight: CFString = "PixelHeight"
  public let kCGImagePropertyOrientation: CFString = "Orientation"

  public func CGImageSourceCreateWithURL(_ url: URL, _ options: CFDictionary?) -> CGImageSource? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let data = try? Data(contentsOf: url, options: .mappedIfSafe)
    return CGImageSource(data: data, url: url)
  }
  public func CGImageSourceCreateWithURL(_ url: CFURL, _ options: CFDictionary?) -> CGImageSource? {
    CGImageSourceCreateWithURL(url as URL, options)
  }
  public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? {
    CGImageSource(data: data as Data)
  }
  public func CGImageSourceGetCount(_ isrc: CGImageSource) -> Int {
    (isrc.data != nil || isrc.url != nil) ? 1 : 0
  }

  public func CGImageSourceCopyPropertiesAtIndex(
    _ isrc: CGImageSource, _ index: Int, _ options: CFDictionary?
  ) -> CFDictionary? {
    guard index == 0 else { return nil }
    let bytes = isrc.data ?? (isrc.url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) })
    guard let data = bytes, !data.isEmpty,
      let (w, h) = _ImageHeaderParser.parseDimensions(data),
      w > 0, h > 0
    else {
      return nil
    }
    let dict: [CFString: Any] = [
      kCGImagePropertyPixelWidth: w,
      kCGImagePropertyPixelHeight: h,
    ]
    return dict as CFDictionary
  }

  public func CGImageSourceCreateThumbnailAtIndex(
    _ isrc: CGImageSource, _ index: Int, _ options: CFDictionary?
  ) -> CGImage? {
    guard index == 0 else { return nil }
    var maxPixel = 1024
    if let dict = options as? [CFString: Any], let rawMax = dict[kCGImageSourceThumbnailMaxPixelSize] {
      if let d = rawMax as? Double { maxPixel = max(1, Int(d.rounded(.up))) }
      else if let cg = rawMax as? CGFloat { maxPixel = max(1, Int(cg.rounded(.up))) }
      else if let i = rawMax as? Int { maxPixel = max(1, i) }
      else if let num = rawMax as? NSNumber { maxPixel = max(1, Int(ceil(num.doubleValue))) }
    }
    return _createCGImage(from: isrc, maxPixel: maxPixel)
  }

  public func CGImageSourceCreateImageAtIndex(
    _ isrc: CGImageSource, _ index: Int, _ options: CFDictionary?
  ) -> CGImage? {
    guard index == 0 else { return nil }
    return _createCGImage(from: isrc, maxPixel: 8192)
  }

  private func _createCGImage(from isrc: CGImageSource, maxPixel: Int) -> CGImage? {
    let bytes = isrc.data ?? (isrc.url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) })
    guard let data = bytes, !data.isEmpty,
      let (w, h) = _ImageHeaderParser.parseDimensions(data),
      w > 0, h > 0
    else {
      return nil
    }
    var outW = w
    var outH = h
    let largest = max(w, h)
    if largest > maxPixel && maxPixel > 0 {
      let scale = Double(maxPixel) / Double(largest)
      outW = max(1, Int((Double(w) * scale).rounded()))
      outH = max(1, Int((Double(h) * scale).rounded()))
    }
    return CGImage(width: outW, height: outH, pngData: data)
  }

  private enum _ImageHeaderParser {
    static func parseDimensions(_ data: Data) -> (Int, Int)? {
      let bytes = [UInt8](data)
      if let d = parsePNG(bytes) { return d }
      if let d = parseJPEG(bytes) { return d }
      if let d = parseGIF(bytes) { return d }
      if let d = parseBMP(bytes) { return d }
      if let d = parseWebP(bytes) { return d }
      return nil
    }

    private static func readBE16(_ b: [UInt8], _ i: Int) -> Int {
      (Int(b[i]) << 8) | Int(b[i + 1])
    }

    private static func readBE32(_ b: [UInt8], _ i: Int) -> Int {
      (Int(b[i]) << 24) | (Int(b[i + 1]) << 16) | (Int(b[i + 2]) << 8) | Int(b[i + 3])
    }

    private static func readLE16(_ b: [UInt8], _ i: Int) -> Int {
      Int(b[i]) | (Int(b[i + 1]) << 8)
    }

    private static func readLE32(_ b: [UInt8], _ i: Int) -> Int32 {
      let u = UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
      return Int32(bitPattern: u)
    }

    private static func parsePNG(_ b: [UInt8]) -> (Int, Int)? {
      guard b.count >= 24,
        b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47,
        b[4] == 0x0D, b[5] == 0x0A, b[6] == 0x1A, b[7] == 0x0A,
        b[12] == 0x49, b[13] == 0x48, b[14] == 0x44, b[15] == 0x52
      else { return nil }
      let w = readBE32(b, 16)
      let h = readBE32(b, 20)
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    private static func parseGIF(_ b: [UInt8]) -> (Int, Int)? {
      guard b.count >= 10,
        b[0] == 0x47, b[1] == 0x49, b[2] == 0x46, b[3] == 0x38,
        (b[4] == 0x37 || b[4] == 0x39), b[5] == 0x61
      else { return nil }
      let w = readLE16(b, 6)
      let h = readLE16(b, 8)
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    private static func parseBMP(_ b: [UInt8]) -> (Int, Int)? {
      guard b.count >= 26, b[0] == 0x42, b[1] == 0x4D else { return nil }
      let w = Int(readLE32(b, 18))
      let h = abs(Int(readLE32(b, 22)))
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    private static func parseJPEG(_ b: [UInt8]) -> (Int, Int)? {
      guard b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
      var i = 2
      while i + 3 < b.count {
        if b[i] != 0xFF { i += 1; continue }
        while i < b.count && b[i] == 0xFF { i += 1 }
        guard i < b.count else { break }
        let marker = b[i]
        i += 1
        if marker == 0xD9 || marker == 0xDA { break }
        if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) { continue }
        guard i + 1 < b.count else { break }
        let segLen = readBE16(b, i)
        guard segLen >= 2, i + segLen <= b.count else { break }
        let isSOF = (marker >= 0xC0 && marker <= 0xCF)
          && marker != 0xC4 && marker != 0xC8 && marker != 0xCC
        if isSOF && segLen >= 7 {
          let h = readBE16(b, i + 3)
          let w = readBE16(b, i + 5)
          return (w > 0 && h > 0) ? (w, h) : nil
        }
        i += segLen
      }
      return nil
    }

    private static func parseWebP(_ b: [UInt8]) -> (Int, Int)? {
      guard b.count >= 30,
        b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46,
        b[8] == 0x57, b[9] == 0x45, b[10] == 0x42, b[11] == 0x50
      else { return nil }
      // VP8X
      if b[12] == 0x56, b[13] == 0x50, b[14] == 0x38, b[15] == 0x58, b.count >= 30 {
        let w = 1 + (Int(b[24]) | (Int(b[25]) << 8) | (Int(b[26]) << 16))
        let h = 1 + (Int(b[27]) | (Int(b[28]) << 8) | (Int(b[29]) << 16))
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      // VP8L
      if b[12] == 0x56, b[13] == 0x50, b[14] == 0x38, b[15] == 0x4C, b.count >= 25, b[20] == 0x2F {
        let bits = UInt32(b[21]) | (UInt32(b[22]) << 8) | (UInt32(b[23]) << 16) | (UInt32(b[24]) << 24)
        let w = Int(bits & 0x3FFF) + 1
        let h = Int((bits >> 14) & 0x3FFF) + 1
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      // VP8 (lossy)
      if b[12] == 0x56, b[13] == 0x50, b[14] == 0x38, b[15] == 0x20, b.count >= 30,
        b[23] == 0x9D, b[24] == 0x01, b[25] == 0x2A
      {
        let w = readLE16(b, 26) & 0x3FFF
        let h = readLE16(b, 28) & 0x3FFF
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      return nil
    }
  }
#endif
