import Foundation

// MARK: - Errors & Schema

/// Input, filesystem safety, or cross-validation errors emitted by `GalleryMatrix` (CLI exit code 2).
public enum GalleryMatrixError: Error, Equatable, Sendable, CustomStringConvertible {
  case invalidPath(role: String, path: String, reason: String)
  case pathTraversalRejected(role: String, path: String)
  case symlinkRejected(role: String, path: String)
  case missingPath(role: String, path: String)
  case unexpectedFileType(role: String, path: String, expected: String)
  case emptyReferenceDirectory(path: String)
  case unreadableFile(role: String, path: String, detail: String)
  case invalidJSON(role: String, path: String, detail: String)
  case invalidReferenceManifest(file: String, detail: String)
  case reportMismatch(detail: String)

  public var code: String {
    switch self {
    case .invalidPath: return "invalid-path"
    case .pathTraversalRejected: return "path-traversal-rejected"
    case .symlinkRejected: return "symlink-rejected"
    case .missingPath: return "missing-path"
    case .unexpectedFileType: return "unexpected-file-type"
    case .emptyReferenceDirectory: return "empty-reference-directory"
    case .unreadableFile: return "unreadable-file"
    case .invalidJSON: return "invalid-json"
    case .invalidReferenceManifest: return "invalid-reference-manifest"
    case .reportMismatch: return "report-mismatch"
    }
  }

  public var description: String {
    switch self {
    case .invalidPath(let r, let p, let reason): return "[\(code)] Invalid \(r) path '\(p)': \(reason)"
    case .pathTraversalRejected(let r, let p): return "[\(code)] Path traversal rejected for \(r): '\(p)'"
    case .symlinkRejected(let r, let p): return "[\(code)] Symbolic link rejected for \(r): '\(p)'"
    case .missingPath(let r, let p): return "[\(code)] Missing \(r) path: '\(p)'"
    case .unexpectedFileType(let r, let p, let e): return "[\(code)] Expected \(r) '\(p)' to be a \(e)"
    case .emptyReferenceDirectory(let p): return "[\(code)] Reference directory has no *-manifest.json files: '\(p)'"
    case .unreadableFile(let r, let p, let d): return "[\(code)] Failed to read \(r) '\(p)': \(d)"
    case .invalidJSON(let r, let p, let d): return "[\(code)] Invalid \(r) JSON '\(p)': \(d)"
    case .invalidReferenceManifest(let f, let d): return "[\(code)] Invalid reference manifest '\(f)': \(d)"
    case .reportMismatch(let d): return "[\(code)] Report cross-validation failed: \(d)"
    }
  }
}

/// Independent strict evidence admissibility and credible-pass classification for one matrix row.
public struct GalleryMatrixRowStrictEvidence: Codable, Equatable, Hashable, Sendable {
  public let rawPassed: Bool
  public let sameScale: Bool
  public let completePixels: Bool
  public let noUnverifiedItems: Bool
  public let windowActivityValidAndConsistent: Bool
  public let windowActivityMatchKind: GalleryWindowActivityMatchKind
  public let isRealMatch: Bool
  public let isSimulatedMatch: Bool
  public let isStrictlyAdmissible: Bool
  public let strictCrediblePassed: Bool
  public let strictRealMatchPassed: Bool
  public let strictSimulatedMatchPassed: Bool
  public let disqualificationReasons: [String]
}

/// Aggregate strict acceptance metrics across all rows of a `GalleryMatrixReport`,
/// explicitly separating raw passes from strictly admissible credible passes and real vs simulated matches.
public struct GalleryMatrixStrictEvidenceSummary: Codable, Equatable, Hashable, Sendable {
  public let totalRows: Int
  public let rawPassedRows: Int
  public let exactPassedRows: Int
  public let sameScaleRows: Int
  public let completePixelRows: Int
  public let noUnverifiedItemRows: Int
  public let validWindowActivityRows: Int
  public let realMatchWindowActivityRows: Int
  public let simulatedMatchWindowActivityRows: Int
  public let mismatchedWindowActivityRows: Int
  public let missingWindowActivityRows: Int
  public let invalidWindowActivityRows: Int
  public let strictAdmissibleRows: Int
  public let strictAdmissibleRealMatchRows: Int
  public let strictAdmissibleSimulatedMatchRows: Int
  public let strictCrediblePassedRows: Int
  public let strictRealMatchPassedRows: Int
  public let strictSimulatedMatchPassedRows: Int

  public init(rows: [GalleryMatrixRow]) {
    var rawPassedRows = 0
    var exactPassedRows = 0
    var sameScaleRows = 0
    var completePixelRows = 0
    var noUnverifiedItemRows = 0
    var validWindowActivityRows = 0
    var realMatchWindowActivityRows = 0
    var simulatedMatchWindowActivityRows = 0
    var mismatchedWindowActivityRows = 0
    var missingWindowActivityRows = 0
    var invalidWindowActivityRows = 0
    var strictAdmissibleRows = 0
    var strictAdmissibleRealMatchRows = 0
    var strictAdmissibleSimulatedMatchRows = 0
    var strictCrediblePassedRows = 0
    var strictRealMatchPassedRows = 0
    var strictSimulatedMatchPassedRows = 0

    for row in rows {
      let ev = row.strictEvidence
      if ev.rawPassed { rawPassedRows += 1 }
      if row.exactPassed { exactPassedRows += 1 }
      if ev.sameScale { sameScaleRows += 1 }
      if ev.completePixels { completePixelRows += 1 }
      if ev.noUnverifiedItems { noUnverifiedItemRows += 1 }
      if ev.windowActivityValidAndConsistent { validWindowActivityRows += 1 }
      switch ev.windowActivityMatchKind {
      case .realMatch:
        realMatchWindowActivityRows += 1
      case .simulatedMatch:
        simulatedMatchWindowActivityRows += 1
      case .mismatched:
        mismatchedWindowActivityRows += 1
      case .missing:
        missingWindowActivityRows += 1
      case .invalid:
        invalidWindowActivityRows += 1
      }
      if ev.isStrictlyAdmissible {
        strictAdmissibleRows += 1
        if ev.isRealMatch { strictAdmissibleRealMatchRows += 1 }
        if ev.isSimulatedMatch { strictAdmissibleSimulatedMatchRows += 1 }
      }
      if ev.strictCrediblePassed { strictCrediblePassedRows += 1 }
      if ev.strictRealMatchPassed { strictRealMatchPassedRows += 1 }
      if ev.strictSimulatedMatchPassed { strictSimulatedMatchPassedRows += 1 }
    }

    self.totalRows = rows.count
    self.rawPassedRows = rawPassedRows
    self.exactPassedRows = exactPassedRows
    self.sameScaleRows = sameScaleRows
    self.completePixelRows = completePixelRows
    self.noUnverifiedItemRows = noUnverifiedItemRows
    self.validWindowActivityRows = validWindowActivityRows
    self.realMatchWindowActivityRows = realMatchWindowActivityRows
    self.simulatedMatchWindowActivityRows = simulatedMatchWindowActivityRows
    self.mismatchedWindowActivityRows = mismatchedWindowActivityRows
    self.missingWindowActivityRows = missingWindowActivityRows
    self.invalidWindowActivityRows = invalidWindowActivityRows
    self.strictAdmissibleRows = strictAdmissibleRows
    self.strictAdmissibleRealMatchRows = strictAdmissibleRealMatchRows
    self.strictAdmissibleSimulatedMatchRows = strictAdmissibleSimulatedMatchRows
    self.strictCrediblePassedRows = strictCrediblePassedRows
    self.strictRealMatchPassedRows = strictRealMatchPassedRows
    self.strictSimulatedMatchPassedRows = strictSimulatedMatchPassedRows
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted { formatting.insert(.prettyPrinted) }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }
}

/// One row of the cross-platform coverage matrix (one cell per reference page/appearance,
/// or a page-level failure row for batch failures without a valid reference manifest).
public struct GalleryMatrixRow: Equatable, Sendable {
  public let pageID, templateID, platform, appearance, cellID: String
  public let row, column: Int?
  public let controlKind, style, variant, state, title: String
  public let planIDs: [String]
  public let sourceManifest, comparisonReport, pageStatus, rowStatus: String
  public let windowActivityStatus, referenceWindowActivity, targetWindowActivity: String
  public let referenceScale, targetScale: Double?
  public let geometryMeasured: Bool
  public let maxBoundsDeltaPt: Double?
  public let referenceRepresentativeColor, targetRepresentativeColor: String
  public let representativeColorDelta, maxColorDelta: Int?
  public let pixelComparisonStatus: String
  public let pixelVerified: Bool
  public let changedPixels, maxPixelChannelDelta: Int?
  public let meanPixelChannelDelta: Double?
  public let exactPassed, behaviorVerified: Bool
  public let reasons: [String]
  public let strictEvidence: GalleryMatrixRowStrictEvidence
}

/// Cross-platform parity matrix. Static geometry/pixel evidence never implies behavioral verification (`behaviorVerified == false`).
public struct GalleryMatrixReport: Equatable, Sendable {
  public let rows: [GalleryMatrixRow]
  public let strictEvidenceSummary: GalleryMatrixStrictEvidenceSummary

  public init(rows: [GalleryMatrixRow]) {
    self.rows = rows
    self.strictEvidenceSummary = GalleryMatrixStrictEvidenceSummary(rows: rows)
  }

  public func csvString() -> String {
    ([GalleryMatrix.csvHeaders.joined(separator: ",")] + rows.map(GalleryMatrix.formatCSVRow))
      .joined(separator: "\r\n") + "\r\n"
  }
  public func csvData() -> Data { Data(csvString().utf8) }
}

// MARK: - Matrix Builder

public enum GalleryMatrix {
  /// Original 36 CSV columns preserved in exact legacy order and semantics.
  public static let legacyCSVHeaders: [String] = [
    "page_id", "template_id", "platform", "appearance",
    "cell_id", "row", "column", "control_kind", "style", "variant", "state", "title",
    "plan_ids", "source_manifest", "comparison_report", "page_status", "row_status",
    "window_activity_status", "reference_window_activity", "target_window_activity",
    "reference_scale", "target_scale", "geometry_measured", "max_bounds_delta_pt",
    "reference_representative_color", "target_representative_color",
    "representative_color_delta", "max_color_delta",
    "pixel_comparison_status", "pixel_verified",
    "changed_pixels", "max_pixel_channel_delta", "mean_pixel_channel_delta",
    "exact_passed", "behavior_verified", "reasons",
  ]

  /// Appended strict acceptance columns separating raw passes from strictly admissible credible evidence
  /// and disclosing real matches vs simulated matches.
  public static let strictEvidenceCSVHeaders: [String] = [
    "raw_passed", "strict_same_scale", "strict_complete_pixels", "strict_no_unverified_items",
    "strict_window_activity_valid", "window_activity_match_kind",
    "strict_admissible", "strict_credible_passed",
    "strict_real_match_passed", "strict_simulated_match_passed",
    "strict_disqualification_reasons",
  ]

  public static let csvHeaders: [String] = legacyCSVHeaders + strictEvidenceCSVHeaders

  public static func build(
    referenceDirectoryPath: String, batchReportPath: String, reportDirectoryPath: String
  ) throws -> GalleryMatrixReport {
    try execute(
      refPath: try validateRawPath(referenceDirectoryPath, role: "reference"),
      batchPath: try validateRawPath(batchReportPath, role: "batch"),
      reportPath: try validateRawPath(reportDirectoryPath, role: "report"))
  }

  public static func build(
    referenceDirectory: URL, batchReport: URL, reportDirectory: URL
  ) throws -> GalleryMatrixReport {
    try execute(
      refPath: try validateFileURL(referenceDirectory, role: "reference"),
      batchPath: try validateFileURL(batchReport, role: "batch"),
      reportPath: try validateFileURL(reportDirectory, role: "report"))
  }

  public static func csvData(
    referenceDirectoryPath: String, batchReportPath: String, reportDirectoryPath: String
  ) throws -> Data {
    try build(
      referenceDirectoryPath: referenceDirectoryPath,
      batchReportPath: batchReportPath,
      reportDirectoryPath: reportDirectoryPath).csvData()
  }

  /// Formats one RFC 4180 CSV field, neutralizing spreadsheet formula prefixes on text fields.
  public static func formatCSVField(_ value: String, isNumeric: Bool = false) -> String {
    let safe = isNumeric ? value : neutralizeFormula(value)
    if safe.utf8.contains(where: { $0 == 0x2C || $0 == 0x22 || $0 == 0x0D || $0 == 0x0A }) {
      return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    return safe
  }

  private struct ReferenceEntry { let fileName: String; let manifest: GalleryPageManifest }

  private static func execute(refPath: String, batchPath: String, reportPath: String) throws -> GalleryMatrixReport {
    let refDir = try requireItem(atPath: refPath, type: .typeDirectory, role: "reference")
    let batchFile = try requireItem(atPath: batchPath, type: .typeRegular, role: "batch")
    let reportDir = try requireItem(atPath: reportPath, type: .typeDirectory, role: "report")

    let batch = try loadBatchReport(atPath: batchFile)
    let (batchByPageID, batchWithoutPageID) = try indexBatchPages(batch.pages)
    let accountedInvalid = Set(batch.pages.filter { $0.status == .invalidManifest }.compactMap { $0.reference?.manifestFile })
    let refByPageID = try scanReferenceDirectory(canonicalDir: refDir, rawPath: refPath, accountedInvalid: accountedInvalid)

    var rows: [GalleryMatrixRow] = []
    var consumed: Set<String> = []
    let comparedStatuses: Set<GalleryBatchPageStatus> = [
      .passed, .pixelDiff, .unverifiedSameScale, .windowActivityMismatch, .crossScalePixelUnverified,
    ]

    for pageID in refByPageID.keys.sorted() {
      let refEntries = refByPageID[pageID] ?? []
      let bp = batchByPageID[pageID]
      if bp != nil { consumed.insert(pageID) }

      if refEntries.count > 1 {
        if let bp, bp.status != .duplicatePageID || bp.comparison != nil || bp.passed {
          throw GalleryMatrixError.reportMismatch(detail: "duplicate reference manifests for '\(pageID)' conflict with batch status '\(bp.status.rawValue)'")
        }
        let dupReason = "duplicate-reference-manifest(\(refEntries.map(\.fileName).joined(separator: ",")))"
        let pageStatus = bp?.status.rawValue ?? "missing-in-batch"
        let reasons = deduplicate([dupReason] + (bp?.reasons ?? ["missing-in-batch"]))
        for ref in refEntries {
          rows.append(contentsOf: ref.manifest.cells.map {
            makeRow(manifest: ref.manifest, source: ref.fileName, cell: $0, bp: bp,
              pageStatus: pageStatus, rowStatus: GalleryBatchPageStatus.duplicatePageID.rawValue, reasons: reasons)
          })
        }
        continue
      }

      guard let ref = refEntries.first else { continue }
      guard let bp else {
        rows.append(contentsOf: ref.manifest.cells.map {
          makeRow(manifest: ref.manifest, source: ref.fileName, cell: $0, bp: nil,
            pageStatus: "missing-in-batch", rowStatus: "missing-in-batch", reasons: ["missing-in-batch"])
        })
        continue
      }

      if let v = bp.templateID, v != ref.manifest.templateID { throw GalleryMatrixError.reportMismatch(detail: "page '\(pageID)' templateID mismatch") }
      if let v = bp.platform, v != ref.manifest.platform { throw GalleryMatrixError.reportMismatch(detail: "page '\(pageID)' platform mismatch") }
      if let v = bp.appearance, v != ref.manifest.appearance { throw GalleryMatrixError.reportMismatch(detail: "page '\(pageID)' appearance mismatch") }

      if let digest = bp.comparison {
        let cmp = try loadComparison(reportFile: digest.reportFile, reportDir: reportDir)
        try validateComparison(cmp, digest: digest, bp: bp, manifest: ref.manifest)
        for (refCell, cmpCell) in zip(ref.manifest.cells, cmp.cells) {
          rows.append(makeRow(manifest: ref.manifest, source: ref.fileName, cell: refCell, bp: bp,
            compared: (digest, cmp, cmpCell)))
        }
      } else {
        if bp.passed || comparedStatuses.contains(bp.status) {
          throw GalleryMatrixError.reportMismatch(detail: "page '\(pageID)' status '\(bp.status.rawValue)' requires comparison report")
        }
        let reasons = bp.reasons.isEmpty ? [bp.status.rawValue] : deduplicate(bp.reasons)
        rows.append(contentsOf: ref.manifest.cells.map {
          makeRow(manifest: ref.manifest, source: ref.fileName, cell: $0, bp: bp,
            pageStatus: bp.status.rawValue, rowStatus: bp.status.rawValue, reasons: reasons)
        })
      }
    }

    let extraPages = batchByPageID.keys.sorted().filter { !consumed.contains($0) }.compactMap { batchByPageID[$0] }
      + batchWithoutPageID.sorted(by: batchFailureSortOrder)
    for bp in extraPages {
      let allowed = bp.status == .missingInReference || bp.status == .invalidManifest
        || bp.status == .orphanFrames || (bp.status == .duplicatePageID && bp.reference == nil)
      guard !bp.passed, bp.comparison == nil, allowed else {
        throw GalleryMatrixError.reportMismatch(detail: "batch page '\(bp.pageID ?? "<unnamed>")' ('\(bp.status.rawValue)') missing from reference directory")
      }
      rows.append(makeRow(manifest: nil, source: nil, cell: nil, bp: bp,
        pageStatus: bp.status.rawValue, rowStatus: bp.status.rawValue,
        reasons: bp.reasons.isEmpty ? [bp.status.rawValue] : deduplicate(bp.reasons)))
    }
    return GalleryMatrixReport(rows: rows)
  }

  // MARK: - Loading & Strict Cross-Validation

  private static func loadBatchReport(atPath path: String) throws -> GalleryBatchReport {
    let data: Data
    do { data = try Data(contentsOf: URL(fileURLWithPath: path)) }
    catch { throw GalleryMatrixError.unreadableFile(role: "batch", path: path, detail: "\(error)") }
    let batch: GalleryBatchReport
    do { batch = try GalleryBatchReport.decode(from: data) }
    catch { throw GalleryMatrixError.invalidJSON(role: "batch", path: path, detail: "\(error)") }
    guard batch.schemaVersion == GalleryBatchReport.currentSchemaVersion else {
      throw GalleryMatrixError.reportMismatch(detail: "unsupported batch schemaVersion \(batch.schemaVersion)")
    }
    guard batch.summary.totalPages == batch.pages.count else {
      throw GalleryMatrixError.reportMismatch(detail: "batch summary.totalPages (\(batch.summary.totalPages)) != pages.count (\(batch.pages.count))")
    }
    return batch
  }

  private static func indexBatchPages(_ pages: [GalleryBatchPageResult]) throws -> ([String: GalleryBatchPageResult], [GalleryBatchPageResult]) {
    var byID: [String: GalleryBatchPageResult] = [:], withoutID: [GalleryBatchPageResult] = []
    for page in pages {
      if let id = page.pageID {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          throw GalleryMatrixError.reportMismatch(detail: "batch report contains blank pageID")
        }
        guard byID[id] == nil else { throw GalleryMatrixError.reportMismatch(detail: "duplicate pageID '\(id)' in batch report") }
        byID[id] = page
      } else {
        guard !page.passed, page.comparison == nil else {
          throw GalleryMatrixError.reportMismatch(detail: "batch page without pageID cannot pass or carry comparison")
        }
        withoutID.append(page)
      }
    }
    return (byID, withoutID)
  }

  private static func scanReferenceDirectory(
    canonicalDir: String, rawPath: String, accountedInvalid: Set<String>
  ) throws -> [String: [ReferenceEntry]] {
    let entries: [String]
    do { entries = try FileManager.default.contentsOfDirectory(atPath: canonicalDir).sorted() }
    catch { throw GalleryMatrixError.unreadableFile(role: "reference", path: rawPath, detail: "\(error)") }
    let dirURL = URL(fileURLWithPath: canonicalDir, isDirectory: true)
    var byPageID: [String: [ReferenceEntry]] = [:], foundAny = false

    for entry in entries {
      guard !entry.isEmpty, entry != ".", entry != "..", !entry.contains("/"), !entry.contains("\\") else {
        throw GalleryMatrixError.pathTraversalRejected(role: "reference", path: entry)
      }
      let childPath = dirURL.appendingPathComponent(entry).path
      let childType = try itemType(atPath: childPath, role: "reference")
      if childType == .typeSymbolicLink { throw GalleryMatrixError.symlinkRejected(role: "reference", path: childPath) }
      let resolved = canonicalPath(childPath)
      guard isPath(resolved, inside: canonicalDir) else {
        throw GalleryMatrixError.pathTraversalRejected(role: "reference", path: childPath)
      }
      guard entry.hasSuffix(GalleryBatch.manifestSuffix) else { continue }
      foundAny = true
      guard childType == .typeRegular else {
        throw GalleryMatrixError.unexpectedFileType(role: "reference", path: childPath, expected: "regular file")
      }
      do {
        let manifest = try GalleryPageManifest.decode(from: try Data(contentsOf: URL(fileURLWithPath: resolved)))
        try manifest.validate()
        byPageID[manifest.pageID, default: []].append(ReferenceEntry(fileName: entry, manifest: manifest))
      } catch {
        if accountedInvalid.contains(entry) { continue }
        throw GalleryMatrixError.invalidReferenceManifest(file: entry, detail: "\(error)")
      }
    }
    guard foundAny else { throw GalleryMatrixError.emptyReferenceDirectory(path: rawPath) }
    return byPageID
  }

  private static func loadComparison(reportFile: String, reportDir: String) throws -> GalleryPageComparison {
    let trimmed = reportFile.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed == reportFile, reportFile != ".", reportFile != "..",
      !reportFile.utf8.contains(0), !reportFile.contains("/"), !reportFile.contains("\\")
    else { throw GalleryMatrixError.pathTraversalRejected(role: "reportFile", path: reportFile) }

    let childPath = URL(fileURLWithPath: reportDir, isDirectory: true).appendingPathComponent(reportFile).path
    let resolved = try requireItem(atPath: childPath, type: .typeRegular, role: "reportFile")
    let parent = stripTrailingSlashes(URL(fileURLWithPath: resolved).deletingLastPathComponent().standardizedFileURL.path)
    guard parent == reportDir else { throw GalleryMatrixError.pathTraversalRejected(role: "reportFile", path: reportFile) }
    let data: Data
    do { data = try Data(contentsOf: URL(fileURLWithPath: resolved)) }
    catch { throw GalleryMatrixError.unreadableFile(role: "reportFile", path: resolved, detail: "\(error)") }
    do { return try JSONDecoder().decode(GalleryPageComparison.self, from: data) }
    catch { throw GalleryMatrixError.invalidJSON(role: "reportFile", path: resolved, detail: "\(error)") }
  }

  private static func validateComparison(
    _ cmp: GalleryPageComparison, digest: GalleryBatchPageComparisonDigest,
    bp: GalleryBatchPageResult, manifest m: GalleryPageManifest
  ) throws {
    func check(_ ok: Bool, _ msg: String) throws {
      if !ok { throw GalleryMatrixError.reportMismatch(detail: "page '\(m.pageID)': \(msg)") }
    }
    let sameScale = cmp.pixelComparisonStatus == .compared
    let declaredBG = GalleryRGB(hex: m.backgroundHex)
    try check(cmp.schemaVersion == 1, "unsupported comparison schemaVersion \(cmp.schemaVersion)")
    try check(cmp.pageID == m.pageID && cmp.templateID == m.templateID && cmp.appearance == m.appearance, "identity/appearance mismatch")
    try check(cmp.canvasWidthPt == m.canvasWidthPt && cmp.canvasHeightPt == m.canvasHeightPt, "canvas size mismatch")
    try check(cmp.cells.count == m.cells.count && cmp.summary.totalCells == m.cells.count, "cell count mismatch")
    try check(digest.pixelComparisonStatus == cmp.pixelComparisonStatus && digest.sameScale == sameScale && digest.pixelVerified == sameScale, "digest scale/status mismatch")
    try check(digest.passed == cmp.passed && digest.summary == cmp.summary, "digest summary/passed mismatch")
    try check(digest.referenceScale == cmp.referenceScale && digest.targetScale == cmp.targetScale, "digest scale mismatch")
    try check(digest.changedPixels == cmp.pixelDifference?.changedPixels && digest.sumCellChangedPixels == cmp.summary.totalChangedPixels, "digest pixel totals mismatch")

    if sameScale {
      guard let whole = cmp.pixelDifference, let cellTotal = cmp.summary.totalChangedPixels, whole.changedPixels >= cellTotal else {
        throw GalleryMatrixError.reportMismatch(detail: "page '\(m.pageID)': missing or inconsistent same-scale pixelDifference")
      }
      let expectedMax = max(whole.maximumChannelDelta, cmp.summary.maxPixelChannelDelta ?? 0)
      try check(digest.outsideComparedCellsChangedPixels == whole.changedPixels - cellTotal && digest.maxPixelChannelDelta == expectedMax, "digest outside/max delta mismatch")
      try check(cmp.cells.compactMap { $0.pixelDifference?.changedPixels }.reduce(0, +) == cellTotal, "cell changed pixel sum mismatch")
    } else {
      try check(cmp.pixelDifference == nil && !cmp.passed && digest.changedPixels == nil && digest.sumCellChangedPixels == nil && digest.outsideComparedCellsChangedPixels == nil && digest.maxPixelChannelDelta == nil, "cross-scale comparison must skip pixels and cannot pass")
    }
    if bp.passed {
      try check(bp.status == .passed && sameScale && cmp.passed && bp.windowActivity?.isInconsistent != true, "batch page claims passed despite failure or activity mismatch")
    }
    for (idx, (r, c)) in zip(m.cells, cmp.cells).enumerated() {
      let expectedRect = GalleryRect(x: r.xPt, y: r.yPt, width: r.widthPt, height: r.heightPt)
      try check(c.id == r.id && c.reference.id == r.id && c.target.id == r.id && c.row == r.row && c.column == r.column, "cell[\(idx)] id/order mismatch")
      try check(c.reference.cellRectPt == expectedRect && c.target.cellRectPt == expectedRect, "cell '\(r.id)' logical rect mismatch")
      try check(c.reference.declaredBackground == declaredBG && c.target.declaredBackground == declaredBG, "cell '\(r.id)' background theme mismatch")
      try check(c.controlKind == r.controlKind && c.style == r.style && c.variant == r.variant && c.state == r.state && c.title == r.title, "cell '\(r.id)' metadata mismatch")
      try check(c.pixelComparisonStatus == cmp.pixelComparisonStatus, "cell '\(r.id)' pixelComparisonStatus mismatch")
      try check(sameScale ? (c.pixelDifference != nil) : (c.pixelDifference == nil && !c.passed), "cell '\(r.id)' pixelDifference inconsistent with scale status")
    }
  }

  // MARK: - Row Construction & CSV Encoding

  private static func makeRow(
    manifest: GalleryPageManifest?, source: String?, cell: GalleryCellManifest?, bp: GalleryBatchPageResult?,
    pageStatus: String = "", rowStatus: String = "", reasons: [String] = [],
    compared: (digest: GalleryBatchPageComparisonDigest, cmp: GalleryPageComparison, cell: GalleryCellComparison)? = nil
  ) -> GalleryMatrixRow {
    var resolvedPageStatus = pageStatus, resolvedRowStatus = rowStatus, resolvedReasons = reasons
    var exactPassed = false, pixelVerified = false, geomMeasured = false
    var cmpReport = "", pixelStatus = "", refColor = "", tgtColor = ""
    var refScale: Double? = bp?.reference?.actualScale ?? manifest?.displayScale ?? bp?.reference?.manifestDisplayScale
    var tgtScale: Double? = bp?.target?.actualScale ?? bp?.target?.manifestDisplayScale
    var maxBounds: Double?, meanDelta: Double?, repDelta: Int?, maxColor: Int?, changedPx: Int?, maxPxDelta: Int?

    if let compared, let bp {
      let (digest, cmp, cmpCell) = compared
      let sameScale = cmp.pixelComparisonStatus == .compared
      let activityBad = bp.windowActivity?.isInconsistent == true
      let outside = digest.outsideComparedCellsChangedPixels ?? 0
      let diff = sameScale ? cmpCell.pixelDifference : nil
      let unmeasurable = !cmpCell.reference.isMeasurable || !cmpCell.target.isMeasurable || !cmpCell.unverifiedReasons.isEmpty

      var list: [String] = []
      if activityBad {
        let act = bp.reasons.filter { $0.hasPrefix("windowActivity.") }
        list.append(contentsOf: act.isEmpty ? ["windowActivity.\(bp.windowActivity?.status.rawValue ?? "mismatch")"] : act)
      }
      list.append(contentsOf: cmpCell.unverifiedReasons)
      if let diff, diff.changedPixels > 0 {
        list.append("cell.pixel-diff(changedPixels=\(diff.changedPixels),maxChannelDelta=\(diff.maximumChannelDelta))")
      }
      if sameScale && outside > 0 { list.append("outside-compared-cells-changed-pixels(\(outside))") }

      exactPassed = sameScale && !activityBad && outside == 0 && !unmeasurable && cmpCell.passed && (diff?.isIdentical == true)
      resolvedPageStatus = bp.status.rawValue
      resolvedRowStatus = !sameScale ? GalleryBatchPageStatus.crossScalePixelUnverified.rawValue
        : (diff?.changedPixels ?? 0) > 0 ? GalleryBatchPageStatus.pixelDiff.rawValue
        : unmeasurable ? "unverified-cell"
        : activityBad ? GalleryBatchPageStatus.windowActivityMismatch.rawValue
        : outside > 0 ? "outside-cell-pixel-diff"
        : (exactPassed ? GalleryBatchPageStatus.passed.rawValue : GalleryBatchPageStatus.unverifiedSameScale.rawValue)
      resolvedReasons = deduplicate(list)
      cmpReport = digest.reportFile
      refScale = cmp.referenceScale; tgtScale = cmp.targetScale
      geomMeasured = cmpCell.geometryComparison != nil
      maxBounds = cmpCell.geometryComparison?.maxAbsoluteBoundsDeltaPt
      refColor = cmpCell.reference.foreground?.representativeColor.hex ?? ""
      tgtColor = cmpCell.target.foreground?.representativeColor.hex ?? ""
      repDelta = cmpCell.colorComparison.representativeColorDelta?.maxAbsoluteDelta
      maxColor = cmpCell.colorComparison.maxAbsoluteColorDelta
      pixelStatus = cmpCell.pixelComparisonStatus.rawValue
      pixelVerified = sameScale && diff != nil
      changedPx = diff?.changedPixels; maxPxDelta = diff?.maximumChannelDelta; meanDelta = diff?.meanMaximumChannelDelta
    }

    let matchKind = GalleryBatchStrictEvidence.classifyWindowActivity(
      reference: bp?.reference, target: bp?.target, windowActivity: bp?.windowActivity)
    let windowActivityValid = matchKind.isValidAndConsistent
    let isRealMatch = matchKind == .realMatch
    let isSimulatedMatch = matchKind == .simulatedMatch

    let strictEvidence: GalleryMatrixRowStrictEvidence
    if let compared, let bp {
      let (digest, cmp, cmpCell) = compared
      let strictSameScale =
        GalleryBatchStrictEvidence.isSameScale(
          reference: bp.reference, target: bp.target, comparison: digest)
        && cmp.pixelComparisonStatus == .compared
        && cmpCell.pixelComparisonStatus == .compared
      let completeCapture = GalleryBatchStrictEvidence.hasCompleteFrameCapture(
        reference: bp.reference, target: bp.target, comparison: digest)
      let hasNoOutsideCellPixelDiff = digest.outsideComparedCellsChangedPixels == 0
      let diff = strictSameScale ? cmpCell.pixelDifference : nil
      let cellPixelsComplete =
        strictSameScale
        && diff != nil
        && diff?.width == cmpCell.reference.cellRectPx.width
        && diff?.height == cmpCell.reference.cellRectPx.height
        && !cmpCell.reference.isClipped
        && !cmpCell.target.isClipped
        && !cmpCell.reference.isBlank
        && !cmpCell.target.isBlank
        && cmpCell.reference.nonOpaquePixelCount == 0
        && cmpCell.target.nonOpaquePixelCount == 0
      let strictCompletePixels = completeCapture && hasNoOutsideCellPixelDiff && cellPixelsComplete
      let strictNoUnverified =
        cmp.unverifiedReasons.isEmpty
        && digest.unverifiedReasons.isEmpty
        && cmpCell.unverifiedReasons.isEmpty
        && cmpCell.reference.isMeasurable
        && cmpCell.target.isMeasurable
      let isStrictlyAdmissible =
        strictSameScale && strictCompletePixels && strictNoUnverified && windowActivityValid
      let rawPassed = cmpCell.passed
      let strictCrediblePassed =
        isStrictlyAdmissible && rawPassed && (diff?.isIdentical == true)

      var disqualifications: [String] = []
      if !strictSameScale { disqualifications.append("scale-mismatch") }
      if !completeCapture || !cellPixelsComplete { disqualifications.append("incomplete-pixels") }
      if strictSameScale && completeCapture && !hasNoOutsideCellPixelDiff {
        disqualifications.append("outside-cell-pixel-diff")
      }
      if !strictNoUnverified { disqualifications.append("unverified-items") }
      if let windowReason = GalleryBatchStrictEvidence.windowActivityDisqualificationReason(
        for: matchKind)
      {
        disqualifications.append(windowReason)
      }

      strictEvidence = GalleryMatrixRowStrictEvidence(
        rawPassed: rawPassed,
        sameScale: strictSameScale,
        completePixels: strictCompletePixels,
        noUnverifiedItems: strictNoUnverified,
        windowActivityValidAndConsistent: windowActivityValid,
        windowActivityMatchKind: matchKind,
        isRealMatch: isRealMatch,
        isSimulatedMatch: isSimulatedMatch,
        isStrictlyAdmissible: isStrictlyAdmissible,
        strictCrediblePassed: strictCrediblePassed,
        strictRealMatchPassed: strictCrediblePassed && isRealMatch,
        strictSimulatedMatchPassed: strictCrediblePassed && isSimulatedMatch,
        disqualificationReasons: disqualifications
      )
    } else {
      var disqualifications = ["scale-mismatch", "incomplete-pixels", "unverified-items"]
      if let windowReason = GalleryBatchStrictEvidence.windowActivityDisqualificationReason(
        for: matchKind)
      {
        disqualifications.append(windowReason)
      }
      strictEvidence = GalleryMatrixRowStrictEvidence(
        rawPassed: false,
        sameScale: false,
        completePixels: false,
        noUnverifiedItems: false,
        windowActivityValidAndConsistent: windowActivityValid,
        windowActivityMatchKind: matchKind,
        isRealMatch: isRealMatch,
        isSimulatedMatch: isSimulatedMatch,
        isStrictlyAdmissible: false,
        strictCrediblePassed: false,
        strictRealMatchPassed: false,
        strictSimulatedMatchPassed: false,
        disqualificationReasons: disqualifications
      )
    }

    let fallbackSrc = bp?.reference?.manifestFile ?? bp?.target?.manifestFile ?? bp?.reference?.stem ?? bp?.target?.stem ?? ""
    return GalleryMatrixRow(
      pageID: manifest?.pageID ?? bp?.pageID ?? "", templateID: manifest?.templateID ?? bp?.templateID ?? "",
      platform: manifest?.platform ?? bp?.platform ?? "", appearance: manifest?.appearance ?? bp?.appearance ?? "",
      cellID: cell?.id ?? "", row: cell?.row, column: cell?.column,
      controlKind: cell?.controlKind ?? "", style: cell?.style ?? "", variant: cell?.variant ?? "",
      state: cell?.state ?? "", title: cell?.title ?? "", planIDs: cell?.planIDs ?? [],
      sourceManifest: source ?? fallbackSrc, comparisonReport: cmpReport,
      pageStatus: resolvedPageStatus, rowStatus: resolvedRowStatus,
      windowActivityStatus: bp?.windowActivity?.status.rawValue ?? "",
      referenceWindowActivity: bp?.windowActivity?.referenceEffective ?? "",
      targetWindowActivity: bp?.windowActivity?.targetEffective ?? "",
      referenceScale: refScale, targetScale: tgtScale,
      geometryMeasured: geomMeasured, maxBoundsDeltaPt: maxBounds,
      referenceRepresentativeColor: refColor, targetRepresentativeColor: tgtColor,
      representativeColorDelta: repDelta, maxColorDelta: maxColor,
      pixelComparisonStatus: pixelStatus, pixelVerified: pixelVerified,
      changedPixels: changedPx, maxPixelChannelDelta: maxPxDelta, meanPixelChannelDelta: meanDelta,
      exactPassed: exactPassed, behaviorVerified: false, reasons: resolvedReasons,
      strictEvidence: strictEvidence)
  }

  fileprivate static func formatCSVRow(_ r: GalleryMatrixRow) -> String {
    func num(_ v: Int?) -> String { v.map(String.init) ?? "" }
    func dbl(_ v: Double?) -> String { guard let v, v.isFinite else { return "" }; return String(v == 0 ? 0.0 : v) }
    func bool(_ v: Bool) -> String { v ? "true" : "false" }
    let ev = r.strictEvidence
    return [
      formatCSVField(r.pageID), formatCSVField(r.templateID), formatCSVField(r.platform), formatCSVField(r.appearance),
      formatCSVField(r.cellID), formatCSVField(num(r.row), isNumeric: true), formatCSVField(num(r.column), isNumeric: true),
      formatCSVField(r.controlKind), formatCSVField(r.style), formatCSVField(r.variant), formatCSVField(r.state), formatCSVField(r.title),
      formatCSVField(r.planIDs.joined(separator: ";")), formatCSVField(r.sourceManifest), formatCSVField(r.comparisonReport),
      formatCSVField(r.pageStatus), formatCSVField(r.rowStatus),
      formatCSVField(r.windowActivityStatus), formatCSVField(r.referenceWindowActivity), formatCSVField(r.targetWindowActivity),
      formatCSVField(dbl(r.referenceScale), isNumeric: true), formatCSVField(dbl(r.targetScale), isNumeric: true),
      formatCSVField(bool(r.geometryMeasured)), formatCSVField(dbl(r.maxBoundsDeltaPt), isNumeric: true),
      formatCSVField(r.referenceRepresentativeColor), formatCSVField(r.targetRepresentativeColor),
      formatCSVField(num(r.representativeColorDelta), isNumeric: true), formatCSVField(num(r.maxColorDelta), isNumeric: true),
      formatCSVField(r.pixelComparisonStatus), formatCSVField(bool(r.pixelVerified)),
      formatCSVField(num(r.changedPixels), isNumeric: true), formatCSVField(num(r.maxPixelChannelDelta), isNumeric: true),
      formatCSVField(dbl(r.meanPixelChannelDelta), isNumeric: true),
      formatCSVField(bool(r.exactPassed)), formatCSVField(bool(r.behaviorVerified)),
      formatCSVField(r.reasons.joined(separator: ";")),
      formatCSVField(bool(ev.rawPassed)), formatCSVField(bool(ev.sameScale)),
      formatCSVField(bool(ev.completePixels)), formatCSVField(bool(ev.noUnverifiedItems)),
      formatCSVField(bool(ev.windowActivityValidAndConsistent)),
      formatCSVField(ev.windowActivityMatchKind.rawValue),
      formatCSVField(bool(ev.isStrictlyAdmissible)), formatCSVField(bool(ev.strictCrediblePassed)),
      formatCSVField(bool(ev.strictRealMatchPassed)), formatCSVField(bool(ev.strictSimulatedMatchPassed)),
      formatCSVField(ev.disqualificationReasons.joined(separator: ";")),
    ].joined(separator: ",")
  }

  private static func neutralizeFormula(_ value: String) -> String {
    guard let first = value.utf8.first else { return value }
    func isTrigger(_ b: UInt8) -> Bool { b == 0x3D || b == 0x2B || b == 0x2D || b == 0x40 }
    if isTrigger(first) || first == 0x09 || first == 0x0D { return "'" + value }
    if let visible = value.utf8.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0D && $0 != 0x0A }),
      isTrigger(visible)
    { return "'" + value }
    return value
  }

  private static func deduplicate(_ items: [String]) -> [String] {
    var seen: Set<String> = []
    return items.filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  private static func batchFailureSortOrder(_ a: GalleryBatchPageResult, _ b: GalleryBatchPageResult) -> Bool {
    let key: (GalleryBatchPageResult) -> (String, String, String) = {
      ($0.status.rawValue, $0.reference?.manifestFile ?? $0.target?.manifestFile ?? $0.reference?.stem ?? $0.target?.stem ?? "", $0.reasons.joined(separator: ";"))
    }
    return key(a) < key(b)
  }

  // MARK: - Path Safety

  private static func stripTrailingSlashes(_ path: String) -> String {
    var s = path
    while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
    return s
  }

  private static func validateRawPath(_ raw: String, role: String) throws -> String {
    guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw GalleryMatrixError.invalidPath(role: role, path: raw, reason: "path must be non-empty")
    }
    guard !raw.utf8.contains(0) else {
      throw GalleryMatrixError.invalidPath(role: role, path: raw, reason: "path contains NUL byte")
    }
    guard !raw.split(whereSeparator: { $0 == "/" || $0 == "\\" }).contains("..") else {
      throw GalleryMatrixError.pathTraversalRejected(role: role, path: raw)
    }
    return raw
  }

  private static func validateFileURL(_ url: URL, role: String) throws -> String {
    guard url.isFileURL else {
      throw GalleryMatrixError.invalidPath(role: role, path: url.absoluteString, reason: "URL must be a local file URL")
    }
    guard !url.pathComponents.contains(".."), !url.absoluteString.contains("/../"), !url.absoluteString.hasSuffix("/..") else {
      throw GalleryMatrixError.pathTraversalRejected(role: role, path: url.absoluteString)
    }
    return try validateRawPath(url.path, role: role)
  }

  private static func itemType(atPath path: String, role: String) throws -> FileAttributeType? {
    do { return try FileManager.default.attributesOfItem(atPath: stripTrailingSlashes(path))[.type] as? FileAttributeType }
    catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    catch let error as NSError where (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError)
      || (error.domain == NSPOSIXErrorDomain && error.code == 2) { return nil }
    catch { throw GalleryMatrixError.unreadableFile(role: role, path: path, detail: "\(error)") }
  }

  private static func requireItem(atPath path: String, type expected: FileAttributeType, role: String) throws -> String {
    guard let actual = try itemType(atPath: path, role: role) else { throw GalleryMatrixError.missingPath(role: role, path: path) }
    if actual == .typeSymbolicLink { throw GalleryMatrixError.symlinkRejected(role: role, path: path) }
    guard actual == expected else {
      throw GalleryMatrixError.unexpectedFileType(role: role, path: path, expected: expected == .typeDirectory ? "directory" : "regular file")
    }
    return canonicalPath(path)
  }

  private static func canonicalPath(_ path: String) -> String {
    stripTrailingSlashes(URL(fileURLWithPath: stripTrailingSlashes(path)).resolvingSymlinksInPath().standardizedFileURL.path)
  }

  private static func isPath(_ candidate: String, inside ancestor: String) -> Bool {
    let lhs = stripTrailingSlashes(candidate), rhs = stripTrailingSlashes(ancestor)
    return lhs == rhs || rhs == "/" || lhs.hasPrefix(rhs + "/")
  }
}
