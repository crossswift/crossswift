import Foundation

public enum HostCaptureMetadataSchema {
  public static let currentVersion = 2
}

public struct HostOSMetadata: Codable, Equatable, Hashable, Sendable {
  public let platform: String
  public let operatingSystemVersion: String
  public let operatingSystemVersionString: String

  public init(
    platform: String,
    operatingSystemVersion: String,
    operatingSystemVersionString: String
  ) {
    self.platform = platform
    self.operatingSystemVersion = operatingSystemVersion
    self.operatingSystemVersionString = operatingSystemVersionString
  }

  public static var currentPlatform: String {
    #if os(Windows)
    return "windows"
    #elseif os(Linux)
    return "linux"
    #elseif os(macOS)
    return "macOS"
    #else
    return "unknown"
    #endif
  }

  public static func current(processInfo: ProcessInfo = .processInfo) -> HostOSMetadata {
    let version = processInfo.operatingSystemVersion
    return HostOSMetadata(
      platform: currentPlatform,
      operatingSystemVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
      operatingSystemVersionString: processInfo.operatingSystemVersionString
    )
  }

  public var jsonObject: [String: Any] {
    [
      "platform": platform,
      "operatingSystemVersion": operatingSystemVersion,
      "operatingSystemVersionString": operatingSystemVersionString,
    ]
  }
}

public enum HostBuildMetadataError: Error, Equatable, CustomStringConvertible, Sendable {
  case invalidGitRevision(variable: String)
  case invalidSHA256(variable: String)

  public var description: String {
    switch self {
    case .invalidGitRevision(let variable):
      return "\(variable) must be a 7-40 character hexadecimal git SHA"
    case .invalidSHA256(let variable):
      return "\(variable) must be a 64-character hexadecimal SHA-256 digest"
    }
  }
}

public struct HostBuildMetadata: Codable, Equatable, Hashable, Sendable {
  public let nativeAPIRevision: String?
  public let coreRevision: String?
  public let sourceSHA256: String?
  public let binarySHA256: String?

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

  public var isEmpty: Bool {
    nativeAPIRevision == nil
      && coreRevision == nil
      && sourceSHA256 == nil
      && binarySHA256 == nil
  }

  public static func isValidGitSHA(_ value: String) -> Bool {
    (7...40).contains(value.unicodeScalars.count) && isASCIIHex(value)
  }

  public static func isValidSHA256(_ value: String) -> Bool {
    value.unicodeScalars.count == 64 && isASCIIHex(value)
  }

  public static func validatedGitRevision(
    for variable: String,
    from environment: [String: String]
  ) throws -> String? {
    guard let raw = environment[variable] else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard isValidGitSHA(trimmed) else {
      throw HostBuildMetadataError.invalidGitRevision(variable: variable)
    }
    return trimmed.lowercased()
  }

  public static func validatedSHA256(
    for variable: String,
    from environment: [String: String]
  ) throws -> String? {
    guard let raw = environment[variable] else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard isValidSHA256(trimmed) else {
      throw HostBuildMetadataError.invalidSHA256(variable: variable)
    }
    return trimmed.lowercased()
  }

  public static func fromEnvironment(
    _ environment: [String: String] = ProcessInfo.processInfo.environment
  ) throws -> HostBuildMetadata {
    try HostBuildMetadata(
      nativeAPIRevision: validatedGitRevision(
        for: "PARITY_NATIVEAPI_REVISION",
        from: environment
      ),
      coreRevision: validatedGitRevision(
        for: "PARITY_CORE_REVISION",
        from: environment
      ),
      sourceSHA256: validatedSHA256(
        for: "PARITY_SOURCE_SHA256",
        from: environment
      ),
      binarySHA256: validatedSHA256(
        for: "PARITY_BINARY_SHA256",
        from: environment
      )
    )
  }

  public func validate() throws {
    if let nativeAPIRevision, !Self.isValidGitSHA(nativeAPIRevision) {
      throw HostBuildMetadataError.invalidGitRevision(variable: "PARITY_NATIVEAPI_REVISION")
    }
    if let coreRevision, !Self.isValidGitSHA(coreRevision) {
      throw HostBuildMetadataError.invalidGitRevision(variable: "PARITY_CORE_REVISION")
    }
    if let sourceSHA256, !Self.isValidSHA256(sourceSHA256) {
      throw HostBuildMetadataError.invalidSHA256(variable: "PARITY_SOURCE_SHA256")
    }
    if let binarySHA256, !Self.isValidSHA256(binarySHA256) {
      throw HostBuildMetadataError.invalidSHA256(variable: "PARITY_BINARY_SHA256")
    }
  }

  public var jsonObject: [String: Any] {
    var record: [String: Any] = [:]
    if let nativeAPIRevision {
      record["nativeAPIRevision"] = nativeAPIRevision
    }
    if let coreRevision {
      record["coreRevision"] = coreRevision
    }
    if let sourceSHA256 {
      record["sourceSHA256"] = sourceSHA256
    }
    if let binarySHA256 {
      record["binarySHA256"] = binarySHA256
    }
    return record
  }

  private static func isASCIIHex(_ value: String) -> Bool {
    !value.isEmpty
      && value.unicodeScalars.allSatisfy { scalar in
        (48...57).contains(scalar.value)
          || (65...70).contains(scalar.value)
          || (97...102).contains(scalar.value)
      }
  }
}

public struct HostCaptureProvenance: Equatable, Hashable, Sendable {
  public let sourceRevision: String?
  public let build: HostBuildMetadata

  public init(sourceRevision: String? = nil, build: HostBuildMetadata = HostBuildMetadata()) {
    self.sourceRevision = sourceRevision
    self.build = build
  }

  public static func fromEnvironment(
    _ environment: [String: String] = ProcessInfo.processInfo.environment
  ) throws -> HostCaptureProvenance {
    let sourceRevision = try HostBuildMetadata.validatedGitRevision(
      for: "PARITY_SOURCE_REVISION",
      from: environment
    )
    let build = try HostBuildMetadata.fromEnvironment(environment)
    return HostCaptureProvenance(sourceRevision: sourceRevision, build: build)
  }

  public func apply(to metadata: inout [String: Any]) {
    metadata["schemaVersion"] = HostCaptureMetadataSchema.currentVersion
    metadata["build"] = build.jsonObject
    if let sourceRevision {
      metadata["sourceRevision"] = sourceRevision
    }
  }
}

public enum FrameCaptureOutcome: String, Codable, Equatable, Sendable {
  case capturable
  case timeout
  case unsupported
  case failed
}

public enum FrameCaptureStage: String, Codable, Equatable, Sendable {
  case none
  case layoutCommitted
  case painted
  case presented
  case capturable
}

public enum FrameNotificationStatus: String, Codable, Equatable, Sendable {
  case none
  case completed
  case coalesced
  case windowHidden
  case windowMinimized
  case windowClosed
  case viewDetached
  case unsupported
  case unavailable
}

public struct FrameNotificationRecord: Equatable, Sendable {
  public let viewId: UInt32
  public let updateId: UInt64
  public let presentedUpdateId: UInt64
  public let requestedStage: FrameCaptureStage
  public let reachedStage: FrameCaptureStage
  public let status: FrameNotificationStatus

  public init(
    viewId: UInt32,
    updateId: UInt64,
    presentedUpdateId: UInt64,
    requestedStage: FrameCaptureStage,
    reachedStage: FrameCaptureStage,
    status: FrameNotificationStatus
  ) {
    self.viewId = viewId
    self.updateId = updateId
    self.presentedUpdateId = presentedUpdateId
    self.requestedStage = requestedStage
    self.reachedStage = reachedStage
    self.status = status
  }
}

public struct FrameCaptureMetadata: Codable, Equatable, Sendable {
  public let outcome: FrameCaptureOutcome
  public let featureSupport: String
  public let guaranteedStage: String
  public let requestedStage: String
  public let requestId: UInt64?
  public let matchedUpdateId: UInt64?
  public let presentedUpdateId: UInt64?
  public let reachedStage: String?
  public let status: String?
  public let timedOut: Bool
  public let cancelled: Bool

  public init(
    outcome: FrameCaptureOutcome,
    featureSupport: String,
    guaranteedStage: String,
    requestedStage: String,
    requestId: UInt64?,
    matchedUpdateId: UInt64?,
    presentedUpdateId: UInt64?,
    reachedStage: String?,
    status: String?,
    timedOut: Bool,
    cancelled: Bool
  ) {
    self.outcome = outcome
    self.featureSupport = featureSupport
    self.guaranteedStage = guaranteedStage
    self.requestedStage = requestedStage
    self.requestId = requestId
    self.matchedUpdateId = matchedUpdateId
    self.presentedUpdateId = presentedUpdateId
    self.reachedStage = reachedStage
    self.status = status
    self.timedOut = timedOut
    self.cancelled = cancelled
  }

  public var jsonObject: [String: Any] {
    var record: [String: Any] = [
      "outcome": outcome.rawValue,
      "featureSupport": featureSupport,
      "guaranteedStage": guaranteedStage,
      "requestedStage": requestedStage,
      "timedOut": timedOut,
      "cancelled": cancelled,
    ]
    if let requestId {
      record["requestId"] = NSNumber(value: requestId)
    }
    if let matchedUpdateId {
      record["matchedUpdateId"] = NSNumber(value: matchedUpdateId)
    }
    if let presentedUpdateId {
      record["presentedUpdateId"] = NSNumber(value: presentedUpdateId)
    }
    if let reachedStage {
      record["reachedStage"] = reachedStage
    }
    if let status {
      record["status"] = status
    }
    return record
  }
}

public enum FrameCaptureClassifier {
  public static func classify(
    status: FrameNotificationStatus,
    reachedStage: FrameCaptureStage,
    requiredStage: FrameCaptureStage = .capturable
  ) -> FrameCaptureOutcome? {
    switch status {
    case .none:
      return nil
    case .unsupported:
      return .unsupported
    case .completed:
      return reachedStage == requiredStage ? .capturable : .failed
    case .coalesced, .windowHidden, .windowMinimized, .windowClosed, .viewDetached, .unavailable:
      return .failed
    }
  }

  public static func resolveWait(
    targetViewId: UInt32,
    requestId: UInt64,
    requiredStage: FrameCaptureStage = .capturable,
    maxPumps: Int,
    drainEvents: () -> [FrameNotificationRecord],
    pump: () -> Void
  ) -> (outcome: FrameCaptureOutcome, matched: FrameNotificationRecord?) {
    var byUpdateId: [UInt64: FrameNotificationRecord] = [:]

    func ingest(_ batch: [FrameNotificationRecord]) {
      for event in batch where event.viewId == targetViewId {
        if let existing = byUpdateId[event.updateId],
          classify(
            status: existing.status,
            reachedStage: existing.reachedStage,
            requiredStage: requiredStage
          ) != nil
        {
          continue
        }
        byUpdateId[event.updateId] = event
      }
    }

    func resolveCurrent() -> (outcome: FrameCaptureOutcome, matched: FrameNotificationRecord)? {
      guard let matched = byUpdateId[requestId],
        matched.updateId == requestId,
        let outcome = classify(
          status: matched.status,
          reachedStage: matched.reachedStage,
          requiredStage: requiredStage
        )
      else {
        return nil
      }
      return (outcome, matched)
    }

    for _ in 0..<max(0, maxPumps) {
      ingest(drainEvents())
      if let resolved = resolveCurrent() {
        return (resolved.outcome, resolved.matched)
      }
      pump()
    }
    ingest(drainEvents())
    if let resolved = resolveCurrent() {
      return (resolved.outcome, resolved.matched)
    }
    return (.timeout, byUpdateId[requestId])
  }

  public static func resolveWait(
    targetViewId: UInt32,
    requestId: UInt64,
    requiredStage: FrameCaptureStage = .capturable,
    pumpBatches: [[FrameNotificationRecord]]
  ) -> (outcome: FrameCaptureOutcome, matched: FrameNotificationRecord?) {
    var index = 0
    var pending: [FrameNotificationRecord] = []
    return resolveWait(
      targetViewId: targetViewId,
      requestId: requestId,
      requiredStage: requiredStage,
      maxPumps: pumpBatches.count,
      drainEvents: {
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        return batch
      },
      pump: {
        pending = pumpBatches[index]
        index += 1
      }
    )
  }
}
