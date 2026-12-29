extension Color {
  /// Host premultiplication rounding for straight 8-bit sRGB fills over an opaque backdrop.
  package enum DesktopPremultiply: Equatable, Sendable {
    /// Nearest-rounded 8-bit premultiplication (`round(c * a / 255)`), matching Direct2D / Win2D.
    case nearest
    /// 16-bit premultiplied short truncated to 8-bit (`round(c * a * 257 / 255) >> 8`), matching Cairo.
    case cairo
  }

  // The reference display composites in encoded Display P3 while desktop
  // canvases blend straight 8-bit sRGB. Near-neutral fills need 8-bit P3
  // backing-store quantization and host premultiplication inversion; higher
  // chroma fills amplify 8-bit P3 rounding through the inverse matrix and stay
  // on continuous P3 blending, with a smoothstep transition by source chroma.
  package func desktopFill(
    over backdrop: Color,
    premultiply: DesktopPremultiply = .nearest
  ) -> Color {
    guard opacity > 0, opacity < 1, backdrop.opacity == 1,
      !isDynamic, !backdrop.isDynamic
    else { return self }

    // For a black source the surviving backdrop is the entire signal.
    // Quantize that fraction once, before passing a byte alpha to the host.
    if red == 0, green == 0, blue == 0,
      backdrop.red == 1, backdrop.green == 1, backdrop.blue == 1
    {
      let alpha = 255 - ((1 - opacity) * 255).rounded()
      guard alpha != (opacity * 255).rounded() else { return self }
      return Color(white: 0, opacity: alpha / 255)
    }

    let a8 = Int((opacity * 255).rounded())
    guard a8 > 0, a8 < 255 else { return self }

    func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    func byte(_ x: Double) -> Int { Int((clamp(x) * 255).rounded()) }
    func linear(_ x: Double) -> Double {
      let c = clamp(x)
      return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    func encoded(_ x: Double) -> Double {
      let c = clamp(x)
      return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
    }
    // D65 sRGB and Display P3 primaries, shared transfer curve.
    func p3(_ color: Color) -> SIMD3<Double> {
      let r = linear(color.red), g = linear(color.green), b = linear(color.blue)
      return SIMD3(
        encoded(0.82246197 * r + 0.17753803 * g),
        encoded(0.03319420 * r + 0.96680580 * g),
        encoded(0.01708263 * r + 0.07239744 * g + 0.91051993 * b))
    }
    func srgb(_ v: SIMD3<Double>) -> SIMD3<Double> {
      let r = linear(v.x), g = linear(v.y), b = linear(v.z)
      return SIMD3(
        encoded(1.22494017 * r - 0.22494017 * g),
        encoded(-0.04205696 * r + 1.04205696 * g),
        encoded(-0.01963755 * r - 0.07863604 * g + 1.09827360 * b))
    }
    func quantizeP3(_ v: SIMD3<Double>) -> SIMD3<Double> {
      SIMD3(
        (clamp(v.x) * 255).rounded() / 255,
        (clamp(v.y) * 255).rounded() / 255,
        (clamp(v.z) * 255).rounded() / 255)
    }

    let src = SIMD3(clamp(red), clamp(green), clamp(blue))
    let dst = SIMD3(clamp(backdrop.red), clamp(backdrop.green), clamp(backdrop.blue))
    let chroma = max(src.x, src.y, src.z) - min(src.x, src.y, src.z)
    let t = clamp((chroma - 0.08) / 0.16)
    let continuousWeight = t * t * (3 - 2 * t)
    let srcP3 = p3(self)
    let dstP3 = p3(backdrop)

    func continuousSource() -> SIMD3<Double> {
      let mixed = srgb(srcP3 * opacity + dstP3 * (1 - opacity))
      return SIMD3(
        clamp((mixed.x - (1 - opacity) * dst.x) / opacity),
        clamp((mixed.y - (1 - opacity) * dst.y) / opacity),
        clamp((mixed.z - (1 - opacity) * dst.z) / opacity))
    }

    if continuousWeight >= 1 {
      let s = continuousSource()
      return Color(red: s.x, green: s.y, blue: s.z, opacity: opacity)
    }

    func premul(_ c8: Int) -> Int {
      switch premultiply {
      case .nearest: return (c8 * a8 + 127) / 255
      case .cairo: return ((c8 * a8 * 257 + 127) / 255) >> 8
      }
    }
    func solveByte(_ orig: Double, target: Int, background: Double) -> Int {
      let orig8 = byte(orig)
      let dstPart = (byte(background) * (255 - a8) + 127) / 255
      let need = min(a8, max(0, target - dstPart))
      if premul(orig8) == need { return orig8 }
      if need == 0 { return 0 }
      if need == a8 { return 255 }
      var lo = 0, hi = 255
      while lo < hi {
        let mid = (lo + hi) >> 1
        if premul(mid) < need { lo = mid + 1 } else { hi = mid }
      }
      let first = lo
      hi = 255
      while lo < hi {
        let mid = (lo + hi + 1) >> 1
        if premul(mid) > need { hi = mid - 1 } else { lo = mid }
      }
      return (first + lo) >> 1
    }

    let target = srgb(quantizeP3(srcP3 * opacity + quantizeP3(dstP3) * (1 - opacity)))
    let r8 = solveByte(red, target: byte(target.x), background: backdrop.red)
    let g8 = solveByte(green, target: byte(target.y), background: backdrop.green)
    let b8 = solveByte(blue, target: byte(target.z), background: backdrop.blue)
    if continuousWeight <= 0 {
      if r8 == byte(red), g8 == byte(green), b8 == byte(blue) { return self }
      return Color(
        red: Double(r8) / 255, green: Double(g8) / 255, blue: Double(b8) / 255, opacity: opacity)
    }
    let q = SIMD3(Double(r8) / 255, Double(g8) / 255, Double(b8) / 255)
    let s = q * (1 - continuousWeight) + continuousSource() * continuousWeight
    return Color(red: s.x, green: s.y, blue: s.z, opacity: opacity)
  }
}
