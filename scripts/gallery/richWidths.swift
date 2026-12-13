import AppKit
import SwiftUI

// Interior spaces remain part of the line when adjacent runs have different styles.
_ = NSApplication.shared
for size in [11, 12, 13, 14, 15, 16, 20] {
  for space in ["", " ", "  "] {
    let first = Text(verbatim: "Morning" + space) + Text("Bold").bold()
    let second = Text(verbatim: " +" + space) + Text("Italic").italic()
    let last = Text(verbatim: " +" + space) + Text("Sunlight").foregroundColor(.blue)
    let line = (first + second + last).font(.system(size: CGFloat(size)))
    let ideal = NSHostingView(rootView: line.fixedSize()).fittingSize
    print(size, space.count, ideal.width, ideal.height)
  }
}
