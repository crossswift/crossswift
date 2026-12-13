import AppKit
import SwiftUI

// Independent runs for estimating how much a change of system typeface
// affects short labels. Each row is a string's total ideal width in points.
_ = NSApplication.shared
let groups = [
  "aegoscdpxbquvhnkyz", "filijlrttfir", "wmwmwmwm", "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
  "0123456789", ".,:-_!?/()", "A A A A A A A A", "AAAAAAAA",
]
let weights: [(Int, Font.Weight)] =
  CommandLine.arguments.contains("--medium")
  ? [(500, .medium)]
  : [(400, .regular), (600, .semibold), (700, .bold)]
for (value, weight) in weights {
  for points in [11, 12, 13, 14, 15, 16, 20] {
    for text in groups {
      let view = Text(verbatim: text).font(.system(size: CGFloat(points), weight: weight))
      print(value, points, NSHostingView(rootView: view).fittingSize.width, text)
    }
  }
}
