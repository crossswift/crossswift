import Foundation

/// Input, manifest, or path safety errors emitted by `GalleryInteractionBatch` (CLI exit code 2).
public enum GalleryInteractionBatchError: Error, Equatable, Sendable, CustomStringConvertible {
  case invalidPath(role: String, path: String, reason: String)
  case pathTraversalRejected(role: String, path: String)
  case symlinkRejected(role: String, path: String)
  case invalidExpectationsJSON(reason: String)
  case emptyExpectations
  case invalidExpectation(index: Int, error: GalleryInteractionError)
  case invalidSpecimenID(String)
  case duplicateExpectation(specimenID: String, appearance: ParityAppearance)

  public var description: String {
    switch self {
    case .invalidPath(let r, let p, let why): return "[invalid-path] \(r) '\(p)': \(why)"
    case .pathTraversalRejected(let r, let p): return "[path-traversal-rejected] \(r): '\(p)'"
    case .symlinkRejected(let r, let p): return "[symlink-rejected] \(r): '\(p)'"
    case .invalidExpectationsJSON(let why): return "[invalid-expectations-json] \(why)"
    case .emptyExpectations: return "[empty-expectations] Expectations array is empty"
    case .invalidExpectation(let i, let e): return "[invalid-expectation] [\(i)]: \(e)"
    case .invalidSpecimenID(let id): return "[invalid-specimen-id] Unsafe specimenID '\(id)'"
    case .duplicateExpectation(let id, let a): return "[duplicate-expectation] (\(id), \(a.rawValue))"
    }
  }
}

public enum GalleryInteractionBatchItemStatus: String, Codable, Equatable, Hashable, Sendable { case passed, failed, missing, error }
public struct GalleryInteractionBatchItem: Codable, Equatable, Hashable, Sendable {
  public let specimenID, controlKind, eventsFile: String
  public let appearance: ParityAppearance
  public let enabled, passed: Bool
  public let status: GalleryInteractionBatchItemStatus
  public let expectedEventCount, observedEventCount, expectedChangeCount, observedChangeCount, mismatchCount: Int
  public let issueCodes: [String]
}
public struct GalleryInteractionBatchSummary: Codable, Equatable, Hashable, Sendable { public let totalExpectations, passedCount, failedCount, missingCount, errorCount, totalMismatchCount: Int }
public struct GalleryInteractionBatchReport: Codable, Equatable, Sendable {
  public static let batchScope = "single-specimen-interaction-batch-only-not-full-gallery-behavior-pixel-or-plan-verification"
  public let schemaVersion: Int
  public let verdictScope: String
  public let fullGalleryBehaviorVerified, pixelVerified, planVerified, passed: Bool
  public let summary: GalleryInteractionBatchSummary
  public let items: [GalleryInteractionBatchItem]
  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder(); encoder.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
  public static func decode(from data: Data) throws -> Self { try JSONDecoder().decode(Self.self, from: data) }
}

public enum GalleryInteractionBatch {
  public static func eventsFileName(specimenID: String, appearance: ParityAppearance) -> String { "\(specimenID)-\(appearance.rawValue)-events.json" }
  public static func verify(expectationsPath: String, eventsDirectoryPath: String) throws -> GalleryInteractionBatchReport {
    try execute(expPath: try validateRawPath(expectationsPath, role: "expectations"), dirPath: try validateRawPath(eventsDirectoryPath, role: "eventsDir"))
  }
  public static func verify(expectationsURL: URL, eventsDirectoryURL: URL) throws -> GalleryInteractionBatchReport {
    try execute(expPath: try validateFileURL(expectationsURL, role: "expectations"), dirPath: try validateFileURL(eventsDirectoryURL, role: "eventsDir"))
  }

  public static func decodeExpectations(from data: Data) throws -> [GalleryInteractionExpectation] {
    guard !data.isEmpty else { throw GalleryInteractionBatchError.invalidExpectationsJSON(reason: "empty payload") }
    let list: [GalleryInteractionExpectation]
    do { list = try JSONDecoder().decode([GalleryInteractionExpectation].self, from: data) }
    catch { throw GalleryInteractionBatchError.invalidExpectationsJSON(reason: "malformed expectations array") }
    guard !list.isEmpty else { throw GalleryInteractionBatchError.emptyExpectations }
    var seen = Set<String>()
    for (i, exp) in list.enumerated() {
      do { try exp.validate() } catch let err as GalleryInteractionError { throw GalleryInteractionBatchError.invalidExpectation(index: i, error: err) }
      guard isSafeSpecimenID(exp.specimenID) else { throw GalleryInteractionBatchError.invalidSpecimenID(exp.specimenID) }
      guard seen.insert("\(exp.specimenID)\0\(exp.appearance.rawValue)").inserted else { throw GalleryInteractionBatchError.duplicateExpectation(specimenID: exp.specimenID, appearance: exp.appearance) }
    }
    return list
  }

  private static func execute(expPath: String, dirPath: String) throws -> GalleryInteractionBatchReport {
    let expFile = try requireItem(atPath: expPath, type: .typeRegular, role: "expectations")
    let eventsDir = try requireItem(atPath: dirPath, type: .typeDirectory, role: "eventsDir")
    let expData: Data
    do { expData = try Data(contentsOf: URL(fileURLWithPath: expFile)) } catch { throw GalleryInteractionBatchError.invalidPath(role: "expectations", path: expPath, reason: "unreadable file") }
    let ordered = try decodeExpectations(from: expData).sorted { ($0.specimenID, $0.appearance.rawValue) < ($1.specimenID, $1.appearance.rawValue) }
    try rejectChildSymlinks(in: eventsDir, rawPath: dirPath)
    let items = try ordered.map { try evaluate($0, in: eventsDir) }
    let passedCount = items.filter { $0.status == .passed }.count
    let summary = GalleryInteractionBatchSummary(
      totalExpectations: items.count, passedCount: passedCount, failedCount: items.filter { $0.status == .failed }.count,
      missingCount: items.filter { $0.status == .missing }.count, errorCount: items.filter { $0.status == .error }.count,
      totalMismatchCount: items.reduce(0) { $0 + $1.mismatchCount })
    return GalleryInteractionBatchReport(
      schemaVersion: GalleryInteractionExpectation.currentSchemaVersion, verdictScope: GalleryInteractionBatchReport.batchScope,
      fullGalleryBehaviorVerified: false, pixelVerified: false, planVerified: false, passed: passedCount == items.count, summary: summary, items: items)
  }

  private static func evaluate(_ exp: GalleryInteractionExpectation, in eventsDir: String) throws -> GalleryInteractionBatchItem {
    let fileName = eventsFileName(specimenID: exp.specimenID, appearance: exp.appearance)
    func item(_ s: GalleryInteractionBatchItemStatus, obsEv: Int = 0, obsCh: Int = 0, mm: Int = 0, codes: [String]) -> GalleryInteractionBatchItem {
      GalleryInteractionBatchItem(
        specimenID: exp.specimenID, controlKind: exp.controlKind, eventsFile: fileName, appearance: exp.appearance,
        enabled: exp.enabled, passed: s == .passed, status: s, expectedEventCount: exp.expectedChanges.count + 2,
        observedEventCount: obsEv, expectedChangeCount: exp.expectedChanges.count, observedChangeCount: obsCh, mismatchCount: mm, issueCodes: codes)
    }
    let childPath = URL(fileURLWithPath: eventsDir, isDirectory: true).appendingPathComponent(fileName).path
    guard let childType = try itemType(atPath: childPath, role: "eventsFile") else { return item(.missing, codes: ["missing-events-file"]) }
    if childType == .typeSymbolicLink { throw GalleryInteractionBatchError.symlinkRejected(role: "eventsFile", path: fileName) }
    guard childType == .typeRegular else { return item(.error, codes: ["unexpected-file-type"]) }
    let resolved = canonicalPath(childPath)
    guard stripSlashes(URL(fileURLWithPath: resolved).deletingLastPathComponent().standardizedFileURL.path) == eventsDir else { throw GalleryInteractionBatchError.pathTraversalRejected(role: "eventsFile", path: fileName) }
    let data: Data
    do { data = try Data(contentsOf: URL(fileURLWithPath: resolved)) } catch { return item(.error, codes: ["unreadable-events-file"]) }
    do {
      let events = try GalleryInteractionVerifier.decodeEvents(from: data)
      let report = try GalleryInteractionVerifier.verify(events: events, expectation: exp)
      var seen = Set<String>()
      return item(report.passed ? .passed : .failed, obsEv: report.summary.totalEvents, obsCh: report.summary.observedChangeCount, mm: report.mismatches.count, codes: report.mismatches.map(\.code.rawValue).filter { seen.insert($0).inserted })
    } catch let err as GalleryInteractionError { return item(.error, codes: [err.code]) }
  }

  private static func isSafeSpecimenID(_ id: String) -> Bool { !id.isEmpty && !id.hasPrefix(".") && !id.contains("..") && !id.contains("/") && !id.contains("\\") && !id.contains(":") && !id.utf8.contains(0) }
  private static func stripSlashes(_ path: String) -> String { var s = path; while s.count > 1 && s.hasSuffix("/") { s.removeLast() }; return s }
  private static func canonicalPath(_ path: String) -> String { stripSlashes(URL(fileURLWithPath: stripSlashes(path)).resolvingSymlinksInPath().standardizedFileURL.path) }
  private static func validateRawPath(_ raw: String, role: String) throws -> String {
    guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !raw.utf8.contains(0) else { throw GalleryInteractionBatchError.invalidPath(role: role, path: raw, reason: "empty or NUL path") }
    guard !raw.split(whereSeparator: { $0 == "/" || $0 == "\\" }).contains("..") else { throw GalleryInteractionBatchError.pathTraversalRejected(role: role, path: raw) }
    return raw
  }
  private static func validateFileURL(_ url: URL, role: String) throws -> String {
    guard url.isFileURL else { throw GalleryInteractionBatchError.invalidPath(role: role, path: url.absoluteString, reason: "must be local file URL") }
    guard !url.pathComponents.contains(".."), !url.absoluteString.contains("/../"), !url.absoluteString.hasSuffix("/..") else { throw GalleryInteractionBatchError.pathTraversalRejected(role: role, path: url.absoluteString) }
    return try validateRawPath(url.path, role: role)
  }
  private static func itemType(atPath path: String, role: String) throws -> FileAttributeType? {
    do { return try FileManager.default.attributesOfItem(atPath: stripSlashes(path))[.type] as? FileAttributeType }
    catch let e as CocoaError where e.code == .fileReadNoSuchFile { return nil }
    catch let e as NSError where (e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError) || (e.domain == NSPOSIXErrorDomain && e.code == 2) { return nil }
    catch { throw GalleryInteractionBatchError.invalidPath(role: role, path: path, reason: "unreadable path") }
  }
  private static func requireItem(atPath path: String, type expected: FileAttributeType, role: String) throws -> String {
    guard let actual = try itemType(atPath: path, role: role) else { throw GalleryInteractionBatchError.invalidPath(role: role, path: path, reason: "missing path") }
    if actual == .typeSymbolicLink { throw GalleryInteractionBatchError.symlinkRejected(role: role, path: path) }
    guard actual == expected else { throw GalleryInteractionBatchError.invalidPath(role: role, path: path, reason: expected == .typeDirectory ? "expected directory" : "expected regular file") }
    return canonicalPath(path)
  }
  private static func rejectChildSymlinks(in dir: String, rawPath: String) throws {
    let entries: [String]
    do { entries = try FileManager.default.contentsOfDirectory(atPath: dir) } catch { throw GalleryInteractionBatchError.invalidPath(role: "eventsDir", path: rawPath, reason: "unreadable directory") }
    let base = URL(fileURLWithPath: dir, isDirectory: true)
    for entry in entries { if try itemType(atPath: base.appendingPathComponent(entry).path, role: "eventsDir") == .typeSymbolicLink { throw GalleryInteractionBatchError.symlinkRejected(role: "eventsDir", path: entry) } }
  }
}
