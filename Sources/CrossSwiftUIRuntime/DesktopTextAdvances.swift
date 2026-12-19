#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
extension TextMeasureRequest {
  /// Estimate the ideal width of Latin text before rounding the
  /// host's individual advances to pixels. Keep the host's kerning and
  /// shaping, correcting only average differences across character groups.
  package struct DesktopTextAdvances {
    private static let samples = [
      "aegoscdpxbquvhnkyz", "filijlrttfir", "wmwmwmwm", "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
      "0123456789", ".,:-_!?/()", "A A A A A A A A", "AAAAAAAA",
    ]
    private var deltas = [Double](repeating: 0, count: 128)
    private var bias = 0.0
    private let paragraph: Bool

    package static func supports(_ text: String, face: Font, paragraph: Bool = false) -> Bool {
      // Bound the cost of an extra large-size measurement for a single line.
      let count = text.utf8.count
      guard count >= 2, count <= 256, text.utf8.allSatisfy({ (32...126).contains($0) }) else {
        return false
      }
      if paragraph {
        return isDesktopParagraph(text, font: face) && paragraphSampleTotal(face) != nil
      }
      return count <= desktopSample.utf8.count && desktopSampleTotal(face) != nil
    }

    // Aggregate fitting sizes from scripts/gallery/advanceGroups.swift.
    // Interpolate within the text sizes and use a separate display sample.
    package init?(face: Font, paragraph: Bool = false, advance: (String) -> Double?) {
      guard let total = paragraph ? paragraphSampleTotal(face) : desktopSampleTotal(face)
      else { return nil }
      self.paragraph = paragraph
      let small: [Double]
      let large: [Double]
      let display: [Double]
      switch face.weight {
      case .regular:
        small = [115, 42, 73, 195, 68, 43, 82, 60]
        large = [159, 56, 102, 273, 94, 59, 114, 84]
        display = [193, 66, 125, 334, 116, 70, 137, 103]
      case .medium:
        small = [118, 44, 75, 199, 70, 45, 84, 62]
        large = [163, 59, 105, 279, 97, 61, 115, 87]
        display = [198, 70, 129, 341, 119, 73, 139, 107]
      case .semibold:
        small = [120, 46, 76, 202, 71, 46, 85, 64]
        large = [167, 62, 108, 282, 99, 63, 117, 89]
        display = [202, 73, 132, 346, 121, 75, 141, 109]
      case .bold:
        small = [123, 48, 79, 205, 73, 48, 86, 65]
        large = [171, 65, 111, 288, 102, 66, 118, 92]
        display = [208, 77, 136, 352, 125, 78, 144, 113]
      default: return nil
      }
      var space = 0.0
      for (i, sample) in Self.samples.enumerated() {
        guard let width = advance(sample), width.isFinite, width > 0 else { return nil }
        let amount = (Double(face.size) - 11) / 5
        let target = face.size == 20 ? display[i] : small[i] + amount * (large[i] - small[i])
        let delta = target - 0.5 - width
        if i < 6 {
          for byte in sample.utf8 { deltas[Int(byte)] = delta / Double(sample.utf8.count) }
        } else {
          // Subtract the same run without spaces, avoiding whitespace trimming.
          space += i == 6 ? delta : -delta
        }
      }
      deltas[32] = space / 7

      // Balance the isolated groups against words containing mixed case
      // and whitespace. Use the same calibration set as the font fit.
      var remainder = total
      var count = 0
      for sample in paragraph ? paragraphSamples : desktopWidthSamples {
        guard let width = advance(sample), width.isFinite, width > 0 else { return nil }
        remainder -= width + adjustment(sample)
        count += sample.utf8.count
      }
      bias = remainder / Double(count)
    }

    private func adjustment(_ text: String) -> Double {
      text.utf8.reduce(0.5) { $0 + deltas[Int($1)] + bias }
    }

    package func idealWidth(_ text: String, face: Font, advance: Double) -> Double? {
      guard Self.supports(text, face: face, paragraph: paragraph), advance.isFinite, advance > 0
      else { return nil }
      let ideal = (advance + adjustment(text)).rounded()
      return ideal > 0 ? ideal : nil
    }

    /// Change the letter spacing only when the existing clipping allowance
    /// cannot absorb the discrepancy. Always leave at least one point for ink.
    package func spacing(
      _ text: String, face: Font, advance: Double, measured: Double
    ) -> (tracking: Double, trim: Double)? {
      guard measured.isFinite, measured > 3,
        let ideal = idealWidth(text, face: face, advance: advance)
      else { return nil }
      let trim = paragraph ? 0 : min(2, max(0, measured - ideal))
      let delta = ideal + trim - measured
      guard delta != 0 else { return (0, trim) }
      let limit = 0.04 * Double(face.size)
      // Aim inside the interval that rounds up to the requested pixel width.
      let tracking = (delta - 0.25) / Double(text.utf8.count - 1)
      return (min(limit, max(-limit, tracking)), trim)
    }
  }
}
