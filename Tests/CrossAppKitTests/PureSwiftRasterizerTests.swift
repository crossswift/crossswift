import Foundation
import XCTest
@testable import CrossAppKit
#if os(macOS) && canImport(ImageIO)
  import ImageIO
#endif

final class PureSwiftRasterizerTests: XCTestCase {
  func testPNGEncodeDecodeRoundTripAndMultiBlock() throws {
    // 180 x 120 x 4 = 86,400 bytes -> exercises multi-block zlib stored encoding (> 65535 bytes).
    let w = 180
    let h = 120
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h {
      for x in 0..<w {
        let i = (y * w + x) * 4
        rgba[i] = UInt8((x * 255) / (w - 1))
        rgba[i + 1] = UInt8((y * 255) / (h - 1))
        rgba[i + 2] = UInt8((x + y) & 0xFF)
        rgba[i + 3] = (x + y) % 5 == 0 ? 128 : 255
      }
    }

    let png = CrossImageCodec.encodePNG(rgba: rgba, width: w, height: h)
    XCTAssertGreaterThan(png.count, 32)

    let dims = try XCTUnwrap(CrossImageCodec.parseDimensions(png))
    XCTAssertEqual(dims.width, w)
    XCTAssertEqual(dims.height, h)

    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(png))
    XCTAssertEqual(decoded.width, w)
    XCTAssertEqual(decoded.height, h)
    XCTAssertEqual(decoded.rgba, rgba)

    // Verify BGRA swizzle encoder matches identical RGBA bytes.
    var bgra = [UInt8](repeating: 0, count: w * h * 4)
    for i in stride(from: 0, to: rgba.count, by: 4) {
      bgra[i] = rgba[i + 2]
      bgra[i + 1] = rgba[i + 1]
      bgra[i + 2] = rgba[i]
      bgra[i + 3] = rgba[i + 3]
    }
    let pngFromBGRA = CrossImageCodec.encodePNG(bgra: bgra, width: w, height: h)
    XCTAssertEqual(pngFromBGRA, png)

    // Verify Apple ImageIO on macOS decodes our pure-Swift PNG with exact dimensions.
    #if os(macOS) && canImport(ImageIO)
      let src = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let cgImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
      XCTAssertEqual(cgImg.width, w)
      XCTAssertEqual(cgImg.height, h)
    #endif
  }

  func testHeaderDimensionParsersCoverPNGJPEGGIFBMPWebPAndFiles() throws {
    // GIF89a 320x240
    let gif = Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x40, 0x01, 0xF0, 0x00])
    let gifDims = try XCTUnwrap(CrossImageCodec.parseDimensions(gif))
    XCTAssertEqual(gifDims.width, 320)
    XCTAssertEqual(gifDims.height, 240)

    // BMP BITMAPINFOHEADER 640x(-480) top-down
    var bmp = [UInt8](repeating: 0, count: 26)
    bmp[0] = 0x42
    bmp[1] = 0x4D
    bmp[14] = 40
    bmp[18] = 0x80
    bmp[19] = 0x02  // 640
    let neg480 = UInt32(bitPattern: Int32(-480))
    bmp[22] = UInt8(neg480 & 0xFF)
    bmp[23] = UInt8((neg480 >> 8) & 0xFF)
    bmp[24] = UInt8((neg480 >> 16) & 0xFF)
    bmp[25] = UInt8((neg480 >> 24) & 0xFF)
    let bmpDims = try XCTUnwrap(CrossImageCodec.parseDimensions(Data(bmp)))
    XCTAssertEqual(bmpDims.width, 640)
    XCTAssertEqual(bmpDims.height, 480)

    // JPEG SOI + APP0 + SOF0 (width=800, height=600)
    let jpeg = Data([
      0xFF, 0xD8,
      0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00,
      0xFF, 0xC0, 0x00, 0x0B, 0x08,
      0x02, 0x58,  // height 600
      0x03, 0x20,  // width 800
      0x03, 0x01, 0x11, 0x00,
    ])
    let jpegDims = try XCTUnwrap(CrossImageCodec.parseDimensions(jpeg))
    XCTAssertEqual(jpegDims.width, 800)
    XCTAssertEqual(jpegDims.height, 600)

    // WebP VP8X (width=512 -> 511, height=256 -> 255)
    var webp = [UInt8](repeating: 0, count: 30)
    webp[0...3] = [0x52, 0x49, 0x46, 0x46]
    webp[8...15] = [0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x58]
    webp[24] = 0xFF
    webp[25] = 0x01
    webp[26] = 0x00  // 511 + 1 = 512
    webp[27] = 0xFF
    webp[28] = 0x00
    webp[29] = 0x00  // 255 + 1 = 256
    let webpDims = try XCTUnwrap(CrossImageCodec.parseDimensions(Data(webp)))
    XCTAssertEqual(webpDims.width, 512)
    XCTAssertEqual(webpDims.height, 256)

    // File dimension probe via NSImage(contentsOfFile:)
    let tmpURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossappkit-dims-\(UUID().uuidString).gif")
    try gif.write(to: tmpURL)
    defer { try? FileManager.default.removeItem(at: tmpURL) }
    let fileDims = try XCTUnwrap(CrossImageCodec.parseFileDimensions(tmpURL.path))
    XCTAssertEqual(fileDims.width, 320)
    XCTAssertEqual(fileDims.height, 240)
    let nsImg = try XCTUnwrap(CrossAppKit.NSImage(contentsOfFile: tmpURL.path))
    XCTAssertEqual(nsImg.size.width, 320)
    XCTAssertEqual(nsImg.size.height, 240)
  }

  func testBilinearResizeAndResizePNG() throws {
    let w = 64
    let h = 32
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    for p in 0..<(w * h) {
      rgba[p * 4] = 40
      rgba[p * 4 + 1] = 160
      rgba[p * 4 + 2] = 220
      rgba[p * 4 + 3] = 255
    }
    let png = CrossImageCodec.encodePNG(rgba: rgba, width: w, height: h)
    let resized = try XCTUnwrap(CrossImageCodec.resizePNG(png, maxDimension: 16))
    XCTAssertEqual(resized.width, 16)
    XCTAssertEqual(resized.height, 8)
    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(resized.data))
    XCTAssertEqual(decoded.width, 16)
    XCTAssertEqual(decoded.height, 8)
    XCTAssertEqual(decoded.rgba[0], 40)
    XCTAssertEqual(decoded.rgba[1], 160)
    XCTAssertEqual(decoded.rgba[2], 220)
    XCTAssertEqual(decoded.rgba[3], 255)
  }

  func testOffscreenCanvasRendersShapePathAndTextToValidPNG() throws {
    let canvas = try XCTUnwrap(CrossOffscreenCanvas(width: 96, height: 64))
    // Blue rounded rectangle with white stroke
    canvas.drawShape(
      x: 8, y: 8, width: 80, height: 48, radius: 10,
      fillARGB: 0xFF2060E0, strokeARGB: 0xFFFFFFFF, strokeWidth: 2
    )
    // Red cubic Bezier triangle/petal path
    let commands: [Double] = [
      0, 20, 20,
      1, 44, 20,
      2, 48, 30, 38, 42, 32, 44,
      3,
    ]
    canvas.drawPath(commands: commands, fillARGB: 0xFFE03030, strokeARGB: 0xFFFFFF00, strokeWidth: 1.5)
    canvas.drawText("OK", x: 52, y: 20, width: 30, height: 24, fontSize: 14, colorARGB: 0xFFFFFFFF)

    let png = canvas.finishPNG()
    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(png))
    XCTAssertEqual(decoded.width, 96)
    XCTAssertEqual(decoded.height, 64)

    // Corner outside rounded rect should stay transparent
    XCTAssertEqual(decoded.rgba[3], 0)
    // Interior of red path (~(32, 26)) should have strong red channel and full alpha
    let redIdx = (26 * 96 + 32) * 4
    XCTAssertGreaterThan(decoded.rgba[redIdx], 180)
    XCTAssertEqual(decoded.rgba[redIdx + 3], 255)
    // Interior of blue rounded rect outside path (~(16, 44)) should have strong blue channel
    let blueIdx = (44 * 96 + 16) * 4
    XCTAssertGreaterThan(decoded.rgba[blueIdx + 2], 180)
    XCTAssertEqual(decoded.rgba[blueIdx + 3], 255)

    #if os(macOS) && canImport(ImageIO)
      let src = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let cgImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
      XCTAssertEqual(cgImg.width, 96)
      XCTAssertEqual(cgImg.height, 64)
    #endif
  }

  func testPNGDeflateCompressesSubstantiallyAndDecodesInImageIO() throws {
    let w = 128
    let h = 128
    let rawSize = w * h * 4  // 65,536 bytes
    let canvas = try XCTUnwrap(CrossOffscreenCanvas(width: w, height: h))
    canvas.drawShape(
      x: 8, y: 8, width: 112, height: 112, radius: 16,
      fillARGB: 0xFF3366CC, strokeARGB: 0xFFFFFFFF, strokeWidth: 3
    )
    canvas.drawText("HELLO", x: 24, y: 48, width: 80, height: 32, fontSize: 16, colorARGB: 0xFFFFFFFF)

    let png = canvas.finishPNG()
    // RFC 1951 Sub-filtered LZ77 + fixed-Huffman deflate should shrink 65 KB UI graphics >10x.
    XCTAssertLessThan(png.count, rawSize / 8, "Expected compressed PNG to be much smaller than raw RGBA (\(png.count) vs \(rawSize))")

    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(png))
    XCTAssertEqual(decoded.width, w)
    XCTAssertEqual(decoded.height, h)
    XCTAssertEqual(decoded.rgba.count, rawSize)

    #if os(macOS) && canImport(ImageIO)
      let src = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let cgImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
      XCTAssertEqual(cgImg.width, w)
      XCTAssertEqual(cgImg.height, h)
    #endif
  }

  func testLinuxKeyvalTranslationCoversASCIIUnicodeControlAndNavigation() {
    let a = CrossAppKit.NSEvent.linuxKeyEvent(keyval: 0x0061)
    XCTAssertEqual(a.characters, "a")
    XCTAssertEqual(a.charactersIgnoringModifiers, "a")
    XCTAssertEqual(a.keyCode, 0x00)

    let ctrlC = CrossAppKit.NSEvent.linuxKeyEvent(keyval: 0x0063, modifierFlags: [.control])
    XCTAssertEqual(ctrlC.characters, "\u{0003}")
    XCTAssertEqual(ctrlC.charactersIgnoringModifiers, "c")

    let cjk = CrossAppKit.NSEvent.linuxKeyEvent(keyval: 0x0100_4E2D)  // '中'
    XCTAssertEqual(cjk.characters, "中")

    let up = CrossAppKit.NSEvent.linuxKeyEvent(keyval: 0xFF52)
    XCTAssertEqual(up.specialKey, .upArrow)
    XCTAssertEqual(up.keyCode, 0x7E)

    let ret = CrossAppKit.NSEvent.linuxKeyEvent(keyval: 0xFF0D)
    XCTAssertEqual(ret.specialKey, .carriageReturn)
    XCTAssertEqual(ret.keyCode, 0x24)

    let f5 = CrossAppKit.NSEvent.linuxKeyEvent(keyval: 0xFFC2)
    XCTAssertEqual(f5.specialKey, .f5)
    XCTAssertEqual(f5.keyCode, 0x60)
  }
}
