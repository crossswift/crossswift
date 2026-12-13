import AppKit
import SwiftUI

_ = NSApplication.shared
func sample(_ name: String, _ view: some View) {
  let host = NSHostingController(rootView: view)
  for width in [20, 60, 100, 200, 420, 600] {
    let measured = host.sizeThatFits(in: CGSize(width: CGFloat(width), height: 200))
    print(name, width, measured.width, measured.height)
  }
}
let label = Text("Hi")
sample("width", label.frame(maxWidth: 140))
sample("height", label.frame(maxHeight: 100))
sample("fixed", label.frame(maxWidth: 140).fixedSize())
sample("two-axis", label.frame(minWidth: 70, maxWidth: 140, maxHeight: 100))
sample(
  "picker",
  Picker("Selection", selection: .constant(1)) {
    Text("A").tag(0)
    Text("September").tag(1)
  }.pickerStyle(.segmented).frame(maxWidth: 420))
