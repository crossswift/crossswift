import AppKit
import SwiftUI

// Compare a single SwiftUI title and the same title in equal-sized segments.
// Use a wide proposal so compression never determines the result.
_ = NSApplication.shared
let titles = [
  "A", "B", "Go", "July", "Apple", "Today", "September", "Number", "Volume", "Albums",
  "Tomorrow", "Calendar", "Favorites", "Account", "Previous", "Overview", "Documents",
  "Three", "Settings", "Details", "History", "Window", "Schedule", "Wi-Fi",
]
for (size, points) in [
  (ControlSize.mini, 9), (.small, 11), (.regular, 13), (.large, 13), (.extraLarge, 13),
] {
  let proposal = CGSize(width: 1200, height: 150)
  for title in titles {
    let label = Text(verbatim: title).font(.system(size: CGFloat(points)))
    let text = NSHostingController(rootView: label).sizeThatFits(in: proposal)
    let widths = [2, 3, 4, 5].map { count in
      let picker = Picker("Title", selection: .constant(0)) {
        ForEach(0..<count, id: \.self) { index in Text(verbatim: title).tag(index) }
      }.controlSize(size).pickerStyle(.segmented).labelsHidden()
      return NSHostingController(rootView: picker).sizeThatFits(in: proposal).width
    }
    print(size, title, text.width, widths[0], widths[1], widths[2], widths[3])
  }
}
