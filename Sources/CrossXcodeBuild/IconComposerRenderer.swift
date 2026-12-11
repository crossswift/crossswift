import Foundation
import CrossSwiftUIRuntime

/// Pure-Swift rasterizer for Apple `.icon` (Icon Composer) bundles into multi-size
/// uncompressed RGBA PNG frames suitable for Windows `.ico` and Linux hicolor icons.
enum IconComposerRenderer {
  struct RGBA {
    var r: Double
    var g: Double
    var b: Double
    var a: Double
  }

  static func renderIconBundle(
    at bundleURL: URL,
    profile: DesktopIconProfile
  ) -> [ICOEncoder.PNGEntry] {
    let sizes: [Int]
    switch profile {
    case .windows:
      sizes = [16, 24, 32, 48, 64, 128, 256]
    case .linux:
      sizes = [16, 32, 48, 64, 128, 256]
    }
    return renderIconBundle(
      at: bundleURL,
      sizes: sizes,
      insetRatioForSize: { profile.insetRatio(forSize: $0) },
      pngProfile: profile
    )
  }

  static func renderIconBundle(
    at bundleURL: URL,
    sizes: [Int] = [16, 32, 48, 64, 128, 256],
    insetRatioForSize: ((Int) -> Double)? = nil,
    pngProfile: DesktopIconProfile = .windows
  ) -> [ICOEncoder.PNGEntry] {
    let fm = FileManager.default
    let iconJSONURL = bundleURL.appendingPathComponent("icon.json")
    let assetsDir = bundleURL.appendingPathComponent("Assets")
    let json =
      (try? Data(contentsOf: iconJSONURL))
      .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
      ?? [:]

    let (bgTop, bgBottom) = parseBackgroundFill(json["fill"])

    struct LayerSpec {
      let vector: VectorImage
      let scale: Double
      let offsetX: Double
      let offsetY: Double
      let shadowOpacity: Double
    }
    var layerSpecs: [LayerSpec] = []
    if let groups = json["groups"] as? [[String: Any]] {
      for group in groups {
        let shadowOpacity: Double
        if let shadow = group["shadow"] as? [String: Any],
           (shadow["kind"] as? String) != "none"
        {
          shadowOpacity = (shadow["opacity"] as? Double) ?? 0.45
        } else {
          shadowOpacity = 0.0
        }
        for layer in (group["layers"] as? [[String: Any]]) ?? [] {
          guard let imageName = layer["image-name"] as? String else { continue }
          let fileURL = assetsDir.appendingPathComponent(imageName)
          guard fm.fileExists(atPath: fileURL.path) else { continue }
          if fileURL.pathExtension.lowercased() == "png",
             let pngData = try? Data(contentsOf: fileURL),
             let dims = ICOEncoder.readPNGDimensions(data: pngData)
          {
            let entry = ICOEncoder.PNGEntry(width: dims.width, height: dims.height, data: pngData)
            return IconImageProcessor.normalizeEntries([entry], profile: pngProfile, trimPadding: true)
          }
          if let vec = VectorImage.load(fileURL.path), !vec.layers.isEmpty {
            let pos = layer["position"] as? [String: Any]
            let userScale = (pos?["scale"] as? Double) ?? 1.0
            let trans = (pos?["translation-in-points"] as? [Double]) ?? [0, 0]
            let tx = trans.count > 0 ? trans[0] / 1024.0 : 0.0
            let ty = trans.count > 1 ? trans[1] / 1024.0 : 0.0
            layerSpecs.append(
              LayerSpec(
                vector: vec,
                scale: userScale,
                offsetX: tx,
                offsetY: ty,
                shadowOpacity: shadowOpacity
              ))
          }
        }
      }
    }

    if layerSpecs.isEmpty,
       let files = try? fm.contentsOfDirectory(at: assetsDir, includingPropertiesForKeys: nil)
    {
      for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        if file.pathExtension.lowercased() == "svg", let vec = VectorImage.load(file.path) {
          layerSpecs.append(
            LayerSpec(vector: vec, scale: 1.0, offsetX: 0, offsetY: 0, shadowOpacity: 0.4))
        } else if file.pathExtension.lowercased() == "png",
                  let data = try? Data(contentsOf: file),
                  let dims = ICOEncoder.readPNGDimensions(data: data)
        {
          let entry = ICOEncoder.PNGEntry(width: dims.width, height: dims.height, data: data)
          return IconImageProcessor.normalizeEntries([entry], profile: pngProfile, trimPadding: true)
        }
      }
    }
    guard !layerSpecs.isEmpty else { return [] }

    let resolveInset = insetRatioForSize ?? { pngProfile.insetRatio(forSize: $0) }
    return sizes.map { size in
      let rgbaBytes = rasterizeIcon(
        size: size,
        insetRatio: resolveInset(size),
        bgTop: bgTop,
        bgBottom: bgBottom,
        layers: layerSpecs.map { ($0.vector, $0.scale, $0.offsetX, $0.offsetY, $0.shadowOpacity) }
      )
      let pngData = encodeUncompressedPNG(width: size, height: size, rgba: rgbaBytes)
      return ICOEncoder.PNGEntry(width: size, height: size, data: pngData)
    }
  }

  private static func parseBackgroundFill(_ raw: Any?) -> (top: RGBA, bottom: RGBA) {
    let defaultTop = RGBA(r: 0.165, g: 0.165, b: 0.205, a: 1.0)
    let defaultBottom = RGBA(r: 0.082, g: 0.082, b: 0.108, a: 1.0)
    guard let dict = raw as? [String: Any] else {
      return (defaultTop, defaultBottom)
    }
    if let solid = dict["solid"] as? String, let c = parseIconColor(solid) {
      return (c, c)
    }
    if let stops = dict["linear-gradient"] as? [String], stops.count >= 2,
       let c0 = parseIconColor(stops.first!),
       let c1 = parseIconColor(stops.last!)
    {
      return (c0, c1)
    }
    return (defaultTop, defaultBottom)
  }

  private static func parseIconColor(_ spec: String) -> RGBA? {
    let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("#") {
      let hex = String(trimmed.dropFirst())
      if hex.count == 6, let v = UInt32(hex, radix: 16) {
        return RGBA(
          r: Double((v >> 16) & 0xFF) / 255.0,
          g: Double((v >> 8) & 0xFF) / 255.0,
          b: Double(v & 0xFF) / 255.0,
          a: 1.0
        )
      }
    }
    if let colon = trimmed.firstIndex(of: ":") {
      let comps = trimmed[trimmed.index(after: colon)...]
        .split(separator: ",")
        .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
      if comps.count >= 3 {
        return RGBA(
          r: min(max(comps[0], 0), 1),
          g: min(max(comps[1], 0), 1),
          b: min(max(comps[2], 0), 1),
          a: comps.count >= 4 ? min(max(comps[3], 0), 1) : 1.0
        )
      }
    }
    return nil
  }

  private struct Edge {
    let x0: Double
    let y0: Double
    let x1: Double
    let y1: Double
  }

  private static func flattenPath(
    _ path: Path,
    transform: (Double, Double) -> (Double, Double)
  ) -> [Edge] {
    var edges: [Edge] = []
    let cmds = path.commands
    var i = 0
    var cur = (0.0, 0.0)
    var subStart = (0.0, 0.0)

    func addSeg(_ a: (Double, Double), _ b: (Double, Double)) {
      if abs(a.1 - b.1) > 1e-9 {
        edges.append(Edge(x0: a.0, y0: a.1, x1: b.0, y1: b.1))
      }
    }

    while i < cmds.count {
      let op = Int(cmds[i])
      i += 1
      switch op {
      case 0:
        guard i + 1 < cmds.count else { break }
        cur = transform(cmds[i], cmds[i + 1])
        subStart = cur
        i += 2
      case 1:
        guard i + 1 < cmds.count else { break }
        let next = transform(cmds[i], cmds[i + 1])
        addSeg(cur, next)
        cur = next
        i += 2
      case 2:
        guard i + 5 < cmds.count else { break }
        let c1 = transform(cmds[i], cmds[i + 1])
        let c2 = transform(cmds[i + 2], cmds[i + 3])
        let end = transform(cmds[i + 4], cmds[i + 5])
        let p0 = cur
        let steps = 16
        var prev = p0
        for s in 1...steps {
          let t = Double(s) / Double(steps)
          let mt = 1.0 - t
          let x =
            mt * mt * mt * p0.0
            + 3.0 * mt * mt * t * c1.0
            + 3.0 * mt * t * t * c2.0
            + t * t * t * end.0
          let y =
            mt * mt * mt * p0.1
            + 3.0 * mt * mt * t * c1.1
            + 3.0 * mt * t * t * c2.1
            + t * t * t * end.1
          let pt = (x, y)
          addSeg(prev, pt)
          prev = pt
        }
        cur = end
        i += 6
      case 3:
        addSeg(cur, subStart)
        cur = subStart
      default:
        break
      }
    }
    return edges
  }

  private static func isInsideNonZero(_ edges: [Edge], x: Double, y: Double) -> Bool {
    var winding = 0
    for e in edges {
      if e.y0 <= y {
        if e.y1 > y {
          let isLeft = (e.x1 - e.x0) * (y - e.y0) - (x - e.x0) * (e.y1 - e.y0)
          if isLeft > 0 { winding += 1 }
        }
      } else {
        if e.y1 <= y {
          let isLeft = (e.x1 - e.x0) * (y - e.y0) - (x - e.x0) * (e.y1 - e.y0)
          if isLeft < 0 { winding -= 1 }
        }
      }
    }
    return winding != 0
  }

  private static func rasterizeIcon(
    size: Int,
    insetRatio: Double,
    bgTop: RGBA,
    bgBottom: RGBA,
    layers: [(vector: VectorImage, scale: Double, offsetX: Double, offsetY: Double, shadowOpacity: Double)]
  ) -> [UInt8] {
    let fSize = Double(size)
    let inset = fSize * min(max(insetRatio, 0.0), 0.45)
    let cardMin = inset
    let cardMax = fSize - inset
    let cardSize = cardMax - cardMin
    let cornerR = cardSize * 0.225
    let sub = 4
    let invSub2 = 1.0 / Double(sub * sub)

    func inRoundedRect(_ px: Double, _ py: Double) -> Bool {
      if px < cardMin || px > cardMax || py < cardMin || py > cardMax { return false }
      let innerMinX = cardMin + cornerR
      let innerMaxX = cardMax - cornerR
      let innerMinY = cardMin + cornerR
      let innerMaxY = cardMax - cornerR
      let dx: Double
      if px < innerMinX { dx = innerMinX - px }
      else if px > innerMaxX { dx = px - innerMaxX }
      else { dx = 0 }
      let dy: Double
      if py < innerMinY { dy = innerMinY - py }
      else if py > innerMaxY { dy = py - innerMaxY }
      else { dy = 0 }
      if dx == 0 || dy == 0 { return true }
      // Continuous squircle exponent (n = 4.4)
      let nx = dx / cornerR
      let ny = dy / cornerR
      return pow(nx, 4.4) + pow(ny, 4.4) <= 1.0
    }

    var pmR = [Double](repeating: 0, count: size * size)
    var pmG = [Double](repeating: 0, count: size * size)
    var pmB = [Double](repeating: 0, count: size * size)
    var pmA = [Double](repeating: 0, count: size * size)

    func blendPixel(idx: Int, sr: Double, sg: Double, sb: Double, sa: Double) {
      guard sa > 0 else { return }
      let inv = 1.0 - sa
      pmR[idx] = sr * sa + pmR[idx] * inv
      pmG[idx] = sg * sa + pmG[idx] * inv
      pmB[idx] = sb * sa + pmB[idx] * inv
      pmA[idx] = sa + pmA[idx] * inv
    }

    // 1. Squircle background + subtle top specular rim
    for y in 0..<size {
      let t = max(0, min(1, (Double(y) + 0.5 - cardMin) / max(1, cardSize)))
      let baseR = bgTop.r + (bgBottom.r - bgTop.r) * t
      let baseG = bgTop.g + (bgBottom.g - bgTop.g) * t
      let baseB = bgTop.b + (bgBottom.b - bgTop.b) * t
      let baseA = bgTop.a + (bgBottom.a - bgTop.a) * t
      for x in 0..<size {
        var hits = 0
        var rimHits = 0
        for sy in 0..<sub {
          let py = Double(y) + (Double(sy) + 0.5) / Double(sub)
          for sx in 0..<sub {
            let px = Double(x) + (Double(sx) + 0.5) / Double(sub)
            if inRoundedRect(px, py) {
              hits += 1
              if size >= 32 && !inRoundedRect(px, py - max(1.0, fSize * 0.012)) {
                rimHits += 1
              }
            }
          }
        }
        if hits > 0 {
          let cov = Double(hits) * invSub2 * baseA
          let idx = y * size + x
          blendPixel(idx: idx, sr: baseR, sg: baseG, sb: baseB, sa: cov)
          if rimHits > 0 {
            let rimAlpha = Double(rimHits) * invSub2 * 0.14
            blendPixel(idx: idx, sr: 1.0, sg: 1.0, sb: 1.0, sa: rimAlpha)
          }
        }
      }
    }

    // 2. Foreground vector layers + soft shadow
    for item in layers {
      let vb = item.vector.bounds
      guard vb.width > 0, vb.height > 0 else { continue }
      let glyphBox = cardSize * 0.66 * item.scale
      let scaleFactor = min(glyphBox / vb.width, glyphBox / vb.height)
      let drawW = vb.width * scaleFactor
      let drawH = vb.height * scaleFactor
      let originX = cardMin + (cardSize - drawW) * 0.5 + item.offsetX * cardSize
      let originY = cardMin + (cardSize - drawH) * 0.5 + item.offsetY * cardSize

      for vLayer in item.vector.layers {
        guard let fill = vLayer.fill, fill.opacity > 0 else { continue }
        let edges = flattenPath(vLayer.path) { vx, vy in
          (originX + (vx - vb.minX) * scaleFactor, originY + (vy - vb.minY) * scaleFactor)
        }
        guard !edges.isEmpty else { continue }

        var minX = Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        for e in edges {
          minX = min(minX, min(e.x0, e.x1))
          minY = min(minY, min(e.y0, e.y1))
          maxX = max(maxX, max(e.x0, e.x1))
          maxY = max(maxY, max(e.y0, e.y1))
        }

        if item.shadowOpacity > 0 && size >= 24 {
          let shOffsetY = max(1.0, fSize * 0.03)
          let y0 = max(0, Int(floor(minY + shOffsetY)) - 1)
          let y1 = min(size - 1, Int(ceil(maxY + shOffsetY)) + 1)
          let x0 = max(0, Int(floor(minX)) - 1)
          let x1 = min(size - 1, Int(ceil(maxX)) + 1)
          if x0 <= x1 && y0 <= y1 {
            for y in y0...y1 {
              for x in x0...x1 {
                var shHits = 0
                for sy in 0..<2 {
                  let py = Double(y) + (Double(sy) + 0.5) * 0.5 - shOffsetY
                  for sx in 0..<2 {
                    let px = Double(x) + (Double(sx) + 0.5) * 0.5
                    if inRoundedRect(Double(x) + 0.5, Double(y) + 0.5) && isInsideNonZero(edges, x: px, y: py) {
                      shHits += 1
                    }
                  }
                }
                if shHits > 0 {
                  let sa = Double(shHits) * 0.25 * item.shadowOpacity * 0.45
                  blendPixel(idx: y * size + x, sr: 0, sg: 0, sb: 0, sa: sa)
                }
              }
            }
          }
        }

        let py0 = max(0, Int(floor(minY)))
        let py1 = min(size - 1, Int(ceil(maxY)))
        let px0 = max(0, Int(floor(minX)))
        let px1 = min(size - 1, Int(ceil(maxX)))
        guard px0 <= px1, py0 <= py1 else { continue }
        for y in py0...py1 {
          for x in px0...px1 {
            var hits = 0
            for sy in 0..<sub {
              let py = Double(y) + (Double(sy) + 0.5) / Double(sub)
              for sx in 0..<sub {
                let px = Double(x) + (Double(sx) + 0.5) / Double(sub)
                if inRoundedRect(px, py) && isInsideNonZero(edges, x: px, y: py) {
                  hits += 1
                }
              }
            }
            if hits > 0 {
              let cov = Double(hits) * invSub2 * fill.opacity
              blendPixel(idx: y * size + x, sr: fill.red, sg: fill.green, sb: fill.blue, sa: cov)
            }
          }
        }
      }
    }

    var out = [UInt8](repeating: 0, count: size * size * 4)
    for i in 0..<(size * size) {
      let a = min(1.0, max(0.0, pmA[i]))
      if a > 1e-6 {
        let r = min(1.0, max(0.0, pmR[i] / a))
        let g = min(1.0, max(0.0, pmG[i] / a))
        let b = min(1.0, max(0.0, pmB[i] / a))
        out[i * 4 + 0] = UInt8((r * 255.0).rounded())
        out[i * 4 + 1] = UInt8((g * 255.0).rounded())
        out[i * 4 + 2] = UInt8((b * 255.0).rounded())
        out[i * 4 + 3] = UInt8((a * 255.0).rounded())
      }
    }
    return out
  }

  static func encodeUncompressedPNG(width: Int, height: Int, rgba: [UInt8]) -> Data {
    var rawScanlines = [UInt8]()
    rawScanlines.reserveCapacity(height * (1 + width * 4))
    for y in 0..<height {
      rawScanlines.append(0) // filter type 0 (None)
      let start = y * width * 4
      rawScanlines.append(contentsOf: rgba[start..<(start + width * 4)])
    }

    // Wrap rawScanlines in valid zlib stream with stored (BTYPE=00) DEFLATE blocks
    var zlib = [UInt8]()
    zlib.reserveCapacity(rawScanlines.count + (rawScanlines.count / 65535 + 2) * 5 + 6)
    zlib.append(0x78)
    zlib.append(0x01)
    var offset = 0
    let total = rawScanlines.count
    while true {
      let chunkLen = min(65535, total - offset)
      let isFinal = (offset + chunkLen >= total)
      zlib.append(isFinal ? 0x01 : 0x00)
      let len16 = UInt16(chunkLen)
      let nlen16 = ~len16
      zlib.append(UInt8(len16 & 0xFF))
      zlib.append(UInt8(len16 >> 8))
      zlib.append(UInt8(nlen16 & 0xFF))
      zlib.append(UInt8(nlen16 >> 8))
      if chunkLen > 0 {
        zlib.append(contentsOf: rawScanlines[offset..<(offset + chunkLen)])
      }
      offset += chunkLen
      if isFinal { break }
    }
    let adler = adler32(rawScanlines)
    zlib.append(UInt8((adler >> 24) & 0xFF))
    zlib.append(UInt8((adler >> 16) & 0xFF))
    zlib.append(UInt8((adler >> 8) & 0xFF))
    zlib.append(UInt8(adler & 0xFF))

    var out = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    func appendChunk(_ type: [UInt8], _ payload: [UInt8]) {
      var lenBE = UInt32(payload.count).bigEndian
      withUnsafeBytes(of: &lenBE) { out.append(contentsOf: $0) }
      out.append(contentsOf: type)
      out.append(contentsOf: payload)
      var crcInput = type
      crcInput.append(contentsOf: payload)
      var crcBE = crc32(crcInput).bigEndian
      withUnsafeBytes(of: &crcBE) { out.append(contentsOf: $0) }
    }

    var ihdr = [UInt8]()
    for v in [UInt32(width), UInt32(height)] {
      ihdr.append(UInt8((v >> 24) & 0xFF))
      ihdr.append(UInt8((v >> 16) & 0xFF))
      ihdr.append(UInt8((v >> 8) & 0xFF))
      ihdr.append(UInt8(v & 0xFF))
    }
    ihdr.append(contentsOf: [8, 6, 0, 0, 0]) // 8-bit RGBA
    appendChunk([0x49, 0x48, 0x44, 0x52], ihdr)
    appendChunk([0x49, 0x44, 0x41, 0x54], zlib)
    appendChunk([0x49, 0x45, 0x4E, 0x44], [])
    return out
  }

  private static func adler32(_ bytes: [UInt8]) -> UInt32 {
    var s1: UInt32 = 1
    var s2: UInt32 = 0
    for b in bytes {
      s1 = (s1 + UInt32(b)) % 65521
      s2 = (s2 + s1) % 65521
    }
    return (s2 << 16) | s1
  }

  private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
    var c = UInt32(n)
    for _ in 0..<8 {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
    }
    return c
  }

  private static func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFFFFFF
    for b in bytes {
      let idx = Int((c ^ UInt32(b)) & 0xFF)
      c = crcTable[idx] ^ (c >> 8)
    }
    return c ^ 0xFFFFFFFF
  }
}
