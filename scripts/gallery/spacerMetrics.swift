import AppKit
import SwiftUI

// A zero proposal exposes the minimum length independently of flexible space.
_ = NSApplication.shared
let block = Color.blue.frame(width: 20, height: 20)
for gap in [0, 5, 14] {
  for length in [nil, CGFloat(0), CGFloat(3), CGFloat(16)] {
    let horizontal = NSHostingController(
      rootView: HStack(spacing: CGFloat(gap)) {
        block
        Spacer(minLength: length)
        block
      })
    let vertical = NSHostingController(
      rootView: VStack(spacing: CGFloat(gap)) {
        block
        Spacer(minLength: length)
        block
      })
    for proposed in [0, 40, 45, 50, 60, 80, 120] {
      let size = CGSize(width: CGFloat(proposed), height: CGFloat(proposed))
      print(
        gap, length.map { String(Int($0)) } ?? "default", proposed,
        horizontal.sizeThatFits(in: size).width, vertical.sizeThatFits(in: size).height)
    }
  }
}
