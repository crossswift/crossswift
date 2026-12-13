import AppKit
import SwiftUI

// Measure stock picker rows independently of Gallery text, both at the
// ideal size and with a wider proposal.
_ = NSApplication.shared
for size in [ControlSize.mini, .small, .regular, .large, .extraLarge] {
  for items in [
    ["A", "B"], ["A", "September"], ["A", "September", "C"], ["One", "Two", "Three", "Four"],
  ] {
    let picker = Picker("Label", selection: .constant(0)) {
      ForEach(items.indices, id: \.self) { index in Text(items[index]).tag(index) }
    }.controlSize(size)
    let segmented = picker.pickerStyle(.segmented)
    let radio = picker.pickerStyle(.radioGroup)
    let host = NSHostingController(rootView: segmented)
    let ideal = host.sizeThatFits(in: CGSize(width: 420, height: 200))
    let w = NSHostingView(rootView: segmented.labelsHidden()).fittingSize
    let text = NSHostingView(rootView: Text(items.max(by: { $0.count < $1.count })!)).fittingSize
    let group = NSHostingView(rootView: radio.labelsHidden()).fittingSize
    let labelled = NSHostingView(rootView: radio).fittingSize
    print(size, items.count, text, w, ideal, group, labelled)
  }
}
