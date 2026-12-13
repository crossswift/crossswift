import AppKit
import SwiftUI

// Measure actual first and last baselines independently of intrinsic height.
// A narrow proposal forces wrapping without any explicit paragraph breaks.
struct LineProbe: Layout {
  let width: CGFloat
  let record: (CGFloat, CGFloat, CGFloat) -> Void

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let dimensions = subviews[0].dimensions(in: .init(width: width, height: nil))
    record(
      dimensions.height, dimensions[VerticalAlignment.firstTextBaseline],
      dimensions[VerticalAlignment.lastTextBaseline])
    return CGSize(width: dimensions.width, height: dimensions.height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews[0].place(at: bounds.origin, proposal: .init(width: width, height: nil))
  }
}

_ = NSApplication.shared
for point in [11, 12, 13, 14, 15, 16, 20] {
  for words in 1...3 {
    for extra: CGFloat in [0, 2, 5] {
      var samples = Set<[CGFloat]>()
      let probe = LineProbe(width: CGFloat(point) * 5) { height, first, last in
        samples.insert([height, first, last])
      }
      let sample = probe {
        Text(verbatim: Array(repeating: "Morning", count: words).joined(separator: " "))
          .font(.system(size: CGFloat(point)))
          .lineSpacing(extra)
      }
      _ = NSHostingView(rootView: sample).fittingSize
      guard samples.count == 1, let metrics = samples.first else { exit(1) }
      print(point, words, extra, metrics[0], metrics[1], metrics[2])
    }
  }
}
