import Foundation

// MARK: - Standalone Per-Sample Text Diagnostics

/// Explicit availability status for a text diagnostic section or reading.
public enum TextDiagnosticAvailability: String, Codable, Equatable, Hashable, Sendable {
  case available, unavailable, redacted
}

/// Classification of an evaluated node with respect to text and security handling.
public enum TextControlClassification: String, Codable, Equatable, Hashable, Sendable {
  case plainText = "plain-text"
  case secureText = "secure-text"
  case nonText = "non-text"
  case unavailable
}

/// Provenance of non-pixel displayed text. Pixel/OCR inference is intentionally excluded.
public enum TextDisplayedTextSource: String, Codable, Equatable, Hashable, Sendable {
  case rendererLabel = "renderer-label"
  case nativeControl = "native-control"
  case accessibility, unavailable, redacted
}

/// Caller-supplied non-pixel observation of whether visible text content is complete.
public enum TextVisibleContentObservation: String, Codable, Equatable, Hashable, Sendable {
  case complete, incomplete
}

/// Resolved visible-content completeness state for truncation comparison.
public enum TextVisibleContentState: String, Codable, Equatable, Hashable, Sendable {
  case complete, incomplete, unavailable, redacted
}

/// Source used to determine `TextVisibleContentState`.
public enum TextVisibleContentSource: String, Codable, Equatable, Hashable, Sendable {
  case callerObservation = "caller-observation"
  case displayedTextComparison = "displayed-text-comparison"
  case nodeClipping = "node-clipping"
  case unavailable, redacted
}

/// Conflict between native truncation flag and observed visible content (signal only; never auto-fails).
public enum TextTruncationConflict: String, Codable, Equatable, Hashable, Sendable {
  case none
  case nativeTruncatedButVisibleContentComplete = "native-truncated-but-visible-content-complete"
  case nativeNotTruncatedButVisibleContentIncomplete = "native-not-truncated-but-visible-content-incomplete"
  case unavailable, redacted
}

/// Resolution status comparing requested font attributes against actual resolved font.
public enum TextFontResolutionStatus: String, Codable, Equatable, Hashable, Sendable {
  case exactMatch = "exact-match"
  case matchedWithDelta = "matched-with-delta"
  case substituted, fallback, partial, unavailable
}

/// Comparison result between expected text and non-pixel actual displayed text.
public enum TextContentComparison: String, Codable, Equatable, Hashable, Sendable {
  case exactMatch = "exact-match"
  case truncated, mismatch, unavailable, redacted
}

/// Detected ellipsis representation from displayed text or native truncation metadata.
public enum TextEllipsisKind: String, Codable, Equatable, Hashable, Sendable {
  case none
  case unicodeEllipsis = "unicode-ellipsis"
  case asciiEllipsis = "ascii-ellipsis"
  case nativeReported = "native-reported"
  case unavailable, redacted
}

/// Position of detected ellipsis within displayed text.
public enum TextEllipsisPosition: String, Codable, Equatable, Hashable, Sendable {
  case none, head, middle, tail, unknown, unavailable, redacted
}

/// Severity of an individual diagnostic signal emitted during evaluation.
public enum TextDiagnosticSignalSeverity: String, Codable, Equatable, Hashable, Sendable {
  case conflict, advisory, unavailable, failure
}

public struct TextDiagnosticSignal: Codable, Equatable, Hashable, Sendable {
  public let code: String
  public let severity: TextDiagnosticSignalSeverity
  public let message: String

  public init(code: String, severity: TextDiagnosticSignalSeverity, message: String) {
    self.code = code
    self.severity = severity
    self.message = message
  }
}

/// Explicit scope guard documenting that actual text is never inferred from pixels.
public struct TextDiagnosticsScope: Codable, Equatable, Hashable, Sendable {
  public let inferredTextFromPixels: Bool
  public let note: String

  public static let nonPixelOnly = TextDiagnosticsScope(
    inferredTextFromPixels: false,
    note: "Text diagnostics derive solely from ControlDiagnostics metadata and non-pixel native/accessibility inputs; displayed text is never guessed from pixels."
  )

  public init(inferredTextFromPixels: Bool, note: String) {
    self.inferredTextFromPixels = inferredTextFromPixels
    self.note = note
  }
}

/// Optional per-sample expectations and non-pixel native/accessibility observations.
public struct TextDiagnosticSampleInput: Codable, Equatable, Hashable, Sendable {
  public let sampleID: String?
  public let expectedText: String?
  public let actualDisplayedText: String?
  public let displayedTextSource: TextDisplayedTextSource
  public let visibleContent: TextVisibleContentObservation?
  public let nativeTruncated: Bool?
  public let nativeEllipsisReported: Bool?
  public let expectedLineCount: Int?
  public let expectedFirstBaselinePt: Double?
  public let expectedLastBaselinePt: Double?
  public let isSecureControl: Bool

  public init(
    sampleID: String? = nil,
    expectedText: String? = nil,
    actualDisplayedText: String? = nil,
    displayedTextSource: TextDisplayedTextSource? = nil,
    visibleContent: TextVisibleContentObservation? = nil,
    nativeTruncated: Bool? = nil,
    nativeEllipsisReported: Bool? = nil,
    expectedLineCount: Int? = nil,
    expectedFirstBaselinePt: Double? = nil,
    expectedLastBaselinePt: Double? = nil,
    isSecureControl: Bool = false
  ) {
    self.sampleID = sampleID
    self.expectedText = expectedText
    self.actualDisplayedText = actualDisplayedText
    self.displayedTextSource =
      displayedTextSource ?? (actualDisplayedText == nil ? .unavailable : .nativeControl)
    self.visibleContent = visibleContent
    self.nativeTruncated = nativeTruncated
    self.nativeEllipsisReported = nativeEllipsisReported
    self.expectedLineCount = expectedLineCount
    self.expectedFirstBaselinePt = expectedFirstBaselinePt
    self.expectedLastBaselinePt = expectedLastBaselinePt
    self.isSecureControl = isSecureControl
  }
}

public struct TextFontDescriptor: Codable, Equatable, Hashable, Sendable {
  public let family: String?
  public let sizePt: Double?
  public let weight: Int?
  public let italic: Bool?

  public init(family: String? = nil, sizePt: Double? = nil, weight: Int? = nil, italic: Bool? = nil) {
    self.family = family
    self.sizePt = sizePt
    self.weight = weight
    self.italic = italic
  }

  public var isEmpty: Bool { family == nil && sizePt == nil && weight == nil && italic == nil }
}

public struct TextFontDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let availability: TextDiagnosticAvailability
  public let status: TextFontResolutionStatus
  public let requested: TextFontDescriptor
  public let actual: TextFontDescriptor
  public let reportedFallback: Bool?
  public let familyMatches: Bool?
  public let sizeDeltaPt: Double?
  public let weightDelta: Int?
  public let fontWeightFeatureSupport: String?
}

public struct TextContentDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let availability: TextDiagnosticAvailability
  public let comparison: TextContentComparison
  public let displayedTextSource: TextDisplayedTextSource
  public let expectedText: String?
  public let actualDisplayedText: String?
  public let expectedCharacterCount: Int?
  public let actualCharacterCount: Int?
}

public struct TextEllipsisDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let availability: TextDiagnosticAvailability
  public let kind: TextEllipsisKind
  public let position: TextEllipsisPosition
  public let detectedInDisplayedText: Bool?
  public let nativeReported: Bool?
  public let expectedContainsEllipsis: Bool?
  public let introducedByTruncation: Bool?
}

public struct TextTruncationDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let availability: TextDiagnosticAvailability
  public let nativeTruncated: Bool?
  public let visibleContent: TextVisibleContentState
  public let visibleContentSource: TextVisibleContentSource
  public let conflict: TextTruncationConflict
  public let isAutomaticFailure: Bool
  public let clippedByParent: Bool
  public let clippedByScrollViewport: Bool
  public let clippedBySelfOverflow: Bool
  public let hasContentOverflow: Bool
  public let hasPositiveLabelClipMargins: Bool?
  public let textTruncationFeatureSupport: String?
}

public struct TextLineCountDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let availability: TextDiagnosticAvailability
  public let actual: Int?
  public let expected: Int?
  public let lineLimit: Int?
  public let delta: Int?
  public let matchesExpected: Bool?
  public let exceedsLineLimit: Bool?
}

public struct TextBaselineDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let availability: TextDiagnosticAvailability
  public let firstBaselinePt: Double?
  public let lastBaselinePt: Double?
  public let baselineSpanPt: Double?
  public let expectedFirstBaselinePt: Double?
  public let expectedLastBaselinePt: Double?
  public let firstBaselineDeltaPt: Double?
  public let lastBaselineDeltaPt: Double?
  public let ascentPt: Double?
  public let descentPt: Double?
  public let lineHeightPt: Double?
}

public struct TextSecureHandlingDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let isSecureControl: Bool
  public let redacted: Bool
  public let sourceReportedSecure: Bool?
  public let sourceLeakedSensitiveGeometry: Bool
  public let sourceSuppliedRawTextRedacted: Bool
}

/// Standalone per-sample diagnostic snapshot built from `ControlNodeDiagnostics`.
public struct TextNodeDiagnostics: Codable, Equatable, Hashable, Sendable {
  public static let currentSchemaVersion = 1

  public let schemaVersion: Int
  public let sampleID: String?
  public let nodeID: UInt32
  public let kind: String
  public let actualBackend: String
  public let backendName: String?
  public let nodeValid: Bool
  public let classification: TextControlClassification
  public let availability: TextDiagnosticAvailability
  public let font: TextFontDiagnostics
  public let content: TextContentDiagnostics
  public let ellipsis: TextEllipsisDiagnostics
  public let truncation: TextTruncationDiagnostics
  public let lineCount: TextLineCountDiagnostics
  public let baseline: TextBaselineDiagnostics
  public let secureHandling: TextSecureHandlingDiagnostics
  public let unavailableFields: [String]
  public let signals: [TextDiagnosticSignal]
  public let scope: TextDiagnosticsScope

  public var hasFailure: Bool { signals.contains { $0.severity == .failure } }
  public var hasConflict: Bool { signals.contains { $0.severity == .conflict } }
  public var hasUnavailableData: Bool { !unavailableFields.isEmpty }

  public static func decode(from data: Data) throws -> TextNodeDiagnostics {
    try JSONDecoder().decode(TextNodeDiagnostics.self, from: data)
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = prettyPrinted
      ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      : [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
}

// MARK: - Evaluator

/// Pure-Swift evaluator turning existing `ControlNodeDiagnostics` into per-sample `TextNodeDiagnostics`.
public enum TextDiagnostics {
  private static let floatTolerance = 1e-6
  private static let unicodeEllipsis = "\u{2026}"
  private static let asciiEllipsis = "..."

  /// Returns `true` when a node kind name indicates a secure/password input control.
  public static func isSecureControlKind(_ kind: String) -> Bool {
    let lowered = kind.lowercased()
    return lowered.contains("secure") || lowered.contains("password")
  }

  /// Evaluates a single `ControlNodeDiagnostics` sample independently.
  public static func evaluate(
    node: ControlNodeDiagnostics,
    sample: TextDiagnosticSampleInput = TextDiagnosticSampleInput()
  ) -> TextNodeDiagnostics {
    let rawText = node.text
    let textAvailable = rawText?.available == true
    let isSecure = rawText?.isSecure == true || sample.isSecureControl || isSecureControlKind(node.kind)
    let classification: TextControlClassification =
      isSecure ? .secureText : (rawText.map { $0.isTextControl ? .plainText : .nonText } ?? .unavailable)

    var signals: [TextDiagnosticSignal] = []
    var unavailable: [String] = []
    func addSignal(_ code: String, _ severity: TextDiagnosticSignalSeverity, _ message: String) {
      signals.append(TextDiagnosticSignal(code: code, severity: severity, message: message))
    }

    if !node.valid {
      addSignal("invalid-node-diagnostics", .failure, "Control node \(node.nodeID) reported valid == false.")
    }

    let sourceLeakedGeometry: Bool = {
      guard isSecure, let rawText else { return false }
      return rawText.hasSensitiveGeometryLeaked || rawText.lineCount != nil
        || rawText.firstBaseline != nil || rawText.lastBaseline != nil
        || rawText.inkBounds != nil || rawText.layoutBounds != nil
        || rawText.isTruncated != nil || rawText.labelContentInsets != nil
        || rawText.labelClipMargins != nil || rawText.fontMetrics != nil
    }()

    let secureHandling = TextSecureHandlingDiagnostics(
      isSecureControl: isSecure,
      redacted: isSecure,
      sourceReportedSecure: rawText?.isSecure,
      sourceLeakedSensitiveGeometry: sourceLeakedGeometry,
      sourceSuppliedRawTextRedacted: isSecure && (sample.expectedText != nil || sample.actualDisplayedText != nil)
    )

    if isSecure {
      if rawText?.isSecure == false {
        addSignal(
          "secure-control-misclassified", .failure,
          "Secure control '\(node.kind)' (node \(node.nodeID)) was marked isSecure == false by backend diagnostics.")
      }
      if sourceLeakedGeometry {
        addSignal(
          "secure-geometry-leaked", .failure,
          "Secure control node \(node.nodeID) contained sensitive text geometry; output has been redacted.")
      }
    }

    let font = evaluateFont(
      node: node, text: textAvailable ? rawText : nil, isSecure: isSecure,
      unavailable: &unavailable, addSignal: addSignal)

    if isSecure {
      return TextNodeDiagnostics(
        schemaVersion: TextNodeDiagnostics.currentSchemaVersion,
        sampleID: sample.sampleID, nodeID: node.nodeID, kind: node.kind,
        actualBackend: node.actualBackend, backendName: node.backendName, nodeValid: node.valid,
        classification: classification, availability: .redacted, font: font,
        content: TextContentDiagnostics(
          availability: .redacted, comparison: .redacted, displayedTextSource: .redacted,
          expectedText: nil, actualDisplayedText: nil, expectedCharacterCount: nil, actualCharacterCount: nil),
        ellipsis: TextEllipsisDiagnostics(
          availability: .redacted, kind: .redacted, position: .redacted,
          detectedInDisplayedText: nil, nativeReported: nil, expectedContainsEllipsis: nil, introducedByTruncation: nil),
        truncation: TextTruncationDiagnostics(
          availability: .redacted, nativeTruncated: nil, visibleContent: .redacted,
          visibleContentSource: .redacted, conflict: .redacted, isAutomaticFailure: false,
          clippedByParent: node.clipping.clippedByParent, clippedByScrollViewport: node.clipping.clippedByScrollViewport,
          clippedBySelfOverflow: node.clipping.clippedBySelfOverflow, hasContentOverflow: node.clipping.hasContentOverflow,
          hasPositiveLabelClipMargins: nil, textTruncationFeatureSupport: node.featureSupport["textTruncation"]),
        lineCount: TextLineCountDiagnostics(
          availability: .redacted, actual: nil, expected: nil, lineLimit: rawText?.lineLimit,
          delta: nil, matchesExpected: nil, exceedsLineLimit: nil),
        baseline: TextBaselineDiagnostics(
          availability: .redacted, firstBaselinePt: nil, lastBaselinePt: nil, baselineSpanPt: nil,
          expectedFirstBaselinePt: nil, expectedLastBaselinePt: nil, firstBaselineDeltaPt: nil,
          lastBaselineDeltaPt: nil, ascentPt: nil, descentPt: nil, lineHeightPt: nil),
        secureHandling: secureHandling,
        unavailableFields: Array(Set(unavailable)).sorted(),
        signals: signals, scope: .nonPixelOnly)
    }

    if rawText == nil || !textAvailable {
      unavailable.append("textDiagnostics")
      addSignal(
        "text-diagnostics-unavailable", .unavailable,
        rawText == nil
          ? "Node \(node.nodeID) omitted text diagnostics."
          : "Node \(node.nodeID) reported text.available == false.")
    }

    let usableText = textAvailable ? rawText : nil
    let content = evaluateContent(sample: sample, unavailable: &unavailable, addSignal: addSignal)
    let ellipsis = evaluateEllipsis(sample: sample, content: content, unavailable: &unavailable, addSignal: addSignal)
    let truncation = evaluateTruncation(
      node: node, text: usableText, sample: sample, content: content, ellipsis: ellipsis,
      unavailable: &unavailable, addSignal: addSignal)
    let lineCount = evaluateLineCount(text: usableText, sample: sample, unavailable: &unavailable, addSignal: addSignal)
    let baseline = evaluateBaseline(text: usableText, sample: sample, unavailable: &unavailable, addSignal: addSignal)
    let topAvailability: TextDiagnosticAvailability =
      (usableText != nil || content.availability == .available) ? .available : .unavailable

    return TextNodeDiagnostics(
      schemaVersion: TextNodeDiagnostics.currentSchemaVersion,
      sampleID: sample.sampleID, nodeID: node.nodeID, kind: node.kind,
      actualBackend: node.actualBackend, backendName: node.backendName, nodeValid: node.valid,
      classification: classification, availability: topAvailability,
      font: font, content: content, ellipsis: ellipsis, truncation: truncation,
      lineCount: lineCount, baseline: baseline, secureHandling: secureHandling,
      unavailableFields: Array(Set(unavailable)).sorted(),
      signals: signals, scope: .nonPixelOnly)
  }

  /// Evaluates all text and secure-control nodes in a `ControlDiagnosticsReport` independently.
  public static func evaluateTextNodes(
    in report: ControlDiagnosticsReport,
    samplesByNodeID: [UInt32: TextDiagnosticSampleInput] = [:]
  ) -> [TextNodeDiagnostics] {
    report.nodes.compactMap { node in
      let sample = samplesByNodeID[node.nodeID]
      guard node.text?.isTextControl == true || isSecureControlKind(node.kind) || sample != nil else {
        return nil
      }
      return evaluate(node: node, sample: sample ?? TextDiagnosticSampleInput())
    }
  }

  // MARK: - Section Evaluators

  private static func evaluateFont(
    node: ControlNodeDiagnostics, text: ControlDiagnosticText?, isSecure: Bool,
    unavailable: inout [String], addSignal: (String, TextDiagnosticSignalSeverity, String) -> Void
  ) -> TextFontDiagnostics {
    let featureSupport = node.featureSupport["fontWeightResolution"]
    guard let text else {
      if !isSecure { unavailable.append(contentsOf: ["fontRequested", "fontActual", "fontFallback"]) }
      return TextFontDiagnostics(
        availability: .unavailable, status: .unavailable,
        requested: TextFontDescriptor(), actual: TextFontDescriptor(),
        reportedFallback: nil, familyMatches: nil, sizeDeltaPt: nil, weightDelta: nil,
        fontWeightFeatureSupport: featureSupport)
    }

    let metrics = isSecure ? nil : text.fontMetrics
    let requested = TextFontDescriptor(
      family: normalizedNonEmpty(text.requestedFontFamily), sizePt: finiteValue(text.requestedFontSize),
      weight: text.requestedFontWeight, italic: text.requestedFontItalic)
    let actual = TextFontDescriptor(
      family: normalizedNonEmpty(text.actualFontFamily) ?? normalizedNonEmpty(metrics?.resolvedFamily),
      sizePt: finiteValue(text.actualFontSize) ?? finiteValue(metrics?.fontSize),
      weight: text.actualFontWeight, italic: nil)

    let reportedFallback: Bool? =
      (text.isFontFallback == true || metrics?.isFallback == true) ? true
      : ((text.isFontFallback == false || metrics?.isFallback == false) ? false : nil)
    let familyMatches: Bool? =
      requested.family.flatMap { req in actual.family.map { req.caseInsensitiveCompare($0) == .orderedSame } }
    let sizeDeltaPt: Double? =
      requested.sizePt.flatMap { req in actual.sizePt.map { $0 - req } }
    let weightDelta: Int? =
      requested.weight.flatMap { req in actual.weight.map { $0 - req } }

    if requested.isEmpty { unavailable.append("fontRequested") }
    if actual.isEmpty { unavailable.append("fontActual") }
    if reportedFallback == nil && !isSecure { unavailable.append("fontFallback") }

    let hasMetricDelta = (sizeDeltaPt.map { abs($0) > floatTolerance } ?? false) || (weightDelta ?? 0) != 0
    let status: TextFontResolutionStatus
    if requested.isEmpty && actual.isEmpty && reportedFallback == nil { status = .unavailable }
    else if reportedFallback == true { status = .fallback }
    else if familyMatches == false { status = .substituted }
    else if reportedFallback == false && familyMatches == true { status = hasMetricDelta ? .matchedWithDelta : .exactMatch }
    else { status = .partial }

    switch status {
    case .fallback:
      addSignal("font-fallback", .advisory, "Font fallback: '\(requested.family ?? "unknown")' -> '\(actual.family ?? "unknown")'.")
    case .substituted:
      addSignal("font-family-substituted", .advisory, "Font family '\(requested.family ?? "unknown")' resolved to '\(actual.family ?? "unknown")' without native fallback flag.")
    case .matchedWithDelta:
      addSignal("font-metric-delta", .advisory, "Resolved font family matched '\(actual.family ?? "unknown")' with size/weight delta.")
    case .exactMatch, .partial, .unavailable: break
    }

    return TextFontDiagnostics(
      availability: status == .unavailable ? .unavailable : .available, status: status,
      requested: requested, actual: actual, reportedFallback: reportedFallback,
      familyMatches: familyMatches, sizeDeltaPt: sizeDeltaPt, weightDelta: weightDelta,
      fontWeightFeatureSupport: featureSupport)
  }

  private static func evaluateContent(
    sample: TextDiagnosticSampleInput,
    unavailable: inout [String], addSignal: (String, TextDiagnosticSignalSeverity, String) -> Void
  ) -> TextContentDiagnostics {
    let validSource = sample.displayedTextSource == .rendererLabel || sample.displayedTextSource == .nativeControl || sample.displayedTextSource == .accessibility
    guard validSource, let actual = sample.actualDisplayedText else {
      unavailable.append("displayedText")
      return TextContentDiagnostics(
        availability: .unavailable, comparison: .unavailable, displayedTextSource: .unavailable,
        expectedText: sample.expectedText, actualDisplayedText: nil,
        expectedCharacterCount: sample.expectedText?.count, actualCharacterCount: nil)
    }

    let comparison: TextContentComparison
    if let expected = sample.expectedText {
      if actual == expected {
        comparison = .exactMatch
      } else if isTruncatedText(actual: actual, expected: expected) {
        comparison = .truncated
        addSignal("displayed-text-truncated", .advisory, "Displayed text is a truncated form of expected text.")
      } else {
        comparison = .mismatch
        addSignal("displayed-text-mismatch", .advisory, "Actual displayed text differs from expected text.")
      }
    } else {
      comparison = .unavailable
    }

    return TextContentDiagnostics(
      availability: .available, comparison: comparison, displayedTextSource: sample.displayedTextSource,
      expectedText: sample.expectedText, actualDisplayedText: actual,
      expectedCharacterCount: sample.expectedText?.count, actualCharacterCount: actual.count)
  }

  private static func evaluateEllipsis(
    sample: TextDiagnosticSampleInput, content: TextContentDiagnostics,
    unavailable: inout [String], addSignal: (String, TextDiagnosticSignalSeverity, String) -> Void
  ) -> TextEllipsisDiagnostics {
    let expectedEllipsis = sample.expectedText.map { detectEllipsis(in: $0) != nil }
    let nativeReported = sample.nativeEllipsisReported

    if let actual = content.actualDisplayedText {
      let detected = detectEllipsis(in: actual)
      let kind: TextEllipsisKind = detected?.kind ?? (nativeReported == true ? .nativeReported : .none)
      let position: TextEllipsisPosition = detected?.position ?? (nativeReported == true ? .unknown : .none)
      let introduced: Bool?
      if nativeReported == true {
        introduced = true
      } else if detected != nil {
        introduced = sample.expectedText.map { actual != $0 && (expectedEllipsis == false || content.comparison == .truncated) }
      } else {
        introduced = false
      }
      if introduced == true {
        addSignal("ellipsis-introduced", .advisory, "Ellipsis (\(kind.rawValue), \(position.rawValue)) detected in displayed text.")
      }
      return TextEllipsisDiagnostics(
        availability: .available, kind: kind, position: position,
        detectedInDisplayedText: detected != nil, nativeReported: nativeReported,
        expectedContainsEllipsis: expectedEllipsis, introducedByTruncation: introduced)
    }

    if let nativeReported {
      if nativeReported {
        addSignal("ellipsis-introduced", .advisory, "Native backend reported ellipsis without supplying displayed text.")
      }
      return TextEllipsisDiagnostics(
        availability: .available,
        kind: nativeReported ? .nativeReported : .none,
        position: nativeReported ? .unknown : .none,
        detectedInDisplayedText: nil, nativeReported: nativeReported,
        expectedContainsEllipsis: expectedEllipsis, introducedByTruncation: nativeReported)
    }

    unavailable.append("ellipsis")
    return TextEllipsisDiagnostics(
      availability: .unavailable, kind: .unavailable, position: .unavailable,
      detectedInDisplayedText: nil, nativeReported: nil,
      expectedContainsEllipsis: expectedEllipsis, introducedByTruncation: nil)
  }

  private static func evaluateTruncation(
    node: ControlNodeDiagnostics, text: ControlDiagnosticText?,
    sample: TextDiagnosticSampleInput, content: TextContentDiagnostics, ellipsis: TextEllipsisDiagnostics,
    unavailable: inout [String], addSignal: (String, TextDiagnosticSignalSeverity, String) -> Void
  ) -> TextTruncationDiagnostics {
    let nativeTruncated = sample.displayedTextSource == .rendererLabel ? sample.nativeTruncated : text?.isTruncated
    if nativeTruncated == nil { unavailable.append("nativeTruncation") }

    let (visibleState, visibleSource): (TextVisibleContentState, TextVisibleContentSource)
    if let observed = sample.visibleContent {
      (visibleState, visibleSource) = (observed == .complete ? .complete : .incomplete, .callerObservation)
    } else if sample.displayedTextSource == .rendererLabel {
      // Renderer input alone cannot establish whether the native view clipped glyphs.
      (visibleState, visibleSource) = (.unavailable, .unavailable)
      unavailable.append("visibleContent")
    } else if content.comparison == .exactMatch {
      (visibleState, visibleSource) = (.complete, .displayedTextComparison)
    } else if content.comparison == .truncated || ellipsis.introducedByTruncation == true {
      (visibleState, visibleSource) = (.incomplete, .displayedTextComparison)
    } else if node.clipping.hasAnyClipping {
      (visibleState, visibleSource) = (.incomplete, .nodeClipping)
    } else {
      (visibleState, visibleSource) = (.unavailable, .unavailable)
      unavailable.append("visibleContent")
    }

    let conflict: TextTruncationConflict
    if let nativeTruncated, visibleState != .unavailable {
      if nativeTruncated && visibleState == .complete {
        conflict = .nativeTruncatedButVisibleContentComplete
        addSignal(
          "truncation-visible-content-conflict", .conflict,
          "Native control reported isTruncated == true while visible content is complete (diagnostic signal only; not an automatic failure).")
      } else if !nativeTruncated && visibleState == .incomplete {
        conflict = .nativeNotTruncatedButVisibleContentIncomplete
        addSignal(
          "truncation-visible-content-conflict", .conflict,
          "Native control reported isTruncated == false while visible content is incomplete/clipped (diagnostic signal only; not an automatic failure).")
      } else {
        conflict = .none
      }
    } else {
      conflict = .unavailable
    }

    let positiveClipMargins = text?.labelClipMargins.map {
      $0.top > floatTolerance || $0.right > floatTolerance || $0.bottom > floatTolerance || $0.left > floatTolerance
    }
    return TextTruncationDiagnostics(
      availability: (nativeTruncated != nil || visibleState != .unavailable) ? .available : .unavailable,
      nativeTruncated: nativeTruncated, visibleContent: visibleState, visibleContentSource: visibleSource,
      conflict: conflict, isAutomaticFailure: false,
      clippedByParent: node.clipping.clippedByParent, clippedByScrollViewport: node.clipping.clippedByScrollViewport,
      clippedBySelfOverflow: node.clipping.clippedBySelfOverflow, hasContentOverflow: node.clipping.hasContentOverflow,
      hasPositiveLabelClipMargins: positiveClipMargins,
      textTruncationFeatureSupport: node.featureSupport["textTruncation"])
  }

  private static func evaluateLineCount(
    text: ControlDiagnosticText?, sample: TextDiagnosticSampleInput,
    unavailable: inout [String], addSignal: (String, TextDiagnosticSignalSeverity, String) -> Void
  ) -> TextLineCountDiagnostics {
    let actual = text?.lineCount
    let limit = text?.lineLimit
    let expected = sample.expectedLineCount
    if actual == nil { unavailable.append("lineCount") }

    let delta = actual.flatMap { a in expected.map { a - $0 } }
    let matchesExpected = delta.map { $0 == 0 }
    let exceedsLimit = actual.flatMap { a in limit.flatMap { $0 > 0 ? a > $0 : nil } }

    if let actual, let expected, matchesExpected == false {
      addSignal("line-count-mismatch", .advisory, "Actual line count \(actual) differs from expected \(expected).")
    }
    if let actual, let limit, exceedsLimit == true {
      addSignal("line-count-exceeds-limit", .advisory, "Actual line count \(actual) exceeds lineLimit \(limit).")
    }
    return TextLineCountDiagnostics(
      availability: actual == nil ? .unavailable : .available,
      actual: actual, expected: expected, lineLimit: limit,
      delta: delta, matchesExpected: matchesExpected, exceedsLineLimit: exceedsLimit)
  }

  private static func evaluateBaseline(
    text: ControlDiagnosticText?, sample: TextDiagnosticSampleInput,
    unavailable: inout [String], addSignal: (String, TextDiagnosticSignalSeverity, String) -> Void
  ) -> TextBaselineDiagnostics {
    let first = finiteValue(text?.firstBaseline)
    let last = finiteValue(text?.lastBaseline)
    if first == nil { unavailable.append("firstBaseline") }
    if last == nil { unavailable.append("lastBaseline") }

    let span = first.flatMap { f in last.map { $0 - f } }
    let expectedFirst = finiteValue(sample.expectedFirstBaselinePt)
    let expectedLast = finiteValue(sample.expectedLastBaselinePt)
    let firstDelta = first.flatMap { f in expectedFirst.map { f - $0 } }
    let lastDelta = last.flatMap { l in expectedLast.map { l - $0 } }

    if let firstDelta, abs(firstDelta) > floatTolerance {
      addSignal("first-baseline-delta", .advisory, "First baseline differs from expected by \(firstDelta) pt.")
    }
    if let lastDelta, abs(lastDelta) > floatTolerance {
      addSignal("last-baseline-delta", .advisory, "Last baseline differs from expected by \(lastDelta) pt.")
    }
    return TextBaselineDiagnostics(
      availability: (first != nil || last != nil) ? .available : .unavailable,
      firstBaselinePt: first, lastBaselinePt: last, baselineSpanPt: span,
      expectedFirstBaselinePt: expectedFirst, expectedLastBaselinePt: expectedLast,
      firstBaselineDeltaPt: firstDelta, lastBaselineDeltaPt: lastDelta,
      ascentPt: finiteValue(text?.fontMetrics?.ascent),
      descentPt: finiteValue(text?.fontMetrics?.descent),
      lineHeightPt: finiteValue(text?.fontMetrics?.lineHeight))
  }

  // MARK: - Helpers

  private static func normalizedNonEmpty(_ value: String?) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    return trimmed
  }

  private static func finiteValue(_ value: Double?) -> Double? {
    guard let value, value.isFinite else { return nil }
    return value
  }

  private static func detectEllipsis(in text: String) -> (kind: TextEllipsisKind, position: TextEllipsisPosition)? {
    let token: String
    let kind: TextEllipsisKind
    if text.contains(unicodeEllipsis) { (token, kind) = (unicodeEllipsis, .unicodeEllipsis) }
    else if text.contains(asciiEllipsis) { (token, kind) = (asciiEllipsis, .asciiEllipsis) }
    else { return nil }

    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let atStart = trimmed.hasPrefix(token)
    let atEnd = trimmed.hasSuffix(token)
    let position: TextEllipsisPosition =
      (atEnd && !atStart) ? .tail
      : (atStart && !atEnd) ? .head
      : (trimmed == token ? .unknown : .middle)
    return (kind, position)
  }

  private static func isTruncatedText(actual: String, expected: String) -> Bool {
    guard actual != expected, !actual.isEmpty else { return false }
    if actual.count < expected.count && expected.hasPrefix(actual) { return true }
    for token in [unicodeEllipsis, asciiEllipsis] {
      guard let range = actual.range(of: token) else { continue }
      let head = String(actual[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
      let tail = String(actual[range.upperBound...]).trimmingCharacters(in: .whitespaces)
      if !head.isEmpty && tail.isEmpty, head.count < expected.count && expected.hasPrefix(head) { return true }
      if head.isEmpty && !tail.isEmpty, tail.count < expected.count && expected.hasSuffix(tail) { return true }
      if !head.isEmpty && !tail.isEmpty,
        head.count + tail.count < expected.count && expected.hasPrefix(head) && expected.hasSuffix(tail)
      {
        return true
      }
    }
    return false
  }
}
