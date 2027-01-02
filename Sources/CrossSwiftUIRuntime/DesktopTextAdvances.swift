extension TextMeasureRequest {
  /// Estimate the ideal width of Latin text before rounding the
  /// host's individual advances to pixels. Keep the host's kerning and
  /// shaping, correcting only average differences across character groups.
  package struct DesktopTextAdvances {
    // Standalone printable ASCII advances in thousandths of an em, measured
    // with NSFont.systemFont on macOS 27 at 11 and 16 pt. Interpolate only
    // inside that range. A hard break separates lines, never glyph advances.
    private static let smallAdvances: [Double] = [
      287, 317, 483, 636, 636, 931, 717, 303, 388, 388, 478, 636,
      303, 478, 303, 311, 636, 470, 609, 633, 649, 624, 643, 575,
      645, 643, 303, 303, 636, 636, 636, 519, 924, 680, 663, 722,
      732, 602, 578, 752, 748, 273, 544, 665, 574, 880, 748, 777,
      641, 777, 659, 643, 640, 743, 680, 974, 685, 661, 667, 334,
      311, 334, 636, 589, 506, 558, 620, 565, 620, 577, 368, 615,
      594, 253, 252, 549, 259, 876, 589, 597, 616, 615, 387, 529,
      369, 589, 548, 780, 530, 549, 545, 388, 265, 388, 636,
    ]
    private static let largeAdvances: [Double] = [
      262, 292, 458, 610, 610, 906, 692, 277, 362, 362, 452, 610,
      277, 452, 277, 285, 610, 444, 584, 607, 624, 599, 617, 550,
      619, 617, 277, 277, 610, 610, 610, 493, 898, 654, 638, 696,
      707, 576, 553, 727, 723, 248, 519, 639, 548, 854, 723, 752,
      616, 752, 634, 618, 614, 718, 654, 948, 659, 636, 642, 333,
      285, 333, 610, 564, 480, 532, 595, 540, 595, 552, 342, 590,
      569, 228, 227, 523, 233, 851, 564, 571, 591, 590, 361, 504,
      344, 564, 522, 755, 505, 523, 520, 362, 239, 362, 610,
    ]

    package static func widestLine(_ text: String, face: Font) -> (width: Double, count: Int)? {
      guard text.utf8.count <= 256, text.utf8.contains(10),
        !face.isItalic, face.weight == .regular, (11...16).contains(face.size),
        text.utf8.allSatisfy({ $0 == 10 || $0 == 13 || (32...126).contains($0) })
      else { return nil }
      let mono = face.family == Font.system(size: face.size, design: .monospaced).family
      guard mono || face.family == Font.body.family else { return nil }
      let size = Double(face.size)
      let t = (size - 11) / 5
      var widest = (width: 0.0, count: 0)
      for line in text.utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
        let width = mono ? size * 0.6181640625 * Double(line.count) : line.reduce(0.0) { sum, byte in
          let i = Int(byte) - 32
          let units = smallAdvances[i] + (largeAdvances[i] - smallAdvances[i]) * t
          return sum + size * units / 1000
        }
        if width > widest.width { widest = (width, line.count) }
      }
      return widest.count > 1 ? widest : nil
    }

    /// SwiftUI uses a near-em advance for Han in compact system labels.
    /// Estimate only simple Han/ASCII lines. Combining and contextual text
    /// must stay with the host shaper. CRLF is one Swift Character.
    package static func mixedParagraphAdvance(
      _ text: String, face: Font
    ) -> (width: Double, count: Int)? {
      guard face.family == Font.body.family, !face.isItalic, face.weight == .regular,
        (11...16).contains(face.size), text.utf8.count <= 256, text.contains(where: \.isNewline)
      else { return nil }
      let size = Double(face.size)
      let t = (size - 11) / 5
      var widest = (width: 0.0, count: 0)
      var mixed = false
      for line in text.split(whereSeparator: \.isNewline) {
        var width = 0.0
        var latin = false, han = false
        for scalar in line.unicodeScalars {
          switch scalar.value {
          case 32...126:
            let i = Int(scalar.value) - 32
            width += size * (smallAdvances[i] + (largeAdvances[i] - smallAdvances[i]) * t) / 1000
            latin = latin || scalar.properties.isAlphabetic
          case 0x3400...0x4DBF, 0x4E00...0x9FFF:
            han = true
            width += size * 0.992
          default: return nil
          }
        }
        if width > widest.width {
          widest = (width, line.count)
          mixed = latin && han
        }
      }
      return mixed ? widest : nil
    }

    /// Ideal standalone advance width for one hard-break line in a regular
    /// desktop system font (11...16 pt) containing printable ASCII and/or Han
    /// ideographs (optionally ending with a truncation ellipsis). Returns the
    /// non-ellipsis core, its ideal advance, inter-glyph gap count, and whether
    /// the core is pure ASCII. Rejects other scripts, combining marks, and
    /// single-character lines so host shaping remains untouched.
    package static func lineAdvance(
      _ line: Substring, face: Font
    ) -> (width: Double, gaps: Int, core: Substring, asciiOnly: Bool)? {
      guard face.family == Font.body.family, !face.isItalic, face.weight == .regular,
        (11...16).contains(face.size), !line.isEmpty
      else { return nil }
      let core = line.last == "\u{2026}" ? line.dropLast() : line
      let size = Double(face.size)
      let t = (size - 11) / 5
      var width = 0.0
      var count = 0
      var hasLatin = false
      var hasHan = false
      for scalar in core.unicodeScalars {
        switch scalar.value {
        case 32...126:
          let i = Int(scalar.value) - 32
          width += size * (smallAdvances[i] + (largeAdvances[i] - smallAdvances[i]) * t) / 1000
          hasLatin = hasLatin || scalar.properties.isAlphabetic
          count += 1
        case 0x3400...0x4DBF, 0x4E00...0x9FFF:
          hasHan = true
          width += size * 0.992
          count += 1
        default:
          return nil
        }
      }
      guard count > 1, !hasHan || hasLatin else { return nil }
      return (width: width, gaps: count - 1, core: core, asciiOnly: !hasHan)
    }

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

    /// A separator and its surrounding spaces participate in a single shaped
    /// line. Exclude fallback scripts, combining sequences and paragraphs.
    package static func supportsSeparatedLabel(_ text: String, face: Font) -> Bool {
      guard text.utf8.count <= 3 * desktopSample.utf8.count,
        text.utf8.contains(where: { $0 > 127 }), desktopSampleTotal(face) != nil
      else { return false }
      let scalars = text.unicodeScalars
      return (2...desktopSample.utf8.count).contains(scalars.count)
        && scalars.contains(where: { $0.isASCII && $0.properties.isAlphabetic })
        && scalars.allSatisfy { (32...126).contains($0.value) || $0 == "·" || $0 == "•" }
    }

    /// Standalone middle dot and bullet advances from NSFont.systemFont on
    /// macOS 27, in em. Only the separator is replaced in the host estimate.
    /// Keep the host kerning of the surrounding words.
    package func separatedLabelWidth(
      _ text: String, face: Font, advance: Double, measure: (String) -> Double?
    ) -> Double? {
      guard !paragraph, Self.supportsSeparatedLabel(text, face: face),
        advance.isFinite, advance > 0 else { return nil }
      var width = advance + 0.5
      var dots = 0, bullets = 0
      for scalar in text.unicodeScalars {
        switch scalar {
        case "·": dots += 1
        case "•": bullets += 1
        default: width += deltas[Int(scalar.value)] + bias
        }
      }
      for (glyph, count, em) in [("·", dots, 0.48), ("•", bullets, 0.46)] where count > 0 {
        guard let host = measure(glyph), host.isFinite, host > 0 else { return nil }
        width += Double(count) * (Double(face.size) * em - host)
      }
      return width > 0 ? width : nil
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
