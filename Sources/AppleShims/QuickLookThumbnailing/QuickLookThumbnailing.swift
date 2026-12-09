import Foundation
import CrossAppKit
import CrossUIKit
import CoreGraphics
#if os(Windows)
  import WinSDK
#endif

#if !os(macOS)
  public final class QLThumbnailRepresentation: NSObject, @unchecked Sendable {
    public enum RepresentationType: Int, Sendable {
      case icon = 0
      case lowQualityThumbnail = 1
      case thumbnail = 2
    }

    public let nsImage: NSImage
    public let type: RepresentationType
    private let pixelWidth: Int
    private let pixelHeight: Int

    public var uiImage: UIImage {
      if let data = nsImage.imageData, let img = UIImage(data: data) {
        return img
      }
      return UIImage()
    }

    public var cgImage: CGImage {
      if pixelWidth > 0 && pixelHeight > 0 {
        return CGImage(
          width: pixelWidth,
          height: pixelHeight,
          pngData: nsImage.imageData
        )
      }
      return nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        ?? CGImage(
          width: max(Int(nsImage.size.width), 1),
          height: max(Int(nsImage.size.height), 1),
          pngData: nsImage.imageData
        )
    }

    public init(
      nsImage: NSImage,
      type: RepresentationType = .thumbnail,
      pixelWidth: Int = 0,
      pixelHeight: Int = 0
    ) {
      self.nsImage = nsImage
      self.type = type
      if pixelWidth > 0 && pixelHeight > 0 {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
      } else if let rep = nsImage.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
        self.pixelWidth = rep.pixelsWide
        self.pixelHeight = rep.pixelsHigh
      } else {
        self.pixelWidth = max(Int(nsImage.size.width.rounded()), 1)
        self.pixelHeight = max(Int(nsImage.size.height.rounded()), 1)
      }
    }
  }

  public final class QLThumbnailGenerator: NSObject, @unchecked Sendable {
    public static let shared = QLThumbnailGenerator()
    public static let errorDomain = "QLThumbnailErrorDomain"

    public final class Request: NSObject, @unchecked Sendable {
      public struct RepresentationTypes: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let icon = RepresentationTypes(rawValue: 1 << 0)
        public static let lowQualityThumbnail = RepresentationTypes(rawValue: 1 << 1)
        public static let thumbnail = RepresentationTypes(rawValue: 1 << 2)
        public static let all: RepresentationTypes = [.icon, .lowQualityThumbnail, .thumbnail]
      }
      public let fileURL: URL
      public let size: CGSize
      public let scale: CGFloat
      public let representationTypes: RepresentationTypes
      public var iconMode: Bool = false
      public var minimumDimension: CGFloat = 0

      public init(fileAt url: URL, size: CGSize, scale: CGFloat, representationTypes: RepresentationTypes) {
        self.fileURL = url
        self.size = size
        self.scale = scale
        self.representationTypes = representationTypes
      }
    }

    public func generateBestRepresentation(for request: Request) async throws -> QLThumbnailRepresentation {
      guard request.fileURL.isFileURL else {
        throw NSError(
          domain: Self.errorDomain,
          code: NSFileReadInvalidFileNameError,
          userInfo: [NSLocalizedDescriptionKey: "Thumbnail request URL must be a file URL."]
        )
      }
      let path = request.fileURL.path
      guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
        throw NSError(
          domain: Self.errorDomain,
          code: NSFileReadNoSuchFileError,
          userInfo: [NSLocalizedDescriptionKey: "File does not exist at path: \(path)"]
        )
      }
      guard request.size.width > 0, request.size.height > 0 else {
        throw NSError(
          domain: Self.errorDomain,
          code: -2,
          userInfo: [NSLocalizedDescriptionKey: "Thumbnail request size must be positive."]
        )
      }

      var modeFlags: UInt32 = 0
      if request.representationTypes.contains(.icon) { modeFlags |= 1 }
      if request.representationTypes.contains(.thumbnail)
        || request.representationTypes.contains(.lowQualityThumbnail)
      {
        modeFlags |= 2
      }
      guard modeFlags != 0 else {
        throw NSError(
          domain: Self.errorDomain,
          code: -3,
          userInfo: [NSLocalizedDescriptionKey: "Thumbnail request must specify at least one representation type."]
        )
      }

      #if os(Windows)
        let effectiveScale = max(request.scale, 1.0)
        let maxW = max(1, Int((request.size.width * effectiveScale).rounded(.up)))
        let maxH = max(1, Int((request.size.height * effectiveScale).rounded(.up)))
        let requestedTypes = request.representationTypes
        let rep: QLThumbnailRepresentation? = await Task.detached(priority: .userInitiated) {
          guard let result = _WinShellThumbnail.generate(
            path: path,
            maxW: maxW,
            maxH: maxH,
            modeFlags: modeFlags
          ) else {
            return nil
          }
          guard let image = NSImage(data: result.png) else { return nil }
          let pxW = result.width > 0 ? result.width : max(Int(image.size.width), 1)
          let pxH = result.height > 0 ? result.height : max(Int(image.size.height), 1)
          image.size = NSSize(
            width: CGFloat(pxW) / effectiveScale,
            height: CGFloat(pxH) / effectiveScale
          )
          let repType: QLThumbnailRepresentation.RepresentationType
          if result.isIcon {
            repType = .icon
          } else if requestedTypes.contains(.thumbnail) {
            repType = .thumbnail
          } else {
            repType = .lowQualityThumbnail
          }
          return QLThumbnailRepresentation(
            nsImage: image,
            type: repType,
            pixelWidth: pxW,
            pixelHeight: pxH
          )
        }.value
        if let rep { return rep }
      #endif
      throw NSError(
        domain: Self.errorDomain,
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "Unable to generate thumbnail for \(path)"]
      )
    }

    public func generateBestRepresentation(
      for request: Request,
      completion completionHandler: @escaping @Sendable (QLThumbnailRepresentation?, (any Error)?) -> Void
    ) {
      Task {
        do {
          let rep = try await generateBestRepresentation(for: request)
          completionHandler(rep, nil)
        } catch {
          completionHandler(nil, error)
        }
      }
    }

    public func generateRepresentations(
      for request: Request,
      update updateHandler: (@Sendable (QLThumbnailRepresentation?, QLThumbnailRepresentation.RepresentationType, (any Error)?) -> Void)?
    ) {
      Task {
        do {
          let rep = try await generateBestRepresentation(for: request)
          updateHandler?(rep, rep.type, nil)
        } catch {
          updateHandler?(nil, .icon, error)
        }
      }
    }

    public func cancel(_ request: Request) {}
  }

  #if os(Windows)
    private enum _WinShellThumbnail {
      struct Result {
        let png: Data
        let width: Int
        let height: Int
        let isIcon: Bool
      }

      // IShellItemImageFactory COM vtable ({bcc18b79-ba16-442f-80c4-8a59c30c463b})
      private struct _IShellItemImageFactoryVtbl {
        var QueryInterface: UnsafeMutableRawPointer?
        var AddRef: UnsafeMutableRawPointer?
        var Release: @convention(c) (UnsafeMutableRawPointer?) -> ULONG
        var GetImage: @convention(c) (
          UnsafeMutableRawPointer?,
          SIZE,
          Int32,
          UnsafeMutablePointer<HBITMAP?>?
        ) -> HRESULT
      }

      private struct _IShellItemImageFactoryObj {
        var lpVtbl: UnsafePointer<_IShellItemImageFactoryVtbl>?
      }

      private typealias _SHCreateItemFromParsingNameFn = @convention(c) (
        UnsafePointer<WCHAR>?,
        UnsafeMutableRawPointer?,
        UnsafePointer<GUID>?,
        UnsafeMutablePointer<UnsafeMutableRawPointer?>?
      ) -> HRESULT

      private static let iidShellItemImageFactory = GUID(
        Data1: 0xbcc1_8b79,
        Data2: 0xba16,
        Data3: 0x442f,
        Data4: (0x80, 0xc4, 0x8a, 0x59, 0xc3, 0x0c, 0x46, 0x3b)
      )

      private static func normalizePath(_ utf8: String) -> [WCHAR] {
        var s = utf8.replacingOccurrences(of: "/", with: "\\")
        if s.count >= 3 {
          let chars = Array(s)
          if chars[0] == "\\", chars[1].isASCII, chars[1].isLetter, chars[2] == ":" {
            s.removeFirst()
          }
        }
        return Array(s.utf16) + [0]
      }

      private static func resolveSHCreateItemFromParsingName() -> _SHCreateItemFromParsingNameFn? {
        let modName = Array("shell32.dll".utf16) + [0]
        let mod = modName.withUnsafeBufferPointer { buf in
          GetModuleHandleW(buf.baseAddress) ?? LoadLibraryW(buf.baseAddress)
        }
        guard let mod, let proc = GetProcAddress(mod, "SHCreateItemFromParsingName") else {
          return nil
        }
        return unsafeBitCast(proc, to: _SHCreateItemFromParsingNameFn.self)
      }

      private static func extractBGRA(from hbmp: HBITMAP) -> (bgra: [UInt8], width: Int, height: Int)? {
        var bm = BITMAP()
        guard GetObjectW(hbmp, Int32(MemoryLayout<BITMAP>.size), &bm) != 0 else { return nil }
        let w = Int(bm.bmWidth)
        let h = Int(abs(bm.bmHeight))
        guard w > 0, h > 0 else { return nil }
        var bmi = BITMAPINFO()
        bmi.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size)
        bmi.bmiHeader.biWidth = Int32(w)
        bmi.bmiHeader.biHeight = -Int32(h) // top-down
        bmi.bmiHeader.biPlanes = 1
        bmi.bmiHeader.biBitCount = 32
        bmi.bmiHeader.biCompression = DWORD(BI_RGB)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let hdc = CreateCompatibleDC(nil)
        guard let hdc else { return nil }
        defer { _ = DeleteDC(hdc) }
        let rows = pixels.withUnsafeMutableBufferPointer { buf in
          GetDIBits(hdc, hbmp, 0, UINT(h), buf.baseAddress, &bmi, UINT(DIB_RGB_COLORS))
        }
        guard rows > 0 else { return nil }
        // If all alpha bytes are zero (opaque GDI bitmap), promote to opaque alpha 255.
        var anyAlpha = false
        for i in stride(from: 3, to: pixels.count, by: 4) where pixels[i] != 0 {
          anyAlpha = true
          break
        }
        if !anyAlpha {
          for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
        }
        return (pixels, w, h)
      }

      private static func extractBGRA(from hicon: HICON) -> (bgra: [UInt8], width: Int, height: Int)? {
        var ii = ICONINFO()
        guard GetIconInfo(hicon, &ii) else { return nil }
        defer {
          if let c = ii.hbmColor { _ = DeleteObject(c) }
          if let m = ii.hbmMask { _ = DeleteObject(m) }
        }
        if let colorBmp = ii.hbmColor {
          return extractBGRA(from: colorBmp)
        }
        return nil
      }

      private static func scaleAndEncodePNG(
        bgra: [UInt8],
        width: Int,
        height: Int,
        maxW: Int,
        maxH: Int,
        isIcon: Bool
      ) -> Result? {
        guard width > 0, height > 0 else { return nil }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: bgra.count, by: 4) {
          rgba[i] = bgra[i + 2]
          rgba[i + 1] = bgra[i + 1]
          rgba[i + 2] = bgra[i]
          rgba[i + 3] = bgra[i + 3]
        }
        var outW = width
        var outH = height
        if width > maxW || height > maxH {
          let sx = Double(maxW) / Double(width)
          let sy = Double(maxH) / Double(height)
          let s = min(sx, sy)
          outW = max(1, Int((Double(width) * s).rounded()))
          outH = max(1, Int((Double(height) * s).rounded()))
          rgba = CrossImageCodec.resizeRGBA(rgba, width: width, height: height, toWidth: outW, toHeight: outH)
        }
        let png = CrossImageCodec.encodePNG(rgba: rgba, width: outW, height: outH)
        guard !png.isEmpty else { return nil }
        return Result(png: png, width: outW, height: outH, isIcon: isIcon)
      }

      static func generate(path: String, maxW: Int, maxH: Int, modeFlags: UInt32) -> Result? {
        let allowIcon = (modeFlags & 1) != 0
        let allowThumb = (modeFlags & 2) != 0
        guard !path.isEmpty, maxW > 0, maxH > 0, (allowIcon || allowThumb) else { return nil }

        let widePath = normalizePath(path)
        let attrs = widePath.withUnsafeBufferPointer { GetFileAttributesW($0.baseAddress) }
        guard attrs != INVALID_FILE_ATTRIBUTES else { return nil }
        let isDir = (attrs & DWORD(FILE_ATTRIBUTE_DIRECTORY)) != 0

        let hrInit = CoInitializeEx(nil, DWORD(COINIT_APARTMENTTHREADED.rawValue | COINIT_DISABLE_OLE1DDE.rawValue))
        let shouldUninit = (hrInit == S_OK || hrInit == S_FALSE)
        defer { if shouldUninit { CoUninitialize() } }

        var factoryPtr: UnsafeMutableRawPointer? = nil
        if let createItem = resolveSHCreateItemFromParsingName() {
          var iid = iidShellItemImageFactory
          _ = widePath.withUnsafeBufferPointer { buf in
            createItem(buf.baseAddress, nil, &iid, &factoryPtr)
          }
        }
        defer {
          if let factoryPtr {
            let obj = factoryPtr.assumingMemoryBound(to: _IShellItemImageFactoryObj.self)
            _ = obj.pointee.lpVtbl?.pointee.Release(factoryPtr)
          }
        }

        func tryFactory(flags: Int32, isIcon: Bool) -> Result? {
          guard let factoryPtr else { return nil }
          let obj = factoryPtr.assumingMemoryBound(to: _IShellItemImageFactoryObj.self)
          guard let vtbl = obj.pointee.lpVtbl else { return nil }
          var hbmp: HBITMAP? = nil
          let req = SIZE(cx: LONG(maxW), cy: LONG(maxH))
          let hr = vtbl.pointee.GetImage(factoryPtr, req, flags, &hbmp)
          guard hr >= 0, let hbmp else { return nil }
          defer { _ = DeleteObject(hbmp) }
          guard let (bgra, w, h) = extractBGRA(from: hbmp) else { return nil }
          return scaleAndEncodePNG(bgra: bgra, width: w, height: h, maxW: maxW, maxH: maxH, isIcon: isIcon)
        }

        // SIIGBF_BIGGERSIZEOK = 0x01, SIIGBF_ICONONLY = 0x04, SIIGBF_THUMBNAILONLY = 0x08
        if allowThumb {
          if let r = tryFactory(flags: 0x08 | 0x01, isIcon: false) { return r }
          if !isDir,
            let rawData = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
            let decoded = CrossImageCodec.decodePNG(rawData)
          {
            var rgba = decoded.rgba
            var outW = decoded.width
            var outH = decoded.height
            if outW > maxW || outH > maxH {
              let s = min(Double(maxW) / Double(outW), Double(maxH) / Double(outH))
              outW = max(1, Int((Double(outW) * s).rounded()))
              outH = max(1, Int((Double(outH) * s).rounded()))
              rgba = CrossImageCodec.resizeRGBA(rgba, width: decoded.width, height: decoded.height, toWidth: outW, toHeight: outH)
            }
            let png = CrossImageCodec.encodePNG(rgba: rgba, width: outW, height: outH)
            if !png.isEmpty {
              return Result(png: png, width: outW, height: outH, isIcon: false)
            }
          }
        }

        if allowIcon {
          if let r = tryFactory(flags: 0x04 | 0x01, isIcon: true) { return r }
          var sfi = SHFILEINFOW()
          let sfiFlags = UINT(SHGFI_ICON) | UINT(max(maxW, maxH) > 20 ? SHGFI_LARGEICON : SHGFI_SMALLICON)
          let ok = widePath.withUnsafeBufferPointer { buf in
            SHGetFileInfoW(buf.baseAddress, attrs, &sfi, UINT(MemoryLayout<SHFILEINFOW>.size), sfiFlags)
          }
          if ok != 0, let hicon = sfi.hIcon {
            defer { _ = DestroyIcon(hicon) }
            if let (bgra, w, h) = extractBGRA(from: hicon) {
              return scaleAndEncodePNG(bgra: bgra, width: w, height: h, maxW: maxW, maxH: maxH, isIcon: true)
            }
          }
        }
        return nil
      }
    }
  #endif
#endif
