import CrossSwiftUIRuntime
import Foundation
#if os(Windows)
  import WinSDK
#endif

/// Image header parser, PNG encoder/decoder, and RGBA resizer forwarding to
/// `CrossSwiftUIRuntime.CrossImageCodec`, paired with `CrossOffscreenCanvas`
/// for pure-Swift 2D software rasterization.
package enum CrossImageCodec {
  package static func parseDimensions(_ data: Data) -> (width: Int, height: Int)? {
    CrossSwiftUIRuntime.CrossImageCodec.parseDimensions(data)
  }

  package static func parseFileDimensions(_ path: String) -> (width: Int, height: Int)? {
    guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? fh.close() }
    let header = fh.readData(ofLength: 65536)
    if let dims = parseDimensions(header) {
      return dims
    }
    if header.count == 65536, let full = try? Data(contentsOf: URL(fileURLWithPath: path)) {
      return parseDimensions(full)
    }
    return nil
  }

  package static func encodePNG(bgra: [UInt8], width: Int, height: Int) -> Data {
    CrossSwiftUIRuntime.CrossImageCodec.encodePNG(bgra: bgra, width: width, height: height)
  }

  package static func encodePNG(rgba: [UInt8], width: Int, height: Int) -> Data {
    CrossSwiftUIRuntime.CrossImageCodec.encodePNG(rgba: rgba, width: width, height: height)
  }

  package static func decodePNG(_ data: Data) -> (rgba: [UInt8], width: Int, height: Int)? {
    guard let decoded = CrossSwiftUIRuntime.CrossImageCodec.decodePNG(data) else { return nil }
    return (decoded.rgba, decoded.width, decoded.height)
  }

  package static func resizeRGBA(
    _ src: [UInt8],
    width sw: Int,
    height sh: Int,
    toWidth dw: Int,
    toHeight dh: Int
  ) -> [UInt8] {
    CrossSwiftUIRuntime.CrossImageCodec.resizeRGBA(src, width: sw, height: sh, toWidth: dw, toHeight: dh)
  }

  package static func resizePNG(
    _ data: Data,
    maxDimension: Int
  ) -> (data: Data, width: Int, height: Int)? {
    CrossSwiftUIRuntime.CrossImageCodec.resizePNG(data, maxDimension: maxDimension)
  }
}

/// Shared pure-Swift offscreen canvas hosted in `CrossSwiftUIRuntime`.
package typealias CrossOffscreenCanvas = CrossSwiftUIRuntime.CrossOffscreenCanvas

#if os(Windows)
  package enum CrossOffscreenWindowsTextBridge {
    private static let installed: Bool = {
      CrossSwiftUIRuntime.CrossOffscreenCanvas.platformTextRenderer = {
        canvas, text, x, y, maxW, maxH, fontSize, colorARGB in
        let bx = Int(floor(x))
        let by = Int(floor(y))
        let bw = max(1, min(canvas.width, Int(ceil(maxW))))
        let bh = max(1, min(canvas.height, Int(ceil(maxH))))
        guard let hdc = CreateCompatibleDC(nil) else { return false }
        defer { _ = DeleteDC(hdc) }

        var bmi = BITMAPINFO()
        bmi.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size)
        bmi.bmiHeader.biWidth = Int32(bw)
        bmi.bmiHeader.biHeight = -Int32(bh)
        bmi.bmiHeader.biPlanes = 1
        bmi.bmiHeader.biBitCount = 32
        bmi.bmiHeader.biCompression = DWORD(BI_RGB)

        var bitsPtr: UnsafeMutableRawPointer?
        guard let dib = CreateDIBSection(hdc, &bmi, UINT(DIB_RGB_COLORS), &bitsPtr, nil, 0),
          let rawBits = bitsPtr
        else { return false }
        defer { _ = DeleteObject(dib) }

        let oldBmp = SelectObject(hdc, dib)
        defer { _ = SelectObject(hdc, oldBmp) }
        _ = memset(rawBits, 0, bw * bh * 4)

        let fontName = Array("Segoe UI".utf16) + [0]
        let pixelHeight = -max(8, Int32(fontSize.rounded()))
        let hfont: HFONT? = fontName.withUnsafeBufferPointer { buf in
          CreateFontW(
            pixelHeight, 0, 0, 0, FW_NORMAL, 0, 0, 0,
            DWORD(DEFAULT_CHARSET),
            DWORD(OUT_DEFAULT_PRECIS),
            DWORD(CLIP_DEFAULT_PRECIS),
            DWORD(ANTIALIASED_QUALITY),
            DWORD(DEFAULT_PITCH | FF_SWISS),
            buf.baseAddress
          )
        }
        let oldFont = hfont.map { SelectObject(hdc, $0) }
        defer {
          if let oldFont { _ = SelectObject(hdc, oldFont) }
          if let hfont { _ = DeleteObject(hfont) }
        }

        _ = SetBkMode(hdc, TRANSPARENT)
        _ = SetTextColor(hdc, 0x00FF_FFFF)

        var rect = RECT(left: 0, top: 0, right: Int32(bw), bottom: Int32(bh))
        var wideText = Array(text.utf16)
        let flags = UINT(DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX)
        let drawn = wideText.withUnsafeMutableBufferPointer { buf in
          DrawTextW(hdc, buf.baseAddress, Int32(buf.count), &rect, flags)
        }
        guard drawn > 0 else { return false }
        _ = GdiFlush()

        let pxBytes = rawBits.assumingMemoryBound(to: UInt8.self)
        for py in 0..<bh {
          let rowOff = py * bw * 4
          for px in 0..<bw {
            let i = rowOff + px * 4
            let lum = max(pxBytes[i], max(pxBytes[i + 1], pxBytes[i + 2]))
            if lum > 0 {
              canvas.blendCoverage(x: bx + px, y: by + py, colorARGB: colorARGB, coverage: lum)
            }
          }
        }
        return true
      }
      return true
    }()

    package static func ensureInstalled() {
      _ = installed
    }
  }
#endif
