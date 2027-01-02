// Run on the reference Mac with swift scripts/gallery/measureTextAdvances.swift.
// Compare the output with DesktopTextAdvances.widestLine before updating the
// calibration. Measure each scalar separately to exclude pair kerning.
import AppKit

func width(_ text: String, in font: NSFont) -> CGFloat {
  (text as NSString).size(withAttributes: [.font: font]).width
}

print(ProcessInfo.processInfo.operatingSystemVersionString)
for (name, points) in [("small", CGFloat(11)), ("large", CGFloat(16))] {
  let font = NSFont.systemFont(ofSize: points)
  let units = (32...126).map { code in
    let glyph = String(Unicode.Scalar(code)!)
    return String(Int((1000 * width(glyph, in: font) / points).rounded()))
  }
  print("private static let \(name)Advances: [Double] = [")
  for i in stride(from: 0, to: units.count, by: 12) {
    print("  " + units[i...].prefix(12).joined(separator: ", ") + ",")
  }
  print("]")
}
for size in 11...16 {
  let font = NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
  let digits = "0123456789"
  let advance = width(digits, in: font) / CGFloat(digits.count) / font.pointSize
  let system = NSFont.systemFont(ofSize: CGFloat(size))
  print("Han", size, "pt", width("中文", in: system) / 2 / system.pointSize, "em")
  print("Monospaced", size, "pt", advance, "em")
}
