
/// Layout-relevant attributes of a styled text run.
///
/// Paint-only properties (`foreground`, `background`, `underline`, `strikethrough`,
/// `linkIndex`) are intentionally excluded so visual-only updates never invalidate
/// text measurement caches.
public struct TextMeasureRun: Hashable, Sendable {
  public var text: String
  public var font: Font?
  public var tracking: Double

  public init(text: String, font: Font? = nil, tracking: Double = 0) {
    self.text = text
    self.font = font
    self.tracking = tracking
  }

  public init(_ run: NativeTextRun) {
    self.text = run.text
    self.font = run.font
    self.tracking = run.tracking
  }
}

/// Structured input contract for measuring laid-out text in logical points.
///
/// Paint-only properties (foreground/background color, border, shadow, opacity)
/// are strictly excluded from this key so recoloring or highlighting triggers
/// zero text re-measurements.
public struct TextMeasureRequest: Hashable, Sendable {
  public var text: String
  public var runs: [TextMeasureRun]
  public var font: Font?
  /// Maximum wrapping width in logical points. `nil` means unconstrained single-line
  /// (explicit newlines still split paragraphs).
  public var maxWidth: Double?
  public var lineLimit: Int?
  public var lineSpacing: Double
  public var tracking: Double
  public var truncationMode: Text.TruncationMode

  public init(
    text: String,
    runs: [TextMeasureRun] = [],
    font: Font? = nil,
    maxWidth: Double? = nil,
    lineLimit: Int? = nil,
    lineSpacing: Double = 0,
    tracking: Double = 0,
    truncationMode: Text.TruncationMode = .tail
  ) {
    self.text = text
    self.runs = runs
    self.font = font
    self.maxWidth = maxWidth.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
    self.lineLimit = lineLimit
    self.lineSpacing = lineSpacing
    self.tracking = tracking
    self.truncationMode = truncationMode
  }

  // Aggregate SwiftUI advances from scripts/gallery/advances.swift. A
  // calibration string keeps the adjustment independent of app content and
  // lets the host measure its current system font rather than assume a family.
  package static let desktopSample = "The Quick Brown Fox Jumps Over the Lazy Dog"

  package static let extendedSample = String(repeating: desktopSample, count: 8)

  package static func isDesktopParagraph(_ text: String, font: Font) -> Bool {
    font.weight == .regular && (11...16).contains(font.size)
      && text.utf8.count > desktopSample.utf8.count && text.utf8.contains(0x20)
  }

  package static func desktopReferenceWidth(_ face: Font, paragraph: Bool = false) -> Double? {
    guard face.family == Font.body.family, !face.isItalic,
      let size = Int(exactly: face.size), (11...16).contains(size)
    else { return nil }
    let widths: [Double]
    switch face.weight {
    case .regular:
      // Measure several repetitions for prose so the host's one-time
      // rounding cushion is not multiplied across the entire line.
      widths = paragraph
        ? [1993, 2150, 2303, 2456, 2606, 2758]
        : [250, 269, 288, 307, 326, 345]
    case .semibold: widths = [258, 278, 298, 318, 337, 357]
    case .bold: widths = [262, 283, 304, 324, 344, 364]
    default: return nil
    }
    return widths[size - 11]
  }

  // Aggregate ideal widths from scripts/gallery/fontWidths.swift. Several
  // short labels balance the uppercase and whitespace in the longer phrase.
  package static let desktopWidthSamples = [desktopSample, "Winter rain", "Orbit", "Quarterly report"]

  // Longer lines accumulate rounding errors differently from isolated
  // labels. Use prose for regular body text beyond the calibration phrase.
  // Targets are the sums of samples 0 and 4 in paragraphWidths.swift.
  package static let paragraphSamples = [
    "At sunrise the last of the overnight trains drew into the quiet railway station.",
    "To use this setting, connect the printer and choose the paper size from the list.",
  ]

  static func paragraphSampleTotal(_ face: Font) -> Double? {
    guard face.family == Font.body.family, !face.isItalic, face.weight == .regular,
      let point = Int(exactly: face.size), (11...16).contains(point)
    else { return nil }
    return [813.0, 875, 936, 996, 1055, 1116][point - 11]
  }

  package static func fittedParagraphFont(_ face: Font, width: (Font) -> Double?) -> Font {
    guard let target = paragraphSampleTotal(face) else { return face }
    guard let initial = width(face), initial.isFinite, initial > 0 else { return face }
    var best = abs(initial - target)
    var result = face
    // Prefer the smallest change and stop at the first exact match.
    // Pango hinting can change advances at eighth-point boundaries.
    let steps = initial < target ? [1, 2] : [-1, -2, -3, -4, -5, -6, -7, -8]
    for step in steps where best > 0 {
      var candidate = face
      candidate.size += CGFloat(step) / 8
      guard let measured = width(candidate), measured.isFinite, measured > 0 else { continue }
      let error = abs(measured - target)
      if error < best {
        best = error
        result = candidate
      }
    }
    return result
  }

  package struct SystemFontFit {
    package let font: Font
    package let trim: Double

    // Never trim a capped proposal twice when a stack measures its
    // child again at the ideal width returned by the first pass.
    package func width(_ measured: Double, limit: Double?, labelTrim: Double? = nil) -> Double {
      let trim = labelTrim ?? self.trim
      guard measured > trim, limit.map({ measured < $0 }) ?? true else { return measured }
      return measured - trim
    }
  }

  static func desktopSampleTotal(_ face: Font) -> Double? {
    guard face.family == Font.body.family, !face.isItalic,
      let point = Int(exactly: face.size), let index = [11, 12, 13, 14, 15, 16, 20].firstIndex(of: point)
    else { return nil }
    let targets: [Double]
    switch face.weight {
    case .regular: targets = [420, 451, 484, 515, 546, 578, 697]
    case .medium: targets = [429, 462, 496, 527, 560, 592, 716]
    case .semibold: targets = [436, 470, 504, 538, 569, 603, 728]
    case .bold: targets = [445, 480, 516, 550, 583, 617, 747]
    default: return nil
    }
    return targets[index]
  }

  package static func fittedSystemFont(
    _ face: Font, removablePadding: Int = 0, width: (Font) -> Double?
  ) -> SystemFontFit {
    let unchanged = SystemFontFit(font: face, trim: 0)
    guard let target = desktopSampleTotal(face) else { return unchanged }
    guard var initial = width(face), initial.isFinite, initial > 0 else { return unchanged }
    var resolved = face
    // A family with just regular and bold can resolve medium as regular.
    // Verify the collision at both normal and large sizes before choosing
    // the next weight. Fit the replacement to the original medium target.
    if face.weight == .medium, width(face.weight(.regular)) == initial {
      var large = face
      large.size *= 8
      let heavier = face.weight(.semibold)
      if let advance = width(large), advance.isFinite, advance > 0,
        width(large.weight(.regular)) == advance,
        let candidate = width(heavier), candidate.isFinite, candidate > initial
      {
        resolved = heavier
        initial = candidate
      }
    }
    var result = SystemFontFit(font: resolved, trim: 0)
    guard initial > target else { return result }
    var best = initial - target
    let count = Double(desktopWidthSamples.count)
    // Pango advances change in discrete steps. Prefer the original size
    // on ties, and reserve at least one point of GTK's clipping allowance.
    for step in 0...8 {
      var candidate = resolved
      candidate.size -= CGFloat(step) / 8
      guard let measured = step == 0 ? initial : width(candidate), measured.isFinite, measured > 0
      else { continue }
      for trim in 0...min(2, max(0, removablePadding)) {
        let error = abs(measured - Double(trim) * count - target)
        if error < best {
          result = SystemFontFit(font: candidate, trim: Double(trim))
          best = error
        }
      }
      if best == 0 || initial - target <= count { break }
    }
    return result
  }

  package static func usesDesktopMetrics(_ text: String) -> Bool {
    // Only extend the basic Latin fast path to common precomposed Latin
    // letters and punctuation. Preserve fallback layout for mixed scripts,
    // combining sequences, emoji, and explicit paragraph breaks.
    guard !text.isEmpty else { return false }
    if text.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }) { return true }
    return text.unicodeScalars.allSatisfy { scalar in
      switch scalar.value {
      case 0x20...0x7E, 0xB0, 0xB7, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0xFF,
        0x2010...0x2015, 0x2018...0x201F, 0x2022, 0x2026:
        return true
      default:
        return false
      }
    }
  }

  // SwiftUI's single-line layout boxes exclude part of the leading reported
  // by DirectWrite and Pango. See scripts/gallery/typography.swift. Keep the
  // host's glyph advances, line breaking, rich and fallback-font metrics.
  private static let desktopLineHeights: [Double] = [
    10, 11, 13, 14, 15, 16, 17, 19, 19, 20, 21, 23, 24, 25, 26, 27, 28,
    29, 30, 32, 33, 34, 35, 37, 38, 39, 40, 41, 43, 44, 45, 46, 47,
  ]

  // First baseline from the top of a SwiftUI Text line. The second optical
  // size range starts at 16 pt (scripts/gallery/baselines.swift).
  package static func desktopBaseline(font: Font?, height: Double, last: Bool) -> Double? {
    let face = font ?? .body
    guard face.family == Font.body.family, !face.isItalic,
      let points = Int(exactly: face.size), (8...40).contains(points)
    else { return nil }
    let ascent = Double(points < 16 ? points : points - 1)
    let descent = desktopLineHeights[points - 8] - ascent
    return last ? max(0, height - descent) : min(height, ascent)
  }

  private var systemLineHeight: Double? {
    let face = font ?? .body
    guard face.family == Font.body.family, !face.isItalic,
      let index = Int(exactly: face.size - 8), Self.desktopLineHeights.indices.contains(index)
    else { return nil }
    return Self.desktopLineHeights[index]
  }

  // baselines.swift --scripts: a fallback font changes ink and advances,
  // but not the system line box. Require a matching native single-line
  // measurement of the actual string. A Latin sample cannot prove this.
  package var fallbackLineHeight: Double? {
    guard !text.isEmpty, runs.isEmpty, tracking == 0, lineSpacing == 0,
      !Self.usesDesktopMetrics(text),
      !text.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127
        || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029 })
    else { return nil }
    return systemLineHeight
  }

  package func fallbackLineBox(for measured: Size, single: Size) -> Size? {
    guard let height = fallbackLineHeight, single.width > 0, single.height > 0,
      single.width.isFinite, single.height.isFinite, measured.height == single.height,
      lineLimit == 1 || maxWidth.map({ single.width <= $0 }) ?? true
    else { return nil }
    return Size(width: measured.width, height: height)
  }

  package var desktopLineHeight: Double? {
    guard let height = systemLineHeight, Self.usesDesktopMetrics(text) else { return nil }
    let face = font ?? .body
    if !runs.isEmpty {
      // Style changes between same-size system runs preserve the line
      // box. Preserve native metrics for attachments and fallback fonts.
      guard tracking == 0, runs.allSatisfy({ run in
        let style = run.font ?? face
        return style.family == face.family && style.size == face.size && run.tracking == 0
          && Self.usesDesktopMetrics(run.text)
      }) else { return nil }
    }
    return height
  }

  /// Apply SwiftUI spacing between lines only. The host supplies line
  /// breaks from the same proposal with additional spacing disabled.
  package func spacedDesktopLineBox(for unspaced: Size) -> Size? {
    guard lineSpacing.isFinite, lineSpacing >= 0, let line = desktopLineHeight,
      unspaced.height.isFinite, unspaced.height >= line
    else { return nil }
    let count = unspaced.height / line
    guard count == count.rounded(), lineLimit.map({ count <= Double($0) }) ?? true else { return nil }
    return Size(width: unspaced.width, height: unspaced.height + (count - 1) * lineSpacing)
  }

  package func desktopLineBox(for measured: Size, nativeLineHeight: @autoclosure () -> Double? = nil) -> Size {
    guard let height = desktopLineHeight else { return measured }
    if maxWidth == nil || lineLimit == 1 {
      return Size(width: measured.width, height: height)
    }
    // The host decides wrapping. Only normalize integral line boxes, allowing
    // up to one point of accumulated pixel rounding in the native measurement.
    guard lineSpacing == 0, let unit = nativeLineHeight(), unit.isFinite, unit > 0,
      measured.height.isFinite
    else { return measured }
    let lines = (measured.height / unit).rounded()
    // A stack can propose the exact ideal width during placement. A
    // single line must retain its ideal height even on this tighter pass.
    guard lines >= 1, lineLimit.map({ lines <= Double($0) }) ?? true,
      abs(measured.height - lines * unit) <= 1
    else { return measured }
    return Size(width: measured.width, height: height * lines)
  }

  /// Builds a layout-only text measurement request from `NodeProps`, stripping all
  /// paint-only properties.
  public init(props: NodeProps, maxWidth: Double?) {
    let effectiveWidth: Double? = props.fixedWidth
      ? nil
      : maxWidth.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
    self.init(
      text: props.text,
      runs: props.textRuns.map(TextMeasureRun.init),
      font: props.font,
      maxWidth: effectiveWidth,
      lineLimit: props.lineLimit,
      lineSpacing: props.lineSpacing,
      tracking: props.tracking,
      truncationMode: props.truncationMode
    )
  }
}

/// Native interactive control categories measured via ``LeafMeasurer``.
public enum ControlMeasureKind: Hashable, Sendable {
  case button
  case textField
  case secureField
  case textEditor
  case toggle
  case checkbox
  case slider
  case picker
  case progressIndicator
  case stepper
  case custom(String)

  public init(semanticKind: String) {
    switch semanticKind {
    case "button": self = .button
    case "switch", "toggle": self = .toggle
    case "checkbox": self = .checkbox
    case "slider": self = .slider
    case "menu", "segmented", "picker": self = .picker
    case "progress", "progressIndicator": self = .progressIndicator
    case "stepper": self = .stepper
    default: self = .custom(semanticKind)
    }
  }
}

/// Structured input contract for measuring a native interactive control's
/// intrinsic size in logical points.
///
/// Paint-only properties (foreground/background color, border, shadow, opacity)
/// are strictly excluded from this key.
public struct ControlMeasureRequest: Hashable, Sendable {
  public var kind: ControlMeasureKind
  public var label: String
  public var placeholder: String
  public var font: Font?
  public var controlSize: ControlSize
  public var maxWidth: Double?
  public var isPlain: Bool

  public init(
    kind: ControlMeasureKind,
    label: String = "",
    placeholder: String = "",
    font: Font? = nil,
    controlSize: ControlSize = .regular,
    maxWidth: Double? = nil,
    isPlain: Bool = false
  ) {
    self.kind = kind
    self.label = label
    self.placeholder = placeholder
    self.font = font
    self.controlSize = controlSize
    self.maxWidth = maxWidth.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
    self.isPlain = isPlain
  }
}

/// Same-process leaf measurement contract between ``LayoutEngine`` (Layer 3) and
/// the active platform host (Layer 2).
public protocol LeafMeasurer: AnyObject {
  /// Measures laid-out text in logical points, respecting `maxWidth` wrapping,
  /// `lineLimit`, `lineSpacing`, `tracking`, and `truncationMode`.
  func measureText(_ request: TextMeasureRequest) -> Size

  /// Measures a native interactive control's natural logical size under the
  /// host's current platform theme and font scale.
  func measureControl(_ request: ControlMeasureRequest) -> Size

  /// Clears any internal measurement caches (called on theme, DPI, or font scale changes).
  func invalidateCaches()
}

/// Split an overflowing word using the deterministic measurer's exact metrics.
/// Find the break once, then walk graphemes once. Proportional host measurements
/// must still probe each candidate prefix through the host.
func wrapUniformWord(
  _ word: inout String, width: Double, characterWidth: Double, tracking: Double,
  into lines: inout [String]
) {
  var remaining = word.count
  guard remaining > 1 else { return }
  var low = 1
  var high = remaining - 1
  while low < high {
    let mid = (low + high + 1) / 2
    if Double(mid) * characterWidth + Double(mid - 1) * tracking <= width {
      low = mid
    } else {
      high = mid - 1
    }
  }
  var start = word.startIndex
  while remaining > low {
    let end = word.index(start, offsetBy: low)
    lines.append(String(word[start..<end]))
    remaining -= low
    start = end
  }
  word = String(word[start...])
}

/// Deterministic ``LeafMeasurer`` backed by ``TextMetrics`` (and an optional
/// legacy single-line measurer) for headless tests and fallback environments.
public final class DeterministicLeafMeasurer: LeafMeasurer {
  public var metrics: TextMetrics {
    didSet {
      if oldValue != metrics { invalidateCaches() }
    }
  }

  /// Optional single-line text measurement adapter for legacy callers.
  public var singleLineTextMeasurer: ((String, Font) -> Size)? {
    didSet { invalidateCaches() }
  }

  private struct SingleLineKey: Hashable {
    let text: String
    let font: Font?
    let tracking: Double
  }

  private let singleLineCache = TwoGenerationCache<SingleLineKey, Size>(generationLimit: 2048)
  private let textCache = TwoGenerationCache<TextMeasureRequest, (text: String, size: Size)>(
    generationLimit: 2048
  )
  private let controlCache = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: 512)

  public init(
    metrics: TextMetrics = .default,
    singleLineTextMeasurer: ((String, Font) -> Size)? = nil
  ) {
    self.metrics = metrics
    self.singleLineTextMeasurer = singleLineTextMeasurer
  }

  public func measureText(_ request: TextMeasureRequest) -> Size {
    layoutText(request).size
  }

  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    if let cached = controlCache.value(forKey: request) {
      return cached
    }
    let measured = computeControlSize(request)
    controlCache.setValue(measured, forKey: request)
    return measured
  }

  public func invalidateCaches() {
    singleLineCache.removeAll()
    textCache.removeAll()
    controlCache.removeAll()
  }

  package func layoutText(_ request: TextMeasureRequest) -> (text: String, size: Size) {
    if request.runs.isEmpty && !request.text.utf8.contains(10) {
      let natural = singleLineSize(request.text, font: request.font, tracking: request.tracking)
      if let maxWidth = request.maxWidth {
        if maxWidth <= 0 || natural.width <= maxWidth {
          return (request.text, natural)
        }
      } else {
        return (request.text, natural)
      }
    }

    if let cached = textCache.value(forKey: request) {
      return cached
    }

    let result: (text: String, size: Size)
    if !request.runs.isEmpty {
      result = layoutRuns(request)
    } else {
      let wrapped = wrapLines(request)
      var size = Size(height: Double(max(0, wrapped.count - 1)) * request.lineSpacing)
      for line in wrapped {
        let measured = singleLineSize(line, font: request.font, tracking: request.tracking)
        size.width = max(size.width, measured.width)
        size.height += measured.height
      }
      result = (wrapped.joined(separator: "\n"), size)
    }

    textCache.setValue(result, forKey: request)
    return result
  }

  private func singleLineSizeUncached(_ text: String, font: Font?, tracking: Double) -> Size {
    var measured =
      singleLineTextMeasurer?(text, font ?? .body)
      ?? Size(
        width: Double(text.count) * metrics.characterWidth,
        height: font.map { Double($0.size) } ?? metrics.lineHeight
      )
    if tracking != 0 && text.count > 1 {
      measured.width = max(0, measured.width + Double(text.count - 1) * tracking)
    }
    return measured
  }

  private func singleLineSize(_ text: String, font: Font?, tracking: Double) -> Size {
    let key = SingleLineKey(text: text, font: font, tracking: tracking)
    if let cached = singleLineCache.value(forKey: key) {
      return cached
    }
    let measured = singleLineSizeUncached(text, font: font, tracking: tracking)
    singleLineCache.setValue(measured, forKey: key)
    return measured
  }

  private func layoutRuns(_ request: TextMeasureRequest) -> (text: String, size: Size) {
    let fullText = request.runs.map(\.text).joined()
    var totalWidth = 0.0
    var maxLineHeight = request.font.map { Double($0.size) } ?? metrics.lineHeight
    for run in request.runs {
      let runFont = run.font ?? request.font
      let runTracking = run.tracking != 0 ? run.tracking : request.tracking
      let runSize = singleLineSize(run.text, font: runFont, tracking: runTracking)
      totalWidth += runSize.width
      maxLineHeight = max(maxLineHeight, runSize.height)
    }

    guard let maxWidth = request.maxWidth, maxWidth > 0, totalWidth > maxWidth else {
      return (fullText, Size(width: totalWidth, height: maxLineHeight))
    }

    let rawLines = max(1, Int(ceil(totalWidth / maxWidth)))
    let clampedLines: Int
    if let limit = request.lineLimit, limit > 0 {
      clampedLines = min(rawLines, limit)
    } else {
      clampedLines = rawLines
    }
    let width = min(totalWidth, maxWidth)
    let height =
      Double(clampedLines) * maxLineHeight
      + Double(max(0, clampedLines - 1)) * request.lineSpacing
    return (fullText, Size(width: width, height: height))
  }

  private func wrapLines(_ request: TextMeasureRequest) -> [String] {
    var result: [String] = []
    let paragraphs: [String] =
      request.text.utf8.contains(10)
      ? request.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      : [request.text]

    let width = request.maxWidth.flatMap { $0 > 0 ? $0 : nil }
    let font = request.font
    let tracking = request.tracking

    for paragraph in paragraphs {
      guard let width, request.lineLimit != 1,
        singleLineSize(paragraph, font: font, tracking: tracking).width > width
      else {
        result.append(paragraph)
        continue
      }
      var line = ""
      let words = paragraph.split(separator: " ", omittingEmptySubsequences: false)
      for wordSlice in words {
        let word = String(wordSlice)
        let next = line.isEmpty ? word : line + " " + word
        if !line.isEmpty && singleLineSize(next, font: font, tracking: tracking).width > width {
          result.append(line)
          line = word
        } else {
          line = next
        }
        if singleLineTextMeasurer == nil, tracking >= 0 {
          if singleLineSize(line, font: font, tracking: tracking).width > width {
            wrapUniformWord(&line, width: width, characterWidth: metrics.characterWidth,
              tracking: tracking, into: &result)
          }
          continue
        }
        if singleLineSizeUncached(line, font: font, tracking: tracking).width > width && line.count > 1 {
          let chars = Array(line)
          let totalChars = chars.count
          var start = 0
          // Maintain a running estimate of characters per line so galloping
          // finds the upper bracket in O(1) probes instead of O(log(remaining)).
          var estSpan = max(1, Int((width / max(1.0, metrics.characterWidth)).rounded(.down)))
          while start < totalChars {
            let remaining = totalChars - start
            if remaining == 1 {
              line = String(chars[start])
              start = totalChars
              break
            }
            if start > 0 {
              let restStr = String(chars[start..<totalChars])
              if singleLineSizeUncached(restStr, font: font, tracking: tracking).width <= width {
                line = restStr
                start = totalChars
                break
              }
            }
            var lo = 1
            var hi = min(remaining - 1, max(1, estSpan))
            if singleLineSizeUncached(String(chars[start..<(start + hi)]), font: font, tracking: tracking).width <= width {
              lo = hi
              var step = max(1, hi)
              while hi < remaining - 1 {
                let probe = min(remaining - 1, hi + step)
                if singleLineSizeUncached(String(chars[start..<(start + probe)]), font: font, tracking: tracking).width <= width {
                  lo = probe
                  hi = probe
                  step &*= 2
                } else {
                  hi = probe - 1
                  break
                }
              }
            } else {
              hi -= 1
            }
            while lo < hi {
              let mid = (lo + hi + 1) / 2
              if singleLineSizeUncached(String(chars[start..<(start + mid)]), font: font, tracking: tracking).width <= width {
                lo = mid
              } else {
                hi = mid - 1
              }
            }
            estSpan = lo
            result.append(String(chars[start..<(start + lo)]))
            start += lo
            if start >= totalChars {
              line = ""
            }
          }
        }
      }
      result.append(line)
    }

    if let limit = request.lineLimit, result.count > limit {
      result = Array(result.prefix(max(1, limit)))
    }

    if let width, request.lineLimit != nil {
      result = result.map { line in
        guard singleLineSize(line, font: font, tracking: tracking).width > width else { return line }
        let chars = Array(line)
        var lo = 0
        var hi = chars.count
        switch request.truncationMode {
        case .head:
          while lo < hi {
            let mid = (lo + hi + 1) / 2
            let candidate = "…" + String(chars[(chars.count - mid)...])
            if singleLineSizeUncached(candidate, font: font, tracking: tracking).width <= width {
              lo = mid
            } else {
              hi = mid - 1
            }
          }
          return "…" + String(chars[(chars.count - lo)...])
        case .middle:
          while lo < hi {
            let mid = (lo + hi + 1) / 2
            let headCount = (mid + 1) / 2
            let tailCount = mid / 2
            let candidate =
              String(chars[..<headCount]) + "…" + String(chars[(chars.count - tailCount)...])
            if singleLineSizeUncached(candidate, font: font, tracking: tracking).width <= width {
              lo = mid
            } else {
              hi = mid - 1
            }
          }
          let headCount = (lo + 1) / 2
          let tailCount = lo / 2
          return String(chars[..<headCount]) + "…" + String(chars[(chars.count - tailCount)...])
        case .tail:
          while lo < hi {
            let mid = (lo + hi + 1) / 2
            let candidate = String(chars[..<mid]) + "…"
            if singleLineSizeUncached(candidate, font: font, tracking: tracking).width <= width {
              lo = mid
            } else {
              hi = mid - 1
            }
          }
          return String(chars[..<lo]) + "…"
        }
      }
    }

    return result
  }

  private func controlScale(_ size: ControlSize) -> Double {
    switch size {
    case .mini: return 0.75
    case .small: return 0.88
    case .regular: return 1.0
    case .large: return 1.18
    case .extraLarge: return 1.32
    }
  }

  private func computeControlSize(_ request: ControlMeasureRequest) -> Size {
    let scale = controlScale(request.controlSize)
    switch request.kind {
    case .button:
      let buttonFont = request.font ?? (singleLineTextMeasurer != nil ? .callout : nil)
      var size = layoutText(TextMeasureRequest(text: request.label, font: buttonFont)).size
      size.width += metrics.buttonHorizontalPadding * 2 * scale
      if singleLineTextMeasurer != nil {
        size.height = max(24 * scale, size.height + 10 * scale)
      } else {
        size.height += metrics.buttonVerticalPadding * 2 * scale
      }
      return size

    case .textField, .secureField, .textEditor:
      let sample: String
      if !request.label.isEmpty {
        sample = request.label
      } else if !request.placeholder.isEmpty {
        sample = request.placeholder
      } else {
        sample = " "
      }
      var size = singleLineSize(sample, font: request.font, tracking: 0)
      size.width = request.maxWidth ?? max(80, size.width)
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
        if !request.isPlain { size.height = max(size.height + 20, 40) }
      #else
        if singleLineTextMeasurer == nil {
          size.height = max(size.height, (request.isPlain ? 18 : 24) * scale)
        } else if !request.isPlain {
          size.height = max(size.height + 8 * scale, 24 * scale)
        }
      #endif
      if request.kind == .textEditor {
        if request.isPlain {
          size.height = layoutText(TextMeasureRequest(
            text: sample, font: request.font, maxWidth: size.width)).size.height
          return size
        }
        let singleLineH = max(18.0, Double((request.font ?? .body).size) * 1.35)
        let minMultilineH = singleLineH * 3 + 8
        size.height = max(minMultilineH, size.height)
      }
      return size

    case .toggle:
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      // Match the track painted by both mobile hosts. The desktop fallback
      // would clip the 36-point thumb before it reached the trailing edge.
      var size = Size(width: 62 * scale, height: 28 * scale)
      #else
      var size = Size(width: 34 * scale, height: 20 * scale)
      #endif
      if !request.label.isEmpty {
        let labelSize = singleLineSize(request.label, font: request.font, tracking: 0)
        size.width += 8 + labelSize.width
        size.height = max(size.height, labelSize.height)
      }
      return size

    case .checkbox:
      var size = Size(width: 16 * scale, height: 16 * scale)
      if !request.label.isEmpty {
        let labelSize = singleLineSize(request.label, font: request.font, tracking: 0)
        size.width += 6 + labelSize.width
        size.height = max(size.height, labelSize.height)
      }
      return size

    case .slider:
      return Size(width: request.maxWidth ?? (120 * scale), height: 20 * scale)

    case .picker:
      let labelText = request.label.isEmpty ? request.placeholder : request.label
      let textSize = singleLineSize(labelText.isEmpty ? " " : labelText, font: request.font ?? .callout, tracking: 0)
      let width = min(request.maxWidth ?? .infinity, textSize.width + 32 * scale)
      return Size(width: max(44 * scale, width), height: max(24 * scale, textSize.height + 8 * scale))

    case .progressIndicator:
      return Size(width: request.maxWidth ?? (120 * scale), height: 20 * scale)

    case .stepper:
      return Size(width: 94 * scale, height: 22 * scale)

    case .custom:
      let labelText = request.label.isEmpty ? request.placeholder : request.label
      let textSize = singleLineSize(labelText.isEmpty ? " " : labelText, font: request.font, tracking: 0)
      return Size(
        width: min(request.maxWidth ?? .infinity, max(44 * scale, textSize.width + 16 * scale)),
        height: max(24 * scale, textSize.height + 8 * scale)
      )
    }
  }
}

/// Shared bounded two-generation caching wrapper around `DeterministicLeafMeasurer`
/// for platform backends (Web Canvas, Android JNI, HarmonyOS ArkUI) that provide
/// a single-line native text measurer.
public final class CachedLeafMeasurer: LeafMeasurer {
  private let textCache: TwoGenerationCache<TextMeasureRequest, Size>
  private let controlCache: TwoGenerationCache<ControlMeasureRequest, Size>
  private let nativeMeasurer: DeterministicLeafMeasurer
  private let uncachedFallback: DeterministicLeafMeasurer
  private let isNativeReady: (() -> Bool)?

  public init(
    metrics: TextMetrics = .default,
    textCacheLimit: Int = 2048,
    controlCacheLimit: Int = 512,
    isNativeReady: (() -> Bool)? = nil,
    singleLineMeasurer: @escaping (String, Font) -> Size
  ) {
    self.textCache = TwoGenerationCache<TextMeasureRequest, Size>(generationLimit: max(1, textCacheLimit))
    self.controlCache = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: max(1, controlCacheLimit))
    self.nativeMeasurer = DeterministicLeafMeasurer(
      metrics: metrics,
      singleLineTextMeasurer: singleLineMeasurer
    )
    self.uncachedFallback = DeterministicLeafMeasurer(metrics: metrics)
    self.isNativeReady = isNativeReady
  }

  private var ready: Bool {
    isNativeReady?() ?? true
  }

  public func measureText(_ request: TextMeasureRequest) -> Size {
    guard ready else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.measureText(request)
    }
    if let cached = textCache.value(forKey: request) {
      return cached
    }
    let measured = nativeMeasurer.measureText(request)
    textCache.setValue(measured, forKey: request)
    return measured
  }

  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    guard ready else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.measureControl(request)
    }
    if let cached = controlCache.value(forKey: request) {
      return cached
    }
    let measured = nativeMeasurer.measureControl(request)
    controlCache.setValue(measured, forKey: request)
    return measured
  }

  public func layoutText(_ request: TextMeasureRequest) -> (text: String, size: Size) {
    guard ready else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.layoutText(request)
    }
    return nativeMeasurer.layoutText(request)
  }

  public func invalidateCaches() {
    textCache.removeAll()
    controlCache.removeAll()
    nativeMeasurer.invalidateCaches()
    uncachedFallback.invalidateCaches()
  }
}
