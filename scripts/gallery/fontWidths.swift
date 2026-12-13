import AppKit
import SwiftUI

// Use the first four phrases for calibration, the remaining phrases for validation.
// The output is plain text, point sizes and aggregate widths, never font data.
_ = NSApplication.shared
let samples = [
  "The Quick Brown Fox Jumps Over the Lazy Dog",
  "Winter rain", "Orbit", "Quarterly report", "June 2026", "Keyboard",
  "Amber", "Light rail", "2001-01-01", "A narrow street in an old city.",
  "Email address", "OK", "Microphone", "Confidential", "View results",
  "Sphinx of black quartz, judge my vow.", "Width 800 px", "7:45 AM",
]
let weights: [(Int, Font.Weight)] =
  CommandLine.arguments.contains("--medium")
  ? [(500, .medium)]
  : [(400, .regular), (600, .semibold), (700, .bold)]
for (value, weight) in weights {
  for points in [11, 12, 13, 14, 15, 16, 20] {
    for text in samples {
      let view = Text(verbatim: text).font(.system(size: CGFloat(points), weight: weight))
      print(value, points, NSHostingView(rootView: view).fittingSize.width, text)
    }
  }
}
