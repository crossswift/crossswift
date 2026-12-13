import AppKit
import SwiftUI

// Measure source-over in the native display profile. The saved samples are
// sRGB triples. No ICC profile or system graphic is copied.
_ = NSApplication.shared
guard let profile = NSScreen.main?.colorSpace else { exit(1) }
print(profile.localizedName ?? "unknown")
for scheme in [ColorScheme.light, .dark] {
  var env = EnvironmentValues()
  env.colorScheme = scheme
  for shade in [0.0, 0.17, 0.5, 0.965, 1.0] {
    let bg = NSColor(srgbRed: shade, green: shade, blue: shade, alpha: 1).usingColorSpace(profile)!
    for color in [Color.blue, .orange, .purple, .green] {
      let c = color.resolve(in: env)
      let fg = NSColor(
        srgbRed: CGFloat(c.red), green: CGFloat(c.green), blue: CGFloat(c.blue), alpha: 1
      ).usingColorSpace(profile)!
      for alpha in [CGFloat(0.15), 0.5, 0.85, 0.9] {
        var components: [CGFloat] = [
          fg.redComponent * alpha + bg.redComponent * (1 - alpha),
          fg.greenComponent * alpha + bg.greenComponent * (1 - alpha),
          fg.blueComponent * alpha + bg.blueComponent * (1 - alpha), 1,
        ]
        let blend = NSColor(colorSpace: profile, components: &components, count: 4)
          .usingColorSpace(.sRGB)!
        print(
          scheme, shade, color, alpha,
          [blend.redComponent, blend.greenComponent, blend.blueComponent].map {
            Int(($0 * 255).rounded())
          })
      }
    }
  }
}
