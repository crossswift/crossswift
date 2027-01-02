import CoreGraphics
import Foundation

/// Expected build identities come from the build runner, independently of the capture.
public struct GalleryAcceptancePolicy: Codable, Sendable {
  public struct Rule: Codable, Sendable {
    public let centerPt, widthPt, heightPt, lineCenterPt: Double?
    public let representativeColor: Int?
    public let expectedText: String?
    public let expectedLineCount, visibleBands: Int?
    public let shortened: Bool?
  }

  public let schemaVersion: Int
  public let pageID: String?
  public let platform, backend, appearance, activity: String
  public let scale: Double
  public let sourceRevision: String
  public let build: GalleryHostBuildMetadata
  public let referenceHashes: [String: String]?
  public let allowSimulatedReference: Bool
  public let centerPt: Double
  public let samples: [String: Rule]

  public func blockers(host: GalleryHostEvidenceReport, manifest: GalleryPageManifest) -> [String] {
    var issues = Set(GalleryPreflight.evaluate(host, backend: backend, activity: activity, scale: scale))
    let names = ["windows": ("winUi3", "WinUI3"), "linux": ("native", "GTK4")]
    if schemaVersion != 1 || names[platform]?.0 != backend || !["light","dark"].contains(appearance)
      || !["active","inactive"].contains(activity) || !scale.isFinite || scale <= 0
      || !centerPt.isFinite || centerPt < 0 {
      issues.insert("policy-invalid")
    }
    let ids = Set(manifest.cells.map(\.id))
    for (id, rule) in samples {
      if !ids.contains(id) { issues.insert("sample-missing." + id) }
      if [rule.centerPt, rule.widthPt, rule.heightPt, rule.lineCenterPt].compactMap({ $0 })
        .contains(where: { !$0.isFinite || $0 < 0 })
        || !(0...255).contains(rule.representativeColor ?? 0)
        || (rule.expectedLineCount ?? 1) < 1 || (rule.visibleBands ?? 1) < 1 {
        issues.insert("rule-invalid." + id)
      }
    }
    if let pageID, pageID != manifest.pageID { issues.insert("page-id-mismatch") }
    if manifest.appearance != appearance { issues.insert("appearance-mismatch") }
    if manifest.displayScale != scale { issues.insert("manifest-scale-mismatch") }
    if host.activity.isSimulated != false { issues.insert("real-activity-required") }
    if host.frames.count != 3 { issues.insert("frame-count") }
    for frame in host.frames {
      if frame.os?.platform != platform { issues.insert("platform-mismatch") }
      if frame.backendName != names[platform]?.1 { issues.insert("backend-name-mismatch") }
      if frame.brightness != appearance { issues.insert("brightness-mismatch") }
      if frame.windowActive != (activity == "active") { issues.insert("window-state-mismatch") }
      if frame.captureSource != "directSnapshot" { issues.insert("direct-snapshot-required") }
      if frame.hostSchemaVersion != GalleryHostEvidence.supportedHostSchemaVersion || frame.frameReadiness.status == .missing {
        issues.insert("incomplete-host-evidence")
      }
      if frame.sourceRevision != sourceRevision || frame.build != build {
        issues.insert("build-mismatch")
      }
    }
    if sourceRevision.count != 40 || build.nativeAPIRevision?.count != 40
      || build.coreRevision?.count != 40 || build.binarySHA256?.count != 64
      || build.sourceSHA256?.count != 64 {
      issues.insert("build-pin-incomplete")
    }
    return issues.sorted()
  }
}

public enum GalleryVerdict: String, Codable, Sendable {
  case passed, failed, unverified, notRequested
  static func combine(_ values: [Self]) -> Self {
    if values.contains(.failed) { return .failed }
    if values.contains(.unverified) { return .unverified }
    return values.contains(.passed) ? .passed : .notRequested
  }
  static func check(_ value: Double?, limit: Double?) -> Self {
    guard let limit else { return .notRequested }
    guard let value, value.isFinite else { return .unverified }
    return abs(value) <= limit + 1e-9 ? .passed : .failed
  }
}

/// Opt-in, static labels only. This records the string supplied to the native control.
/// A native host may subsequently clip it. No screenshot text is inferred.
public struct GalleryLabelEvidence: Codable, Sendable {
  public struct Label: Codable, Sendable {
    public let display: String
    public let shortened: Bool
    public let nativeTruncated: Bool?
  }
  public let pid: Int
  public let labels: [String: Label]
}

/// Zero-based grapheme offsets in the submitted label, excluding line separators.
/// Emit ranges only when hard breaks account for the reported lines and all ink bands.
/// An empty paragraph keeps its logical line index and has no ink-band index.
public struct GalleryLabelRange: Codable, Equatable, Sendable {
  public let logicalLine, start, endExclusive: Int
  public let inkBand, ellipsisOffset: Int?

  public static func resolve(_ label: String, nativeLines: Int?, visibleBands: Int) -> [Self]? {
    let paragraphs = label.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard paragraphs.count == nativeLines,
      paragraphs.filter({ !$0.allSatisfy(\.isWhitespace) }).count == visibleBands else { return nil }
    var offset = 0
    var band = 0
    return paragraphs.enumerated().map { index, part in
      let empty = part.allSatisfy(\.isWhitespace)
      if !empty { band += 1 }
      let end = offset + part.count
      let ellipsis = part.firstIndex(of: "…").map { offset + part.distance(from: part.startIndex, to: $0) }
      defer { offset = end + 1 }
      return Self(logicalLine: index + 1, start: offset, endExclusive: end,
                  inkBand: empty ? nil : band, ellipsisOffset: ellipsis)
    }
  }
}

public struct GalleryCellAcceptance: Codable, Sendable {
  public let id: String
  public let labelContent, nativeLineCount: GalleryVerdict
  public let position, size, color, linePosition, content, verdict: GalleryVerdict
  public let pixelStatus: GalleryPixelComparisonStatus
  public let changedPixels: Int?
  public let geometry: GalleryGeometryComparison?
  public let representativeColorDelta: Int?
  public let lines: [GalleryTextLineComparison]
  public let text: TextNodeDiagnostics?
  public let shortened: Bool?
  public let submittedLineRanges: [GalleryLabelRange]?
  public let layoutPrefixCharacters: Int?
  public let nativeTruncated: Bool?
  public let truncationFlagConflict: Bool?
  public let maskedLineFailure: Bool
}

public enum GalleryAcceptance {
  public static func evaluate(
    comparison: GalleryPageComparison, lines: [GalleryTextLineComparison],
    policy: GalleryAcceptancePolicy, diagnostics: ControlDiagnosticsReport,
    labels: GalleryLabelEvidence?
  ) -> [GalleryCellAcceptance] {
    let bands = Dictionary(grouping: lines, by: \.cellID)
    // ProbeApp centers the chart in its host. Resolve labels by measured bounds,
    // never by a transient node ID or traversal order across captures.
    let root = diagnostics.host.boundsInRoot
    return comparison.cells.map { cell in
      let rule = policy.samples[cell.id]
      let box = cell.target.cellRectPt
      let candidates = diagnostics.nodes.filter { node in
        guard let root, let rect = node.boundsInRoot, node.valid, node.mounted, node.isVisible,
          node.kind == "Text", node.text?.isSecure == false else { return false }
        let x = rect.x + rect.width/2 - root.x - (root.width - comparison.canvasWidthPt)/2
        let y = rect.y + rect.height/2 - root.y - (root.height - comparison.canvasHeightPt)/2
        return x >= box.x && x < box.x + box.width && y >= box.y && y < box.y + box.height
      }
      let node = candidates.count == 1 ? candidates.first : nil
      let label = node.flatMap { labels?.labels[String($0.nodeID)] }
      let text = node.map {
        TextDiagnostics.evaluate(node: $0, sample: .init(
          sampleID: cell.id, expectedText: rule?.expectedText, actualDisplayedText: label?.display,
          displayedTextSource: .rendererLabel, nativeTruncated: label?.nativeTruncated,
          expectedLineCount: rule?.expectedLineCount))
      }
      let geometry = cell.geometryComparison
      let limit = rule?.centerPt ?? policy.centerPt
      let position: GalleryVerdict = cell.reference.isMeasurable && cell.target.isMeasurable
        ? .combine([.check(geometry?.centerOffsetXPtDelta, limit: limit),
                    .check(geometry?.centerOffsetYPtDelta, limit: limit)]) : .unverified
      let size = GalleryVerdict.combine([
        .check(geometry?.widthPtDelta, limit: rule?.widthPt),
        .check(geometry?.heightPtDelta, limit: rule?.heightPt)])
      let delta = cell.colorComparison.representativeColorDelta?.maxAbsoluteDelta
      let color = GalleryVerdict.check(delta.map(Double.init), limit: rule?.representativeColor.map(Double.init))
      let rows = bands[cell.id] ?? []
      var linePosition = GalleryVerdict.notRequested
      if let tolerance = rule?.lineCenterPt ?? (rule?.visibleBands == nil ? nil : limit) {
        if rows.isEmpty || rows.contains(where: { $0.centerDeltaPt == nil })
          || (rule?.visibleBands.map { $0 != rows.count } ?? false) {
          linePosition = .unverified
        } else {
          linePosition = .combine(rows.map { .check($0.centerDeltaPt, limit: tolerance) })
        }
      }
      var checks = [GalleryVerdict]()
      if let expected = rule?.expectedText {
        checks.append(label.map { $0.display == expected ? .passed : .failed } ?? .unverified)
      }
      if let expected = rule?.shortened {
        checks.append(label.map { $0.shortened == expected ? .passed : .failed } ?? .unverified)
      }
      let labelContent = GalleryVerdict.combine(checks)
      let nativeLineCount: GalleryVerdict
      if let expected = rule?.expectedLineCount {
        nativeLineCount = node?.text?.lineCount.map { $0 == expected ? .passed : .failed } ?? .unverified
      } else {
        nativeLineCount = .notRequested
      }
      let content = GalleryVerdict.combine([labelContent, nativeLineCount])
      let conflict = label.flatMap { observed in observed.nativeTruncated.map { $0 != observed.shortened } }
      let masked = geometry.map { abs($0.centerOffsetXPtDelta) <= limit + 1e-9 } == true
        && linePosition == .failed
      return GalleryCellAcceptance(
        id: cell.id, labelContent: labelContent, nativeLineCount: nativeLineCount,
        position: position, size: size, color: color, linePosition: linePosition,
        content: content, verdict: .combine([position, size, color, linePosition, content]),
        pixelStatus: cell.pixelComparisonStatus, changedPixels: cell.pixelDifference?.changedPixels,
        geometry: geometry, representativeColorDelta: delta, lines: rows, text: text,
        shortened: label?.shortened,
        submittedLineRanges: label.flatMap {
          GalleryLabelRange.resolve($0.display, nativeLines: node?.text?.lineCount,
                                    visibleBands: rows.filter { $0.targetLeftPt != nil }.count)
        },
        layoutPrefixCharacters: label.map { $0.display.count - ($0.shortened && $0.display.hasSuffix("…") ? 1 : 0) },
        nativeTruncated: label?.nativeTruncated, truncationFlagConflict: conflict, maskedLineFailure: masked)
    }
  }
}
