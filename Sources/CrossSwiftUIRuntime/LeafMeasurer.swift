import Foundation

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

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

  private func singleLineSize(_ text: String, font: Font?, tracking: Double) -> Size {
    let key = SingleLineKey(text: text, font: font, tracking: tracking)
    if let cached = singleLineCache.value(forKey: key) {
      return cached
    }
    var measured =
      singleLineTextMeasurer?(text, font ?? .body)
      ?? Size(
        width: Double(text.count) * metrics.characterWidth,
        height: font.map { Double($0.size) } ?? metrics.lineHeight
      )
    if tracking != 0 && text.count > 1 {
      measured.width = max(0, measured.width + Double(text.count - 1) * tracking)
    }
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
        while singleLineSize(line, font: font, tracking: tracking).width > width && line.count > 1 {
          let chars = Array(line)
          var lo = 1
          var hi = chars.count - 1
          while lo < hi {
            let mid = (lo + hi + 1) / 2
            if singleLineSize(String(chars[..<mid]), font: font, tracking: tracking).width <= width {
              lo = mid
            } else {
              hi = mid - 1
            }
          }
          result.append(String(chars[..<lo]))
          line = String(chars[lo...])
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
            if singleLineSize(candidate, font: font, tracking: tracking).width <= width {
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
            if singleLineSize(candidate, font: font, tracking: tracking).width <= width {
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
            if singleLineSize(candidate, font: font, tracking: tracking).width <= width {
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
        size.height = max(size.height + 28, 56)
      #else
        if singleLineTextMeasurer == nil {
          size.height = max(size.height, (request.isPlain ? 18 : 24) * scale)
        } else if !request.isPlain {
          size.height = max(size.height + 8 * scale, 24 * scale)
        }
      #endif
      if request.kind == .textEditor {
        let singleLineH = max(18.0, Double((request.font ?? .body).size) * 1.35)
        let minMultilineH = singleLineH * 3 + 8
        size.height = max(minMultilineH, size.height)
      }
      return size

    case .toggle:
      var size = Size(width: 34 * scale, height: 20 * scale)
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
