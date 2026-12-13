import AppKit
import SwiftUI

for scheme in [ColorScheme.light, .dark] {
  var env = EnvironmentValues()
  env.colorScheme = scheme
  let colors: [(String, Color)] = [
    ("red", .red), ("orange", .orange), ("yellow", .yellow), ("green", .green),
    ("mint", .mint), ("teal", .teal), ("cyan", .cyan), ("blue", .blue),
    ("indigo", .indigo), ("purple", .purple), ("pink", .pink), ("brown", .brown),
    ("gray", .gray), ("primary", .primary), ("secondary", .secondary),
    ("accentColor", .accentColor), ("separator", Color(nsColor: .separatorColor)),
  ]
  for (name, color) in colors {
    let c = color.resolve(in: env)
    let rgba = [c.red, c.green, c.blue, c.opacity].map { Int((min(1, max(0, $0)) * 255).rounded()) }
    print(scheme, name, rgba.map { String(format: "%02X", $0) }.joined())
  }
}
