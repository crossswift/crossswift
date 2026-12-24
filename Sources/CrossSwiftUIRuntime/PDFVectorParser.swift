/// Minimal, zero-dependency single-page vector PDF parser for icon assets
/// (such as Apple `.xcassets` PDF vector imagesets used by Microsoft FluentIcons).
/// Extracts `/MediaBox` (or `/CropBox`) and converts PDF path operators
/// (`m`, `l`, `c`, `v`, `y`, `re`, `h`, `q`/`Q`/`cm`, `f`/`f*`/`S`/`s`/`B`/`b`)
/// from both uncompressed and `/FlateDecode` content streams into `VectorImage`.
package enum PDFVectorParser {
  private struct AffineMatrix {
    var a: Double = 1
    var b: Double = 0
    var c: Double = 0
    var d: Double = 1
    var e: Double = 0
    var f: Double = 0

    static let identity = AffineMatrix()

    /// Concatenates `local` onto `self` (`point -> local -> self`), matching PDF `cm`.
    func concatenating(_ local: AffineMatrix) -> AffineMatrix {
      AffineMatrix(
        a: local.a * a + local.b * c,
        b: local.a * b + local.b * d,
        c: local.c * a + local.d * c,
        d: local.c * b + local.d * d,
        e: local.e * a + local.f * c + e,
        f: local.e * b + local.f * d + f
      )
    }

    func apply(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(x: a * x + c * y + e, y: b * x + d * y + f)
    }
  }

  package static func parse(filePath: String) -> VectorImage? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)) else { return nil }
    return parse(data: data)
  }

  package static func parse(data: Data) -> VectorImage? {
    guard data.count >= 8 else { return nil }
    let bytes = [UInt8](data)

    guard let mediaBox = extractBox(named: "CropBox", in: bytes)
      ?? extractBox(named: "MediaBox", in: bytes),
      mediaBox.width > 0, mediaBox.height > 0
    else {
      return nil
    }

    let streams = extractContentStreams(bytes: bytes)
    var paths: [Path] = []
    for streamBytes in streams {
      let parsed = parseContentStream(streamBytes, mediaBox: mediaBox)
      paths.append(contentsOf: parsed)
    }
    guard !paths.isEmpty else { return nil }
    return VectorImage(bounds: mediaBox, paths: paths, strokeWidth: 0)
  }

  private static func extractBox(named name: String, in bytes: [UInt8]) -> CGRect? {
    let marker = Array(("/\(name)").utf8)
    var i = 0
    while i + marker.count <= bytes.count {
      var match = true
      for k in 0..<marker.count where bytes[i + k] != marker[k] {
        match = false
        break
      }
      if match {
        var j = i + marker.count
        while j < bytes.count && (bytes[j] == 0x20 || bytes[j] == 0x09 || bytes[j] == 0x0A || bytes[j] == 0x0D) {
          j += 1
        }
        if j < bytes.count && bytes[j] == 0x5B { // '['
          j += 1
          let start = j
          while j < bytes.count && bytes[j] != 0x5D { j += 1 }
          if j < bytes.count {
            let inner = String(decoding: bytes[start..<j], as: UTF8.self)
            let vals = inner.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
            if vals.count == 4, vals.allSatisfy(\.isFinite) {
              let minX = min(vals[0], vals[2])
              let minY = min(vals[1], vals[3])
              let w = abs(vals[2] - vals[0])
              let h = abs(vals[3] - vals[1])
              return CGRect(x: minX, y: minY, width: w, height: h)
            }
          }
        }
      }
      i += 1
    }
    return nil
  }

  private static func extractContentStreams(bytes: [UInt8]) -> [[UInt8]] {
    let streamMarker: [UInt8] = Array("stream".utf8)
    let endMarker: [UInt8] = Array("endstream".utf8)
    var results: [[UInt8]] = []
    var idx = 0

    func matches(_ pattern: [UInt8], at pos: Int) -> Bool {
      guard pos + pattern.count <= bytes.count else { return false }
      for k in 0..<pattern.count where bytes[pos + k] != pattern[k] {
        return false
      }
      return true
    }

    while idx < bytes.count {
      guard matches(streamMarker, at: idx) else {
        idx += 1
        continue
      }
      // Ensure "stream" is not part of "endstream" or another identifier.
      let prevIsAlpha = idx > 0 && isASCIIAlpha(bytes[idx - 1])
      let afterPos = idx + streamMarker.count
      guard !prevIsAlpha, afterPos < bytes.count,
            bytes[afterPos] == 0x0A || bytes[afterPos] == 0x0D
      else {
        idx += 1
        continue
      }

      // Inspect the preceding dictionary snippet for filter / stream type.
      let dictStart = max(0, idx - 512)
      let dictSnippet = String(bytes: bytes[dictStart..<idx], encoding: .isoLatin1) ?? ""
      let isNonContent =
        dictSnippet.contains("/Type /XRef")
        || dictSnippet.contains("/Type/XRef")
        || dictSnippet.contains("/Type /ObjStm")
        || dictSnippet.contains("/Type/ObjStm")
        || dictSnippet.contains("/Subtype /Image")
        || dictSnippet.contains("/Subtype/Image")
        || dictSnippet.contains("/Type /Metadata")
        || dictSnippet.contains("/Type/Metadata")
      let isFlate = dictSnippet.contains("/FlateDecode")

      // Skip CRLF or LF after "stream".
      var contentStart = afterPos
      if bytes[contentStart] == 0x0D {
        contentStart += 1
        if contentStart < bytes.count && bytes[contentStart] == 0x0A {
          contentStart += 1
        }
      } else if bytes[contentStart] == 0x0A {
        contentStart += 1
      }

      // Find matching "endstream".
      var contentEnd = contentStart
      while contentEnd < bytes.count && !matches(endMarker, at: contentEnd) {
        contentEnd += 1
      }
      guard contentEnd < bytes.count else { break }

      if !isNonContent {
        var trimmedEnd = contentEnd
        while trimmedEnd > contentStart && (bytes[trimmedEnd - 1] == 0x0A || bytes[trimmedEnd - 1] == 0x0D) {
          trimmedEnd -= 1
        }
        let rawSlice = Array(bytes[contentStart..<trimmedEnd])
        let decodedBytes: [UInt8]?
        if isFlate {
          decodedBytes = ZlibInflater.decompress(rawSlice)
        } else {
          decodedBytes = rawSlice
        }
        if let decodedBytes {
          results.append(decodedBytes)
        }
      }

      idx = contentEnd + endMarker.count
    }

    return results
  }

  private static func isASCIIAlpha(_ b: UInt8) -> Bool {
    (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
  }

  private static func parseContentStream(_ bytes: [UInt8], mediaBox: CGRect) -> [Path] {
    let tokens = tokenize(bytes)
    var paths: [Path] = []
    var currentPath = Path()
    var hasSubpath = false
    var currentPoint = CGPoint.zero
    var startPoint = CGPoint.zero
    var ctm = AffineMatrix.identity
    var stack: [AffineMatrix] = []
    var operands: [Double] = []

    func mapPoint(_ x: Double, _ y: Double) -> CGPoint {
      let t = ctm.apply(x, y)
      return CGPoint(x: t.x, y: mediaBox.minY + mediaBox.maxY - t.y)
    }

    func commitPath(close: Bool) {
      if close && hasSubpath {
        currentPath.closeSubpath()
      }
      if hasSubpath {
        paths.append(currentPath)
      }
      currentPath = Path()
      hasSubpath = false
    }

    for token in tokens {
      if let num = Double(token) {
        operands.append(num)
        continue
      }

      switch token {
      case "q":
        stack.append(ctm)
      case "Q":
        if let saved = stack.popLast() { ctm = saved }
      case "cm":
        if operands.count >= 6 {
          let n = operands.count
          let m = AffineMatrix(
            a: operands[n - 6], b: operands[n - 5],
            c: operands[n - 4], d: operands[n - 3],
            e: operands[n - 2], f: operands[n - 1]
          )
          ctm = ctm.concatenating(m)
        }
      case "m":
        if operands.count >= 2 {
          let x = operands[operands.count - 2]
          let y = operands[operands.count - 1]
          let pt = mapPoint(x, y)
          currentPath.move(to: pt)
          currentPoint = CGPoint(x: x, y: y)
          startPoint = currentPoint
          hasSubpath = true
        }
      case "l":
        if operands.count >= 2 {
          let x = operands[operands.count - 2]
          let y = operands[operands.count - 1]
          currentPath.addLine(to: mapPoint(x, y))
          currentPoint = CGPoint(x: x, y: y)
          hasSubpath = true
        }
      case "c":
        if operands.count >= 6 {
          let n = operands.count
          let c1 = mapPoint(operands[n - 6], operands[n - 5])
          let c2 = mapPoint(operands[n - 4], operands[n - 3])
          let endX = operands[n - 2]
          let endY = operands[n - 1]
          currentPath.addCurve(to: mapPoint(endX, endY), control1: c1, control2: c2)
          currentPoint = CGPoint(x: endX, y: endY)
          hasSubpath = true
        }
      case "v":
        if operands.count >= 4 {
          let n = operands.count
          let c1 = mapPoint(currentPoint.x, currentPoint.y)
          let c2 = mapPoint(operands[n - 4], operands[n - 3])
          let endX = operands[n - 2]
          let endY = operands[n - 1]
          currentPath.addCurve(to: mapPoint(endX, endY), control1: c1, control2: c2)
          currentPoint = CGPoint(x: endX, y: endY)
          hasSubpath = true
        }
      case "y":
        if operands.count >= 4 {
          let n = operands.count
          let c1 = mapPoint(operands[n - 4], operands[n - 3])
          let endX = operands[n - 2]
          let endY = operands[n - 1]
          let endPt = mapPoint(endX, endY)
          currentPath.addCurve(to: endPt, control1: c1, control2: endPt)
          currentPoint = CGPoint(x: endX, y: endY)
          hasSubpath = true
        }
      case "re":
        if operands.count >= 4 {
          let n = operands.count
          let x = operands[n - 4]
          let y = operands[n - 3]
          let w = operands[n - 2]
          let h = operands[n - 1]
          currentPath.move(to: mapPoint(x, y))
          currentPath.addLine(to: mapPoint(x + w, y))
          currentPath.addLine(to: mapPoint(x + w, y + h))
          currentPath.addLine(to: mapPoint(x, y + h))
          currentPath.closeSubpath()
          currentPoint = CGPoint(x: x, y: y)
          startPoint = currentPoint
          hasSubpath = true
        }
      case "h":
        if hasSubpath {
          currentPath.closeSubpath()
          currentPoint = startPoint
        }
      case "f", "F", "f*", "B", "B*", "S":
        commitPath(close: false)
      case "b", "b*", "s":
        commitPath(close: true)
      case "n":
        // End path without filling or stroking (e.g. after clipping W/W*).
        currentPath = Path()
        hasSubpath = false
      default:
        break
      }
      operands.removeAll(keepingCapacity: true)
    }

    return paths
  }

  private static func tokenize(_ bytes: [UInt8]) -> [String] {
    var tokens: [String] = []
    var i = 0
    let count = bytes.count

    func isWhitespace(_ b: UInt8) -> Bool {
      b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C || b == 0x00
    }

    func isDelimiter(_ b: UInt8) -> Bool {
      switch b {
      case 0x28, 0x29, 0x3C, 0x3E, 0x5B, 0x5D, 0x7B, 0x7D, 0x2F, 0x25:
        return true
      default:
        return false
      }
    }

    while i < count {
      let b = bytes[i]
      if isWhitespace(b) {
        i += 1
        continue
      }
      if b == 0x25 { // '%' comment
        while i < count && bytes[i] != 0x0A && bytes[i] != 0x0D { i += 1 }
        continue
      }
      if b == 0x28 { // '(' literal string
        var depth = 1
        i += 1
        while i < count && depth > 0 {
          if bytes[i] == 0x5C { i += 2; continue }
          if bytes[i] == 0x28 { depth += 1 }
          else if bytes[i] == 0x29 { depth -= 1 }
          i += 1
        }
        continue
      }
      if b == 0x3C { // '<' hex string or '<<' dict
        if i + 1 < count && bytes[i + 1] == 0x3C {
          var depth = 1
          i += 2
          while i + 1 < count && depth > 0 {
            if bytes[i] == 0x3C && bytes[i + 1] == 0x3C { depth += 1; i += 2 }
            else if bytes[i] == 0x3E && bytes[i + 1] == 0x3E { depth -= 1; i += 2 }
            else { i += 1 }
          }
        } else {
          i += 1
          while i < count && bytes[i] != 0x3E { i += 1 }
          if i < count { i += 1 }
        }
        continue
      }
      if b == 0x5B || b == 0x5D { // '[' or ']'
        i += 1
        continue
      }
      if b == 0x2F { // '/' name
        let start = i
        i += 1
        while i < count && !isWhitespace(bytes[i]) && !isDelimiter(bytes[i]) { i += 1 }
        if let name = String(bytes: bytes[start..<i], encoding: .isoLatin1) {
          tokens.append(name)
        }
        continue
      }
      let start = i
      while i < count && !isWhitespace(bytes[i]) && !isDelimiter(bytes[i]) { i += 1 }
      if i > start, let tok = String(bytes: bytes[start..<i], encoding: .isoLatin1) {
        tokens.append(tok)
      } else {
        i += 1
      }
    }
    return tokens
  }
}
