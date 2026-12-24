import Foundation
import XCTest

@testable import CrossAppKit

#if os(Windows)
  import WinSDK
#endif

/// Reference Windows `CommandLineToArgvW` unquoting parser for a single quoted argument token.
private func parseWindowsArgvToken(_ quoted: String) -> String {
  let scalars = Array(quoted.unicodeScalars)
  var out = ""
  var i = 0
  var inQuotes = false
  while i < scalars.count {
    if scalars[i] == "\\" {
      var bsCount = 0
      while i < scalars.count && scalars[i] == "\\" {
        bsCount += 1
        i += 1
      }
      if i < scalars.count && scalars[i] == "\"" {
        out.append(String(repeating: "\\", count: bsCount / 2))
        if bsCount % 2 == 1 {
          out.append("\"")
        } else {
          inQuotes.toggle()
        }
        i += 1
      } else {
        out.append(String(repeating: "\\", count: bsCount))
      }
    } else if scalars[i] == "\"" {
      inQuotes.toggle()
      i += 1
    } else {
      out.unicodeScalars.append(scalars[i])
      i += 1
    }
  }
  return out
}

final class AppKitRegressionAndPerfTests: XCTestCase {
  // MARK: - X17: Win32AppKitBridge Quoting & CF_DIB Bounds Validation

  #if os(Windows)
    func testX17Win32CommandLineQuotingRoundTripsUnderCommandLineToArgvWRules() {
      let cases = [
        #"C:\dir\"#,
        #"C:\Program Files\My App\"#,
        #"C:\dir\\sub\\\"#,
        #"hello "world""#,
        #"a\"b\\""#,
        #"\"#,
        #"\\\"#,
        #"plain"#,
        #"with spaces and "quotes" and trailing \"#,
        #""""#,
        #"foo\\bar\"baz\\"#,
      ]

      for raw in cases {
        let quoted = _Win32AppKit.quoteWindowsCommandLineArgument(raw)
        XCTAssertTrue(quoted.hasPrefix("\"") && quoted.hasSuffix("\""), "Quoted arg must be wrapped in quotes: \(quoted)")
        let roundTripped = parseWindowsArgvToken(quoted)
        XCTAssertEqual(roundTripped, raw, "X17: CommandLineToArgvW round-trip failed for '\(raw)' -> '\(quoted)'")
      }
    }

    func testX17Win32ValidatedDIBBitsOffsetRejectsMalformedAndOverflowingHeaders() {
      let hdrSize = MemoryLayout<BITMAPINFOHEADER>.size

      // Valid 32-bit 4x4 BI_RGB DIB: header (40) + 4*4*4 (64) = 104 bytes.
      XCTAssertEqual(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: hdrSize + 64,
          headerSize: hdrSize,
          width: 4,
          height: 4,
          bitCount: 32,
          compression: UInt32(BI_RGB),
          clrUsed: 0,
          sizeImage: 0
        ),
        hdrSize
      )

      // Valid top-down (negative height) 24-bit 3x2 DIB: stride = ((3*24+31)/32)*4 = 12, total pixels = 24.
      XCTAssertEqual(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: hdrSize + 24,
          headerSize: hdrSize,
          width: 3,
          height: -2,
          bitCount: 24,
          compression: UInt32(BI_RGB),
          clrUsed: 0,
          sizeImage: 0
        ),
        hdrSize
      )

      // Valid 8-bit paletted DIB with 16 colors: palette = 16 * 4 = 64, pixels 4x4 = 16.
      XCTAssertEqual(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: hdrSize + 64 + 16,
          headerSize: hdrSize,
          width: 4,
          height: 4,
          bitCount: 8,
          compression: UInt32(BI_RGB),
          clrUsed: 16,
          sizeImage: 0
        ),
        hdrSize + 64
      )

      // Valid BI_BITFIELDS (32-bit): adds 12-byte color masks when headerSize == 40.
      XCTAssertEqual(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: hdrSize + 12 + 16,
          headerSize: hdrSize,
          width: 2,
          height: 2,
          bitCount: 32,
          compression: UInt32(BI_BITFIELDS),
          clrUsed: 0,
          sizeImage: 0
        ),
        hdrSize + 12
      )

      // Truncated buffer smaller than BITMAPINFOHEADER.
      XCTAssertNil(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: hdrSize - 1,
          headerSize: hdrSize,
          width: 1,
          height: 1,
          bitCount: 32,
          compression: UInt32(BI_RGB),
          clrUsed: 0,
          sizeImage: 0
        )
      )

      // Truncated pixel payload (1 byte short).
      XCTAssertNil(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: hdrSize + 63,
          headerSize: hdrSize,
          width: 4,
          height: 4,
          bitCount: 32,
          compression: UInt32(BI_RGB),
          clrUsed: 0,
          sizeImage: 0
        )
      )

      // Extreme overflow dimensions (Int32.max x Int32.max).
      XCTAssertNil(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: 4096,
          headerSize: hdrSize,
          width: Int32.max,
          height: Int32.max,
          bitCount: 32,
          compression: UInt32(BI_RGB),
          clrUsed: 0,
          sizeImage: 0
        )
      )

      // Invalid bitCount and clrUsed > 2^bpp.
      XCTAssertNil(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: 4096,
          headerSize: hdrSize,
          width: 4,
          height: 4,
          bitCount: 12,
          compression: UInt32(BI_RGB),
          clrUsed: 0,
          sizeImage: 0
        )
      )
      XCTAssertNil(
        _Win32AppKit.validatedDIBBitsOffset(
          bufferSize: 4096,
          headerSize: hdrSize,
          width: 4,
          height: 4,
          bitCount: 8,
          compression: UInt32(BI_RGB),
          clrUsed: 512,
          sizeImage: 0
        )
      )
    }
  #endif

  // MARK: - PureSwiftRasterizer Stroke/Fill/PNG Parity & Performance

  func testPureSwiftRasterizerStrokeFillParityAndMultiSegmentSpeed() throws {
    let w = 256
    let h = 256
    let canvas = try XCTUnwrap(CrossOffscreenCanvas(width: w, height: h))

    // Build a 160-segment zigzag stroke path spanning the canvas.
    var commands: [Double] = [0, 16, 128]
    for i in 1...160 {
      let x = 16.0 + Double(i) * (224.0 / 160.0)
      let y = (i % 2 == 0) ? 100.0 : 156.0
      commands.append(contentsOf: [1, x, y])
    }

    let start = Date()
    canvas.drawShape(
      x: 20, y: 20, width: 216, height: 60, radius: 12,
      fillARGB: 0xFF1080E0, strokeARGB: 0xFFFFFFFF, strokeWidth: 2.0
    )
    canvas.drawPath(
      commands: commands,
      fillARGB: 0,
      strokeARGB: 0xFFE02020,
      strokeWidth: 3.0
    )
    let png = canvas.finishPNG()
    let elapsed = Date().timeIntervalSince(start)

    XCTAssertLessThan(elapsed, 2.0, "PureSwiftRasterizer 256x256 160-segment stroke regressed (\(elapsed)s)")

    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(png))
    XCTAssertEqual(decoded.width, w)
    XCTAssertEqual(decoded.height, h)
    XCTAssertEqual(decoded.rgba.count, w * h * 4)

    // Solid interior of top rounded rect (~(128, 50)) must be blue (R=0x10, G=0x80, B=0xE0, A=0xFF).
    let fillIdx = (50 * w + 128) * 4
    XCTAssertEqual(decoded.rgba[fillIdx + 0], 0x10)
    XCTAssertEqual(decoded.rgba[fillIdx + 1], 0x80)
    XCTAssertEqual(decoded.rgba[fillIdx + 2], 0xE0)
    XCTAssertEqual(decoded.rgba[fillIdx + 3], 0xFF)

    // Far bottom corner ~(240, 240) must remain completely transparent.
    let cornerIdx = (240 * w + 240) * 4
    XCTAssertEqual(decoded.rgba[cornerIdx + 3], 0)

    // Stroke region around y=128 should contain bright red stroked pixels.
    var redStrokePixels = 0
    for x in 20..<236 {
      let idx = (128 * w + x) * 4
      if decoded.rgba[idx] > 160 && decoded.rgba[idx + 3] > 180 {
        redStrokePixels += 1
      }
    }
    XCTAssertGreaterThan(redStrokePixels, 40, "Expected stroked path pixels along midline y=128")
  }

  // MARK: - NSLayoutConstraint Activation Perf & Correctness

  @MainActor
  func testNSLayoutConstraintBulkActivationAndDeactivationPerfAndCorrectness() async {
    let container = CrossAppKit.NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    var views: [CrossAppKit.NSView] = []
    var constraints: [CrossAppKit.NSLayoutConstraint] = []
    views.reserveCapacity(200)
    constraints.reserveCapacity(400)

    for i in 0..<200 {
      let v = CrossAppKit.NSView(frame: .zero)
      v.translatesAutoresizingMaskIntoConstraints = false
      container.addSubview(v)
      views.append(v)
      let cW = v.widthAnchor.constraint(equalToConstant: CGFloat(40 + (i % 20)))
      let cH = v.heightAnchor.constraint(equalToConstant: CGFloat(20 + (i % 10)))
      constraints.append(cW)
      constraints.append(cH)
    }

    let start = Date()
    CrossAppKit.NSLayoutConstraint.activate(constraints)
    // Toggle a subset individually to exercise per-view bucket updates without O(C^2) scans.
    for i in stride(from: 0, to: constraints.count, by: 4) {
      constraints[i].isActive = false
      constraints[i].isActive = true
    }
    let activeCount = CrossAppKit.NSLayoutConstraint._activeConstraints(for: [views[0]]).count
    CrossAppKit.NSLayoutConstraint.deactivate(constraints)
    let elapsed = Date().timeIntervalSince(start)

    XCTAssertEqual(activeCount, 2, "Expected 2 active constraints on views[0]")
    XCTAssertEqual(
      CrossAppKit.NSLayoutConstraint._activeConstraints(for: [views[0]]).count,
      0,
      "Constraints remained active after deactivate"
    )
    XCTAssertLessThan(elapsed, 2.0, "NSLayoutConstraint bulk activation regressed to quadratic time (\(elapsed)s)")
  }
}
