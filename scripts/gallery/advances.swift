import AppKit
import SwiftUI

// A calibration phrase independent of Gallery content. Store only aggregate
// widths, never glyph data. Re-run when the desktop reference changes.
_ = NSApplication.shared
let sample = String(
  repeating: "The Quick Brown Fox Jumps Over the Lazy Dog",
  count: CommandLine.arguments.contains("--repeat") ? 8 : 1)
for weight in [Font.Weight.regular, .semibold, .bold] {
  var widths = [CGFloat]()
  for points in 11...16 {
    let text = Text(verbatim: sample).font(.system(size: CGFloat(points), weight: weight))
    widths.append(NSHostingView(rootView: text).fittingSize.width)
  }
  print(widths)
}
