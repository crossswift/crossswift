import AppKit
import SwiftUI

// Ask SwiftUI for the ideal single-line height, independent of host font leading.
_ = NSApplication.shared
for size in 8...40 {
  let text = Text(verbatim: "Hgj").font(.system(size: CGFloat(size)))
  let host = NSHostingView(rootView: text)
  print(size, host.fittingSize.height)
}

// Explicit breaks exercise the same font leading without depending on the
// wrapping width or on one particular UI string.
for size in 8...40 {
  let font = Font.system(size: CGFloat(size))
  let single = NSHostingView(rootView: Text(verbatim: "Hgj").font(font)).fittingSize.height
  for lines in [2, 3, 5] {
    let sample = Array(repeating: "Hgj", count: lines).joined(separator: "\n")
    let height = NSHostingView(rootView: Text(verbatim: sample).font(font)).fittingSize.height
    print(size, lines, height, height - single * CGFloat(lines))
  }
}
