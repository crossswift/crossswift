import Foundation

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
