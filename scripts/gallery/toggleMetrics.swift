import AppKit
import SwiftUI

// Read subpixel layout dimensions before NSHostingView rounds its fitting size.
struct ToggleProbe: Layout {
  let record: (CGFloat, CGFloat, CGFloat) -> Void

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let d = subviews[0].dimensions(in: .unspecified)
    record(d.width, d.height, d[VerticalAlignment.firstTextBaseline])
    return CGSize(width: d.width, height: d.height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews[0].place(at: bounds.origin, proposal: .unspecified)
  }
}

_ = NSApplication.shared
func measure(_ view: some View, _ size: ControlSize) -> [CGFloat] {
  var samples = Set<[CGFloat]>()
  let probe = ToggleProbe { w, h, baseline in samples.insert([w, h, baseline]) }
  let sample = probe { view }.controlSize(size).environment(\.displayScale, 2)
  _ = NSHostingView(rootView: sample).fittingSize
  guard samples.count == 1, let metrics = samples.first else { exit(1) }
  return metrics
}

for size in [ControlSize.mini, .small, .regular, .large, .extraLarge] {
  for title in ["Search", "W", "Winter rain"] {
    for on in [false, true] {
      let text = Text(verbatim: title)
      let toggle = Toggle(isOn: .constant(on)) { text }
      let box = toggle.toggleStyle(.checkbox)
      let pill = toggle.toggleStyle(.switch)
      print(
        size, title, on, measure(text, size), measure(box, size), measure(box.labelsHidden(), size),
        measure(pill, size), measure(pill.labelsHidden(), size))
    }
  }
}
