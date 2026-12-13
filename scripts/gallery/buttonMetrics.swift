import AppKit
import SwiftUI

// Obtain style insets by comparing different labels with their unstyled
// equivalents. Use independent text so the result applies outside the gallery.
_ = NSApplication.shared
func ideal(_ view: some View) -> CGSize {
  NSHostingView(rootView: view.fixedSize()).fittingSize
}
for size in [ControlSize.mini, .small, .regular, .large, .extraLarge] {
  for title in ["Search", "W", "The Quick Brown Fox Jumps Over the Lazy Dog"] {
    let label = Text(verbatim: title)
    let button = Button(action: {}, label: { label })
    let bordered = ideal(button.buttonStyle(.bordered).controlSize(size))
    let prominent = ideal(button.buttonStyle(.borderedProminent).controlSize(size))
    let plain = ideal(button.buttonStyle(.plain).controlSize(size))
    print(size, title, bordered, prominent, plain)
  }
}
