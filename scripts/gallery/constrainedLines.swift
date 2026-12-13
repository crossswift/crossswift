import AppKit
import SwiftUI

// Compare a tight finite width against the same line's ideal size. A cold
// measurement can differ from the allocation a stack proposes on placement.
_ = NSApplication.shared
for (weight, style) in [(400, Font.Weight.regular), (600, .semibold), (700, .bold)] {
  for points in [11, 12, 13, 14, 15, 16, 20] {
    let font = Font.system(size: CGFloat(points), weight: style)
    let text = Text("Morning rain in spring").font(font)
    let host = NSHostingController(rootView: text)
    let ideal = NSHostingView(rootView: text.fixedSize()).fittingSize
    for extra in [-2, -1, 0, 1, 2] {
      let size = host.sizeThatFits(in: CGSize(width: ideal.width + CGFloat(extra), height: 200))
      print(weight, points, extra, ideal.width, ideal.height, size.width, size.height)
    }
  }
}
