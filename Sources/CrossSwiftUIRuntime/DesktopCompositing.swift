#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
extension Color {
  // The reference display composites in encoded Display P3. The desktop
  // canvases blend encoded sRGB. Solve source-over for a straight sRGB
  // source with the original alpha so the host still owns antialiasing,
  // hit testing and occlusion. Exact only for a uniform opaque backdrop.
  package func desktopFill(over backdrop: Color) -> Color {
    guard opacity > 0, opacity < 1, backdrop.opacity == 1,
      !isDynamic, !backdrop.isDynamic,
      red != green || green != blue
    else { return self }

    func linear(_ x: Double) -> Double {
      x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    func encoded(_ x: Double) -> Double {
      x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }
    // D65 sRGB and Display P3 primaries, shared transfer curve.
    func p3(_ color: Color) -> SIMD3<Double> {
      let r = linear(color.red)
      let g = linear(color.green)
      let b = linear(color.blue)
      return SIMD3(
        encoded(0.82246197 * r + 0.17753803 * g),
        encoded(0.03319420 * r + 0.96680580 * g),
        encoded(0.01708263 * r + 0.07239744 * g + 0.91051993 * b))
    }
    let mix = p3(self) * opacity + p3(backdrop) * (1 - opacity)
    let r = linear(mix.x)
    let g = linear(mix.y)
    let b = linear(mix.z)
    func source(_ component: Double, _ background: Double) -> Double {
      min(1, max(0, (encoded(component) - (1 - opacity) * background) / opacity))
    }
    return Color(
      red: source(1.22494017 * r - 0.22494017 * g, backdrop.red),
      green: source(-0.04205696 * r + 1.04205696 * g, backdrop.green),
      blue: source(-0.01963755 * r - 0.07863604 * g + 1.09827360 * b, backdrop.blue),
      opacity: opacity)
  }
}
