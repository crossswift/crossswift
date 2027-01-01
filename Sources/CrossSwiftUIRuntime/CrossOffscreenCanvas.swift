#if canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Pure-Swift 2D antialiased software rasterizer for offscreen vector symbols,
/// rounded-rect shapes, Bézier paths, gradients, RGBA image compositing, and
/// text rendering to RGBA/PNG bytes.
public final class CrossOffscreenCanvas {
  /// Optional platform-specific text renderer hook (e.g. Win32 GDI `DrawTextW`
  /// installed by `CrossAppKit` on Windows). Return `true` if text was drawn.
  public typealias PlatformTextRenderer = (
    _ canvas: CrossOffscreenCanvas,
    _ text: String,
    _ x: Double,
    _ y: Double,
    _ width: Double,
    _ height: Double,
    _ fontSize: Double,
    _ colorARGB: UInt32
  ) -> Bool

  nonisolated(unsafe) public static var platformTextRenderer: PlatformTextRenderer?

  public let width: Int
  public let height: Int
  private var pixels: [UInt8]

  public init?(width: Int, height: Int) {
    guard width > 0, height > 0 else { return nil }
    self.width = width
    self.height = height
    self.pixels = [UInt8](repeating: 0, count: width * height * 4)
  }

  private struct RGBA8 {
    let r: UInt8
    let g: UInt8
    let b: UInt8
    let a: UInt8

    init(argb: UInt32) {
      self.a = UInt8((argb >> 24) & 0xFF)
      self.r = UInt8((argb >> 16) & 0xFF)
      self.g = UInt8((argb >> 8) & 0xFF)
      self.b = UInt8(argb & 0xFF)
    }

    init(r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
      self.r = r
      self.g = g
      self.b = b
      self.a = a
    }
  }

  /// Exact rounded division by 255 for `v` in `0...65025` without hardware division.
  @inline(__always)
  private static func div255(_ v: UInt32) -> UInt32 {
    let t = v + 128
    return (t + (t >> 8)) >> 8
  }

  @inline(__always)
  private func blendPixelAt(idx: Int, color: RGBA8, covByte: UInt32) {
    let sa = covByte == 255 ? UInt32(color.a) : Self.div255(UInt32(color.a) * covByte)
    guard sa > 0 else { return }
    if sa == 255 {
      pixels[idx] = color.r
      pixels[idx + 1] = color.g
      pixels[idx + 2] = color.b
      pixels[idx + 3] = 255
      return
    }
    let da = UInt32(pixels[idx + 3])
    if da == 0 {
      pixels[idx] = color.r
      pixels[idx + 1] = color.g
      pixels[idx + 2] = color.b
      pixels[idx + 3] = UInt8(sa)
      return
    }
    let invSa = 255 - sa
    if da == 255 {
      pixels[idx] = UInt8(Self.div255(UInt32(color.r) * sa + UInt32(pixels[idx]) * invSa))
      pixels[idx + 1] = UInt8(Self.div255(UInt32(color.g) * sa + UInt32(pixels[idx + 1]) * invSa))
      pixels[idx + 2] = UInt8(Self.div255(UInt32(color.b) * sa + UInt32(pixels[idx + 2]) * invSa))
      pixels[idx + 3] = 255
      return
    }
    let daInv = Self.div255(da * invSa)
    let outA = sa + daInv
    guard outA > 0 else { return }
    let half = outA >> 1
    pixels[idx] = UInt8((UInt32(color.r) * sa + UInt32(pixels[idx]) * daInv + half) / outA)
    pixels[idx + 1] = UInt8((UInt32(color.g) * sa + UInt32(pixels[idx + 1]) * daInv + half) / outA)
    pixels[idx + 2] = UInt8((UInt32(color.b) * sa + UInt32(pixels[idx + 2]) * daInv + half) / outA)
    pixels[idx + 3] = UInt8(min(255, outA))
  }

  @inline(__always)
  private func blendPixel(x: Int, y: Int, color: RGBA8, covByte: UInt32) {
    guard x >= 0, x < width, y >= 0, y < height, covByte > 0 else { return }
    blendPixelAt(idx: (y * width + x) * 4, color: color, covByte: covByte)
  }

  /// Blends a single pixel with an explicit alpha coverage mask (`0...255`).
  public func blendCoverage(x: Int, y: Int, colorARGB: UInt32, coverage: UInt8) {
    guard coverage > 0 else { return }
    blendPixel(x: x, y: y, color: RGBA8(argb: colorARGB), covByte: UInt32(coverage))
  }

  /// Fills the entire canvas with a solid ARGB color.
  public func clear(argb: UInt32) {
    let c = RGBA8(argb: argb)
    var idx = 0
    let end = pixels.count
    while idx < end {
      pixels[idx] = c.r
      pixels[idx + 1] = c.g
      pixels[idx + 2] = c.b
      pixels[idx + 3] = c.a
      idx += 4
    }
  }

  /// Flattens alpha over an opaque background color so every pixel has alpha `255`.
  public func makeOpaque(backgroundARGB: UInt32 = 0xFF00_0000) {
    let bg = RGBA8(argb: backgroundARGB)
    var idx = 0
    let end = pixels.count
    while idx < end {
      let a = UInt32(pixels[idx + 3])
      if a == 255 {
        idx += 4
        continue
      }
      if a == 0 {
        pixels[idx] = bg.r
        pixels[idx + 1] = bg.g
        pixels[idx + 2] = bg.b
        pixels[idx + 3] = 255
      } else {
        let invA = 255 - a
        pixels[idx] = UInt8(Self.div255(UInt32(pixels[idx]) * a + UInt32(bg.r) * invA))
        pixels[idx + 1] = UInt8(Self.div255(UInt32(pixels[idx + 1]) * a + UInt32(bg.g) * invA))
        pixels[idx + 2] = UInt8(Self.div255(UInt32(pixels[idx + 2]) * a + UInt32(bg.b) * invA))
        pixels[idx + 3] = 255
      }
      idx += 4
    }
  }

  @inline(__always)
  private func fillSpan(y: Int, x0: Int, x1: Int, color: RGBA8) {
    guard x0 <= x1, color.a > 0 else { return }
    var idx = (y * width + x0) * 4
    let endIdx = (y * width + x1) * 4
    if color.a == 255 {
      while idx <= endIdx {
        pixels[idx] = color.r
        pixels[idx + 1] = color.g
        pixels[idx + 2] = color.b
        pixels[idx + 3] = 255
        idx += 4
      }
    } else {
      while idx <= endIdx {
        blendPixelAt(idx: idx, color: color, covByte: 255)
        idx += 4
      }
    }
  }

  public func drawShape(
    x: Double,
    y: Double,
    width w: Double,
    height h: Double,
    radius: Double,
    fillARGB: UInt32,
    strokeARGB: UInt32,
    strokeWidth: Double
  ) {
    guard w > 0, h > 0 else { return }
    let fill = RGBA8(argb: fillARGB)
    let stroke = RGBA8(argb: strokeARGB)
    let hasFill = fill.a > 0
    let hasStroke = strokeWidth > 0 && stroke.a > 0
    guard hasFill || hasStroke else { return }

    let rad = max(0.0, min(radius.isFinite ? radius : min(w, h) * 0.5, min(w, h) * 0.5))
    let cx = x + w * 0.5
    let cy = y + h * 0.5
    let halfW = w * 0.5 - rad
    let halfH = h * 0.5 - rad
    let halfStroke = strokeWidth * 0.5
    let pad = ceil(halfStroke) + 2.0

    let minX = max(0, Int(floor(x - pad)))
    let maxX = min(self.width - 1, Int(ceil(x + w + pad)))
    let minY = max(0, Int(floor(y - pad)))
    let maxY = min(self.height - 1, Int(ceil(y + h + pad)))
    guard minX <= maxX && minY <= maxY else { return }

    let safeMargin = hasStroke ? (halfStroke + 0.5) : 0.5
    let innerR = rad - safeMargin
    let innerR2 = innerR > 0 ? innerR * innerR : 0.0

    @inline(__always)
    func shadeBorderPixel(px: Int, py: Int, dy: Double, oy: Double, oy2: Double) {
      let dx = abs((Double(px) + 0.5) - cx) - halfW
      let ox = dx > 0.0 ? dx : 0.0
      let outer: Double
      if ox == 0.0 {
        outer = oy
      } else if oy == 0.0 {
        outer = ox
      } else {
        outer = (ox * ox + oy2).squareRoot()
      }
      let inner = max(dx, dy)
      let dist = outer + (inner < 0.0 ? inner : 0.0) - rad

      let idx = (py * width + px) * 4
      if hasFill {
        let cov = 0.5 - dist
        if cov > 0.0 {
          let covByte: UInt32 = cov >= 1.0 ? 255 : UInt32((cov * 255.0).rounded())
          if covByte > 0 {
            blendPixelAt(idx: idx, color: fill, covByte: covByte)
          }
        }
      }
      if hasStroke {
        let cov = 0.5 - (abs(dist) - halfStroke)
        if cov > 0.0 {
          let covByte: UInt32 = cov >= 1.0 ? 255 : UInt32((cov * 255.0).rounded())
          if covByte > 0 {
            blendPixelAt(idx: idx, color: stroke, covByte: covByte)
          }
        }
      }
    }

    for py in minY...maxY {
      let dy = abs((Double(py) + 0.5) - cy) - halfH
      let oy = dy > 0.0 ? dy : 0.0
      let oy2 = oy * oy

      var inX0 = maxX + 1
      var inX1 = minX - 1
      if dy <= innerR {
        let spanHalf: Double
        if innerR >= 0.0 {
          spanHalf = halfW + (oy == 0.0 ? innerR : max(0.0, innerR2 - oy2).squareRoot())
        } else {
          spanHalf = halfW + innerR
        }
        if spanHalf > 0.0 {
          inX0 = max(minX, Int(ceil(cx - spanHalf - 0.5 + 1e-9)))
          inX1 = min(maxX, Int(floor(cx + spanHalf - 0.5 - 1e-9)))
        }
      }

      if inX0 <= inX1 {
        if minX < inX0 {
          for px in minX..<inX0 {
            shadeBorderPixel(px: px, py: py, dy: dy, oy: oy, oy2: oy2)
          }
        }
        if hasFill {
          fillSpan(y: py, x0: inX0, x1: inX1, color: fill)
        }
        if inX1 < maxX {
          for px in (inX1 + 1)...maxX {
            shadeBorderPixel(px: px, py: py, dy: dy, oy: oy, oy2: oy2)
          }
        }
      } else {
        for px in minX...maxX {
          shadeBorderPixel(px: px, py: py, dy: dy, oy: oy, oy2: oy2)
        }
      }
    }
  }

  /// Renders a linear, radial, or angular gradient inside a rounded rectangle.
  public func drawGradient(
    x: Double,
    y: Double,
    width w: Double,
    height h: Double,
    radius: Double,
    gradient: LinearGradient.Data,
    opacity: Double = 1.0
  ) {
    guard w > 0, h > 0, opacity > 0, !gradient.colors.isEmpty else { return }
    let rad = max(0.0, min(radius.isFinite ? radius : 0.0, min(w, h) * 0.5))
    let cx = x + w * 0.5
    let cy = y + h * 0.5
    let halfW = w * 0.5 - rad
    let halfH = h * 0.5 - rad

    let minX = max(0, Int(floor(x - 1.0)))
    let maxX = min(self.width - 1, Int(ceil(x + w + 1.0)))
    let minY = max(0, Int(floor(y - 1.0)))
    let maxY = min(self.height - 1, Int(ceil(y + h + 1.0)))
    guard minX <= maxX && minY <= maxY else { return }

    let count = gradient.colors.count
    let locations: [Double] =
      gradient.locations.count == count
      ? gradient.locations
      : (0..<count).map { count <= 1 ? 0.0 : Double($0) / Double(count - 1) }

    func sampleColor(at rawT: Double) -> RGBA8 {
      let t = max(0.0, min(1.0, rawT))
      if count == 1 {
        let c = gradient.colors[0]
        return RGBA8(
          r: UInt8(max(0, min(255, (c.red * 255.0).rounded()))),
          g: UInt8(max(0, min(255, (c.green * 255.0).rounded()))),
          b: UInt8(max(0, min(255, (c.blue * 255.0).rounded()))),
          a: UInt8(max(0, min(255, (c.opacity * opacity * 255.0).rounded())))
        )
      }
      var i = 0
      while i + 1 < count && t > locations[i + 1] {
        i += 1
      }
      let next = min(count - 1, i + 1)
      let span = locations[next] - locations[i]
      let f = span > 1e-6 ? max(0.0, min(1.0, (t - locations[i]) / span)) : 0.0
      let c0 = gradient.colors[i]
      let c1 = gradient.colors[next]
      let r = c0.red + (c1.red - c0.red) * f
      let g = c0.green + (c1.green - c0.green) * f
      let b = c0.blue + (c1.blue - c0.blue) * f
      let a = (c0.opacity + (c1.opacity - c0.opacity) * f) * opacity
      return RGBA8(
        r: UInt8(max(0, min(255, (r * 255.0).rounded()))),
        g: UInt8(max(0, min(255, (g * 255.0).rounded()))),
        b: UInt8(max(0, min(255, (b * 255.0).rounded()))),
        a: UInt8(max(0, min(255, (a * 255.0).rounded())))
      )
    }

    let sx = x + Double(gradient.start.x) * w
    let sy = y + Double(gradient.start.y) * h
    let ex = x + Double(gradient.end.x) * w
    let ey = y + Double(gradient.end.y) * h
    let vx = ex - sx
    let vy = ey - sy
    let vLenSq = max(1e-6, vx * vx + vy * vy)

    for py in minY...maxY {
      let fpy = Double(py) + 0.5
      let dy = abs(fpy - cy) - halfH
      let oy = dy > 0.0 ? dy : 0.0
      let oy2 = oy * oy
      for px in minX...maxX {
        let fpx = Double(px) + 0.5
        let dx = abs(fpx - cx) - halfW
        let ox = dx > 0.0 ? dx : 0.0
        let outer = (ox == 0.0) ? oy : (oy == 0.0 ? ox : (ox * ox + oy2).squareRoot())
        let inner = max(dx, dy)
        let dist = outer + (inner < 0.0 ? inner : 0.0) - rad
        let cov = 0.5 - dist
        guard cov > 0.0 else { continue }

        let t: Double
        switch gradient.kind {
        case .linear:
          t = ((fpx - sx) * vx + (fpy - sy) * vy) / vLenSq
        case .radial:
          let d = ((fpx - sx) * (fpx - sx) + (fpy - sy) * (fpy - sy)).squareRoot()
          let maxR = gradient.endRadius > gradient.startRadius
            ? gradient.endRadius
            : max(1.0, (w * w + h * h).squareRoot() * 0.5)
          t = (d - gradient.startRadius) / max(1e-6, maxR - gradient.startRadius)
        case .angular:
          var deg = atan2(fpy - sy, fpx - sx) * 180.0 / .pi - gradient.startAngle
          deg = deg.truncatingRemainder(dividingBy: 360.0)
          if deg < 0 { deg += 360.0 }
          let span = max(1.0, gradient.endAngle - gradient.startAngle)
          t = deg / span
        }
        let covByte: UInt32 = cov >= 1.0 ? 255 : UInt32((cov * 255.0).rounded())
        blendPixelAt(idx: (py * width + px) * 4, color: sampleColor(at: t), covByte: covByte)
      }
    }
  }

  /// Composites an RGBA8888 image into the target rectangle with bilinear sampling.
  public func drawRGBAImage(
    _ src: [UInt8],
    srcWidth sw: Int,
    srcHeight sh: Int,
    dstX: Double,
    dstY: Double,
    dstWidth: Double,
    dstHeight: Double,
    aspectFit: Bool = true,
    opacity: Double = 1.0,
    templateTintARGB: UInt32? = nil
  ) {
    guard sw > 0, sh > 0, dstWidth > 0, dstHeight > 0, opacity > 0, src.count >= sw * sh * 4 else {
      return
    }
    var rx = dstX
    var ry = dstY
    var rw = dstWidth
    var rh = dstHeight
    if aspectFit {
      let scale = min(dstWidth / Double(sw), dstHeight / Double(sh))
      rw = Double(sw) * scale
      rh = Double(sh) * scale
      rx = dstX + (dstWidth - rw) * 0.5
      ry = dstY + (dstHeight - rh) * 0.5
    }
    guard rw > 0, rh > 0 else { return }

    let minX = max(0, Int(floor(rx)))
    let maxX = min(width - 1, Int(ceil(rx + rw)) - 1)
    let minY = max(0, Int(floor(ry)))
    let maxY = min(height - 1, Int(ceil(ry + rh)) - 1)
    guard minX <= maxX && minY <= maxY else { return }

    let tint = templateTintARGB.map(RGBA8.init(argb:))
    let opByte = UInt32(max(0, min(255, (opacity * 255.0).rounded())))

    for py in minY...maxY {
      let v = ((Double(py) + 0.5 - ry) / rh) * Double(sh) - 0.5
      let sy0 = max(0, min(sh - 1, Int(floor(v))))
      let sy1 = min(sh - 1, sy0 + 1)
      let fy = max(0.0, min(1.0, v - Double(sy0)))

      for px in minX...maxX {
        let u = ((Double(px) + 0.5 - rx) / rw) * Double(sw) - 0.5
        let sx0 = max(0, min(sw - 1, Int(floor(u))))
        let sx1 = min(sw - 1, sx0 + 1)
        let fx = max(0.0, min(1.0, u - Double(sx0)))

        let i00 = (sy0 * sw + sx0) * 4
        let i10 = (sy0 * sw + sx1) * 4
        let i01 = (sy1 * sw + sx0) * 4
        let i11 = (sy1 * sw + sx1) * 4

        let w00 = (1.0 - fx) * (1.0 - fy)
        let w10 = fx * (1.0 - fy)
        let w01 = (1.0 - fx) * fy
        let w11 = fx * fy

        let a = Double(src[i00 + 3]) * w00 + Double(src[i10 + 3]) * w10
          + Double(src[i01 + 3]) * w01 + Double(src[i11 + 3]) * w11
        let aByte = UInt8(max(0, min(255, a.rounded())))
        guard aByte > 0 else { continue }

        let sampled: RGBA8
        if let tint {
          sampled = RGBA8(
            r: tint.r,
            g: tint.g,
            b: tint.b,
            a: UInt8(Self.div255(UInt32(aByte) * UInt32(tint.a)))
          )
        } else {
          let r = Double(src[i00]) * w00 + Double(src[i10]) * w10
            + Double(src[i01]) * w01 + Double(src[i11]) * w11
          let g = Double(src[i00 + 1]) * w00 + Double(src[i10 + 1]) * w10
            + Double(src[i01 + 1]) * w01 + Double(src[i11 + 1]) * w11
          let b = Double(src[i00 + 2]) * w00 + Double(src[i10 + 2]) * w10
            + Double(src[i01 + 2]) * w01 + Double(src[i11 + 2]) * w11
          sampled = RGBA8(
            r: UInt8(max(0, min(255, r.rounded()))),
            g: UInt8(max(0, min(255, g.rounded()))),
            b: UInt8(max(0, min(255, b.rounded()))),
            a: aByte
          )
        }
        blendPixelAt(idx: (py * width + px) * 4, color: sampled, covByte: opByte)
      }
    }
  }

  private struct Seg {
    let x0: Double
    let y0: Double
    let x1: Double
    let y1: Double
  }

  private static func flattenPath(_ commands: [Double]) -> ([Seg], [Seg]) {
    var strokeSegs = [Seg]()
    var fillSegs = [Seg]()
    var curX = 0.0
    var curY = 0.0
    var startX = 0.0
    var startY = 0.0
    var hasSubpath = false

    func closeIfNeeded() {
      if hasSubpath && (abs(curX - startX) > 1e-6 || abs(curY - startY) > 1e-6) {
        fillSegs.append(Seg(x0: curX, y0: curY, x1: startX, y1: startY))
      }
    }

    var i = 0
    while i < commands.count {
      let op = Int(commands[i])
      i += 1
      switch op {
      case 0:  // moveTo
        guard i + 1 < commands.count else { break }
        closeIfNeeded()
        curX = commands[i]
        curY = commands[i + 1]
        startX = curX
        startY = curY
        hasSubpath = true
        i += 2
      case 1:  // lineTo
        guard i + 1 < commands.count else { break }
        let nx = commands[i]
        let ny = commands[i + 1]
        let s = Seg(x0: curX, y0: curY, x1: nx, y1: ny)
        strokeSegs.append(s)
        fillSegs.append(s)
        curX = nx
        curY = ny
        i += 2
      case 2:  // cubicTo
        guard i + 5 < commands.count else { break }
        let cx1 = commands[i]
        let cy1 = commands[i + 1]
        let cx2 = commands[i + 2]
        let cy2 = commands[i + 3]
        let ex = commands[i + 4]
        let ey = commands[i + 5]
        i += 6
        let chord = hypot(ex - curX, ey - curY)
        let ctrl = hypot(cx1 - curX, cy1 - curY) + hypot(cx2 - cx1, cy2 - cy1) + hypot(ex - cx2, ey - cy2)
        let steps = max(6, min(48, Int(ceil((chord + ctrl) * 0.35))))
        var px = curX
        var py = curY
        for step in 1...steps {
          let t = Double(step) / Double(steps)
          let mt = 1.0 - t
          let mt2 = mt * mt
          let t2 = t * t
          let qx = mt2 * mt * curX + 3.0 * mt2 * t * cx1 + 3.0 * mt * t2 * cx2 + t2 * t * ex
          let qy = mt2 * mt * curY + 3.0 * mt2 * t * cy1 + 3.0 * mt * t2 * cy2 + t2 * t * ey
          let s = Seg(x0: px, y0: py, x1: qx, y1: qy)
          strokeSegs.append(s)
          fillSegs.append(s)
          px = qx
          py = qy
        }
        curX = ex
        curY = ey
      case 3:  // close
        if hasSubpath {
          let s = Seg(x0: curX, y0: curY, x1: startX, y1: startY)
          strokeSegs.append(s)
          fillSegs.append(s)
          curX = startX
          curY = startY
          hasSubpath = false
        }
      default:
        break
      }
    }
    closeIfNeeded()
    return (strokeSegs, fillSegs)
  }

  public func drawPath(
    commands: [Double],
    fillARGB: UInt32,
    strokeARGB: UInt32,
    strokeWidth: Double
  ) {
    guard !commands.isEmpty else { return }
    let fill = RGBA8(argb: fillARGB)
    let stroke = RGBA8(argb: strokeARGB)
    let hasFill = fill.a > 0
    let hasStroke = strokeWidth > 0 && stroke.a > 0
    guard hasFill || hasStroke else { return }

    let (strokeSegs, fillSegs) = Self.flattenPath(commands)

    if hasFill && !fillSegs.isEmpty {
      var minY = Double.greatestFiniteMagnitude
      var maxY = -Double.greatestFiniteMagnitude
      var minX = Double.greatestFiniteMagnitude
      var maxX = -Double.greatestFiniteMagnitude
      for s in fillSegs {
        minX = min(minX, min(s.x0, s.x1))
        maxX = max(maxX, max(s.x0, s.x1))
        minY = min(minY, min(s.y0, s.y1))
        maxY = max(maxY, max(s.y0, s.y1))
      }
      let yStart = max(0, Int(floor(minY)))
      let yEnd = min(height - 1, Int(ceil(maxY)))
      let xStart = max(0, Int(floor(minX)))
      let xEnd = min(width - 1, Int(ceil(maxX)))
      if xStart <= xEnd && yStart <= yEnd {
        let samples = 4
        var crossings = [(x: Double, dir: Int)]()
        var rowCov = [Int](repeating: 0, count: xEnd - xStart + 1)
        for py in yStart...yEnd {
          for i in 0..<rowCov.count { rowCov[i] = 0 }
          for sy in 0..<samples {
            let y = Double(py) + (Double(sy) + 0.5) / Double(samples)
            crossings.removeAll(keepingCapacity: true)
            for s in fillSegs {
              if (s.y0 <= y && s.y1 > y) || (s.y1 <= y && s.y0 > y) {
                let t = (y - s.y0) / (s.y1 - s.y0)
                let ix = s.x0 + t * (s.x1 - s.x0)
                crossings.append((ix, s.y1 > s.y0 ? 1 : -1))
              }
            }
            if crossings.isEmpty { continue }
            crossings.sort { $0.x < $1.x }
            var winding = 0
            var ci = 0
            for px in xStart...xEnd {
              for sx in 0..<samples {
                let x = Double(px) + (Double(sx) + 0.5) / Double(samples)
                while ci < crossings.count && crossings[ci].x <= x {
                  winding += crossings[ci].dir
                  ci += 1
                }
                if winding != 0 {
                  rowCov[px - xStart] += 1
                }
              }
            }
          }
          let rowBase = py * width
          for idx in 0..<rowCov.count {
            let count = rowCov[idx]
            if count > 0 {
              let covByte = UInt32((count * 255 + 8) >> 4)
              blendPixelAt(idx: (rowBase + xStart + idx) * 4, color: fill, covByte: covByte)
            }
          }
        }
      }
    }

    if hasStroke && !strokeSegs.isEmpty {
      let halfW = strokeWidth * 0.5
      let outerR = halfW + 0.5
      let innerR = max(0.0, halfW - 0.5)
      let outerR2 = outerR * outerR
      let innerR2 = innerR * innerR

      var minX = Double.infinity
      var maxX = -Double.infinity
      var minY = Double.infinity
      var maxY = -Double.infinity
      for s in strokeSegs {
        if s.x0 < minX { minX = s.x0 }
        if s.x1 < minX { minX = s.x1 }
        if s.x0 > maxX { maxX = s.x0 }
        if s.x1 > maxX { maxX = s.x1 }
        if s.y0 < minY { minY = s.y0 }
        if s.y1 < minY { minY = s.y1 }
        if s.y0 > maxY { maxY = s.y0 }
        if s.y1 > maxY { maxY = s.y1 }
      }
      let pad = outerR + 1.0
      let xStart = max(0, Int(floor(minX - pad)))
      let xEnd = min(width - 1, Int(ceil(maxX + pad)))
      let yStart = max(0, Int(floor(minY - pad)))
      let yEnd = min(height - 1, Int(ceil(maxY + pad)))
      if xStart <= xEnd && yStart <= yEnd {
        let bboxW = xEnd - xStart + 1
        let bboxH = yEnd - yStart + 1
        var strokeCov = [UInt8](repeating: 0, count: bboxW * bboxH)
        var rowMinX = [Int](repeating: bboxW, count: bboxH)
        var rowMaxX = [Int](repeating: -1, count: bboxH)

        for s in strokeSegs {
          let sMinX = max(xStart, Int(floor(min(s.x0, s.x1) - outerR - 1.0)))
          let sMaxX = min(xEnd, Int(ceil(max(s.x0, s.x1) + outerR + 1.0)))
          let sMinY = max(yStart, Int(floor(min(s.y0, s.y1) - outerR - 1.0)))
          let sMaxY = min(yEnd, Int(ceil(max(s.y0, s.y1) + outerR + 1.0)))
          guard sMinX <= sMaxX && sMinY <= sMaxY else { continue }

          let dx = s.x1 - s.x0
          let dy = s.y1 - s.y0
          let lenSq = dx * dx + dy * dy
          let invLenSq = lenSq > 1e-12 ? (1.0 / lenSq) : 0.0

          for py in sMinY...sMaxY {
            let localY = py - yStart
            let rowOff = localY * bboxW
            let fpy = Double(py) + 0.5
            let ry = fpy - s.y0
            var rMin = rowMinX[localY]
            var rMax = rowMaxX[localY]
            for px in sMinX...sMaxX {
              let localX = px - xStart
              let cIdx = rowOff + localX
              if strokeCov[cIdx] == 255 { continue }
              let fpx = Double(px) + 0.5
              let rx = fpx - s.x0
              let t: Double
              if invLenSq > 0.0 {
                let proj = (rx * dx + ry * dy) * invLenSq
                t = proj <= 0.0 ? 0.0 : (proj >= 1.0 ? 1.0 : proj)
              } else {
                t = 0.0
              }
              let ex = rx - t * dx
              let ey = ry - t * dy
              let distSq = ex * ex + ey * ey
              if distSq >= outerR2 { continue }

              let covByte: UInt8
              if distSq <= innerR2 {
                covByte = 255
              } else {
                let cov = outerR - distSq.squareRoot()
                covByte = UInt8(max(0, min(255, Int((cov * 255.0).rounded()))))
              }
              if covByte > strokeCov[cIdx] {
                strokeCov[cIdx] = covByte
                if localX < rMin { rMin = localX }
                if localX > rMax { rMax = localX }
              }
            }
            rowMinX[localY] = rMin
            rowMaxX[localY] = rMax
          }
        }

        for localY in 0..<bboxH {
          let rMin = rowMinX[localY]
          let rMax = rowMaxX[localY]
          guard rMin <= rMax else { continue }
          let py = yStart + localY
          let covRowBase = localY * bboxW
          let pxRowBase = py * width + xStart
          for localX in rMin...rMax {
            let cov = strokeCov[covRowBase + localX]
            if cov > 0 {
              blendPixelAt(idx: (pxRowBase + localX) * 4, color: stroke, covByte: UInt32(cov))
            }
          }
        }
      }
    }
  }

  /// Renders text into the offscreen canvas using an installed platform text
  /// renderer (e.g. Win32 GDI), dynamically loaded Pango/Cairo on Linux, or
  /// the built-in portable 5x7 bitmap font fallback.
  public func drawText(
    _ text: String,
    x: Double,
    y: Double,
    width maxW: Double,
    height maxH: Double,
    fontSize: Double,
    colorARGB: UInt32
  ) {
    let color = RGBA8(argb: colorARGB)
    guard color.a > 0, !text.isEmpty, maxW > 0, maxH > 0 else { return }

    if let renderer = Self.platformTextRenderer,
      renderer(self, text, x, y, maxW, maxH, fontSize, colorARGB)
    {
      return
    }

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY && !os(Android)
      if drawTextLinuxPangoCairo(text, x: x, y: y, width: maxW, height: maxH, fontSize: fontSize, color: color) {
        return
      }
    #endif

    drawTextBitmapFallback(text, x: x, y: y, width: maxW, height: maxH, fontSize: fontSize, color: color)
  }

  #if os(Linux) && !CROSS_SWIFTUI_HARMONY && !os(Android)
    private enum _LinuxPangoCairo {
      typealias CairoCreateForDataFn = @convention(c) (
        UnsafeMutablePointer<UInt8>?, Int32, Int32, Int32, Int32
      ) -> UnsafeMutableRawPointer?
      typealias CairoCreateFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
      typealias CairoDestroyFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
      typealias CairoSurfaceFlushFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
      typealias CairoSetSourceRGBAFn = @convention(c) (
        UnsafeMutableRawPointer?, Double, Double, Double, Double
      ) -> Void
      typealias CairoMoveToFn = @convention(c) (UnsafeMutableRawPointer?, Double, Double) -> Void
      typealias PangoCairoCreateLayoutFn = @convention(c) (
        UnsafeMutableRawPointer?
      ) -> UnsafeMutableRawPointer?
      typealias PangoCairoShowLayoutFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
      ) -> Void
      typealias PangoFontDescFromStringFn = @convention(c) (
        UnsafePointer<CChar>?
      ) -> UnsafeMutableRawPointer?
      typealias PangoFontDescFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
      typealias PangoLayoutSetFontDescFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
      ) -> Void
      typealias PangoLayoutSetTextFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Int32
      ) -> Void
      typealias PangoLayoutSetWidthFn = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
      typealias PangoLayoutGetPixelSizeFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?
      ) -> Void
      typealias GObjectUnrefFn = @convention(c) (UnsafeMutableRawPointer?) -> Void

      final class Loaded: @unchecked Sendable {
        let surfaceForData: CairoCreateForDataFn?
        let cairoCreate: CairoCreateFn?
        let cairoDestroy: CairoDestroyFn?
        let surfaceDestroy: CairoDestroyFn?
        let surfaceFlush: CairoSurfaceFlushFn?
        let setSourceRGBA: CairoSetSourceRGBAFn?
        let moveTo: CairoMoveToFn?
        let createLayout: PangoCairoCreateLayoutFn?
        let showLayout: PangoCairoShowLayoutFn?
        let fontDescFromString: PangoFontDescFromStringFn?
        let fontDescFree: PangoFontDescFreeFn?
        let layoutSetFontDesc: PangoLayoutSetFontDescFn?
        let layoutSetText: PangoLayoutSetTextFn?
        let layoutSetWidth: PangoLayoutSetWidthFn?
        let layoutGetPixelSize: PangoLayoutGetPixelSizeFn?
        let objectUnref: GObjectUnrefFn?

        init() {
          let pc = dlopen("libpangocairo-1.0.so.0", RTLD_LAZY)
          let cr = dlopen("libcairo.so.2", RTLD_LAZY) ?? pc
          let pg = dlopen("libpango-1.0.so.0", RTLD_LAZY) ?? pc
          let go = dlopen("libgobject-2.0.so.0", RTLD_LAZY) ?? pc
          func sym<T>(_ h: UnsafeMutableRawPointer?, _ name: String, as type: T.Type) -> T? {
            guard let h, let raw = dlsym(h, name) else { return nil }
            return unsafeBitCast(raw, to: type)
          }
          surfaceForData = sym(cr, "cairo_image_surface_create_for_data", as: CairoCreateForDataFn.self)
          cairoCreate = sym(cr, "cairo_create", as: CairoCreateFn.self)
          cairoDestroy = sym(cr, "cairo_destroy", as: CairoDestroyFn.self)
          surfaceDestroy = sym(cr, "cairo_surface_destroy", as: CairoDestroyFn.self)
          surfaceFlush = sym(cr, "cairo_surface_flush", as: CairoSurfaceFlushFn.self)
          setSourceRGBA = sym(cr, "cairo_set_source_rgba", as: CairoSetSourceRGBAFn.self)
          moveTo = sym(cr, "cairo_move_to", as: CairoMoveToFn.self)
          createLayout = sym(pc, "pango_cairo_create_layout", as: PangoCairoCreateLayoutFn.self)
          showLayout = sym(pc, "pango_cairo_show_layout", as: PangoCairoShowLayoutFn.self)
          fontDescFromString = sym(pg, "pango_font_description_from_string", as: PangoFontDescFromStringFn.self)
          fontDescFree = sym(pg, "pango_font_description_free", as: PangoFontDescFreeFn.self)
          layoutSetFontDesc = sym(pg, "pango_layout_set_font_description", as: PangoLayoutSetFontDescFn.self)
          layoutSetText = sym(pg, "pango_layout_set_text", as: PangoLayoutSetTextFn.self)
          layoutSetWidth = sym(pg, "pango_layout_set_width", as: PangoLayoutSetWidthFn.self)
          layoutGetPixelSize = sym(pg, "pango_layout_get_pixel_size", as: PangoLayoutGetPixelSizeFn.self)
          objectUnref = sym(go, "g_object_unref", as: GObjectUnrefFn.self)
        }
      }

      static let shared = Loaded()
    }

    private func drawTextLinuxPangoCairo(
      _ text: String,
      x: Double,
      y: Double,
      width maxW: Double,
      height maxH: Double,
      fontSize: Double,
      color: RGBA8
    ) -> Bool {
      let api = _LinuxPangoCairo.shared
      guard let surfaceForData = api.surfaceForData,
        let cairoCreate = api.cairoCreate,
        let cairoDestroy = api.cairoDestroy,
        let surfaceDestroy = api.surfaceDestroy,
        let surfaceFlush = api.surfaceFlush,
        let setSourceRGBA = api.setSourceRGBA,
        let moveTo = api.moveTo,
        let createLayout = api.createLayout,
        let showLayout = api.showLayout,
        let fontDescFromString = api.fontDescFromString,
        let fontDescFree = api.fontDescFree,
        let layoutSetFontDesc = api.layoutSetFontDesc,
        let layoutSetText = api.layoutSetText,
        let layoutSetWidth = api.layoutSetWidth,
        let layoutGetPixelSize = api.layoutGetPixelSize,
        let objectUnref = api.objectUnref
      else { return false }

      let bx = Int(floor(x))
      let by = Int(floor(y))
      let bw = max(1, min(width, Int(ceil(maxW))))
      let bh = max(1, min(height, Int(ceil(maxH))))
      var scratch = [UInt8](repeating: 0, count: bw * bh * 4)

      let ok: Bool = scratch.withUnsafeMutableBufferPointer { buf in
        guard let surface = surfaceForData(buf.baseAddress, 0, Int32(bw), Int32(bh), Int32(bw * 4))
        else { return false }
        defer { surfaceDestroy(surface) }
        guard let cr = cairoCreate(surface) else { return false }
        defer { cairoDestroy(cr) }
        guard let layout = createLayout(cr) else { return false }
        defer { objectUnref(layout) }

        let descStr = "Sans \(max(6, Int(fontSize.rounded())))px"
        if let desc = descStr.withCString({ fontDescFromString($0) }) {
          layoutSetFontDesc(layout, desc)
          fontDescFree(desc)
        }
        layoutSetWidth(layout, Int32(bw) * 1024)
        text.withCString { cstr in
          layoutSetText(layout, cstr, -1)
        }
        var tw: Int32 = 0
        var th: Int32 = 0
        layoutGetPixelSize(layout, &tw, &th)
        let offsetY = max(0.0, (Double(bh) - Double(th)) * 0.5)
        moveTo(cr, 0.0, offsetY)
        setSourceRGBA(cr, 1.0, 1.0, 1.0, 1.0)
        showLayout(cr, layout)
        surfaceFlush(surface)
        return true
      }
      guard ok else { return false }

      for py in 0..<bh {
        let rowOff = py * bw * 4
        for px in 0..<bw {
          let a = scratch[rowOff + px * 4 + 3]
          if a > 0 {
            blendPixel(x: bx + px, y: by + py, color: color, covByte: UInt32(a))
          }
        }
      }
      return true
    }
  #endif

  private func drawTextBitmapFallback(
    _ text: String,
    x: Double,
    y: Double,
    width maxW: Double,
    height maxH: Double,
    fontSize: Double,
    color: RGBA8
  ) {
    let scale = max(1.0, fontSize / 7.0)
    let advance = 6.0 * scale
    let glyphH = 7.0 * scale
    let baseY = y + max(0.0, (maxH - glyphH) * 0.5)
    var penX = x

    for scalar in text.unicodeScalars {
      if penX + 5.0 * scale > x + maxW + 1.0 { break }
      let rows = Self.bitmap5x7(for: scalar)
      for (ry, bits) in rows.enumerated() {
        for rx in 0..<5 where (bits & (1 << (4 - rx))) != 0 {
          let gx0 = Int(floor(penX + Double(rx) * scale))
          let gy0 = Int(floor(baseY + Double(ry) * scale))
          let gx1 = max(gx0, Int(ceil(penX + Double(rx + 1) * scale)) - 1)
          let gy1 = max(gy0, Int(ceil(baseY + Double(ry + 1) * scale)) - 1)
          for py in gy0...gy1 {
            for px in gx0...gx1 {
              blendPixel(x: px, y: py, color: color, covByte: 255)
            }
          }
        }
      }
      penX += advance
    }
  }

  /// Returns a copy of the straight RGBA8888 pixel buffer (`width * height * 4` bytes).
  public func finishRGBA(isOpaque: Bool = false) -> [UInt8] {
    if isOpaque {
      makeOpaque()
    }
    return pixels
  }

  /// Encodes the canvas to PNG bytes.
  public func finishPNG(isOpaque: Bool = false) -> Data {
    if isOpaque {
      makeOpaque()
    }
    return CrossImageCodec.encodePNG(rgba: pixels, width: width, height: height)
  }

  private static func bitmap5x7(for scalar: UnicodeScalar) -> [UInt8] {
    let code = scalar.value
    guard code >= 32 && code <= 126 else {
      return [0x1F, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1F]
    }
    switch code {
    case 32: return [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]  // ' '
    case 33: return [0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04]  // '!'
    case 43: return [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00]  // '+'
    case 45: return [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00]  // '-'
    case 46: return [0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0x06]  // '.'
    case 47: return [0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10]  // '/'
    case 48: return [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E]  // '0'
    case 49: return [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E]  // '1'
    case 50: return [0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F]  // '2'
    case 51: return [0x1F, 0x02, 0x04, 0x06, 0x01, 0x11, 0x0E]  // '3'
    case 52: return [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02]  // '4'
    case 53: return [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E]  // '5'
    case 54: return [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E]  // '6'
    case 55: return [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08]  // '7'
    case 56: return [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E]  // '8'
    case 57: return [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C]  // '9'
    case 58: return [0x00, 0x06, 0x06, 0x00, 0x06, 0x06, 0x00]  // ':'
    case 65, 97: return [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11]   // A/a
    case 66, 98: return [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E]   // B/b
    case 67, 99: return [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E]   // C/c
    case 68, 100: return [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C]  // D/d
    case 69, 101: return [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F]  // E/e
    case 70, 102: return [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10]  // F/f
    case 71, 103: return [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F]  // G/g
    case 72, 104: return [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11]  // H/h
    case 73, 105: return [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E]  // I/i
    case 74, 106: return [0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C]  // J/j
    case 75, 107: return [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11]  // K/k
    case 76, 108: return [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F]  // L/l
    case 77, 109: return [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11]  // M/m
    case 78, 110: return [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11]  // N/n
    case 79, 111: return [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E]  // O/o
    case 80, 112: return [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10]  // P/p
    case 81, 113: return [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D]  // Q/q
    case 82, 114: return [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11]  // R/r
    case 83, 115: return [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E]  // S/s
    case 84, 116: return [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04]  // T/t
    case 85, 117: return [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E]  // U/u
    case 86, 118: return [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04]  // V/v
    case 87, 119: return [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11]  // W/w
    case 88, 120: return [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11]  // X/x
    case 89, 121: return [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04]  // Y/y
    case 90, 122: return [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F]  // Z/z
    default: return [0x0E, 0x11, 0x02, 0x04, 0x04, 0x00, 0x04]  // '?'
    }
  }
}
