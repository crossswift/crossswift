import Foundation

public enum GalleryHostEvidenceError: Error, Equatable, CustomStringConvertible, Sendable {
  case invalidPagePrefix(String)
  case symlinkNotAllowed(String)
  case missingHostMetadata(frameIndex: Int, expectedFile: String)
  case malformedHostMetadata(frameIndex: Int, reason: String)
  case missingDiagnostics(expectedFile: String)
  case malformedDiagnostics(reason: String)
  case malformedManifest(reason: String)

  public var description: String {
    switch self {
    case .invalidPagePrefix(let prefix): return "Invalid page prefix '\(prefix)'."
    case .symlinkNotAllowed(let file): return "Symbolic link is not allowed for '\(file)'."
    case .missingHostMetadata(let i, let f): return "Missing host metadata for frame \(i): \(f)."
    case .malformedHostMetadata(let i, let r): return "Malformed host metadata for frame \(i): \(r)"
    case .missingDiagnostics(let f): return "Missing control diagnostics file: \(f)."
    case .malformedDiagnostics(let r): return "Malformed control diagnostics: \(r)"
    case .malformedManifest(let r): return "Malformed page manifest: \(r)"
    }
  }
}

public enum GalleryFrameReadinessStatus: String, Codable, Equatable, Hashable, Sendable {
  case ready, timeout, unsupported, failed, missing
}

public enum GalleryHostActivityStatus: String, Codable, Equatable, Hashable, Sendable {
  case real, simulated, missing
}

public struct GalleryHostOSMetadata: Codable, Equatable, Hashable, Sendable {
  public let platform, operatingSystemVersion, operatingSystemVersionString: String?
}

public struct GalleryFrameReadinessEvidence: Codable, Equatable, Hashable, Sendable {
  public let status: GalleryFrameReadinessStatus
  public let outcome, featureSupport, guaranteedStage, requestedStage, reachedStage, notificationStatus: String?
  public let timedOut, cancelled: Bool?

  static let missing = GalleryFrameReadinessEvidence(
    status: .missing, outcome: nil, featureSupport: nil, guaranteedStage: nil,
    requestedStage: nil, reachedStage: nil, notificationStatus: nil, timedOut: nil, cancelled: nil
  )
}

public struct GalleryHostFrameEvidence: Codable, Equatable, Hashable, Sendable {
  public let frameIndex, pid: Int
  public let fileName, requestedRenderer, actualRenderer, captureSource: String
  public let backendName, brightness, captureFallbackReason, captureError, sourceRevision: String?
  public let rendererMatched, backendFellBack, hostWindowFocused, captureSucceeded, diagnosticsValid: Bool
  public let scaleFactor: Double
  public let windowActive, highContrast: Bool?
  public let frameReadiness: GalleryFrameReadinessEvidence
  public let os: GalleryHostOSMetadata?
}

public struct GalleryHostActivityEvidence: Codable, Equatable, Hashable, Sendable {
  public let status: GalleryHostActivityStatus
  public let requested, effective, mode: String?
  public let isSimulated, hostWindowFocusedConsistentWithActivity: Bool?

  static let missing = GalleryHostActivityEvidence(
    status: .missing, requested: nil, effective: nil, mode: nil,
    isSimulated: nil, hostWindowFocusedConsistentWithActivity: nil
  )
}

public struct GalleryHostDiagnosticsEvidence: Codable, Equatable, Hashable, Sendable {
  public let fileName, hostRequestedBackend, hostActualBackend: String
  public let schemaVersion: Int
  public let valid, hostBackendFellBack, hostDiagnosticsValid, hostWindowFocused: Bool
  public let hostWindowScaleFactor: Double?
  public let summary: ControlDiagnosticsSummary
}

public struct GalleryHostConsistencySummary: Codable, Equatable, Hashable, Sendable {
  public let pidConsistent, requestedRendererConsistent, actualRendererConsistent: Bool
  public let scaleConsistent, focusConsistent, allCapturesSucceeded: Bool
  public let noBackendFallback, allDiagnosticsValid, sourceRevisionConsistent: Bool
  public let diagnosticsConsistentWithFrames: Bool
}

public struct GalleryHostEvidenceIssue: Codable, Equatable, Hashable, Sendable {
  public let code: String
  public let frameIndex: Int?
  public let message: String
}

public struct GalleryHostEvidenceScope: Codable, Equatable, Hashable, Sendable {
  public let pixelStabilityVerified, visualParityVerified, behaviorVerified: Bool
  public let note: String

  static let metadataOnly = GalleryHostEvidenceScope(
    pixelStabilityVerified: false, visualParityVerified: false, behaviorVerified: false,
    note: "Host evidence verifies capture metadata and control diagnostics only; it does not infer pixel stability, visual parity, or interaction behavior."
  )
}

public struct GalleryHostEvidenceReport: Codable, Equatable, Hashable, Sendable {
  public static let currentSchemaVersion = 1
  public let schemaVersion: Int
  public let pagePrefix: String
  public let passed: Bool
  public let issues: [GalleryHostEvidenceIssue]
  public let frames: [GalleryHostFrameEvidence]
  public let consistency: GalleryHostConsistencySummary
  public let activity: GalleryHostActivityEvidence
  public let diagnostics: GalleryHostDiagnosticsEvidence
  public let sourceRevision: String?
  public let os: GalleryHostOSMetadata?
  public let scope: GalleryHostEvidenceScope

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = prettyPrinted
      ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      : [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
}

public enum GalleryHostEvidence {
  private static let scaleTolerance = 1e-6

  private struct RawFrameCapture: Decodable {
    let outcome: String
    let featureSupport, guaranteedStage, requestedStage, reachedStage, status: String?
    let timedOut, cancelled: Bool?
  }

  private struct RawHostMetadata: Decodable {
    let pid: Int
    let backend, requestedBackend, capture: String
    let backendName, captureFallbackReason, captureError, brightness, sourceRevision: String?
    let backendFellBack, diagnosticsValid, hostWindowFocused, captureSucceeded: Bool
    let scaleFactor: Double
    let windowActive, highContrast: Bool?
    let frameCapture: RawFrameCapture?
    let os: GalleryHostOSMetadata?
  }

  private struct ManifestEnvelope: Decodable {
    let windowActivity: GalleryWindowActivity?
  }

  public static func isValidGitSHA(_ value: String) -> Bool {
    (7...40).contains(value.count) && value.unicodeScalars.allSatisfy {
      (48...57).contains($0.value) || (65...70).contains($0.value) || (97...102).contains($0.value)
    }
  }

  public static func evaluate(pagePrefix: String) throws -> GalleryHostEvidenceReport {
    let trimmed = pagePrefix.trimmingCharacters(in: .whitespacesAndNewlines)
    let basename = URL(fileURLWithPath: trimmed).lastPathComponent
    guard !trimmed.isEmpty, !trimmed.hasSuffix("/"), !basename.isEmpty, basename != ".", basename != ".." else {
      throw GalleryHostEvidenceError.invalidPagePrefix(pagePrefix)
    }

    // Construct sibling paths directly from <page-prefix>; never follow paths inside metadata.
    let frames = try (0..<3).map { try loadFrame(trimmedPrefix: trimmed, index: $0) }
    let diagURL = URL(fileURLWithPath: "\(trimmed)-diagnostics.json")
    let diagData = try readRegularFile(
      at: diagURL, missingError: .missingDiagnostics(expectedFile: diagURL.lastPathComponent))
    let diagReport: ControlDiagnosticsReport
    do {
      diagReport = try ControlDiagnosticsReport.decode(from: diagData)
      try diagReport.validate()
    } catch { throw GalleryHostEvidenceError.malformedDiagnostics(reason: "\(error)") }

    let diagValid = diagReport.host.diagnosticsValid && diagReport.summary.invalidDiagnosticsNodes == 0
      && !diagReport.host.backendFellBack && diagReport.summary.backendFallbackNodes == 0
    let diagEvidence = GalleryHostDiagnosticsEvidence(
      fileName: diagURL.lastPathComponent, hostRequestedBackend: diagReport.host.requestedBackend,
      hostActualBackend: diagReport.host.actualBackend, schemaVersion: diagReport.schemaVersion,
      valid: diagValid, hostBackendFellBack: diagReport.host.backendFellBack,
      hostDiagnosticsValid: diagReport.host.diagnosticsValid,
      hostWindowFocused: diagReport.host.hostWindowFocused,
      hostWindowScaleFactor: diagReport.host.windowScaleFactor, summary: diagReport.summary)

    let f0 = frames[0]
    let pidOK = frames.allSatisfy { $0.pid == f0.pid }
    let reqOK = frames.allSatisfy { $0.requestedRenderer == f0.requestedRenderer }
    let actOK = frames.allSatisfy { $0.actualRenderer == f0.actualRenderer }
    let scaleOK = frames.allSatisfy { abs($0.scaleFactor - f0.scaleFactor) <= scaleTolerance }
    let focusOK = frames.allSatisfy { $0.hostWindowFocused == f0.hostWindowFocused }
    let revOK = frames.allSatisfy { $0.sourceRevision == f0.sourceRevision }
    let osOK = frames.allSatisfy { $0.os == f0.os }
    let readinessMixed = frames.contains { $0.frameReadiness.status == .missing }
      && frames.contains { $0.frameReadiness.status != .missing }
    let diagScaleOK = diagReport.host.windowScaleFactor.map { abs($0 - f0.scaleFactor) <= scaleTolerance } ?? true
    let diagMatch = diagReport.host.requestedBackend == f0.requestedRenderer
      && diagReport.host.actualBackend == f0.actualRenderer
      && diagReport.host.hostWindowFocused == f0.hostWindowFocused && diagScaleOK

    let consistency = GalleryHostConsistencySummary(
      pidConsistent: pidOK, requestedRendererConsistent: reqOK, actualRendererConsistent: actOK,
      scaleConsistent: scaleOK, focusConsistent: focusOK,
      allCapturesSucceeded: frames.allSatisfy(\.captureSucceeded),
      noBackendFallback: frames.allSatisfy { !$0.backendFellBack && $0.rendererMatched }
        && !diagReport.host.backendFellBack && diagReport.summary.backendFallbackNodes == 0,
      allDiagnosticsValid: frames.allSatisfy(\.diagnosticsValid) && diagValid,
      sourceRevisionConsistent: revOK, diagnosticsConsistentWithFrames: diagMatch
    )

    let activity = try loadOptionalManifestActivity(
      trimmedPrefix: trimmed, focusConsistent: focusOK, hostWindowFocused: f0.hostWindowFocused)

    var issues: [GalleryHostEvidenceIssue] = []
    func add(_ code: String, _ frameIndex: Int? = nil, _ message: String) {
      issues.append(GalleryHostEvidenceIssue(code: code, frameIndex: frameIndex, message: message))
    }

    if !pidOK { add("inconsistent-pid", nil, "Host PIDs differ across the 3 captured frames.") }
    if !reqOK { add("inconsistent-requested-renderer", nil, "Requested renderer differs across the 3 captured frames.") }
    if !actOK { add("inconsistent-actual-renderer", nil, "Actual renderer differs across the 3 captured frames.") }
    if !scaleOK { add("inconsistent-scale", nil, "Display scale factor differs across the 3 captured frames.") }
    if !focusOK { add("inconsistent-focus", nil, "Host window focus state differs across the 3 captured frames.") }
    if !revOK { add("inconsistent-source-revision", nil, "Source revision is mismatched or mixed missing/present across the 3 captured frames.") }
    if !osOK { add("inconsistent-os-metadata", nil, "OS metadata is mismatched or mixed missing/present across the 3 captured frames.") }
    if readinessMixed { add("inconsistent-frame-readiness", nil, "Frame readiness metadata is mixed missing and present across the 3 captured frames.") }
    if !diagMatch { add("diagnostics-host-mismatch", nil, "Control diagnostics host metadata does not match frame host metadata.") }

    for f in frames {
      if !f.captureSucceeded { add("capture-failed", f.frameIndex, f.captureError ?? "Frame \(f.frameIndex) capture did not succeed.") }
      if !f.rendererMatched { add("renderer-mismatch", f.frameIndex, "Requested renderer '\(f.requestedRenderer)' does not match actual '\(f.actualRenderer)'.") }
      if f.backendFellBack { add("backend-fallback", f.frameIndex, "Frame \(f.frameIndex) reported backend fallback.") }
      if !f.diagnosticsValid { add("frame-diagnostics-invalid", f.frameIndex, "Frame \(f.frameIndex) reported invalid host diagnostics.") }
      if f.frameReadiness.status == .failed { add("frame-readiness-failed", f.frameIndex, "Frame \(f.frameIndex) readiness notification confirmed failure.") }
      if f.frameReadiness.status == .timeout { add("frame-readiness-timeout", f.frameIndex, "Frame \(f.frameIndex) readiness notification timed out.") }
      if let rev = f.sourceRevision, !isValidGitSHA(rev) {
        add("invalid-source-revision", f.frameIndex, "Frame \(f.frameIndex) sourceRevision is not a valid 7-40 character hex git SHA.")
      }
    }

    if !diagReport.host.diagnosticsValid { add("diagnostics-host-invalid", nil, "Control diagnostics report indicates invalid host diagnostics.") }
    if diagReport.host.backendFellBack { add("diagnostics-host-backend-fallback", nil, "Control diagnostics report indicates host backend fallback.") }
    if diagReport.summary.invalidDiagnosticsNodes > 0 {
      add("diagnostics-invalid-nodes", nil, "Control diagnostics report contains \(diagReport.summary.invalidDiagnosticsNodes) invalid node(s).")
    }
    if diagReport.summary.backendFallbackNodes > 0 {
      add("diagnostics-backend-fallback-nodes", nil, "Control diagnostics report contains \(diagReport.summary.backendFallbackNodes) backend-fallback node(s).")
    }

    return GalleryHostEvidenceReport(
      schemaVersion: GalleryHostEvidenceReport.currentSchemaVersion,
      pagePrefix: basename, passed: issues.isEmpty, issues: issues, frames: frames,
      consistency: consistency, activity: activity, diagnostics: diagEvidence,
      sourceRevision: revOK ? f0.sourceRevision : nil, os: osOK ? f0.os : nil,
      scope: .metadataOnly
    )
  }

  private static func loadFrame(trimmedPrefix: String, index: Int) throws -> GalleryHostFrameEvidence {
    let url = URL(fileURLWithPath: "\(trimmedPrefix)-screen-\(index)-host.json")
    let data = try readRegularFile(
      at: url, missingError: .missingHostMetadata(frameIndex: index, expectedFile: url.lastPathComponent))
    let raw: RawHostMetadata
    do { raw = try JSONDecoder().decode(RawHostMetadata.self, from: data) }
    catch { throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "\(error)") }
    guard raw.pid > 0 else {
      throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "pid must be positive (got \(raw.pid)).")
    }
    guard raw.scaleFactor.isFinite, raw.scaleFactor > 0 else {
      throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "scaleFactor must be finite and positive.")
    }
    guard !raw.backend.isEmpty, !raw.requestedBackend.isEmpty, !raw.capture.isEmpty else {
      throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "backend, requestedBackend, and capture must be non-empty.")
    }

    let readiness: GalleryFrameReadinessEvidence
    if let fc = raw.frameCapture {
      let status: GalleryFrameReadinessStatus
      switch fc.outcome {
      case "capturable": status = .ready
      case "timeout": status = .timeout
      case "unsupported": status = .unsupported
      case "failed": status = .failed
      default: throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "unknown frameCapture.outcome '\(fc.outcome)'.")
      }
      readiness = GalleryFrameReadinessEvidence(
        status: status, outcome: fc.outcome, featureSupport: fc.featureSupport,
        guaranteedStage: fc.guaranteedStage, requestedStage: fc.requestedStage,
        reachedStage: fc.reachedStage, notificationStatus: fc.status,
        timedOut: fc.timedOut, cancelled: fc.cancelled)
    } else {
      readiness = .missing
    }

    return GalleryHostFrameEvidence(
      frameIndex: index, pid: raw.pid, fileName: url.lastPathComponent,
      requestedRenderer: raw.requestedBackend, actualRenderer: raw.backend,
      captureSource: raw.capture, backendName: raw.backendName, brightness: raw.brightness,
      captureFallbackReason: raw.captureFallbackReason, captureError: raw.captureError,
      sourceRevision: raw.sourceRevision, rendererMatched: raw.requestedBackend == raw.backend,
      backendFellBack: raw.backendFellBack, hostWindowFocused: raw.hostWindowFocused,
      captureSucceeded: raw.captureSucceeded, diagnosticsValid: raw.diagnosticsValid,
      scaleFactor: raw.scaleFactor, windowActive: raw.windowActive, highContrast: raw.highContrast,
      frameReadiness: readiness, os: raw.os
    )
  }

  private static func loadOptionalManifestActivity(
    trimmedPrefix: String, focusConsistent: Bool, hostWindowFocused: Bool
  ) throws -> GalleryHostActivityEvidence {
    let url = URL(fileURLWithPath: "\(trimmedPrefix)-manifest.json")
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return .missing }
    if (try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink {
      throw GalleryHostEvidenceError.symlinkNotAllowed(url.lastPathComponent)
    }
    if isDir.boolValue { throw GalleryHostEvidenceError.malformedManifest(reason: "\(url.lastPathComponent) is a directory.") }
    let envelope: ManifestEnvelope
    do { envelope = try JSONDecoder().decode(ManifestEnvelope.self, from: try Data(contentsOf: url)) }
    catch { throw GalleryHostEvidenceError.malformedManifest(reason: "\(error)") }
    guard let a = envelope.windowActivity else { return .missing }
    let simulated = a.isSimulated ?? false
    var focusMatches: Bool?
    if !simulated, focusConsistent, let effective = a.normalizedEffective {
      focusMatches = effective == "active" ? hostWindowFocused : (effective == "inactive" ? !hostWindowFocused : nil)
    }
    return GalleryHostActivityEvidence(
      status: simulated ? .simulated : .real, requested: a.requested, effective: a.effective,
      mode: a.mode, isSimulated: a.isSimulated, hostWindowFocusedConsistentWithActivity: focusMatches)
  }

  private static func readRegularFile(at url: URL, missingError: GalleryHostEvidenceError) throws -> Data {
    do {
      let fileType = try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
      if fileType == .typeSymbolicLink { throw GalleryHostEvidenceError.symlinkNotAllowed(url.lastPathComponent) }
      guard fileType == .typeRegular else { throw missingError }
      return try Data(contentsOf: url)
    } catch let error as GalleryHostEvidenceError { throw error }
    catch { throw missingError }
  }
}
