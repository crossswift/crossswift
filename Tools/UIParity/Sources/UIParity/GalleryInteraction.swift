import Foundation

// MARK: - Event & Expectation Schema

/// Lifecycle phase emitted by ProbeApp interactive single-specimen runs.
public enum GalleryInteractionEventKind: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case initial
  case change
  case reset
}

/// One interaction event record emitted by `DesktopShapeProbe specimen` (or compatible ProbeApp runner).
public struct GalleryInteractionEvent: Codable, Equatable, Hashable, Sendable {
  public let schemaVersion: Int
  public let specimenID: String
  public let appearance: String
  public let controlKind: String
  public let enabled: Bool
  public let sequence: Int
  public let event: GalleryInteractionEventKind
  public let status: String
  public let activationCount: Int
  public let callbackCount: Int
  public let resetCount: Int
  public let toggleValue: Bool?
  public let pid: Int

  public init(
    schemaVersion: Int = 1,
    specimenID: String,
    appearance: String,
    controlKind: String,
    enabled: Bool,
    sequence: Int,
    event: GalleryInteractionEventKind,
    status: String,
    activationCount: Int,
    callbackCount: Int,
    resetCount: Int,
    toggleValue: Bool? = nil,
    pid: Int
  ) {
    self.schemaVersion = schemaVersion
    self.specimenID = specimenID
    self.appearance = appearance
    self.controlKind = controlKind
    self.enabled = enabled
    self.sequence = sequence
    self.event = event
    self.status = status
    self.activationCount = activationCount
    self.callbackCount = callbackCount
    self.resetCount = resetCount
    self.toggleValue = toggleValue
    self.pid = pid
  }
}

/// Expected state produced by one user action (`change` event) before `reset`.
public struct GalleryInteractionExpectedChange: Codable, Equatable, Hashable, Sendable {
  public let status: String
  public let toggleValue: Bool?
  public let activationCount: Int?

  public init(
    status: String,
    toggleValue: Bool? = nil,
    activationCount: Int? = nil
  ) {
    self.status = status
    self.toggleValue = toggleValue
    self.activationCount = activationCount
  }
}

/// Independent declarative expectation for one single-specimen interaction run:
/// `initial` -> 0..N `change` events (1..N for enabled controls unless `expectsNoChange == true`,
/// 0 for disabled controls) -> `reset`.
public struct GalleryInteractionExpectation: Codable, Equatable, Hashable, Sendable {
  public static let currentSchemaVersion = 1

  public let schemaVersion: Int
  public let specimenID: String
  public let appearance: ParityAppearance
  public let controlKind: String
  public let enabled: Bool
  public let initialStatus: String
  public let initialToggleValue: Bool?
  public let expectedChanges: [GalleryInteractionExpectedChange]
  public let resetStatus: String?
  public let resetToggleValue: Bool?
  public let expectsNoChange: Bool?

  public init(
    schemaVersion: Int = GalleryInteractionExpectation.currentSchemaVersion,
    specimenID: String,
    appearance: ParityAppearance,
    controlKind: String,
    enabled: Bool,
    initialStatus: String,
    initialToggleValue: Bool? = nil,
    expectedChanges: [GalleryInteractionExpectedChange] = [],
    resetStatus: String? = nil,
    resetToggleValue: Bool? = nil,
    expectsNoChange: Bool? = nil
  ) {
    self.schemaVersion = schemaVersion
    self.specimenID = specimenID
    self.appearance = appearance
    self.controlKind = controlKind
    self.enabled = enabled
    self.initialStatus = initialStatus
    self.initialToggleValue = initialToggleValue
    self.expectedChanges = expectedChanges
    self.resetStatus = resetStatus
    self.resetToggleValue = resetToggleValue
    self.expectsNoChange = expectsNoChange
  }

  /// Strictly validates expectation structure and internal consistency before comparing events.
  public func validate() throws {
    try validateMetadata()
    try validateEnabledAndToggleRules()
    try validateExpectedChanges()
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    try encodeDeterministicJSON(self, prettyPrinted: prettyPrinted)
  }

  public static func decode(from data: Data) throws -> GalleryInteractionExpectation {
    try GalleryInteractionVerifier.decodeExpectation(from: data)
  }

  private func validateMetadata() throws {
    guard schemaVersion == Self.currentSchemaVersion else {
      throw GalleryInteractionError.unsupportedExpectationSchemaVersion(schemaVersion)
    }
    try requireTrimmedNonEmpty(specimenID, field: "specimenID")
    try requireTrimmedNonEmpty(controlKind, field: "controlKind")
    try requireNonBlank(initialStatus, field: "initialStatus")
    if let resetStatus {
      try requireNonBlank(resetStatus, field: "resetStatus", reason: "must be non-empty when specified")
    }
  }

  private func validateEnabledAndToggleRules() throws {
    if controlKind != "toggle" {
      if initialToggleValue != nil {
        throw GalleryInteractionError.contradictoryExpectation(
          field: "initialToggleValue",
          reason: "non-toggle expectation cannot specify initialToggleValue"
        )
      }
      if resetToggleValue != nil {
        throw GalleryInteractionError.contradictoryExpectation(
          field: "resetToggleValue",
          reason: "non-toggle expectation cannot specify resetToggleValue"
        )
      }
    }

    if expectsNoChange == true {
      guard expectedChanges.isEmpty else {
        throw GalleryInteractionError.contradictoryExpectation(
          field: "expectsNoChange",
          reason: "expectsNoChange=true cannot be combined with non-empty expectedChanges"
        )
      }
      try validateNoChangeResetConsistency(label: "no-change expectation")
      return
    }

    if enabled {
      guard !expectedChanges.isEmpty else {
        throw GalleryInteractionError.contradictoryExpectation(
          field: "expectedChanges",
          reason: "enabled control expectation must expect at least one change event or set expectsNoChange to true"
        )
      }
      return
    }

    if expectsNoChange == false {
      throw GalleryInteractionError.contradictoryExpectation(
        field: "expectsNoChange",
        reason: "disabled control expectation cannot set expectsNoChange to false"
      )
    }
    guard expectedChanges.isEmpty else {
      throw GalleryInteractionError.contradictoryExpectation(
        field: "expectedChanges",
        reason: "disabled control expectation must not expect change events"
      )
    }
    try validateNoChangeResetConsistency(label: "disabled control")
  }

  private func validateNoChangeResetConsistency(label: String) throws {
    if let resetStatus, resetStatus != initialStatus {
      throw GalleryInteractionError.contradictoryExpectation(
        field: "resetStatus",
        reason: "\(label) resetStatus must match initialStatus"
      )
    }
    if let resetToggleValue, let initialToggleValue, resetToggleValue != initialToggleValue {
      throw GalleryInteractionError.contradictoryExpectation(
        field: "resetToggleValue",
        reason: "\(label) resetToggleValue must match initialToggleValue"
      )
    }
  }

  private func validateExpectedChanges() throws {
    let isButton = controlKind == "button"
    let isToggle = controlKind == "toggle"
    var previousToggle = initialToggleValue

    for (index, change) in expectedChanges.enumerated() {
      let prefix = "expectedChanges[\(index)]"
      try requireNonBlank(change.status, field: "\(prefix).status")

      if let expectedActivation = change.activationCount {
        guard expectedActivation >= 0 else {
          throw GalleryInteractionError.invalidExpectationField(
            field: "\(prefix).activationCount",
            reason: "must be non-negative"
          )
        }
        let required = isButton ? (index + 1) : 0
        guard expectedActivation == required else {
          throw GalleryInteractionError.contradictoryExpectation(
            field: "\(prefix).activationCount",
            reason: isButton
              ? "button activationCount must increment by 1 per change"
              : "non-button activationCount must be 0"
          )
        }
      }

      if let changeToggle = change.toggleValue {
        guard isToggle else {
          throw GalleryInteractionError.contradictoryExpectation(
            field: "\(prefix).toggleValue",
            reason: "non-toggle expectation cannot specify toggleValue"
          )
        }
        if let prevToggle = previousToggle, prevToggle == changeToggle {
          throw GalleryInteractionError.contradictoryExpectation(
            field: "\(prefix).toggleValue",
            reason: "toggle change must flip toggleValue from the previous state"
          )
        }
        previousToggle = changeToggle
      } else if isToggle {
        previousToggle = nil
      }
    }
  }

  private func requireTrimmedNonEmpty(_ value: String, field: String) throws {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed == value else {
      throw GalleryInteractionError.invalidExpectationField(
        field: field,
        reason: "must be non-empty without leading or trailing whitespace"
      )
    }
  }

  private func requireNonBlank(
    _ value: String,
    field: String,
    reason: String = "must be non-empty"
  ) throws {
    guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw GalleryInteractionError.invalidExpectationField(field: field, reason: reason)
    }
  }
}

// MARK: - Input Errors (CLI Exit Code 2)

/// Invalid-input errors thrown before or during decoding and expectation validation.
/// Error descriptions never echo raw input payloads, raw status strings, or user-entered text.
public enum GalleryInteractionError: Error, Equatable, Sendable, CustomStringConvertible {
  case unreadableEventsFile(path: String)
  case unreadableExpectationFile(path: String)
  case invalidEventsJSON(reason: String)
  case invalidExpectationJSON(reason: String)
  case emptyEvents
  case unsupportedExpectationSchemaVersion(Int)
  case invalidExpectationField(field: String, reason: String)
  case contradictoryExpectation(field: String, reason: String)

  public var code: String {
    switch self {
    case .unreadableEventsFile: return "unreadable-events-file"
    case .unreadableExpectationFile: return "unreadable-expectation-file"
    case .invalidEventsJSON: return "invalid-events-json"
    case .invalidExpectationJSON: return "invalid-expectation-json"
    case .emptyEvents: return "empty-events"
    case .unsupportedExpectationSchemaVersion: return "unsupported-expectation-schema-version"
    case .invalidExpectationField: return "invalid-expectation-field"
    case .contradictoryExpectation: return "contradictory-expectation"
    }
  }

  public var description: String {
    switch self {
    case .unreadableEventsFile(let path):
      return "[\(code)] Unreadable events file '\(path)'"
    case .unreadableExpectationFile(let path):
      return "[\(code)] Unreadable expectation file '\(path)'"
    case .invalidEventsJSON(let reason):
      return "[\(code)] Invalid events JSON: \(reason)"
    case .invalidExpectationJSON(let reason):
      return "[\(code)] Invalid expectation JSON: \(reason)"
    case .emptyEvents:
      return "[\(code)] Events array is empty; expected at least initial and reset events"
    case .unsupportedExpectationSchemaVersion(let version):
      return "[\(code)] Unsupported expectation schemaVersion \(version); expected \(GalleryInteractionExpectation.currentSchemaVersion)"
    case .invalidExpectationField(let field, let reason):
      return "[\(code)] Invalid expectation field '\(field)': \(reason)"
    case .contradictoryExpectation(let field, let reason):
      return "[\(code)] Contradictory expectation for field '\(field)': \(reason)"
    }
  }
}

// MARK: - Verification Diagnostics & Report (CLI Exit Code 0 / 1)

/// Machine-readable mismatch codes emitted when a recorded interaction run disagrees with expectation
/// or violates single-process ProbeApp interaction invariants.
public enum GalleryInteractionMismatchCode: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case schemaVersionMismatch = "schema-version-mismatch"
  case invalidPID = "invalid-pid"
  case pidMismatch = "pid-mismatch"
  case sequenceMismatch = "sequence-mismatch"
  case specimenIDMismatch = "specimen-id-mismatch"
  case appearanceMismatch = "appearance-mismatch"
  case controlKindMismatch = "control-kind-mismatch"
  case enabledMismatch = "enabled-mismatch"
  case missingInitialEvent = "missing-initial-event"
  case duplicateInitialEvent = "duplicate-initial-event"
  case missingResetEvent = "missing-reset-event"
  case duplicateResetEvent = "duplicate-reset-event"
  case eventAfterReset = "event-after-reset"
  case disabledControlChanged = "disabled-control-changed"
  case changeCountMismatch = "change-count-mismatch"
  case activationCountMismatch = "activation-count-mismatch"
  case callbackCountMismatch = "callback-count-mismatch"
  case resetCallbackCountMismatch = "reset-callback-count-mismatch"
  case finalCallbackCountMismatch = "final-callback-count-mismatch"
  case resetCountMismatch = "reset-count-mismatch"
  case initialStatusMismatch = "initial-status-mismatch"
  case changeStatusMismatch = "change-status-mismatch"
  case resetStatusMismatch = "reset-status-mismatch"
  case missingToggleValue = "missing-toggle-value"
  case unexpectedToggleValue = "unexpected-toggle-value"
  case initialToggleValueMismatch = "initial-toggle-value-mismatch"
  case changeToggleValueMismatch = "change-toggle-value-mismatch"
  case toggleValueUnchanged = "toggle-value-unchanged"
  case resetToggleValueMismatch = "reset-toggle-value-mismatch"
}

/// Redacted diagnostic entry identifying a mismatch strictly by code, field name, and indices.
/// Never echoes raw event logs, raw status text, passwords, or user-entered input.
public struct GalleryInteractionMismatch: Codable, Equatable, Hashable, Sendable {
  public let code: GalleryInteractionMismatchCode
  public let field: String
  public let eventIndex: Int?
  public let changeIndex: Int?
  public let sequence: Int?
  public let message: String

  public init(
    code: GalleryInteractionMismatchCode,
    field: String,
    eventIndex: Int? = nil,
    changeIndex: Int? = nil,
    sequence: Int? = nil,
    message: String
  ) {
    self.code = code
    self.field = field
    self.eventIndex = eventIndex
    self.changeIndex = changeIndex
    self.sequence = sequence
    self.message = message
  }

  private enum CodingKeys: String, CodingKey {
    case code, field, eventIndex, changeIndex, sequence, message
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(code, forKey: .code)
    try container.encode(field, forKey: .field)
    try container.encode(eventIndex, forKey: .eventIndex)
    try container.encode(changeIndex, forKey: .changeIndex)
    try container.encode(sequence, forKey: .sequence)
    try container.encode(message, forKey: .message)
  }
}

/// Numeric counts summarizing one verified single-specimen interaction session.
public struct GalleryInteractionSummary: Codable, Equatable, Hashable, Sendable {
  public let totalEvents: Int
  public let expectedEventCount: Int
  public let observedInitialCount: Int
  public let observedChangeCount: Int
  public let expectedChangeCount: Int
  public let observedResetCount: Int
  public let finalCallbackCount: Int
  public let expectedFinalCallbackCount: Int
  public let distinctPIDCount: Int
  public let mismatchCount: Int

  public init(
    totalEvents: Int,
    expectedEventCount: Int,
    observedInitialCount: Int,
    observedChangeCount: Int,
    expectedChangeCount: Int,
    observedResetCount: Int,
    finalCallbackCount: Int,
    expectedFinalCallbackCount: Int,
    distinctPIDCount: Int,
    mismatchCount: Int
  ) {
    self.totalEvents = totalEvents
    self.expectedEventCount = expectedEventCount
    self.observedInitialCount = observedInitialCount
    self.observedChangeCount = observedChangeCount
    self.expectedChangeCount = expectedChangeCount
    self.observedResetCount = observedResetCount
    self.finalCallbackCount = finalCallbackCount
    self.expectedFinalCallbackCount = expectedFinalCallbackCount
    self.distinctPIDCount = distinctPIDCount
    self.mismatchCount = mismatchCount
  }
}

/// Machine-readable verification report for one single-specimen interaction run.
/// Explicitly scopes its verdict to a single run and never claims full Gallery behavioral verification.
public struct GalleryInteractionReport: Codable, Equatable, Sendable {
  public static let singleSpecimenRunScope =
    "single-specimen-interaction-run-only-not-full-gallery-behavior-verification"

  public let schemaVersion: Int
  public let verdictScope: String
  public let fullGalleryBehaviorVerified: Bool
  public let passed: Bool
  public let specimenID: String
  public let appearance: ParityAppearance
  public let controlKind: String
  public let enabled: Bool
  public let summary: GalleryInteractionSummary
  public let mismatches: [GalleryInteractionMismatch]

  public init(
    schemaVersion: Int = GalleryInteractionExpectation.currentSchemaVersion,
    verdictScope: String = GalleryInteractionReport.singleSpecimenRunScope,
    fullGalleryBehaviorVerified: Bool = false,
    passed: Bool,
    specimenID: String,
    appearance: ParityAppearance,
    controlKind: String,
    enabled: Bool,
    summary: GalleryInteractionSummary,
    mismatches: [GalleryInteractionMismatch]
  ) {
    self.schemaVersion = schemaVersion
    self.verdictScope = verdictScope
    self.fullGalleryBehaviorVerified = fullGalleryBehaviorVerified
    self.passed = passed
    self.specimenID = specimenID
    self.appearance = appearance
    self.controlKind = controlKind
    self.enabled = enabled
    self.summary = summary
    self.mismatches = mismatches
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    try encodeDeterministicJSON(self, prettyPrinted: prettyPrinted)
  }

  public static func decode(from data: Data) throws -> GalleryInteractionReport {
    try JSONDecoder().decode(GalleryInteractionReport.self, from: data)
  }
}

// MARK: - Verification Engine (Input Decoding & Entrypoints)

public enum GalleryInteractionVerifier {
  /// Strictly decodes a non-empty JSON array of ProbeApp interaction events.
  /// Rejects empty files, static screenshots, manifest objects, and malformed entries without leaking raw payloads.
  public static func decodeEvents(from data: Data) throws -> [GalleryInteractionEvent] {
    guard !data.isEmpty else {
      throw GalleryInteractionError.invalidEventsJSON(reason: "empty payload")
    }
    let events: [GalleryInteractionEvent]
    do {
      events = try JSONDecoder().decode([GalleryInteractionEvent].self, from: data)
    } catch {
      throw GalleryInteractionError.invalidEventsJSON(reason: safeDecodingReason(error))
    }
    guard !events.isEmpty else {
      throw GalleryInteractionError.emptyEvents
    }
    return events
  }

  /// Strictly decodes and validates a single-specimen interaction expectation JSON object.
  public static func decodeExpectation(from data: Data) throws -> GalleryInteractionExpectation {
    guard !data.isEmpty else {
      throw GalleryInteractionError.invalidExpectationJSON(reason: "empty payload")
    }
    let expectation: GalleryInteractionExpectation
    do {
      expectation = try JSONDecoder().decode(GalleryInteractionExpectation.self, from: data)
    } catch {
      throw GalleryInteractionError.invalidExpectationJSON(reason: safeDecodingReason(error))
    }
    try expectation.validate()
    return expectation
  }

  /// Loads `events.json` and `expectation.json` from disk and verifies the recorded interaction run.
  public static func verify(
    eventsURL: URL,
    expectationURL: URL
  ) throws -> GalleryInteractionReport {
    let eventsData = try readFile(at: eventsURL) {
      GalleryInteractionError.unreadableEventsFile(path: $0)
    }
    let expectationData = try readFile(at: expectationURL) {
      GalleryInteractionError.unreadableExpectationFile(path: $0)
    }
    return try verify(eventsData: eventsData, expectationData: expectationData)
  }

  /// Decodes raw JSON bytes for events and expectation and verifies the interaction run.
  public static func verify(
    eventsData: Data,
    expectationData: Data
  ) throws -> GalleryInteractionReport {
    let events = try decodeEvents(from: eventsData)
    let expectation = try decodeExpectation(from: expectationData)
    return try verify(events: events, expectation: expectation)
  }

  /// Strictly verifies a decoded interaction event sequence against an independent expectation.
  public static func verify(
    events: [GalleryInteractionEvent],
    expectation: GalleryInteractionExpectation
  ) throws -> GalleryInteractionReport {
    try expectation.validate()
    guard !events.isEmpty else {
      throw GalleryInteractionError.emptyEvents
    }
    var session = SessionVerifier(events: events, expectation: expectation)
    return session.run()
  }

  private static func readFile(
    at url: URL,
    makeError: (String) -> GalleryInteractionError
  ) throws -> Data {
    do {
      return try Data(contentsOf: url)
    } catch {
      throw makeError(url.path)
    }
  }

  private static func safeDecodingReason(_ error: Error) -> String {
    guard let decodingError = error as? DecodingError else {
      return "malformed JSON payload"
    }
    switch decodingError {
    case .keyNotFound(let key, let context):
      return "missing required key '\(key.stringValue)' at \(safeCodingPath(context.codingPath))"
    case .typeMismatch(_, let context):
      return "type mismatch at \(safeCodingPath(context.codingPath))"
    case .valueNotFound(_, let context):
      return "null value for required field at \(safeCodingPath(context.codingPath))"
    case .dataCorrupted(let context):
      return context.codingPath.isEmpty
        ? "malformed JSON payload"
        : "invalid value at \(safeCodingPath(context.codingPath))"
    @unknown default:
      return "malformed JSON payload"
    }
  }

  private static func safeCodingPath(_ path: [CodingKey]) -> String {
    guard !path.isEmpty else { return "root" }
    return path.map { key in
      if let index = key.intValue {
        return "[\(index)]"
      }
      return key.stringValue
    }.joined(separator: ".")
  }
}

// MARK: - Modular Session Verifier

private struct SessionVerifier {
  let events: [GalleryInteractionEvent]
  let expectation: GalleryInteractionExpectation
  let isButton: Bool
  let isToggle: Bool
  let expectedResetStatus: String
  let sessionPID: Int

  var recorder = MismatchRecorder()
  var distinctPIDs: Set<Int> = []
  var observedInitialCount = 0
  var observedChangeCount = 0
  var observedResetCount = 0
  var sawInitial = false
  var sawReset = false
  var expectedActivationCount = 0
  var expectedCallbackCount = 0
  var expectedResetCount = 0
  var previousEvent: GalleryInteractionEvent?

  init(events: [GalleryInteractionEvent], expectation: GalleryInteractionExpectation) {
    self.events = events
    self.expectation = expectation
    self.isButton = expectation.controlKind == "button"
    self.isToggle = expectation.controlKind == "toggle"
    self.expectedResetStatus = expectation.resetStatus ?? expectation.initialStatus
    self.sessionPID = events[0].pid
    self.distinctPIDs.reserveCapacity(events.count)
  }

  mutating func run() -> GalleryInteractionReport {
    for (index, event) in events.enumerated() {
      distinctPIDs.insert(event.pid)
      verifyEnvelope(event, at: index)
      verifyLifecycle(event, at: index)
      previousEvent = event
    }
    verifyCompleteness()
    return buildReport()
  }

  private mutating func verifyEnvelope(_ event: GalleryInteractionEvent, at index: Int) {
    let seq = event.sequence
    if event.schemaVersion != expectation.schemaVersion {
      recorder.record(.schemaVersionMismatch, eventIndex: index, sequence: seq)
    }
    if event.pid <= 0 {
      recorder.record(.invalidPID, eventIndex: index, sequence: seq)
    } else if index > 0 && event.pid != sessionPID {
      recorder.record(.pidMismatch, eventIndex: index, sequence: seq)
    }
    if event.sequence != index + 1 {
      recorder.record(.sequenceMismatch, eventIndex: index, sequence: seq, expectedCount: index + 1)
    }
    if event.specimenID != expectation.specimenID {
      recorder.record(.specimenIDMismatch, eventIndex: index, sequence: seq)
    }
    if event.appearance != expectation.appearance.rawValue {
      recorder.record(.appearanceMismatch, eventIndex: index, sequence: seq)
    }
    if event.controlKind != expectation.controlKind {
      recorder.record(.controlKindMismatch, eventIndex: index, sequence: seq)
    }
    if event.enabled != expectation.enabled {
      recorder.record(.enabledMismatch, eventIndex: index, sequence: seq)
    }

    let expectsToggle = isToggle || expectation.initialToggleValue != nil
    if expectsToggle && event.toggleValue == nil {
      recorder.record(.missingToggleValue, eventIndex: index, sequence: seq)
    } else if !expectsToggle && event.toggleValue != nil {
      recorder.record(.unexpectedToggleValue, eventIndex: index, sequence: seq)
    }
  }

  private mutating func verifyLifecycle(_ event: GalleryInteractionEvent, at index: Int) {
    if index == 0 && event.event != .initial {
      recorder.record(.missingInitialEvent, eventIndex: 0, sequence: event.sequence)
    }
    switch event.event {
    case .initial:
      verifyInitialEvent(event, at: index)
    case .change:
      verifyChangeEvent(event, at: index)
    case .reset:
      verifyResetEvent(event, at: index)
    }
  }

  private mutating func verifyInitialEvent(_ event: GalleryInteractionEvent, at index: Int) {
    observedInitialCount += 1
    let seq = event.sequence
    if index > 0 {
      if sawReset {
        recorder.record(.eventAfterReset, eventIndex: index, sequence: seq)
      }
      recorder.record(.duplicateInitialEvent, eventIndex: index, sequence: seq)
      return
    }

    sawInitial = true
    if event.activationCount != 0 {
      recorder.record(.activationCountMismatch, eventIndex: 0, sequence: seq, phase: .initial)
    }
    if event.callbackCount != 0 {
      recorder.record(.callbackCountMismatch, eventIndex: 0, sequence: seq, phase: .initial)
    }
    if event.resetCount != 0 {
      recorder.record(.resetCountMismatch, eventIndex: 0, sequence: seq, phase: .initial)
    }
    if event.status != expectation.initialStatus {
      recorder.record(.initialStatusMismatch, eventIndex: 0, sequence: seq)
    }
    if let expectedToggle = expectation.initialToggleValue,
      let actualToggle = event.toggleValue,
      actualToggle != expectedToggle
    {
      recorder.record(.initialToggleValueMismatch, eventIndex: 0, sequence: seq)
    }
  }

  private mutating func verifyChangeEvent(_ event: GalleryInteractionEvent, at index: Int) {
    let changeIndex = observedChangeCount
    observedChangeCount += 1
    let seq = event.sequence

    if sawReset {
      recorder.record(.eventAfterReset, eventIndex: index, changeIndex: changeIndex, sequence: seq)
    }
    if !expectation.enabled {
      recorder.record(
        .disabledControlChanged,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq
      )
    }

    let expectedChange = changeIndex < expectation.expectedChanges.count
      ? expectation.expectedChanges[changeIndex]
      : nil
    verifyChangeCounters(event, at: index, changeIndex: changeIndex, expectedChange: expectedChange)
    verifyChangeOutcome(event, at: index, changeIndex: changeIndex, expectedChange: expectedChange)
  }

  private mutating func verifyChangeCounters(
    _ event: GalleryInteractionEvent,
    at index: Int,
    changeIndex: Int,
    expectedChange: GalleryInteractionExpectedChange?
  ) {
    let seq = event.sequence
    expectedCallbackCount += 1
    if isButton {
      expectedActivationCount += 1
    }

    let callbackStepInvalid = previousEvent.map {
      !Self.isIncrementedByOne(from: $0.callbackCount, to: event.callbackCount)
    } ?? false
    if event.callbackCount != expectedCallbackCount || callbackStepInvalid {
      recorder.record(
        .callbackCountMismatch,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq,
        phase: .change
      )
    }

    let expectedActivation = expectedChange?.activationCount ?? (isButton ? expectedActivationCount : 0)
    let activationStepInvalid = isButton && (previousEvent.map {
      !Self.isIncrementedByOne(from: $0.activationCount, to: event.activationCount)
    } ?? false)
    if event.activationCount != expectedActivation || activationStepInvalid {
      recorder.record(
        .activationCountMismatch,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq,
        phase: .change
      )
    }

    if event.resetCount != expectedResetCount {
      recorder.record(
        .resetCountMismatch,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq,
        phase: .change
      )
    }
  }

  private mutating func verifyChangeOutcome(
    _ event: GalleryInteractionEvent,
    at index: Int,
    changeIndex: Int,
    expectedChange: GalleryInteractionExpectedChange?
  ) {
    let seq = event.sequence
    if isToggle,
      let prevToggle = previousEvent?.toggleValue,
      let actualToggle = event.toggleValue,
      actualToggle == prevToggle
    {
      recorder.record(
        .toggleValueUnchanged,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq
      )
    }

    guard let expectedChange else { return }
    if event.status != expectedChange.status {
      recorder.record(
        .changeStatusMismatch,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq
      )
    }
    if let expectedToggle = expectedChange.toggleValue,
      let actualToggle = event.toggleValue,
      actualToggle != expectedToggle
    {
      recorder.record(
        .changeToggleValueMismatch,
        eventIndex: index,
        changeIndex: changeIndex,
        sequence: seq
      )
    }
  }

  private mutating func verifyResetEvent(_ event: GalleryInteractionEvent, at index: Int) {
    observedResetCount += 1
    let seq = event.sequence
    if sawReset {
      recorder.record(.duplicateResetEvent, eventIndex: index, sequence: seq)
    }
    sawReset = true
    expectedResetCount += 1
    expectedActivationCount = 0

    if event.resetCount != 1 || event.resetCount != expectedResetCount {
      recorder.record(.resetCountMismatch, eventIndex: index, sequence: seq, phase: .reset)
    }
    if event.activationCount != 0 {
      recorder.record(.activationCountMismatch, eventIndex: index, sequence: seq, phase: .reset)
    }

    let callbackChanged = previousEvent.map { event.callbackCount != $0.callbackCount } ?? false
    if event.callbackCount != expectedCallbackCount || callbackChanged {
      recorder.record(.resetCallbackCountMismatch, eventIndex: index, sequence: seq)
    }
    if event.status != expectedResetStatus {
      recorder.record(.resetStatusMismatch, eventIndex: index, sequence: seq)
    }

    let expectedResetToggle =
      expectation.resetToggleValue
      ?? expectation.initialToggleValue
      ?? (sawInitial ? events[0].toggleValue : nil)
    let toggleDidNotMatchExpected =
      expectedResetToggle != nil && event.toggleValue != nil && event.toggleValue != expectedResetToggle
    let noChangeToggleDrifted =
      (expectation.expectsNoChange == true || !expectation.enabled)
      && sawInitial
      && events[0].toggleValue != nil
      && event.toggleValue != nil
      && event.toggleValue != events[0].toggleValue
    if toggleDidNotMatchExpected || noChangeToggleDrifted {
      recorder.record(.resetToggleValueMismatch, eventIndex: index, sequence: seq)
    }
  }

  private mutating func verifyCompleteness() {
    if observedResetCount == 0 {
      recorder.record(.missingResetEvent)
    }
    if observedChangeCount != expectation.expectedChanges.count {
      recorder.record(
        .changeCountMismatch,
        observedCount: observedChangeCount,
        expectedCount: expectation.expectedChanges.count
      )
    }

    let finalCallbackCount = events.last?.callbackCount ?? 0
    if finalCallbackCount != expectation.expectedChanges.count {
      recorder.record(
        .finalCallbackCountMismatch,
        eventIndex: events.count - 1,
        sequence: events.last?.sequence,
        observedCount: finalCallbackCount,
        expectedCount: expectation.expectedChanges.count
      )
    }
  }

  private func buildReport() -> GalleryInteractionReport {
    let finalCallbackCount = events.last?.callbackCount ?? 0
    let summary = GalleryInteractionSummary(
      totalEvents: events.count,
      expectedEventCount: expectation.expectedChanges.count + 2,
      observedInitialCount: observedInitialCount,
      observedChangeCount: observedChangeCount,
      expectedChangeCount: expectation.expectedChanges.count,
      observedResetCount: observedResetCount,
      finalCallbackCount: finalCallbackCount,
      expectedFinalCallbackCount: expectation.expectedChanges.count,
      distinctPIDCount: distinctPIDs.count,
      mismatchCount: recorder.mismatches.count
    )

    return GalleryInteractionReport(
      schemaVersion: GalleryInteractionExpectation.currentSchemaVersion,
      verdictScope: GalleryInteractionReport.singleSpecimenRunScope,
      fullGalleryBehaviorVerified: false,
      passed: recorder.mismatches.isEmpty,
      specimenID: expectation.specimenID,
      appearance: expectation.appearance,
      controlKind: expectation.controlKind,
      enabled: expectation.enabled,
      summary: summary,
      mismatches: recorder.mismatches
    )
  }

  private static func isIncrementedByOne(from previous: Int, to current: Int) -> Bool {
    let (next, overflow) = previous.addingReportingOverflow(1)
    return !overflow && current == next
  }
}

// MARK: - Centralized Redacted Mismatch Builder

/// Constructs redacted `GalleryInteractionMismatch` records strictly from typed error codes,
/// integer indices, and numeric counts so raw status strings or passwords cannot enter diagnostics.
private struct MismatchRecorder {
  private(set) var mismatches: [GalleryInteractionMismatch] = []

  mutating func record(
    _ code: GalleryInteractionMismatchCode,
    eventIndex: Int? = nil,
    changeIndex: Int? = nil,
    sequence: Int? = nil,
    phase: GalleryInteractionEventKind? = nil,
    observedCount: Int? = nil,
    expectedCount: Int? = nil
  ) {
    mismatches.append(
      GalleryInteractionMismatch(
        code: code,
        field: Self.fieldName(for: code),
        eventIndex: eventIndex,
        changeIndex: changeIndex,
        sequence: sequence,
        message: Self.message(
          for: code,
          eventIndex: eventIndex,
          changeIndex: changeIndex,
          sequence: sequence,
          phase: phase,
          observedCount: observedCount,
          expectedCount: expectedCount
        )
      )
    )
  }

  private static func fieldName(for code: GalleryInteractionMismatchCode) -> String {
    switch code {
    case .schemaVersionMismatch: return "schemaVersion"
    case .invalidPID, .pidMismatch: return "pid"
    case .sequenceMismatch: return "sequence"
    case .specimenIDMismatch: return "specimenID"
    case .appearanceMismatch: return "appearance"
    case .controlKindMismatch: return "controlKind"
    case .enabledMismatch: return "enabled"
    case .missingInitialEvent, .duplicateInitialEvent, .duplicateResetEvent,
      .eventAfterReset, .disabledControlChanged:
      return "event"
    case .missingResetEvent: return "reset"
    case .changeCountMismatch: return "changes"
    case .activationCountMismatch: return "activationCount"
    case .callbackCountMismatch, .resetCallbackCountMismatch, .finalCallbackCountMismatch:
      return "callbackCount"
    case .resetCountMismatch: return "resetCount"
    case .initialStatusMismatch, .changeStatusMismatch, .resetStatusMismatch:
      return "status"
    case .missingToggleValue, .unexpectedToggleValue, .initialToggleValueMismatch,
      .changeToggleValueMismatch, .toggleValueUnchanged, .resetToggleValueMismatch:
      return "toggleValue"
    }
  }

  private static func message(
    for code: GalleryInteractionMismatchCode,
    eventIndex: Int?,
    changeIndex: Int?,
    sequence: Int?,
    phase: GalleryInteractionEventKind?,
    observedCount: Int?,
    expectedCount: Int?
  ) -> String {
    let idx = eventIndex.map(String.init) ?? "?"
    let chg = changeIndex.map(String.init) ?? "?"
    let seq = sequence.map(String.init) ?? "?"
    let obs = observedCount.map(String.init) ?? "?"
    let exp = expectedCount.map(String.init) ?? "?"

    switch code {
    case .schemaVersionMismatch:
      return "Event at index \(idx) has unsupported or mismatched schemaVersion."
    case .invalidPID:
      return "Event at index \(idx) has non-positive pid."
    case .pidMismatch:
      return "Event at index \(idx) comes from a different process pid than event 0."
    case .sequenceMismatch:
      return "Event at index \(idx) has sequence \(seq), expected \(exp)."
    case .specimenIDMismatch:
      return "Event at index \(idx) has mismatched specimenID."
    case .appearanceMismatch:
      return "Event at index \(idx) has mismatched appearance."
    case .controlKindMismatch:
      return "Event at index \(idx) has mismatched controlKind."
    case .enabledMismatch:
      return "Event at index \(idx) has mismatched enabled flag."
    case .missingInitialEvent:
      return "First event at index 0 must be 'initial'."
    case .duplicateInitialEvent:
      return "Unexpected 'initial' event at index \(idx); initial may appear only at index 0."
    case .missingResetEvent:
      return "Interaction record ended without a final reset event."
    case .duplicateResetEvent:
      return "Duplicate reset event at index \(idx); expected exactly one reset event."
    case .eventAfterReset:
      return "Event at index \(idx) occurred after reset."
    case .disabledControlChanged:
      return "Disabled control emitted a change event at index \(idx)."
    case .changeCountMismatch:
      return "Observed \(obs) change event(s), expected \(exp)."
    case .activationCountMismatch:
      switch phase {
      case .initial:
        return "Initial event at index \(idx) must have activationCount 0."
      case .reset:
        return "Reset event at index \(idx) must reset activationCount to 0."
      case .change, nil:
        return "Change event at index \(idx) (change \(chg)) has invalid activationCount."
      }
    case .callbackCountMismatch:
      if phase == .initial {
        return "Initial event at index \(idx) must have callbackCount 0."
      }
      return "Change event at index \(idx) (change \(chg)) has invalid callbackCount."
    case .resetCallbackCountMismatch:
      return "Reset event at index \(idx) must preserve cumulative callbackCount without incrementing or zeroing it."
    case .finalCallbackCountMismatch:
      return "Final callbackCount is \(obs), expected \(exp)."
    case .resetCountMismatch:
      switch phase {
      case .initial:
        return "Initial event at index \(idx) must have resetCount 0."
      case .reset:
        return "Reset event at index \(idx) must have resetCount 1."
      case .change, nil:
        return "Change event at index \(idx) (change \(chg)) has invalid resetCount."
      }
    case .initialStatusMismatch:
      return "Initial event at index 0 has status mismatch (raw status redacted)."
    case .changeStatusMismatch:
      return "Change event at index \(idx) (change \(chg)) has status mismatch (raw status redacted)."
    case .resetStatusMismatch:
      return "Reset event at index \(idx) has status mismatch (raw status redacted)."
    case .missingToggleValue:
      return "Event at index \(idx) is missing required toggleValue."
    case .unexpectedToggleValue:
      return "Event at index \(idx) includes unexpected toggleValue for non-toggle control."
    case .initialToggleValueMismatch:
      return "Initial event at index 0 has mismatched toggleValue."
    case .changeToggleValueMismatch:
      return "Change event at index \(idx) (change \(chg)) has mismatched toggleValue."
    case .toggleValueUnchanged:
      return "Toggle change event at index \(idx) (change \(chg)) did not change toggleValue."
    case .resetToggleValueMismatch:
      return "Reset event at index \(idx) did not restore expected toggleValue."
    }
  }
}

// MARK: - Shared Deterministic JSON Helper

private func encodeDeterministicJSON<T: Encodable>(
  _ value: T,
  prettyPrinted: Bool
) throws -> Data {
  let encoder = JSONEncoder()
  var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  if prettyPrinted {
    formatting.insert(.prettyPrinted)
  }
  encoder.outputFormatting = formatting
  return try encoder.encode(value)
}
