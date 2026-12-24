import Foundation
import CrossSwiftUIRuntime

/// Pure-Swift active-edge scanline rasterizer for Apple `.icon` (Icon Composer) bundles into
/// compressed multi-size RGBA PNG frames suitable for Windows `.ico` and Linux hicolor icons.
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
      let pngData = CrossImageCodec.encodePNG(rgba: rgbaBytes, width: size, height: size)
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

  /// Normalized downward edge for active-edge scanline rasterization (`yMin < yMax`).
  private struct ScanEdge {
    let yMin: Double
    let yMax: Double
    let xAtYMin: Double
    let dxPerY: Double
    let dir: Int
  }

  private static func flattenPath(
    _ path: Path,
    transform: (Double, Double) -> (Double, Double)
  ) -> [ScanEdge] {
    var edges: [ScanEdge] = []
    let cmds = path.commands
    var i = 0
    var cur = (0.0, 0.0)
    var subStart = (0.0, 0.0)

    func addSeg(_ a: (Double, Double), _ b: (Double, Double)) {
      let dy = b.1 - a.1
      guard abs(dy) > 1e-9 else { return }
      if dy > 0 {
        edges.append(ScanEdge(
          yMin: a.1, yMax: b.1, xAtYMin: a.0, dxPerY: (b.0 - a.0) / dy, dir: 1
        ))
      } else {
        edges.append(ScanEdge(
          yMin: b.1, yMax: a.1, xAtYMin: b.0, dxPerY: (a.0 - b.0) / -dy, dir: -1
        ))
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
    edges.sort { $0.yMin < $1.yMin }
    return edges
  }

  /// Active-edge scanline rasterizer with `sub × sub` supersampling and non-zero winding rule.
  private static func rasterizeEdgesScanline(
    sortedEdges: [ScanEdge],
    size: Int,
    yStart: Int,
    yEnd: Int,
    xStart: Int,
    xEnd: Int,
    sub: Int,
    yOffset: Double,
    clipXMin: (Double) -> Double,
    clipXMax: (Double) -> Double,
    applyRowHits: (_ y: Int, _ rowHits: [Int], _ xBase: Int) -> Void
  ) {
    let rowWidth = xEnd - xStart + 1
    guard rowWidth > 0, yStart <= yEnd, !sortedEdges.isEmpty else { return }

    var active: [ScanEdge] = []
    active.reserveCapacity(min(sortedEdges.count, 64))
    var nextEdgeIdx = 0
    let edgeCount = sortedEdges.count
    var crossings: [(x: Double, dir: Int)] = []
    crossings.reserveCapacity(32)
    var rowHits = [Int](repeating: 0, count: rowWidth)
    let fSub = Double(sub)
    let invSub = 1.0 / fSub

    for y in yStart...yEnd {
      var anyHit = false
      for k in 0..<rowWidth { rowHits[k] = 0 }

      for sy in 0..<sub {
        let screenY = Double(y) + (Double(sy) + 0.5) * invSub
        let py = screenY - yOffset

        while nextEdgeIdx < edgeCount && sortedEdges[nextEdgeIdx].yMin <= py {
          let e = sortedEdges[nextEdgeIdx]
          if e.yMax > py {
            active.append(e)
          }
          nextEdgeIdx += 1
        }
        if active.isEmpty { continue }

        // Prune expired active edges in-place and collect crossings.
        crossings.removeAll(keepingCapacity: true)
        var writeIdx = 0
        for readIdx in 0..<active.count {
          let e = active[readIdx]
          if e.yMax > py {
            if writeIdx != readIdx { active[writeIdx] = e }
            writeIdx += 1
            crossings.append((x: e.xAtYMin + (py - e.yMin) * e.dxPerY, dir: e.dir))
          }
        }
        if writeIdx < active.count {
          active.removeSubrange(writeIdx..<active.count)
        }
        guard crossings.count >= 2 else { continue }

        // Insertion sort — crossings per scanline are typically 2..16.
        for i in 1..<crossings.count {
          let key = crossings[i]
          var j = i - 1
          while j >= 0 && crossings[j].x > key.x {
            crossings[j + 1] = crossings[j]
            j -= 1
          }
          crossings[j + 1] = key
        }

        let clipLo = clipXMin(screenY)
        let clipHi = clipXMax(screenY)
        guard clipHi > clipLo else { continue }

        var winding = 0
        var spanStart = 0.0
        for c in crossings {
          let prev = winding
          winding += c.dir
          if prev == 0 && winding != 0 {
            spanStart = c.x
          } else if prev != 0 && winding == 0 {
            let s0 = max(spanStart, clipLo)
            let s1 = min(c.x, clipHi)
            guard s1 > s0 else { continue }

            // Subsample centers lie at `(Double(k) + 0.5) / sub` for integer sub-column `k`.
            let kStart = max(xStart * sub, Int(ceil(s0 * fSub - 0.5)))
            let kEnd = min((xEnd + 1) * sub - 1, Int(floor(s1 * fSub - 0.5)))
            guard kStart <= kEnd else { continue }
            anyHit = true

            let firstPix = kStart / sub
            let lastPix = kEnd / sub
            if firstPix == lastPix {
              rowHits[firstPix - xStart] += (kEnd - kStart + 1)
            } else {
              let firstCount = (firstPix + 1) * sub - kStart
              rowHits[firstPix - xStart] += firstCount
              let lastCount = kEnd - lastPix * sub + 1
              rowHits[lastPix - xStart] += lastCount
              if firstPix + 1 < lastPix {
                for px in (firstPix + 1)..<lastPix {
                  rowHits[px - xStart] += sub
                }
              }
            }
          }
        }
      }

      if anyHit {
        applyRowHits(y, rowHits, xStart)
      }
    }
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
    let innerMinX = cardMin + cornerR
    let innerMaxX = cardMax - cornerR
    let innerMinY = cardMin + cornerR
    let innerMaxY = cardMax - cornerR
    let sub = 4
    let invSub = 1.0 / Double(sub)
    let invSub2 = 1.0 / Double(sub * sub)

    // For a given `py`, returns the horizontal squircle interval `[xMin, xMax]` (or empty if outside).
    func squircleXBounds(at py: Double) -> (Double, Double) {
      if py < cardMin || py > cardMax { return (1.0, 0.0) }
      let dy: Double
      if py < innerMinY { dy = innerMinY - py }
      else if py > innerMaxY { dy = py - innerMaxY }
      else { return (cardMin, cardMax) }
      let ny = dy / cornerR
      let nyPow = pow(ny, 4.4)
      guard nyPow <= 1.0 else { return (1.0, 0.0) }
      let dx = cornerR * pow(max(0.0, 1.0 - nyPow), 1.0 / 4.4)
      return (innerMinX - dx, innerMaxX + dx)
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

    // 1. Squircle background + subtle top specular rim using analytical row bounds.
    let rimShift = max(1.0, fSize * 0.012)
    let hasRim = size >= 32
    var rowBgHits = [Int](repeating: 0, count: size)
    var rowRimHits = [Int](repeating: 0, count: size)
    for y in 0..<size {
      let t = max(0, min(1, (Double(y) + 0.5 - cardMin) / max(1, cardSize)))
      let baseR = bgTop.r + (bgBottom.r - bgTop.r) * t
      let baseG = bgTop.g + (bgBottom.g - bgTop.g) * t
      let baseB = bgTop.b + (bgBottom.b - bgTop.b) * t
      let baseA = bgTop.a + (bgBottom.a - bgTop.a) * t

      let yRowBase = y * size
      // Fast path for rows completely inside the straight-edged interior below the top rim.
      if Double(y) >= innerMinY + rimShift && Double(y + 1) <= innerMaxY {
        let fullX0 = Int(ceil(cardMin))
        let fullX1 = Int(floor(cardMax)) - 1
        if fullX0 <= fullX1 {
          for x in fullX0...fullX1 {
            blendPixel(idx: yRowBase + x, sr: baseR, sg: baseG, sb: baseB, sa: baseA)
          }
        }
        // Only supersample the 1-2 border pixels on left & right edges.
        let edgeXs = [fullX0 - 1, fullX1 + 1]
        for x in edgeXs where x >= 0 && x < size {
          var hits = 0
          for sx in 0..<sub {
            let px = Double(x) + (Double(sx) + 0.5) * invSub
            if px >= cardMin && px <= cardMax { hits += sub }
          }
          if hits > 0 {
            blendPixel(idx: yRowBase + x, sr: baseR, sg: baseG, sb: baseB, sa: Double(hits) * invSub2 * baseA)
          }
        }
        continue
      }

      for x in 0..<size {
        rowBgHits[x] = 0
        rowRimHits[x] = 0
      }
      var anyRowHit = false
      for sy in 0..<sub {
        let py = Double(y) + (Double(sy) + 0.5) * invSub
        let (xLo, xHi) = squircleXBounds(at: py)
        guard xHi > xLo else { continue }
        let (rimLo, rimHi) = hasRim ? squircleXBounds(at: py - rimShift) : (xLo, xHi)
        let kStart = max(0, Int(ceil(xLo * Double(sub) - 0.5)))
        let kEnd = min(size * sub - 1, Int(floor(xHi * Double(sub) - 0.5)))
        guard kStart <= kEnd else { continue }
        anyRowHit = true
        for k in kStart...kEnd {
          let pxPix = k / sub
          rowBgHits[pxPix] += 1
          if hasRim {
            let px = (Double(k) + 0.5) * invSub
            if px < rimLo || px > rimHi || rimHi <= rimLo {
              rowRimHits[pxPix] += 1
            }
          }
        }
      }
      if anyRowHit {
        for x in 0..<size {
          let hits = rowBgHits[x]
          if hits > 0 {
            let idx = yRowBase + x
            blendPixel(idx: idx, sr: baseR, sg: baseG, sb: baseB, sa: Double(hits) * invSub2 * baseA)
            let rHits = rowRimHits[x]
            if rHits > 0 {
              blendPixel(idx: idx, sr: 1.0, sg: 1.0, sb: 1.0, sa: Double(rHits) * invSub2 * 0.14)
            }
          }
        }
      }
    }

    // 2. Foreground vector layers + soft shadow using active-edge scanline rasterizer.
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
        let sortedEdges = flattenPath(vLayer.path) { vx, vy in
          (originX + (vx - vb.minX) * scaleFactor, originY + (vy - vb.minY) * scaleFactor)
        }
        guard !sortedEdges.isEmpty else { continue }

        var minX = Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        for e in sortedEdges {
          let xEnd = e.xAtYMin + (e.yMax - e.yMin) * e.dxPerY
          minX = min(minX, min(e.xAtYMin, xEnd))
          minY = min(minY, e.yMin)
          maxX = max(maxX, max(e.xAtYMin, xEnd))
          maxY = max(maxY, e.yMax)
        }

        if item.shadowOpacity > 0 && size >= 24 {
          let shOffsetY = max(1.0, fSize * 0.03)
          let y0 = max(0, Int(floor(minY + shOffsetY)) - 1)
          let y1 = min(size - 1, Int(ceil(maxY + shOffsetY)) + 1)
          let x0 = max(0, Int(floor(minX)) - 1)
          let x1 = min(size - 1, Int(ceil(maxX)) + 1)
          let shScale = 0.25 * item.shadowOpacity * 0.45
          rasterizeEdgesScanline(
            sortedEdges: sortedEdges,
            size: size,
            yStart: y0,
            yEnd: y1,
            xStart: x0,
            xEnd: x1,
            sub: 2,
            yOffset: shOffsetY,
            clipXMin: { squircleXBounds(at: $0).0 },
            clipXMax: { squircleXBounds(at: $0).1 }
          ) { y, rowHits, xBase in
            let rowBase = y * size
            for i in 0..<rowHits.count {
              let hits = rowHits[i]
              if hits > 0 {
                blendPixel(idx: rowBase + xBase + i, sr: 0, sg: 0, sb: 0, sa: Double(hits) * shScale)
              }
            }
          }
        }

        let py0 = max(0, Int(floor(minY)))
        let py1 = min(size - 1, Int(ceil(maxY)))
        let px0 = max(0, Int(floor(minX)))
        let px1 = min(size - 1, Int(ceil(maxX)))
        let fillScale = invSub2 * fill.opacity
        rasterizeEdgesScanline(
          sortedEdges: sortedEdges,
          size: size,
          yStart: py0,
          yEnd: py1,
          xStart: px0,
          xEnd: px1,
          sub: sub,
          yOffset: 0.0,
          clipXMin: { squircleXBounds(at: $0).0 },
          clipXMax: { squircleXBounds(at: $0).1 }
        ) { y, rowHits, xBase in
          let rowBase = y * size
          for i in 0..<rowHits.count {
            let hits = rowHits[i]
            if hits > 0 {
              blendPixel(
                idx: rowBase + xBase + i,
                sr: fill.red,
                sg: fill.green,
                sb: fill.blue,
                sa: Double(hits) * fillScale
              )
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

  /// Encodes 8-bit straight RGBA pixels as a compressed PNG using `CrossImageCodec`.
  /// Retained under this symbol for compatibility with existing test callers.
  static func encodeUncompressedPNG(width: Int, height: Int, rgba: [UInt8]) -> Data {
    CrossImageCodec.encodePNG(rgba: rgba, width: width, height: height)
  }
}
