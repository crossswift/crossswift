/// SVG path geometry for bundled template images. Parsing is cached by URL.
/// Supports the SVG path grammar, including elliptical arcs and smooth curves.
public struct VectorLayer {
  public let path: Path
  public let fill: Color?
  public let stroke: Color?
  public let strokeWidth: Double

  public init(path: Path, fill: Color?, stroke: Color?, strokeWidth: Double) {
    self.path = path
    self.fill = fill
    self.stroke = stroke
    self.strokeWidth = strokeWidth
  }
}

public struct VectorImage {
  public let bounds: CGRect
  public let layers: [VectorLayer]
  public let strokeWidth: Double

  public var paths: [Path] { layers.map(\.path) }

  package init(bounds: CGRect, paths: [Path], strokeWidth: Double = 0) {
    self.bounds = bounds
    self.strokeWidth = strokeWidth
    self.layers = paths.map { p in
      if strokeWidth > 0 {
        VectorLayer(path: p, fill: nil, stroke: .black, strokeWidth: strokeWidth)
      } else {
        VectorLayer(path: p, fill: .black, stroke: nil, strokeWidth: 0)
      }
    }
  }

  package init(bounds: CGRect, layers: [VectorLayer], strokeWidth: Double = 0) {
    self.bounds = bounds
    self.layers = layers
    self.strokeWidth = strokeWidth
  }
  private static let lock = NSRecursiveLock()
  nonisolated(unsafe) package static var cache: [String: VectorImage] = [:]
  nonisolated(unsafe) package static var symbolDefinitions: [String: (viewBox: CGRect, strokeWidth: Double, paths: [String])] = [:]
  nonisolated(unsafe) private static var missingBuiltinSymbols: Set<String> = []

  package static func registerSymbol(
    _ name: String,
    viewBox: CGRect = CGRect(x: 0, y: 0, width: 24, height: 24),
    strokeWidth: Double = 2.0,
    paths: [String]
  ) {
    lock.lock()
    symbolDefinitions[name] = (viewBox, strokeWidth, paths)
    missingBuiltinSymbols.remove(name)
    lock.unlock()
  }

  /// Insert under `lock`; a document that cycles through many images must not grow the
  /// process cache without bound, so the cache is dropped once it reaches the limit.
  /// Rasterizing an evicted entry again is cheap compared to holding every image forever.
  private static let cacheLimit = 512
  private static func storeInCache(_ key: String, _ image: VectorImage) {
    if cache.count >= cacheLimit, cache[key] == nil {
      cache.removeAll(keepingCapacity: true)
    }
    cache[key] = image
  }

  private static func resolveSymbolDefinitionLocked(
    _ name: String
  ) -> (viewBox: CGRect, strokeWidth: Double, paths: [String])? {
    if let existing = symbolDefinitions[name] {
      return existing
    }
    if missingBuiltinSymbols.contains(name) {
      return nil
    }
    if let builtin = lookupBuiltinSFSymbol(name) {
      symbolDefinitions[name] = builtin
      return builtin
    }
    missingBuiltinSymbols.insert(name)
    return nil
  }

  private static func strippedSymbolVariant(_ name: String) -> String {
    name
      .replacingOccurrences(of: ".filled", with: "")
      .replacingOccurrences(of: ".fill", with: "")
      .replacingOccurrences(of: ".inverse", with: "")
  }

  package static func hasSymbol(_ name: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if resolveSymbolDefinitionLocked(name) != nil { return true }
    let stripped = strippedSymbolVariant(name)
    return stripped != name && resolveSymbolDefinitionLocked(stripped) != nil
  }

  package static func loadSymbol(_ rawName: String) -> VectorImage? {
    lock.lock()
    defer { lock.unlock() }
    let key = "sf://" + rawName
    if let cached = cache[key] { return cached }
    let def =
      resolveSymbolDefinitionLocked(rawName)
      ?? resolveSymbolDefinitionLocked(strippedSymbolVariant(rawName))
      ?? resolveSymbolDefinitionLocked("circle")
    guard let def else { return nil }
    let img = VectorImage(bounds: def.viewBox, paths: def.paths.map { parse($0) }, strokeWidth: def.strokeWidth)
    storeInCache(key, img)
    return img
  }

  public static func load(_ file: String) -> VectorImage? {
    if file.hasPrefix("sf://") {
      return loadSymbol(String(file.dropFirst(5)))
    }
    lock.lock()
    if let cached = cache[file] {
      lock.unlock()
      return cached
    }
    lock.unlock()
    if file.lowercased().hasSuffix(".pdf") {
      #if !os(WASI)
        guard let image = PDFVectorParser.parse(filePath: file) else { return nil }
        lock.lock()
        cache[file] = image
        lock.unlock()
        return image
      #else
        return nil
      #endif
    }
    guard let source = try? String(contentsOfFile: file, encoding: .utf8) else { return nil }
    let box =
      svgAttribute("viewBox", in: source)?.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap {
        Double($0)
      } ?? []
    guard box.count == 4, box[2] > 0, box[3] > 0 else { return nil }

    let svgTag = findTags(named: "svg", in: source, firstOnly: true).first ?? ""
    let defaultFillAttr = svgAttribute("fill", in: svgTag)

    var layers: [VectorLayer] = []
    for tag in findTags(named: "path", in: source, firstOnly: false) {
      guard let d = svgAttribute("d", in: tag) else { continue }
      let fillAttr = svgAttribute("fill", in: tag) ?? defaultFillAttr
      let fillColor: Color?
      if let fillAttr {
        fillColor = parseSVGColor(fillAttr)
      } else {
        // SVG default fill is black when omitted.
        fillColor = .black
      }
      let strokeAttr = svgAttribute("stroke", in: tag)
      let strokeColor = strokeAttr.flatMap(parseSVGColor)
      let strokeW: Double
      if strokeColor != nil {
        strokeW = svgAttribute("stroke-width", in: tag).flatMap(Double.init) ?? 1.0
      } else {
        strokeW = 0
      }
      layers.append(VectorLayer(
        path: parse(d),
        fill: fillColor,
        stroke: strokeColor,
        strokeWidth: strokeW
      ))
    }

    let image = VectorImage(
      bounds: CGRect(x: box[0], y: box[1], width: box[2], height: box[3]),
      layers: layers,
      strokeWidth: 0
    )
    lock.lock()
    storeInCache(file, image)
    lock.unlock()
    return image
  }

  private static func isWordByte(_ b: UInt8) -> Bool {
    (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F
  }

  private static func isSpaceByte(_ b: UInt8) -> Bool {
    b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
  }

  private static func findTags(named name: String, in source: String, firstOnly: Bool) -> [String] {
    let bytes = Array(source.utf8)
    let prefix = Array(("<\(name)").utf8)
    var results: [String] = []
    var i = 0
    while i + prefix.count <= bytes.count {
      if bytes[i] == 0x3C {
        var match = true
        for k in 0..<prefix.count where bytes[i + k] != prefix[k] {
          match = false
          break
        }
        if match {
          let after = i + prefix.count
          if after == bytes.count || !isWordByte(bytes[after]) {
            var j = after
            while j < bytes.count && bytes[j] != 0x3E { j += 1 }
            if j < bytes.count {
              results.append(String(decoding: bytes[i...j], as: UTF8.self))
              if firstOnly { return results }
              i = j + 1
              continue
            }
          }
        }
      }
      i += 1
    }
    return results
  }

  private static func svgAttribute(_ name: String, in fragment: String) -> String? {
    let bytes = Array(fragment.utf8)
    let target = Array(name.utf8)
    guard !target.isEmpty else { return nil }
    var i = 0
    while i + target.count <= bytes.count {
      if i == 0 || isSpaceByte(bytes[i - 1]) {
        var match = true
        for k in 0..<target.count where bytes[i + k] != target[k] {
          match = false
          break
        }
        if match {
          var j = i + target.count
          while j < bytes.count && isSpaceByte(bytes[j]) { j += 1 }
          if j < bytes.count && bytes[j] == 0x3D { // '='
            j += 1
            while j < bytes.count && isSpaceByte(bytes[j]) { j += 1 }
            if j < bytes.count && (bytes[j] == 0x22 || bytes[j] == 0x27) {
              let quote = bytes[j]
              j += 1
              let valStart = j
              while j < bytes.count && bytes[j] != quote { j += 1 }
              if j < bytes.count {
                return String(decoding: bytes[valStart..<j], as: UTF8.self)
              }
            }
          }
        }
      }
      i += 1
    }
    return nil
  }

  private static func tokenizeSVGPath(_ source: String) -> [String] {
    let bytes = Array(source.utf8)
    var tokens: [String] = []
    var i = 0
    while i < bytes.count {
      let b = bytes[i]
      if (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) {
        tokens.append(String(UnicodeScalar(b)))
        i += 1
        continue
      }
      if b == 0x2B || b == 0x2D || b == 0x2E || (b >= 0x30 && b <= 0x39) {
        let start = i
        if b == 0x2B || b == 0x2D { i += 1 }
        var hasDigits = false
        while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
          hasDigits = true
          i += 1
        }
        if i < bytes.count && bytes[i] == 0x2E {
          i += 1
          while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
            hasDigits = true
            i += 1
          }
        }
        if hasDigits, i < bytes.count && (bytes[i] == 0x65 || bytes[i] == 0x45) {
          let expPos = i
          i += 1
          if i < bytes.count && (bytes[i] == 0x2B || bytes[i] == 0x2D) { i += 1 }
          let expDigitStart = i
          while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 { i += 1 }
          if i == expDigitStart { i = expPos }
        }
        if hasDigits {
          tokens.append(String(decoding: bytes[start..<i], as: UTF8.self))
        } else {
          i = start + 1
        }
        continue
      }
      i += 1
    }
    return tokens
  }

  private static func parseSVGColor(_ raw: String) -> Color? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if trimmed.isEmpty || trimmed == "none" || trimmed == "transparent" {
      return nil
    }
    if trimmed == "currentcolor" || trimmed == "black" {
      return .black
    }
    if trimmed == "white" {
      return .white
    }
    if trimmed.hasPrefix("#") {
      let hex = String(trimmed.dropFirst())
      if hex.count == 3, let val = UInt32(hex, radix: 16) {
        let r = Double((val >> 8) & 0xF) / 15.0
        let g = Double((val >> 4) & 0xF) / 15.0
        let b = Double(val & 0xF) / 15.0
        return Color(red: r, green: g, blue: b)
      }
      if hex.count == 6, let val = UInt32(hex, radix: 16) {
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
      }
      if hex.count == 8, let val = UInt32(hex, radix: 16) {
        let r = Double((val >> 24) & 0xFF) / 255.0
        let g = Double((val >> 16) & 0xFF) / 255.0
        let b = Double((val >> 8) & 0xFF) / 255.0
        let a = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b, opacity: a)
      }
    }
    return .black
  }

  static func parse(_ source: String) -> Path {
    let tokens = tokenizeSVGPath(source)
    var i = 0
    var command = "M"
    var previous = ""
    var point = CGPoint.zero
    var start = CGPoint.zero
    var control = CGPoint.zero
    var path = Path()
    func number() -> Double {
      defer { i += 1 }
      return Double(tokens[i]) ?? 0
    }
    func isCommand(_ token: String) -> Bool { token.count == 1 && token.first!.isLetter }
    while i < tokens.count {
      if isCommand(tokens[i]) {
        command = tokens[i]
        i += 1
      }
      let upper = command.uppercased()
      let relative = command != upper
      let count: Int
      switch upper {
      case "Z": count = 0
      case "H", "V": count = 1
      case "M", "L", "T": count = 2
      case "S", "Q": count = 4
      case "C": count = 6
      case "A": count = 7
      default: return path
      }
      if count > 0 && (i + count > tokens.count || tokens[i..<i + count].contains(where: isCommand))
      {
        return path
      }
      let base = relative ? point : .zero
      func pair() -> CGPoint {
        let x = number()
        let y = number()
        return CGPoint(x: x + base.x, y: y + base.y)
      }
      switch upper {
      case "M":
        point = pair()
        start = point
        path.move(to: point)
        command = relative ? "l" : "L"
      case "L":
        point = pair()
        path.addLine(to: point)
      case "H":
        point.x = number() + base.x
        path.addLine(to: point)
      case "V":
        point.y = number() + base.y
        path.addLine(to: point)
      case "C":
        let c1 = pair()
        let c2 = pair()
        let end = pair()
        path.addCurve(to: end, control1: c1, control2: c2)
        control = c2
        point = end
      case "S":
        let c1 =
          (previous == "C" || previous == "S")
          ? CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y) : point
        let c2 = pair()
        let end = pair()
        path.addCurve(to: end, control1: c1, control2: c2)
        control = c2
        point = end
      case "Q", "T":
        let c: CGPoint
        if upper == "Q" {
          c = pair()
        } else {
          c =
            (previous == "Q" || previous == "T")
            ? CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y) : point
        }
        let end = pair()
        path.addCurve(
          to: end,
          control1: CGPoint(
            x: point.x + (c.x - point.x) * 2 / 3, y: point.y + (c.y - point.y) * 2 / 3),
          control2: CGPoint(x: end.x + (c.x - end.x) * 2 / 3, y: end.y + (c.y - end.y) * 2 / 3))
        control = c
        point = end
      case "A":
        let rx = number()
        let ry = number()
        let rotation = number()
        let large = number() != 0
        let sweep = number() != 0
        let end = pair()
        arc(
          &path, from: point, to: end, rx: rx, ry: ry, rotation: rotation, large: large,
          sweep: sweep)
        point = end
      case "Z":
        path.closeSubpath()
        point = start
        command = "M"
      default: break
      }
      previous = upper
    }
    return path
  }
  private static func arc(
    _ path: inout Path, from p: CGPoint, to q: CGPoint, rx rX: Double, ry rY: Double,
    rotation: Double, large: Bool, sweep: Bool
  ) {
    var rx = abs(rX)
    var ry = abs(rY)
    if rx == 0 || ry == 0 {
      path.addLine(to: q)
      return
    }
    if p == q { return }
    let phi = rotation * .pi / 180
    let c = cos(phi)
    let s = sin(phi)
    let dx = (p.x - q.x) / 2
    let dy = (p.y - q.y) / 2
    let x = c * dx + s * dy
    let y = -s * dx + c * dy
    let lambda = x * x / (rx * rx) + y * y / (ry * ry)
    if lambda > 1 {
      rx *= sqrt(lambda)
      ry *= sqrt(lambda)
    }
    let numerator = max(0, rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x)
    let denominator = rx * rx * y * y + ry * ry * x * x
    let factor = (large == sweep ? -1.0 : 1.0) * sqrt(numerator / max(denominator, 1e-20))
    let cxp = factor * rx * y / ry
    let cyp = -factor * ry * x / rx
    let cx = c * cxp - s * cyp + (p.x + q.x) / 2
    let cy = s * cxp + c * cyp + (p.y + q.y) / 2
    let a = atan2((y - cyp) / ry, (x - cxp) / rx)
    let end = atan2((-y - cyp) / ry, (-x - cxp) / rx)
    var delta = end - a
    if sweep && delta < 0 { delta += 2 * .pi }
    if !sweep && delta > 0 { delta -= 2 * .pi }
    let pieces = max(1, Int(ceil(abs(delta) / (.pi / 2))))
    let step = delta / Double(pieces)
    func transform(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(x: cx + c * rx * x - s * ry * y, y: cy + s * rx * x + c * ry * y)
    }
    for i in 0..<pieces {
      let a = a + Double(i) * step
      let b = a + step
      let k = 4 / 3 * tan(step / 4)
      path.addCurve(
        to: transform(cos(b), sin(b)),
        control1: transform(cos(a) - k * sin(a), sin(a) + k * cos(a)),
        control2: transform(cos(b) + k * sin(b), sin(b) - k * cos(b)))
    }
  }

  package func toSVG() -> String {
    let minX = bounds.minX
    let minY = bounds.minY
    let width = bounds.width
    let height = bounds.height
    var lines: [String] = [
      "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(minX) \(minY) \(width) \(height)\">"
    ]
    for path in paths {
      let d = path.svgData
      guard !d.isEmpty else { continue }
      if strokeWidth > 0 {
        lines.append(
          "  <path d=\"\(d)\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"\(strokeWidth)\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
        )
      } else {
        lines.append("  <path d=\"\(d)\" fill=\"currentColor\" fill-rule=\"evenodd\"/>")
      }
    }
    lines.append("</svg>")
    return lines.joined(separator: "\n") + "\n"
  }
}

extension Path {
  package var svgData: String {
    var result = ""
    var index = 0
    while index < commands.count {
      let command: String
      let count: Int
      switch commands[index] {
      case 0: (command, count) = ("M", 2)
      case 1: (command, count) = ("L", 2)
      case 2: (command, count) = ("C", 6)
      case 3: (command, count) = ("Z", 0)
      default: return result
      }
      let end = index + 1 + count
      guard end <= commands.count else { break }
      result += command
      for coordinate in commands[(index + 1)..<end] { result += " \(coordinate)" }
      index = end
    }
    return result
  }
}
