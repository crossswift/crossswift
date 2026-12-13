import AppKit
import SwiftUI

// SwiftUI reports this distance from the top of the typographic line box.
// Keep it separate from both the AX rectangle and the glyph ink bounds.
struct BaselineProbe: Layout {
  let record: (CGFloat) -> Void

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let dimensions = subviews[0].dimensions(in: .unspecified)
    record(dimensions[VerticalAlignment.firstTextBaseline])
    return CGSize(width: dimensions.width, height: dimensions.height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews[0].place(at: bounds.origin, proposal: .unspecified)
  }
}

_ = NSApplication.shared
let punctuation = CommandLine.arguments.contains("--punctuation")
let medium = CommandLine.arguments.contains("--medium")
let weighted = medium || punctuation || CommandLine.arguments.contains("--weights")
let sampleText =
  punctuation ? "Hgj · Café — ‘Tea’ … 20–25°" : (weighted ? "Hgj Winter rain" : "Hgj")
let weights: [(Int, Font.Weight)] =
  medium
  ? [(500, .medium)]
  : (weighted ? [(400, .regular), (600, .semibold), (700, .bold)] : [(400, .regular)])
let scripts = CommandLine.arguments.contains("--scripts")
let samples =
  scripts
  ? [
    "Hgj", "山川", "Hgj 山川", "Hgj かきくけこ", "Hgj 안녕하세요", "Hgj 🚀", "Hgj 🌱✨",
    "Hgj 山川 · 春の朝 · 아침 🚀✨", "Hgj مرحبا", "Hgj नमस्ते", "Hgj A\u{0301}",
  ] : [sampleText]
for (index, text) in samples.enumerated() {
  if scripts { print("#", index, text) }
  for (value, weight) in weights {
    for size in 8...40 {
      var offsets = Set<CGFloat>()
      let probe = BaselineProbe(record: { baseline in
        offsets.insert(baseline)
      })
      let sample = probe {
        Text(verbatim: text)
          .font(.system(size: CGFloat(size), weight: weight))
      }
      let height = NSHostingView(rootView: sample).fittingSize.height
      guard offsets.count == 1, let offset = offsets.first else { exit(1) }
      if weighted { print(value, terminator: " ") }
      print(size, height, offset)
    }
  }
}
