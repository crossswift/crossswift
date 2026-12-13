import AppKit
import SwiftUI

// Unrelated captions and prose to check accumulated tracking error.
// Calibrate on samples 0 and 4. Validate on odd indices.
_ = NSApplication.shared
let samples = [
  "At sunrise the last of the overnight trains drew into the quiet railway station.",
  "The autumn sky above the mountains slowly changed from a warm orange to blue.",
  "While the library is closed, books can be returned to the box by the front door.",
  "A slim strip of light through the curtains was the first sign of the new day.",
  "To use this setting, connect the printer and choose the paper size from the list.",
  "You can view your changes in the preview, then print the file or save a copy.",
  "Please remember to bring your own water bottle and a hat for the afternoon walk.",
  "The old trail winds down the hillside to a small stone bridge across the river.",
  "Photos, maps, and handwritten notes from the family archives are available online.",
  "This room includes a reading lamp, a desk, an armchair, and a small coffee table.",
  "The first part of the exhibition explores city life through postcards and posters.",
  "Use the search box above to find a message by subject, sender, or attachment name.",
  "Viewing Options, Shared Albums, Export Settings, and Keyboard Shortcuts.",
  "Window size, preferred language, display brightness, and automatic updates.",
  "Published in January 2024, revised in March 2025, and approved by the committee.",
  "The ferry runs every 30 minutes on weekdays, and every 45 minutes on Sundays.",
]
for points in 11...16 {
  for text in samples {
    let view = Text(verbatim: text).font(.system(size: CGFloat(points)))
    print(400, points, NSHostingView(rootView: view).fittingSize.width, text)
  }
}
