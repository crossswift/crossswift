import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class VectorAndLocaleFuzzTests: XCTestCase {
  // MARK: - CrossImageCodec & ZlibInflater Round-Trip + Fuzzing

  func testZlibCompressStoreDecompressRoundTripAndFuzz() {
    runProperty(name: "zlib-roundtrip", iterations: 60) { rng, iter, hint in
      let raw: [UInt8]
      switch iter % 4 {
      case 0:
        // Highly compressible repetitive data
        let pat = rng.nextBytes(count: rng.nextInt(in: 1...8))
        let reps = rng.nextInt(in: 0...400)
        raw = (0..<reps).flatMap { _ in pat }
      case 1:
        // Random incompressible bytes
        raw = rng.nextBytes(count: rng.nextInt(in: 0...4096))
      case 2:
        // Mixed runs and random bytes
        var buf: [UInt8] = []
        for _ in 0..<rng.nextInt(in: 1...20) {
          if rng.nextBool() {
            buf.append(contentsOf: repeatElement(UInt8(rng.nextInt(in: 0...255)), count: rng.nextInt(in: 1...64)))
          } else {
            buf.append(contentsOf: rng.nextBytes(count: rng.nextInt(in: 1...32)))
          }
        }
        raw = buf
      default:
        // Empty or tiny edge cases
        raw = rng.nextBytes(count: rng.nextInt(in: 0...16))
      }

      let stored = CrossImageCodec.zlibStore(raw)
      let inflatedStored = ZlibInflater.decompress(stored)
      XCTAssertEqual(inflatedStored, raw, "zlibStore -> decompress mismatch \(hint)")

      let compressed = CrossImageCodec.zlibCompress(raw)
      let inflatedCompressed = ZlibInflater.decompress(compressed)
      XCTAssertEqual(inflatedCompressed, raw, "zlibCompress -> decompress mismatch \(hint)")

      // Bit-flipped compressed data must never crash or trap (either returns nil or valid bytes).
      if !compressed.isEmpty {
        let corrupted = rng.flipRandomBits(in: compressed, flips: rng.nextInt(in: 1...4))
        _ = ZlibInflater.decompress(corrupted)
        let truncated = Array(compressed.prefix(rng.nextInt(in: 0..<compressed.count)))
        _ = ZlibInflater.decompress(truncated)
      }
    }

    // Pure random garbage fed into zlib & raw inflate must never crash.
    runProperty(name: "zlib-random-fuzz", iterations: 80) { rng, _, _ in
      let garbage = rng.nextBytes(count: rng.nextInt(in: 0...256))
      _ = ZlibInflater.decompress(garbage)
      _ = ZlibInflater.inflateRaw(garbage)
    }
  }

  func testCrossImageCodecPNGRoundTripAndBitFlipFuzz() {
    runProperty(name: "png-roundtrip-fuzz", iterations: 40) { rng, iter, hint in
      let w = rng.nextInt(in: 1...64)
      let h = rng.nextInt(in: 1...48)
      var rgba = [UInt8](repeating: 0, count: w * h * 4)

      if iter % 2 == 0 {
        // Structured gradient + alpha pattern (exercises Sub filter + LZ77)
        for y in 0..<h {
          for x in 0..<w {
            let i = (y * w + x) * 4
            rgba[i] = UInt8((x * 255) / max(1, w - 1))
            rgba[i + 1] = UInt8((y * 255) / max(1, h - 1))
            rgba[i + 2] = UInt8((x ^ y) & 0xFF)
            rgba[i + 3] = (x + y) % 3 == 0 ? 200 : 255
          }
        }
      } else {
        rgba = rng.nextBytes(count: w * h * 4)
      }

      let png = CrossImageCodec.encodePNG(rgba: rgba, width: w, height: h)
      XCTAssertGreaterThan(png.count, 32, "PNG too small \(hint)")

      let dims = CrossImageCodec.parseDimensions(png)
      XCTAssertEqual(dims?.width, w, "parseDimensions width mismatch \(hint)")
      XCTAssertEqual(dims?.height, h, "parseDimensions height mismatch \(hint)")

      let decoded = CrossImageCodec.decodePNG(png)
      XCTAssertNotNil(decoded, "decodePNG returned nil on valid PNG \(hint)")
      XCTAssertEqual(decoded?.width, w, "Decoded width mismatch \(hint)")
      XCTAssertEqual(decoded?.height, h, "Decoded height mismatch \(hint)")
      XCTAssertEqual(decoded?.rgba, rgba, "Decoded RGBA pixel mismatch \(hint)")

      // BGRA swizzle parity.
      var bgra = rgba
      for i in stride(from: 0, to: bgra.count, by: 4) {
        bgra.swapAt(i, i + 2)
      }
      let pngFromBGRA = CrossImageCodec.encodePNG(bgra: bgra, width: w, height: h)
      XCTAssertEqual(pngFromBGRA, png, "BGRA encode parity mismatch \(hint)")

      // Mutated / bit-flipped / truncated PNGs must never crash or trap.
      let pngBytes = Array(png)
      let flipped = rng.flipRandomBits(in: pngBytes, flips: rng.nextInt(in: 1...6))
      _ = CrossImageCodec.decodePNG(Data(flipped))
      _ = CrossImageCodec.parseDimensions(Data(flipped))
      let truncLen = rng.nextInt(in: 0..<pngBytes.count)
      _ = CrossImageCodec.decodePNG(Data(pngBytes.prefix(truncLen)))
      _ = CrossImageCodec.parseDimensions(Data(pngBytes.prefix(truncLen)))
    }
  }

  // MARK: - PDFVectorParser Fuzzing

  func testPDFVectorParserGrammarAndBitFlipFuzz() {
    let ops = ["m", "l", "c", "v", "y", "re", "h", "f", "f*", "S", "s", "B", "b", "q", "Q", "cm"]

    runProperty(name: "pdf-vector-parser-fuzz", iterations: 60) { rng, iter, hint in
      let w = rng.nextInt(in: 8...256)
      let h = rng.nextInt(in: 8...256)

      // Build a grammar-guided PDF content stream.
      var stream = "q 1 0 0 1 0 0 cm "
      let cmdCount = rng.nextInt(in: 1...12)
      for _ in 0..<cmdCount {
        let op = rng.nextChoice(ops)
        switch op {
        case "m", "l":
          stream += "\(rng.nextInt(in: 0...w)) \(rng.nextInt(in: 0...h)) \(op) "
        case "c":
          let nums = (0..<6).map { _ in "\(rng.nextInt(in: 0...w))" }.joined(separator: " ")
          stream += "\(nums) c "
        case "v", "y":
          let nums = (0..<4).map { _ in "\(rng.nextInt(in: 0...w))" }.joined(separator: " ")
          stream += "\(nums) \(op) "
        case "re":
          stream += "\(rng.nextInt(in: 0...w)) \(rng.nextInt(in: 0...h)) \(rng.nextInt(in: 1...40)) \(rng.nextInt(in: 1...40)) re "
        case "cm":
          stream += "1 0 0 1 \(rng.nextInt(in: -10...10)) \(rng.nextInt(in: -10...10)) cm "
        default:
          stream += "\(op) "
        }
      }
      stream += "0 0 10 10 re f Q\n"

      let useFlate = iter % 2 == 1
      let rawStreamBytes = Array(stream.utf8)
      let payloadBytes = useFlate ? CrossImageCodec.zlibCompress(rawStreamBytes) : rawStreamBytes
      let filterHeader = useFlate ? "/Filter /FlateDecode " : ""

      var pdfBytes: [UInt8] = []
      let header = "%PDF-1.4\n1 0 obj\n<< /MediaBox [0 0 \(w) \(h)] \(filterHeader)/Length \(payloadBytes.count) >>\nstream\n"
      let footer = "\nendstream\nendobj\n%%EOF\n"
      pdfBytes.append(contentsOf: header.utf8)
      pdfBytes.append(contentsOf: payloadBytes)
      pdfBytes.append(contentsOf: footer.utf8)

      let parsed = PDFVectorParser.parse(data: Data(pdfBytes))
      XCTAssertNotNil(parsed, "Valid grammar PDF failed to parse (flate=\(useFlate)) \(hint)")
      if let img = parsed {
        XCTAssertEqual(img.bounds.width, Double(w), accuracy: 1e-6, "PDF width mismatch \(hint)")
        XCTAssertEqual(img.bounds.height, Double(h), accuracy: 1e-6, "PDF height mismatch \(hint)")
        XCTAssertFalse(img.paths.isEmpty, "PDF produced zero paths \(hint)")
      }

      // Bit-flipped & truncated PDF must never crash.
      let mutated = rng.flipRandomBits(in: pdfBytes, flips: rng.nextInt(in: 1...8))
      _ = PDFVectorParser.parse(data: Data(mutated))
      _ = PDFVectorParser.parse(data: Data(pdfBytes.prefix(rng.nextInt(in: 0..<pdfBytes.count))))
    }

    // Pure random bytes into PDFVectorParser.
    runProperty(name: "pdf-random-bytes-fuzz", iterations: 60) { rng, _, _ in
      let garbage = Data(rng.nextBytes(count: rng.nextInt(in: 0...300)))
      _ = PDFVectorParser.parse(data: garbage)
    }
  }

  // MARK: - VectorImage SVG Path Grammar Fuzzing

  func testVectorImageSVGPathFuzz() {
    let cmds = ["M", "m", "L", "l", "H", "h", "V", "v", "C", "c", "S", "s", "Q", "q", "T", "t", "A", "a", "Z", "z"]

    runProperty(name: "svg-path-grammar-fuzz", iterations: 100) { rng, _, _ in
      var d = ""
      let parts = rng.nextInt(in: 0...18)
      for _ in 0..<parts {
        d.append(rng.nextChoice(cmds))
        let argCount = rng.nextInt(in: 0...7)
        for _ in 0..<argCount {
          d.append(rng.nextBool() ? " " : ",")
          switch rng.nextInt(in: 0...5) {
          case 0: d.append(String(format: "%.2f", rng.nextDouble(in: -200...200)))
          case 1: d.append("\(rng.nextInt(in: -50...50))")
          case 2: d.append("1e-5")
          case 3: d.append("0")
          case 4: d.append(".5")
          default: d.append(rng.nextChoice(["-0", "1e99", "NaN", "inf", ""]))
          }
        }
      }
      _ = VectorImage.parse(d)

      // Also fuzz random ASCII/Unicode strings.
      let noise = rng.nextASCIIString(maxLength: 80)
      _ = VectorImage.parse(noise)
    }
  }

  // MARK: - XCStringsCatalog & Locale Fuzzing

  func testXCStringsCatalogFuzzAndResolution() {
    runProperty(name: "xcstrings-catalog-fuzz", iterations: 60) { rng, iter, hint in
      let catalog = XCStringsCatalog()

      // Valid structured catalog with random keys, plural rules, and locale overrides.
      let key = "key_\(iter)_\(rng.nextInt(in: 0...100))"
      let enVal = "Hello \(iter)"
      let zhVal = "你好 \(iter)"
      let json = """
      {
        "sourceLanguage": "en",
        "strings": {
          "\(key)": {
            "localizations": {
              "en": { "stringUnit": { "state": "translated", "value": "\(enVal)" } },
              "zh-Hans": { "stringUnit": { "state": "translated", "value": "\(zhVal)" } }
            }
          }
        },
        "version": "1.0"
      }
      """
      let loaded = catalog.load(data: Data(json.utf8))
      XCTAssertTrue(loaded, "Valid xcstrings JSON failed to load \(hint)")

      catalog.preferredLanguage = "zh-Hans"
      XCTAssertEqual(catalog.resolve(key: key), zhVal, "zh-Hans lookup mismatch \(hint)")
      catalog.preferredLanguage = "en"
      XCTAssertEqual(catalog.resolve(key: key), enVal, "en lookup mismatch \(hint)")

      // Fuzz preferredLocalizations with arbitrary locale identifiers.
      let randomPrefs = (0..<rng.nextInt(in: 0...5)).map { _ in
        rng.nextChoice(["en", "en-US", "zh-Hans-CN", "zh_Hant_TW", "ja-JP", "C", "POSIX", "", "xx_YY.UTF-8", rng.nextASCIIString(maxLength: 16)])
      }
      _ = XCStringsCatalog.preferredLocalizations(from: ["en", "zh-Hans", "ja", "de"], forPreferences: randomPrefs)

      // Corrupted / random JSON bytes must never crash load(data:).
      let corrupted = Data(rng.flipRandomBits(in: Array(json.utf8), flips: rng.nextInt(in: 1...8)))
      _ = catalog.load(data: corrupted)
      _ = catalog.load(data: Data(rng.nextBytes(count: rng.nextInt(in: 0...128))))
    }
  }

  func testLocaleAndPreferencesEdgeCases() {
    let identifiers = [
      "en_US", "en-GB", "zh_Hans_CN", "zh-Hant-TW", "ja_JP", "ar_SA",
      "fr-FR", "de_DE", "", "C", "POSIX", "en_001", "und",
    ]
    for id in identifiers {
      let locale = Locale(identifier: id)
      #if CROSS_SWIFTUI_ZERO_FOUNDATION || (CROSS_SWIFTUI_ESSENTIALS && (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)))
        XCTAssertEqual(locale.identifier, id)
      #else
        // Foundation may canonicalize identifiers such as zh_Hans_CN, C and POSIX.
        XCTAssertEqual(Locale(identifier: locale.identifier).identifier, locale.identifier)
        if !id.isEmpty { XCTAssertFalse(locale.identifier.isEmpty) }
      #endif
    }

    #if CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI) && (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY))
      // Invalid domain names containing path separators or NUL must be rejected by DesktopPreferences.
      for badSuite in ["foo/bar", "foo\\bar", "bad\0suite", "C:drive"] {
        XCTAssertNil(DesktopPreferences(suite: badSuite), "DesktopPreferences accepted unsafe suite '\(badSuite)'")
      }
    #endif
  }
}
