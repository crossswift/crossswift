import Foundation
import CoreFoundation
import CoreGraphics
import CrossAppKit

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
      let (w, h) = CrossImageCodec.parseDimensions(data),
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
      let (w, h) = CrossImageCodec.parseDimensions(data),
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
#endif
