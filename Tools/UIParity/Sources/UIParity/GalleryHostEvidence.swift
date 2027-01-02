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

public enum GalleryHostCaptureStatus: String, Codable, Equatable, Hashable, Sendable {
  case succeeded, failed, unknown
}

public struct GalleryHostOSMetadata: Codable, Equatable, Hashable, Sendable {
  public let platform, operatingSystemVersion, operatingSystemVersionString: String?
}

public struct GalleryHostBuildMetadata: Codable, Equatable, Hashable, Sendable {
  public let nativeAPIRevision, coreRevision, sourceSHA256, binarySHA256: String?

  public init(
    nativeAPIRevision: String? = nil,
    coreRevision: String? = nil,
    sourceSHA256: String? = nil,
    binarySHA256: String? = nil
  ) {
    self.nativeAPIRevision = nativeAPIRevision
    self.coreRevision = coreRevision
    self.sourceSHA256 = sourceSHA256
    self.binarySHA256 = binarySHA256
  }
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
  public let hostSchemaVersion: Int?
  public let fileName, requestedRenderer, actualRenderer, captureSource: String
  public let backendName, brightness, captureFallbackReason, captureError, sourceRevision: String?
  public let rendererMatched, backendFellBack, hostWindowFocused, diagnosticsValid: Bool
  public let captureSucceeded: Bool?
  public let captureStatus: GalleryHostCaptureStatus
  public let scaleFactor: Double
  public let windowActive, highContrast: Bool?
  public let frameReadiness: GalleryFrameReadinessEvidence
  public let os: GalleryHostOSMetadata?
  public let build: GalleryHostBuildMetadata?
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
  public let buildMetadataConsistent, diagnosticsConsistentWithFrames: Bool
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
  public let hostSchemaVersion: Int?
  public let pagePrefix: String
  public let passed: Bool
  public let issues: [GalleryHostEvidenceIssue]
  public let frames: [GalleryHostFrameEvidence]
  public let consistency: GalleryHostConsistencySummary
  public let activity: GalleryHostActivityEvidence
  public let diagnostics: GalleryHostDiagnosticsEvidence
  public let sourceRevision: String?
  public let build: GalleryHostBuildMetadata?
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
  public static let supportedHostSchemaVersion = 2
  private static let scaleTolerance = 1e-6

  private struct AnyCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?
    init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
    init?(intValue: Int) { self.stringValue = "\(intValue)"; self.intValue = intValue }
  }

  private struct RawFrameCapture: Decodable {
    let outcome: String
    let featureSupport, guaranteedStage, requestedStage, reachedStage, status: String?
    let timedOut, cancelled: Bool?
  }

  private struct RawBuildMetadata: Decodable {
    private static let allowedKeys: Set<String> = [
      "nativeAPIRevision", "coreRevision", "sourceSHA256", "binarySHA256",
    ]
    let metadata: GalleryHostBuildMetadata

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: AnyCodingKey.self)
      for key in c.allKeys {
        guard Self.allowedKeys.contains(key.stringValue) else {
          throw DecodingError.dataCorrupted(
            .init(codingPath: c.codingPath + [key], debugDescription: "Unknown build key '\(key.stringValue)'.")
          )
        }
      }
      func strictString(_ name: String) throws -> String? {
        guard let key = AnyCodingKey(stringValue: name), c.contains(key) else { return nil }
        if try c.decodeNil(forKey: key) {
          throw DecodingError.valueNotFound(
            String.self, .init(codingPath: c.codingPath + [key], debugDescription: "build.\(name) must not be null.")
          )
        }
        return try c.decode(String.self, forKey: key)
      }
      self.metadata = GalleryHostBuildMetadata(
        nativeAPIRevision: try strictString("nativeAPIRevision"),
        coreRevision: try strictString("coreRevision"),
        sourceSHA256: try strictString("sourceSHA256"),
        binarySHA256: try strictString("binarySHA256")
      )
    }
  }

  private struct RawHostMetadata: Decodable {
    enum CodingKeys: String, CodingKey {
      case schemaVersion, pid, backend, requestedBackend, capture
      case backendName, captureFallbackReason, captureError, brightness, sourceRevision
      case backendFellBack, diagnosticsValid, hostWindowFocused, captureSucceeded
      case scaleFactor, windowActive, highContrast, frameCapture, os, build
    }

    let schemaVersion: Int?
    let pid: Int
    let backend, requestedBackend, capture: String
    let backendName, captureFallbackReason, captureError, brightness, sourceRevision: String?
    let backendFellBack, diagnosticsValid, hostWindowFocused: Bool
    let captureSucceeded: Bool?
    let scaleFactor: Double
    let windowActive, highContrast: Bool?
    let frameCapture: RawFrameCapture?
    let os: GalleryHostOSMetadata?
    let build: RawBuildMetadata?
    let hasBuildKey: Bool

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      func nonNullIfPresent<T: Decodable>(_ type: T.Type, forKey key: CodingKeys) throws -> T? {
        guard c.contains(key) else { return nil }
        if try c.decodeNil(forKey: key) {
          throw DecodingError.valueNotFound(
            T.self, .init(codingPath: c.codingPath + [key], debugDescription: "'\(key.stringValue)' must not be null.")
          )
        }
        return try c.decode(T.self, forKey: key)
      }

      self.schemaVersion = try nonNullIfPresent(Int.self, forKey: .schemaVersion)
      self.pid = try c.decode(Int.self, forKey: .pid)
      self.backend = try c.decode(String.self, forKey: .backend)
      self.requestedBackend = try c.decode(String.self, forKey: .requestedBackend)
      self.capture = try c.decode(String.self, forKey: .capture)
      self.backendName = try c.decodeIfPresent(String.self, forKey: .backendName)
      self.captureFallbackReason = try c.decodeIfPresent(String.self, forKey: .captureFallbackReason)
      self.captureError = try c.decodeIfPresent(String.self, forKey: .captureError)
      self.brightness = try c.decodeIfPresent(String.self, forKey: .brightness)
      self.sourceRevision = try nonNullIfPresent(String.self, forKey: .sourceRevision)
      self.backendFellBack = try c.decode(Bool.self, forKey: .backendFellBack)
      self.diagnosticsValid = try c.decode(Bool.self, forKey: .diagnosticsValid)
      self.hostWindowFocused = try c.decode(Bool.self, forKey: .hostWindowFocused)
      self.captureSucceeded = try nonNullIfPresent(Bool.self, forKey: .captureSucceeded)
      self.scaleFactor = try c.decode(Double.self, forKey: .scaleFactor)
      self.windowActive = try c.decodeIfPresent(Bool.self, forKey: .windowActive)
      self.highContrast = try c.decodeIfPresent(Bool.self, forKey: .highContrast)
      self.frameCapture = try nonNullIfPresent(RawFrameCapture.self, forKey: .frameCapture)
      self.os = try nonNullIfPresent(GalleryHostOSMetadata.self, forKey: .os)
      self.hasBuildKey = c.contains(.build)
      self.build = try nonNullIfPresent(RawBuildMetadata.self, forKey: .build)
    }
  }

  private struct ManifestEnvelope: Decodable {
    let windowActivity: GalleryWindowActivity?
  }

  private static func isHexString(_ value: String, lengthRange: ClosedRange<Int>) -> Bool {
    lengthRange.contains(value.count) && value.unicodeScalars.allSatisfy {
      (48...57).contains($0.value) || (65...70).contains($0.value) || (97...102).contains($0.value)
    }
  }

  public static func isValidGitSHA(_ value: String) -> Bool {
    isHexString(value, lengthRange: 7...40)
  }

  public static func isValidSHA256(_ value: String) -> Bool {
    isHexString(value, lengthRange: 64...64)
  }

  public static func evaluate(pagePrefix: String) throws -> GalleryHostEvidenceReport {
    let trimmed = pagePrefix.trimmingCharacters(in: .whitespacesAndNewlines)
    let basename = URL(fileURLWithPath: trimmed).lastPathComponent
    guard !trimmed.isEmpty, !trimmed.hasSuffix("/"), !basename.isEmpty, basename != ".", basename != ".." else {
      throw GalleryHostEvidenceError.invalidPagePrefix(pagePrefix)
    }

    // Construct sibling paths directly from <page-prefix>; never follow paths inside metadata.
    let frames = try (0..<3).map { try loadFrame(trimmedPrefix: trimmed, index: $0) }
    let f0 = frames[0]
    for f in frames.dropFirst() {
      if f.hostSchemaVersion != f0.hostSchemaVersion {
        let v0 = f0.hostSchemaVersion.map(String.init) ?? "unversioned"
        let vi = f.hostSchemaVersion.map(String.init) ?? "unversioned"
        throw GalleryHostEvidenceError.malformedHostMetadata(
          frameIndex: f.frameIndex,
          reason: "Mixed host metadata schemaVersion across frames (frame 0: \(v0), frame \(f.frameIndex): \(vi))."
        )
      }
      if (f.captureSucceeded == nil) != (f0.captureSucceeded == nil) {
        throw GalleryHostEvidenceError.malformedHostMetadata(
          frameIndex: f.frameIndex,
          reason: "Mixed legacy host metadata: captureSucceeded presence differs between frame 0 and frame \(f.frameIndex)."
        )
      }
    }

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

    let pidOK = frames.allSatisfy { $0.pid == f0.pid }
    let reqOK = frames.allSatisfy { $0.requestedRenderer == f0.requestedRenderer }
    let actOK = frames.allSatisfy { $0.actualRenderer == f0.actualRenderer }
    let scaleOK = frames.allSatisfy { abs($0.scaleFactor - f0.scaleFactor) <= scaleTolerance }
    let focusOK = frames.allSatisfy { $0.hostWindowFocused == f0.hostWindowFocused }
    let revOK = frames.allSatisfy { $0.sourceRevision == f0.sourceRevision }
    let buildOK = frames.allSatisfy { $0.build == f0.build }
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
      allCapturesSucceeded: frames.allSatisfy { $0.captureStatus == .succeeded },
      noBackendFallback: frames.allSatisfy { !$0.backendFellBack && $0.rendererMatched }
        && !diagReport.host.backendFellBack && diagReport.summary.backendFallbackNodes == 0,
      allDiagnosticsValid: frames.allSatisfy(\.diagnosticsValid) && diagValid,
      sourceRevisionConsistent: revOK, buildMetadataConsistent: buildOK,
      diagnosticsConsistentWithFrames: diagMatch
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
    if !buildOK { add("inconsistent-build-metadata", nil, "Build metadata is mismatched or mixed missing/present across the 3 captured frames.") }
    if !osOK { add("inconsistent-os-metadata", nil, "OS metadata is mismatched or mixed missing/present across the 3 captured frames.") }
    if readinessMixed { add("inconsistent-frame-readiness", nil, "Frame readiness metadata is mixed missing and present across the 3 captured frames.") }
    if !diagMatch { add("diagnostics-host-mismatch", nil, "Control diagnostics host metadata does not match frame host metadata.") }

    for f in frames {
      switch f.captureStatus {
      case .succeeded: break
      case .failed:
        add("capture-failed", f.frameIndex, f.captureError ?? "Frame \(f.frameIndex) capture did not succeed.")
      case .unknown:
        add("capture-success-unknown", f.frameIndex, "Frame \(f.frameIndex) uses unversioned host metadata missing captureSucceeded; capture success is unknown.")
      }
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
      hostSchemaVersion: f0.hostSchemaVersion,
      pagePrefix: basename, passed: issues.isEmpty, issues: issues, frames: frames,
      consistency: consistency, activity: activity, diagnostics: diagEvidence,
      sourceRevision: revOK ? f0.sourceRevision : nil,
      build: buildOK ? f0.build : nil,
      os: osOK ? f0.os : nil,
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

    if let version = raw.schemaVersion {
      guard version == supportedHostSchemaVersion else {
        throw GalleryHostEvidenceError.malformedHostMetadata(
          frameIndex: index, reason: "unsupported schemaVersion \(version) (expected \(supportedHostSchemaVersion)).")
      }
      guard raw.captureSucceeded != nil else {
        throw GalleryHostEvidenceError.malformedHostMetadata(
          frameIndex: index, reason: "schemaVersion \(supportedHostSchemaVersion) requires captureSucceeded.")
      }
      if let rev = raw.sourceRevision, !isValidGitSHA(rev) {
        throw GalleryHostEvidenceError.malformedHostMetadata(
          frameIndex: index, reason: "schemaVersion \(supportedHostSchemaVersion) sourceRevision must be a valid 7-40 character hex git SHA.")
      }
      if let os = raw.os {
        guard let platform = os.platform?.trimmingCharacters(in: .whitespacesAndNewlines), !platform.isEmpty else {
          throw GalleryHostEvidenceError.malformedHostMetadata(
            frameIndex: index, reason: "schemaVersion \(supportedHostSchemaVersion) os.platform must be non-empty.")
        }
      }
      if let build = raw.build?.metadata {
        if let rev = build.nativeAPIRevision, !isValidGitSHA(rev) {
          throw GalleryHostEvidenceError.malformedHostMetadata(
            frameIndex: index, reason: "build.nativeAPIRevision must be a valid 7-40 character hex git SHA.")
        }
        if let rev = build.coreRevision, !isValidGitSHA(rev) {
          throw GalleryHostEvidenceError.malformedHostMetadata(
            frameIndex: index, reason: "build.coreRevision must be a valid 7-40 character hex git SHA.")
        }
        if let sha = build.sourceSHA256, !isValidSHA256(sha) {
          throw GalleryHostEvidenceError.malformedHostMetadata(
            frameIndex: index, reason: "build.sourceSHA256 must be a valid 64-character hex SHA-256.")
        }
        if let sha = build.binarySHA256, !isValidSHA256(sha) {
          throw GalleryHostEvidenceError.malformedHostMetadata(
            frameIndex: index, reason: "build.binarySHA256 must be a valid 64-character hex SHA-256.")
        }
      }
    } else if raw.hasBuildKey {
      throw GalleryHostEvidenceError.malformedHostMetadata(
        frameIndex: index, reason: "unversioned host metadata must not contain v2 'build' metadata.")
    }

    guard raw.pid > 0 else {
      throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "pid must be positive (got \(raw.pid)).")
    }
    guard raw.scaleFactor.isFinite, raw.scaleFactor > 0 else {
      throw GalleryHostEvidenceError.malformedHostMetadata(frameIndex: index, reason: "scaleFactor must be finite and positive.")
    }
    guard !raw.backend.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !raw.requestedBackend.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !raw.capture.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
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

    let captureStatus: GalleryHostCaptureStatus
    switch raw.captureSucceeded {
    case true?: captureStatus = .succeeded
    case false?: captureStatus = .failed
    case nil: captureStatus = .unknown
    }

    return GalleryHostFrameEvidence(
      frameIndex: index, pid: raw.pid, hostSchemaVersion: raw.schemaVersion,
      fileName: url.lastPathComponent,
      requestedRenderer: raw.requestedBackend, actualRenderer: raw.backend,
      captureSource: raw.capture, backendName: raw.backendName, brightness: raw.brightness,
      captureFallbackReason: raw.captureFallbackReason, captureError: raw.captureError,
      sourceRevision: raw.sourceRevision, rendererMatched: raw.requestedBackend == raw.backend,
      backendFellBack: raw.backendFellBack, hostWindowFocused: raw.hostWindowFocused,
      diagnosticsValid: raw.diagnosticsValid, captureSucceeded: raw.captureSucceeded,
      captureStatus: captureStatus, scaleFactor: raw.scaleFactor,
      windowActive: raw.windowActive, highContrast: raw.highContrast,
      frameReadiness: readiness, os: raw.os, build: raw.build?.metadata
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

public enum GalleryPreflight {
  private static let scaleTolerance = 1e-6

  /// Evaluates a host evidence report against intended capture preflight requirements.
  /// Returns sorted, unique blocking codes; an empty array means preflight passed.
  public static func evaluate(
    _ report: GalleryHostEvidenceReport,
    backend: String,
    activity: String,
    scale: Double? = nil
  ) -> [String] {
    var blockers = Set<String>()

    let expectedBackend = backend.trimmingCharacters(in: .whitespacesAndNewlines)
    let expectedActivity = activity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

    if !report.passed {
      blockers.insert("host-evidence-failed")
    }
    if report.frames.isEmpty {
      blockers.insert("host-evidence-missing-frames")
    }
    if report.frames.contains(where: { $0.captureStatus == .unknown }) {
      blockers.insert("capture-success-unknown")
    }
    if report.frames.contains(where: { $0.captureStatus == .failed }) {
      blockers.insert("capture-failed")
    }
    if !report.consistency.allDiagnosticsValid {
      blockers.insert("diagnostics-invalid")
    }

    let hasBackendFallback =
      report.frames.contains(where: {
        $0.backendFellBack || $0.actualRenderer.caseInsensitiveCompare("fallback") == .orderedSame
      })
      || report.diagnostics.hostBackendFellBack
      || report.diagnostics.hostActualBackend.caseInsensitiveCompare("fallback") == .orderedSame
      || report.diagnostics.summary.backendFallbackNodes > 0
    if hasBackendFallback {
      blockers.insert("backend-fallback")
    }
    if report.frames.contains(where: {
      $0.captureFallbackReason?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }) {
      blockers.insert("capture-fallback")
    }
    if report.frames.contains(where: { !$0.rendererMatched })
      || report.diagnostics.hostRequestedBackend != report.diagnostics.hostActualBackend
    {
      blockers.insert("renderer-mismatch")
    }

    if expectedBackend.isEmpty {
      blockers.insert("backend-invalid")
    } else {
      let backendMatches =
        !report.frames.isEmpty
        && report.consistency.requestedRendererConsistent
        && report.consistency.actualRendererConsistent
        && report.frames.allSatisfy {
          $0.requestedRenderer == expectedBackend && $0.actualRenderer == expectedBackend
        }
        && report.diagnostics.hostRequestedBackend == expectedBackend
        && report.diagnostics.hostActualBackend == expectedBackend
      if !backendMatches {
        blockers.insert("backend-mismatch")
      }
    }

    let expectedFocused: Bool?
    switch expectedActivity {
    case "active": expectedFocused = true
    case "inactive": expectedFocused = false
    default:
      expectedFocused = nil
      blockers.insert("activity-invalid")
    }

    switch report.activity.status {
    case .simulated:
      blockers.insert("activity-simulated")
    case .missing:
      blockers.insert("activity-missing")
    case .real:
      if report.activity.isSimulated == true {
        blockers.insert("activity-simulated")
      }
    }

    if report.activity.status != .missing {
      let effective = report.activity.effective?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      let requested = report.activity.requested?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if effective != "active" && effective != "inactive" {
        blockers.insert("activity-invalid")
      } else if expectedFocused != nil {
        if effective != expectedActivity
          || (requested.map { !$0.isEmpty && $0 != expectedActivity } ?? false)
        {
          blockers.insert("activity-mismatch")
        }
      }
    }

    let focusConsistent =
      !report.frames.isEmpty
      && report.consistency.focusConsistent
      && report.frames.allSatisfy { $0.hostWindowFocused == report.diagnostics.hostWindowFocused }
    if !focusConsistent {
      blockers.insert("focus-inconsistent")
    }

    if let expectedFocused {
      let focusMatches =
        !report.frames.isEmpty
        && report.frames.allSatisfy { $0.hostWindowFocused == expectedFocused }
        && report.diagnostics.hostWindowFocused == expectedFocused
        && report.activity.hostWindowFocusedConsistentWithActivity != false
      if !focusMatches {
        blockers.insert("focus-mismatch")
      }
    }

    let diagScaleConsistent: Bool
    if let firstScale = report.frames.first?.scaleFactor,
      let diagScale = report.diagnostics.hostWindowScaleFactor
    {
      diagScaleConsistent = abs(diagScale - firstScale) <= scaleTolerance
    } else {
      diagScaleConsistent = true
    }
    if !report.consistency.scaleConsistent || !diagScaleConsistent {
      blockers.insert("scale-inconsistent")
    }

    if let expectedScale = scale {
      if !expectedScale.isFinite || expectedScale <= 0 {
        blockers.insert("scale-invalid")
      } else {
        let diagScaleMatches =
          report.diagnostics.hostWindowScaleFactor.map { abs($0 - expectedScale) <= scaleTolerance } ?? true
        let scaleMatches =
          !report.frames.isEmpty
          && report.frames.allSatisfy { abs($0.scaleFactor - expectedScale) <= scaleTolerance }
          && diagScaleMatches
        if !scaleMatches {
          blockers.insert("scale-mismatch")
        }
      }
    }

    return blockers.sorted()
  }
}
