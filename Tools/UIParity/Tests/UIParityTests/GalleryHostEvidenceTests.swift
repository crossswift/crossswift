import Foundation
import UIParity
import XCTest

final class GalleryHostEvidenceTests: XCTestCase {
  private func makeTempDir(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-host-evidence-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func writeJSON(_ object: Any, to url: URL) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: url)
  }

  private func makeHostRecord(
    pid: Int = 4242,
    backend: String = "winUi3",
    requestedBackend: String = "winUi3",
    backendFellBack: Bool = false,
    diagnosticsValid: Bool = true,
    scaleFactor: Double = 2.0,
    hostWindowFocused: Bool = true,
    capture: String = "directSnapshot",
    captureSucceeded: Bool = true,
    frameCapture: [String: Any]? = [
      "outcome": "capturable",
      "featureSupport": "native",
      "guaranteedStage": "capturable",
      "requestedStage": "capturable",
      "reachedStage": "capturable",
      "status": "completed",
      "timedOut": false,
      "cancelled": false,
    ],
    sourceRevision: String? = "0123456789abcdef",
    controlDiagnosticsFile: String? = nil
  ) -> [String: Any] {
    var record: [String: Any] = [
      "pid": pid,
      "backend": backend,
      "requestedBackend": requestedBackend,
      "backendFellBack": backendFellBack,
      "diagnosticsValid": diagnosticsValid,
      "scaleFactor": scaleFactor,
      "hostWindowFocused": hostWindowFocused,
      "capture": capture,
      "captureSucceeded": captureSucceeded,
      "os": [
        "platform": "windows",
        "operatingSystemVersion": "10.0.22631",
        "operatingSystemVersionString": "Version 10.0 (Build 22631)",
      ],
    ]
    if let frameCapture {
      record["frameCapture"] = frameCapture
    }
    if let sourceRevision {
      record["sourceRevision"] = sourceRevision
    }
    if let controlDiagnosticsFile {
      record["controlDiagnosticsFile"] = controlDiagnosticsFile
    }
    return record
  }

  private func writeValidDiagnostics(
    prefix: URL,
    requestedBackend: String = "winUi3",
    actualBackend: String = "winUi3",
    backendFellBack: Bool = false,
    diagnosticsValid: Bool = true,
    hostWindowFocused: Bool = true,
    scaleFactor: Double = 2.0
  ) throws {
    let report = ControlDiagnosticsReport(
      host: ControlHostDiagnostics(
        requestedBackend: requestedBackend,
        actualBackend: actualBackend,
        backendFellBack: backendFellBack,
        backendName: "WinUI3",
        diagnosticsValid: diagnosticsValid,
        mounted: true,
        isVisible: true,
        windowScaleFactor: scaleFactor,
        hostWindowFocused: hostWindowFocused,
        hostWindowIsKey: hostWindowFocused
      ),
      summary: ControlDiagnosticsReport.recomputeSummary(for: []),
      nodes: []
    )
    let url = URL(fileURLWithPath: "\(prefix.path)-diagnostics.json")
    try report.jsonData(prettyPrinted: true).write(to: url)
  }

  private func writeThreeFrames(
    prefix: URL,
    records: [[String: Any]]
  ) throws {
    XCTAssertEqual(records.count, 3)
    for (index, record) in records.enumerated() {
      let url = URL(fileURLWithPath: "\(prefix.path)-screen-\(index)-host.json")
      try writeJSON(record, to: url)
    }
  }

  private func writeManifestActivity(
    prefix: URL,
    requested: String,
    effective: String,
    isSimulated: Bool,
    mode: String
  ) throws {
    let payload: [String: Any] = [
      "windowActivity": [
        "requested": requested,
        "effective": effective,
        "isSimulated": isSimulated,
        "mode": mode,
      ]
    ]
    let url = URL(fileURLWithPath: "\(prefix.path)-manifest.json")
    try writeJSON(payload, to: url)
  }

  // MARK: - Passing & Non-Inference Scope

  func testValidThreeFrameEvidencePassesAndDoesNotInferPixelOrVisualParity() throws {
    let dir = try makeTempDir("valid")
    defer { try? FileManager.default.removeItem(at: dir) }
    let prefix = dir.appendingPathComponent("desktop-buttons-light")

    // Include a decoy controlDiagnosticsFile pointing outside the directory; evaluator must never follow it.
    let rec = makeHostRecord(controlDiagnosticsFile: "/nonexistent/evil/path-diagnostics.json")
    try writeThreeFrames(prefix: prefix, records: [rec, rec, rec])
    try writeValidDiagnostics(prefix: prefix)
    try writeManifestActivity(
      prefix: prefix,
      requested: "active",
      effective: "active",
      isSimulated: false,
      mode: "host-foreground"
    )

    let report = try GalleryHostEvidence.evaluate(pagePrefix: prefix.path)
    XCTAssertTrue(report.passed)
    XCTAssertTrue(report.issues.isEmpty)
    XCTAssertEqual(report.frames.count, 3)
    XCTAssertTrue(report.consistency.pidConsistent)
    XCTAssertTrue(report.consistency.requestedRendererConsistent)
    XCTAssertTrue(report.consistency.actualRendererConsistent)
    XCTAssertTrue(report.consistency.scaleConsistent)
    XCTAssertTrue(report.consistency.focusConsistent)
    XCTAssertTrue(report.consistency.allCapturesSucceeded)
    XCTAssertTrue(report.consistency.noBackendFallback)
    XCTAssertTrue(report.consistency.allDiagnosticsValid)
    XCTAssertEqual(report.activity.status, .real)
    XCTAssertEqual(report.activity.hostWindowFocusedConsistentWithActivity, true)
    XCTAssertEqual(report.sourceRevision, "0123456789abcdef")
    XCTAssertEqual(report.os?.platform, "windows")

    // Must never infer pixel stability, visual parity, or behavior from metadata.
    XCTAssertFalse(report.scope.pixelStabilityVerified)
    XCTAssertFalse(report.scope.visualParityVerified)
    XCTAssertFalse(report.scope.behaviorVerified)
  }

  // MARK: - Distinction: Missing vs Unsupported vs Confirmed Failure & Simulated vs Real Activity

  func testPreservesMissingVsUnsupportedVsConfirmedFailureAndSimulatedVsRealActivity() throws {
    let dir = try makeTempDir("distinctions")
    defer { try? FileManager.default.removeItem(at: dir) }

    // 1) Unsupported frame readiness + simulated activity -> passes metadata check while preserving distinctions.
    let p1 = dir.appendingPathComponent("page-unsupported-sim")
    let unsupportedFrame = makeHostRecord(
      hostWindowFocused: false,
      frameCapture: [
        "outcome": "unsupported",
        "featureSupport": "unavailable",
        "guaranteedStage": "none",
        "requestedStage": "capturable",
        "timedOut": false,
        "cancelled": false,
      ]
    )
    try writeThreeFrames(prefix: p1, records: [unsupportedFrame, unsupportedFrame, unsupportedFrame])
    try writeValidDiagnostics(prefix: p1, hostWindowFocused: false)
    try writeManifestActivity(
      prefix: p1,
      requested: "active",
      effective: "active",
      isSimulated: true,
      mode: "simulated-control-active-state"
    )

    let r1 = try GalleryHostEvidence.evaluate(pagePrefix: p1.path)
    XCTAssertTrue(r1.passed)
    XCTAssertEqual(r1.frames[0].frameReadiness.status, .unsupported)
    XCTAssertEqual(r1.activity.status, .simulated)
    XCTAssertEqual(r1.activity.isSimulated, true)

    // 2) Missing frame readiness + missing manifest activity -> preserved as .missing.
    let p2 = dir.appendingPathComponent("page-missing")
    let missingReadinessFrame = makeHostRecord(frameCapture: nil)
    try writeThreeFrames(prefix: p2, records: [missingReadinessFrame, missingReadinessFrame, missingReadinessFrame])
    try writeValidDiagnostics(prefix: p2)

    let r2 = try GalleryHostEvidence.evaluate(pagePrefix: p2.path)
    XCTAssertTrue(r2.passed)
    XCTAssertEqual(r2.frames[0].frameReadiness.status, .missing)
    XCTAssertEqual(r2.activity.status, .missing)

    // 3) Confirmed frame readiness failure -> rejected with frame-readiness-failed.
    let p3 = dir.appendingPathComponent("page-failed")
    let failedReadinessFrame = makeHostRecord(
      frameCapture: [
        "outcome": "failed",
        "featureSupport": "native",
        "guaranteedStage": "capturable",
        "requestedStage": "capturable",
        "reachedStage": "none",
        "status": "windowHidden",
        "timedOut": false,
        "cancelled": false,
      ]
    )
    try writeThreeFrames(prefix: p3, records: [failedReadinessFrame, failedReadinessFrame, failedReadinessFrame])
    try writeValidDiagnostics(prefix: p3)

    let r3 = try GalleryHostEvidence.evaluate(pagePrefix: p3.path)
    XCTAssertFalse(r3.passed)
    XCTAssertEqual(r3.frames[0].frameReadiness.status, .failed)
    XCTAssertTrue(r3.issues.contains { $0.code == "frame-readiness-failed" })
  }

  // MARK: - Reject Inconsistent PID / Backend / Scale / Focus & Capture Failure

  func testRejectsInconsistentPIDBackendScaleFocusAndCaptureFailure() throws {
    let dir = try makeTempDir("inconsistencies")
    defer { try? FileManager.default.removeItem(at: dir) }
    let prefix = dir.appendingPathComponent("desktop-inconsistent")

    let f0 = makeHostRecord(pid: 100, backend: "winUi3", scaleFactor: 2.0, hostWindowFocused: true, captureSucceeded: true)
    let f1 = makeHostRecord(pid: 101, backend: "native", scaleFactor: 1.5, hostWindowFocused: false, captureSucceeded: false)
    let f2 = makeHostRecord(pid: 100, backend: "winUi3", scaleFactor: 2.0, hostWindowFocused: true, captureSucceeded: true)
    try writeThreeFrames(prefix: prefix, records: [f0, f1, f2])
    try writeValidDiagnostics(prefix: prefix)

    let report = try GalleryHostEvidence.evaluate(pagePrefix: prefix.path)
    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.consistency.pidConsistent)
    XCTAssertFalse(report.consistency.actualRendererConsistent)
    XCTAssertFalse(report.consistency.scaleConsistent)
    XCTAssertFalse(report.consistency.focusConsistent)
    XCTAssertFalse(report.consistency.allCapturesSucceeded)

    let codes = Set(report.issues.map(\.code))
    XCTAssertTrue(codes.contains("inconsistent-pid"))
    XCTAssertTrue(codes.contains("inconsistent-actual-renderer"))
    XCTAssertTrue(codes.contains("inconsistent-scale"))
    XCTAssertTrue(codes.contains("inconsistent-focus"))
    XCTAssertTrue(codes.contains("capture-failed"))
    XCTAssertTrue(codes.contains("renderer-mismatch"))
  }

  // MARK: - Reject Missing, Malformed, Symlink, and Invalid Source Revision

  func testRejectsMissingAndMalformedRecordsAndInvalidRevision() throws {
    let dir = try makeTempDir("errors")
    defer { try? FileManager.default.removeItem(at: dir) }

    // Missing frame 2
    let pMissing = dir.appendingPathComponent("missing-frame")
    let rec = makeHostRecord()
    try writeJSON(rec, to: URL(fileURLWithPath: "\(pMissing.path)-screen-0-host.json"))
    try writeJSON(rec, to: URL(fileURLWithPath: "\(pMissing.path)-screen-1-host.json"))
    try writeValidDiagnostics(prefix: pMissing)
    XCTAssertThrowsError(try GalleryHostEvidence.evaluate(pagePrefix: pMissing.path)) { error in
      guard case GalleryHostEvidenceError.missingHostMetadata(let frameIndex, _) = error else {
        return XCTFail("Expected missingHostMetadata, got \(error)")
      }
      XCTAssertEqual(frameIndex, 2)
    }

    // Malformed host JSON
    let pMalformed = dir.appendingPathComponent("malformed-frame")
    try Data("{not-json".utf8).write(to: URL(fileURLWithPath: "\(pMalformed.path)-screen-0-host.json"))
    XCTAssertThrowsError(try GalleryHostEvidence.evaluate(pagePrefix: pMalformed.path)) { error in
      guard case GalleryHostEvidenceError.malformedHostMetadata(let frameIndex, _) = error else {
        return XCTFail("Expected malformedHostMetadata, got \(error)")
      }
      XCTAssertEqual(frameIndex, 0)
    }

    // Invalid sourceRevision (not a git SHA)
    let pBadRev = dir.appendingPathComponent("bad-revision")
    let badRevRec = makeHostRecord(sourceRevision: "not-a-sha-secret-token")
    try writeThreeFrames(prefix: pBadRev, records: [badRevRec, badRevRec, badRevRec])
    try writeValidDiagnostics(prefix: pBadRev)
    let badRevReport = try GalleryHostEvidence.evaluate(pagePrefix: pBadRev.path)
    XCTAssertFalse(badRevReport.passed)
    XCTAssertTrue(badRevReport.issues.contains { $0.code == "invalid-source-revision" })

    // Mismatched sourceRevision across frames
    let pMismatchRev = dir.appendingPathComponent("mismatch-revision")
    let revA = makeHostRecord(sourceRevision: "0123456789abcdef")
    let revB = makeHostRecord(sourceRevision: "fedcba9876543210")
    try writeThreeFrames(prefix: pMismatchRev, records: [revA, revB, revA])
    try writeValidDiagnostics(prefix: pMismatchRev)
    let mismatchRevReport = try GalleryHostEvidence.evaluate(pagePrefix: pMismatchRev.path)
    XCTAssertFalse(mismatchRevReport.passed)
    XCTAssertFalse(mismatchRevReport.consistency.sourceRevisionConsistent)
    XCTAssertNil(mismatchRevReport.sourceRevision)
    XCTAssertTrue(mismatchRevReport.issues.contains { $0.code == "inconsistent-source-revision" })

    // Mixed missing and present metadata (sourceRevision, os, frameCapture)
    let pMixed = dir.appendingPathComponent("mixed-metadata")
    let fullRec = makeHostRecord(sourceRevision: "0123456789abcdef")
    var sparseRec = makeHostRecord(frameCapture: nil, sourceRevision: nil)
    sparseRec.removeValue(forKey: "os")
    try writeThreeFrames(prefix: pMixed, records: [fullRec, sparseRec, fullRec])
    try writeValidDiagnostics(prefix: pMixed)
    let mixedReport = try GalleryHostEvidence.evaluate(pagePrefix: pMixed.path)
    XCTAssertFalse(mixedReport.passed)
    XCTAssertFalse(mixedReport.consistency.sourceRevisionConsistent)
    XCTAssertNil(mixedReport.sourceRevision)
    XCTAssertNil(mixedReport.os)
    let mixedCodes = Set(mixedReport.issues.map(\.code))
    XCTAssertTrue(mixedCodes.contains("inconsistent-source-revision"))
    XCTAssertTrue(mixedCodes.contains("inconsistent-os-metadata"))
    XCTAssertTrue(mixedCodes.contains("inconsistent-frame-readiness"))
  }

  // MARK: - Historical Unversioned Evidence Without captureSucceeded

  func testHistoricalUnversionedHostJSONWithoutCaptureSucceededIsReadableUnknownEvidence() throws {
    let dir = try makeTempDir("historical-unknown")
    defer { try? FileManager.default.removeItem(at: dir) }
    let prefix = dir.appendingPathComponent("desktop-text-tail-light")

    // Exact historical shape from evidence/desktop-text-tail-light-screen-*-host.json (missing captureSucceeded, schemaVersion, os, sourceRevision).
    let historical: [String: Any] = [
      "backend": "winUi3",
      "backendFellBack": false,
      "backendName": "WinUI3",
      "brightness": "light",
      "capture": "directSnapshot",
      "diagnosticsValid": true,
      "highContrast": false,
      "hostWindowFocused": false,
      "pid": 18344,
      "requestedBackend": "winUi3",
      "scaleFactor": 1.5,
      "windowActive": false,
    ]
    try writeThreeFrames(prefix: prefix, records: [historical, historical, historical])
    try writeValidDiagnostics(prefix: prefix, hostWindowFocused: false, scaleFactor: 1.5)
    try writeManifestActivity(
      prefix: prefix,
      requested: "inactive",
      effective: "inactive",
      isSimulated: false,
      mode: "host-inactive-window"
    )

    let report = try GalleryHostEvidence.evaluate(pagePrefix: prefix.path)
    XCTAssertFalse(report.passed, "Unversioned legacy evidence without captureSucceeded must never silently pass.")
    XCTAssertNil(report.hostSchemaVersion)
    XCTAssertFalse(report.consistency.allCapturesSucceeded)
    XCTAssertEqual(report.frames.count, 3)
    for (idx, frame) in report.frames.enumerated() {
      XCTAssertNil(frame.captureSucceeded)
      XCTAssertEqual(frame.captureStatus, .unknown)
      XCTAssertNil(frame.hostSchemaVersion)
      XCTAssertTrue(
        report.issues.contains { $0.code == "capture-success-unknown" && $0.frameIndex == idx }
      )
    }

    let preflight = GalleryPreflight.evaluate(
      report, backend: "winUi3", activity: "inactive", scale: 1.5)
    XCTAssertEqual(preflight, ["capture-success-unknown", "host-evidence-failed"])
  }

  // MARK: - Valid v2, Malformed v2, and Mixed Legacy Fail Closed

  private func makeV2HostRecord(
    backend: String = "winUi3",
    requestedBackend: String = "winUi3",
    backendFellBack: Bool = false,
    hostWindowFocused: Bool = true,
    scaleFactor: Double = 2.0,
    captureSucceeded: Bool? = true,
    captureFallbackReason: String? = nil,
    sourceRevision: String? = "0123456789abcdef",
    build: [String: Any]? = [
      "nativeAPIRevision": "1111111222222233333334444444555555566666",
      "coreRevision": "abcdef0123456789",
      "sourceSHA256": String(repeating: "a", count: 64),
      "binarySHA256": String(repeating: "0123456789abcdef", count: 4),
    ]
  ) -> [String: Any] {
    var record = makeHostRecord(
      backend: backend,
      requestedBackend: requestedBackend,
      backendFellBack: backendFellBack,
      scaleFactor: scaleFactor,
      hostWindowFocused: hostWindowFocused,
      captureSucceeded: captureSucceeded ?? true,
      sourceRevision: sourceRevision
    )
    record["schemaVersion"] = 2
    if captureSucceeded == nil {
      record.removeValue(forKey: "captureSucceeded")
    }
    if let captureFallbackReason {
      record["captureFallbackReason"] = captureFallbackReason
    }
    if let build {
      record["build"] = build
    }
    return record
  }

  func testValidV2HostEvidencePassesWithAndWithoutBuildMetadata() throws {
    let dir = try makeTempDir("valid-v2")
    defer { try? FileManager.default.removeItem(at: dir) }

    // Full v2 with build metadata
    let p1 = dir.appendingPathComponent("v2-full")
    let rec = makeV2HostRecord()
    try writeThreeFrames(prefix: p1, records: [rec, rec, rec])
    try writeValidDiagnostics(prefix: p1)
    try writeManifestActivity(
      prefix: p1, requested: "active", effective: "active", isSimulated: false, mode: "host-foreground")

    let r1 = try GalleryHostEvidence.evaluate(pagePrefix: p1.path)
    XCTAssertTrue(r1.passed)
    XCTAssertEqual(r1.hostSchemaVersion, 2)
    XCTAssertTrue(r1.consistency.buildMetadataConsistent)
    XCTAssertEqual(r1.build?.coreRevision, "abcdef0123456789")
    XCTAssertEqual(r1.build?.sourceSHA256, String(repeating: "a", count: 64))
    XCTAssertEqual(r1.frames[0].captureStatus, .succeeded)
    XCTAssertEqual(GalleryPreflight.evaluate(r1, backend: "winUi3", activity: "active", scale: 2.0), [])
    XCTAssertEqual(GalleryPreflight.evaluate(r1, backend: "winUi3", activity: "active", scale: nil), [])

    // Standalone v2 without build metadata
    let p2 = dir.appendingPathComponent("v2-standalone")
    let standalone = makeV2HostRecord(sourceRevision: nil, build: nil)
    try writeThreeFrames(prefix: p2, records: [standalone, standalone, standalone])
    try writeValidDiagnostics(prefix: p2)
    let r2 = try GalleryHostEvidence.evaluate(pagePrefix: p2.path)
    XCTAssertTrue(r2.passed)
    XCTAssertEqual(r2.hostSchemaVersion, 2)
    XCTAssertNil(r2.build)

    // Inconsistent v2 build metadata across frames fails report
    let p3 = dir.appendingPathComponent("v2-inconsistent-build")
    let buildB = makeV2HostRecord(build: ["sourceSHA256": String(repeating: "b", count: 64)])
    try writeThreeFrames(prefix: p3, records: [rec, buildB, rec])
    try writeValidDiagnostics(prefix: p3)
    let r3 = try GalleryHostEvidence.evaluate(pagePrefix: p3.path)
    XCTAssertFalse(r3.passed)
    XCTAssertFalse(r3.consistency.buildMetadataConsistent)
    XCTAssertNil(r3.build)
    XCTAssertTrue(r3.issues.contains { $0.code == "inconsistent-build-metadata" })
  }

  func testMalformedV2AndMixedLegacyFailClosed() throws {
    let dir = try makeTempDir("fail-closed")
    defer { try? FileManager.default.removeItem(at: dir) }

    func assertMalformed(
      _ name: String,
      records: [[String: Any]],
      expectedFrame: Int = 0
    ) throws {
      let prefix = dir.appendingPathComponent(name)
      try writeThreeFrames(prefix: prefix, records: records)
      try writeValidDiagnostics(prefix: prefix)
      XCTAssertThrowsError(try GalleryHostEvidence.evaluate(pagePrefix: prefix.path), name) { error in
        guard case GalleryHostEvidenceError.malformedHostMetadata(let frameIndex, _) = error else {
          return XCTFail("\(name): expected malformedHostMetadata, got \(error)")
        }
        XCTAssertEqual(frameIndex, expectedFrame, name)
      }
    }

    // 1. v2 missing required captureSucceeded
    let v2MissingCapture = makeV2HostRecord(captureSucceeded: nil)
    try assertMalformed("v2-missing-captureSucceeded", records: [v2MissingCapture, v2MissingCapture, v2MissingCapture])

    // 2. Unsupported schema versions (1, 3, 0, string, null)
    for (label, version) in [("v1", 1 as Any), ("v3", 3 as Any), ("v0", 0 as Any), ("vStr", "2" as Any), ("vNull", NSNull() as Any)] {
      var bad = makeV2HostRecord()
      bad["schemaVersion"] = version
      try assertMalformed("bad-schema-\(label)", records: [bad, bad, bad])
    }

    // 3. Malformed v2 build metadata (bad SHA-256, bad git SHA, unknown key, wrong type, null)
    let badBuildCases: [(String, Any)] = [
      ("short-source-sha", ["sourceSHA256": "deadbeef"]),
      ("nonhex-binary-sha", ["binarySHA256": String(repeating: "z", count: 64)]),
      ("bad-nativeapi-rev", ["nativeAPIRevision": "not-a-sha"]),
      ("bad-core-rev", ["coreRevision": "123"]),
      ("unknown-key", ["extraKey": "value"]),
      ("non-string-value", ["sourceSHA256": 12345]),
      ("null-field", ["sourceSHA256": NSNull()]),
      ("non-object-build", "not-an-object"),
      ("null-build", NSNull()),
    ]
    for (label, badBuild) in badBuildCases {
      var bad = makeV2HostRecord()
      bad["build"] = badBuild
      try assertMalformed("bad-build-\(label)", records: [bad, bad, bad])
    }

    // 4. Malformed v2 sourceRevision & os.platform & null captureSucceeded
    let badV2Rev = makeV2HostRecord(sourceRevision: "not-a-git-sha")
    try assertMalformed("v2-bad-sourceRevision", records: [badV2Rev, badV2Rev, badV2Rev])

    var badV2OS = makeV2HostRecord()
    badV2OS["os"] = ["platform": ""]
    try assertMalformed("v2-empty-os-platform", records: [badV2OS, badV2OS, badV2OS])

    var nullCapture = makeV2HostRecord()
    nullCapture["captureSucceeded"] = NSNull()
    try assertMalformed("v2-null-captureSucceeded", records: [nullCapture, nullCapture, nullCapture])

    // 5. Mixed legacy: unversioned host JSON containing v2 'build' key
    var unversionedWithBuild = makeHostRecord()
    unversionedWithBuild["build"] = ["coreRevision": "0123456789abcdef"]
    try assertMalformed("mixed-unversioned-with-build", records: [unversionedWithBuild, unversionedWithBuild, unversionedWithBuild])

    // 6. Mixed legacy across frames: frame 0 is v2, frame 1 is unversioned
    let v2Valid = makeV2HostRecord()
    let legacyValid = makeHostRecord()
    try assertMalformed("mixed-v2-and-legacy-frames", records: [v2Valid, legacyValid, v2Valid], expectedFrame: 1)

    // 7. Mixed legacy across frames: frame 0 has captureSucceeded, frame 1 omits captureSucceeded
    var legacyNoCapture = makeHostRecord()
    legacyNoCapture.removeValue(forKey: "captureSucceeded")
    try assertMalformed("mixed-captureSucceeded-presence", records: [legacyValid, legacyNoCapture, legacyValid], expectedFrame: 1)
  }

  // MARK: - GalleryPreflight.evaluate

  func testGalleryPreflightRejectsFallbackBackendFocusActivityScaleAndReturnsSortedUniqueCodes() throws {
    let dir = try makeTempDir("preflight")
    defer { try? FileManager.default.removeItem(at: dir) }

    func assertSortedUnique(_ codes: [String], file: StaticString = #filePath, line: UInt = #line) {
      XCTAssertEqual(codes, Array(Set(codes)).sorted(), "Blocking codes must be sorted and unique.", file: file, line: line)
    }

    // 1. Clean inactive real capture passes preflight for inactive + matching backend/scale.
    let pInactive = dir.appendingPathComponent("clean-inactive")
    let recInactive = makeV2HostRecord(backend: "native", requestedBackend: "native", hostWindowFocused: false, scaleFactor: 1.5)
    try writeThreeFrames(prefix: pInactive, records: [recInactive, recInactive, recInactive])
    try writeValidDiagnostics(prefix: pInactive, requestedBackend: "native", actualBackend: "native", hostWindowFocused: false, scaleFactor: 1.5)
    try writeManifestActivity(prefix: pInactive, requested: "inactive", effective: "inactive", isSimulated: false, mode: "host-inactive-window")
    let rInactive = try GalleryHostEvidence.evaluate(pagePrefix: pInactive.path)
    XCTAssertEqual(GalleryPreflight.evaluate(rInactive, backend: "native", activity: "inactive", scale: 1.5), [])

    // 2. Backend mismatch (requested & actual "native" vs intended "winUi3")
    let backendMismatch = GalleryPreflight.evaluate(rInactive, backend: "winUi3", activity: "inactive", scale: 1.5)
    assertSortedUnique(backendMismatch)
    XCTAssertEqual(backendMismatch, ["backend-mismatch"])

    // 3. Scale mismatch (1.5 vs intended 2.0) and invalid scale
    let scaleMismatch = GalleryPreflight.evaluate(rInactive, backend: "native", activity: "inactive", scale: 2.0)
    assertSortedUnique(scaleMismatch)
    XCTAssertEqual(scaleMismatch, ["scale-mismatch"])

    let scaleInvalid = GalleryPreflight.evaluate(rInactive, backend: "native", activity: "inactive", scale: 0.0)
    assertSortedUnique(scaleInvalid)
    XCTAssertEqual(scaleInvalid, ["scale-invalid"])

    // 4. Activity mismatch (real inactive vs intended active -> activity-mismatch + focus-mismatch)
    let activityMismatch = GalleryPreflight.evaluate(rInactive, backend: "native", activity: "active", scale: 1.5)
    assertSortedUnique(activityMismatch)
    XCTAssertEqual(activityMismatch, ["activity-mismatch", "focus-mismatch"])

    // 5. Fallback backend + capture fallback reason
    let pFallback = dir.appendingPathComponent("fallback")
    let recFallback = makeV2HostRecord(
      backend: "native", requestedBackend: "winUi3", backendFellBack: true,
      hostWindowFocused: true, scaleFactor: 2.0, captureFallbackReason: "timeout")
    try writeThreeFrames(prefix: pFallback, records: [recFallback, recFallback, recFallback])
    try writeValidDiagnostics(
      prefix: pFallback, requestedBackend: "winUi3", actualBackend: "native",
      backendFellBack: true, hostWindowFocused: true, scaleFactor: 2.0)
    try writeManifestActivity(prefix: pFallback, requested: "active", effective: "active", isSimulated: false, mode: "host-foreground")
    let rFallback = try GalleryHostEvidence.evaluate(pagePrefix: pFallback.path)
    let fallbackCodes = GalleryPreflight.evaluate(rFallback, backend: "winUi3", activity: "active", scale: 2.0)
    assertSortedUnique(fallbackCodes)
    XCTAssertTrue(fallbackCodes.contains("backend-fallback"))
    XCTAssertTrue(fallbackCodes.contains("backend-mismatch"))
    XCTAssertTrue(fallbackCodes.contains("capture-fallback"))
    XCTAssertTrue(fallbackCodes.contains("renderer-mismatch"))
    XCTAssertTrue(fallbackCodes.contains("host-evidence-failed"))

    // 6. Simulated activity/focus (rejected even when hostWindowFocused == true)
    let pSim = dir.appendingPathComponent("simulated")
    let recActive = makeV2HostRecord(hostWindowFocused: true, scaleFactor: 2.0)
    try writeThreeFrames(prefix: pSim, records: [recActive, recActive, recActive])
    try writeValidDiagnostics(prefix: pSim, hostWindowFocused: true, scaleFactor: 2.0)
    try writeManifestActivity(
      prefix: pSim, requested: "active", effective: "active", isSimulated: true, mode: "simulated-control-active-state")
    let rSim = try GalleryHostEvidence.evaluate(pagePrefix: pSim.path)
    let simCodes = GalleryPreflight.evaluate(rSim, backend: "winUi3", activity: "active", scale: 2.0)
    assertSortedUnique(simCodes)
    XCTAssertEqual(simCodes, ["activity-simulated"])

    // 7. Missing activity/focus (no manifest)
    let pMissingAct = dir.appendingPathComponent("missing-activity")
    try writeThreeFrames(prefix: pMissingAct, records: [recActive, recActive, recActive])
    try writeValidDiagnostics(prefix: pMissingAct, hostWindowFocused: true, scaleFactor: 2.0)
    let rMissingAct = try GalleryHostEvidence.evaluate(pagePrefix: pMissingAct.path)
    let missingActCodes = GalleryPreflight.evaluate(rMissingAct, backend: "winUi3", activity: "active", scale: 2.0)
    assertSortedUnique(missingActCodes)
    XCTAssertEqual(missingActCodes, ["activity-missing"])

    // 8. Wrong real focus (real active manifest but hostWindowFocused == false)
    let pWrongFocus = dir.appendingPathComponent("wrong-focus")
    let recUnfocused = makeV2HostRecord(hostWindowFocused: false, scaleFactor: 2.0)
    try writeThreeFrames(prefix: pWrongFocus, records: [recUnfocused, recUnfocused, recUnfocused])
    try writeValidDiagnostics(prefix: pWrongFocus, hostWindowFocused: false, scaleFactor: 2.0)
    try writeManifestActivity(prefix: pWrongFocus, requested: "active", effective: "active", isSimulated: false, mode: "host-foreground")
    let rWrongFocus = try GalleryHostEvidence.evaluate(pagePrefix: pWrongFocus.path)
    let wrongFocusCodes = GalleryPreflight.evaluate(rWrongFocus, backend: "winUi3", activity: "active", scale: 2.0)
    assertSortedUnique(wrongFocusCodes)
    XCTAssertEqual(wrongFocusCodes, ["focus-mismatch"])

    // 9. Multi-failure combined check (verifies uniqueness & deterministic sort across all categories)
    let multiCodes = GalleryPreflight.evaluate(rFallback, backend: "native", activity: "inactive", scale: 1.0)
    assertSortedUnique(multiCodes)
    XCTAssertTrue(multiCodes.contains("activity-mismatch"))
    XCTAssertTrue(multiCodes.contains("backend-fallback"))
    XCTAssertTrue(multiCodes.contains("backend-mismatch"))
    XCTAssertTrue(multiCodes.contains("capture-fallback"))
    XCTAssertTrue(multiCodes.contains("focus-mismatch"))
    XCTAssertTrue(multiCodes.contains("host-evidence-failed"))
    XCTAssertTrue(multiCodes.contains("renderer-mismatch"))
    XCTAssertTrue(multiCodes.contains("scale-mismatch"))
  }
}

extension GalleryHostEvidenceTests {
  func testPinnedPolicyRejectsWrongPlatformAppearanceAndReusedBinary() throws {
    let dir = try makeTempDir("pinned")
    defer { try? FileManager.default.removeItem(at: dir) }
    let prefix = dir.appendingPathComponent("desktop-text-tail-light")
    let revision = String(repeating: "1", count: 40)
    let digest = String(repeating: "a", count: 64)
    let build = ["nativeAPIRevision": revision, "coreRevision": revision,
                 "sourceSHA256": digest, "binarySHA256": digest]
    var rec = makeV2HostRecord(sourceRevision: revision, build: build)
    rec["backendName"] = "WinUI3"
    rec["brightness"] = "light"
    rec["windowActive"] = true
    try writeThreeFrames(prefix: prefix, records: [rec, rec, rec])
    try writeValidDiagnostics(prefix: prefix)
    try writeManifestActivity(prefix: prefix, requested: "active", effective: "active",
                              isSimulated: false, mode: "host-foreground")
    let host = try GalleryHostEvidence.evaluate(pagePrefix: prefix.path)
    let manifest = GalleryPageManifest(
      pageID: "desktop-text-tail-light", templateID: "desktop-text-tail", title: "Text",
      platform: "desktop", category: "content", appearance: "light", backgroundHex: "#FFFFFF",
      canvasWidthPt: 152, canvasHeightPt: 84, columns: 1, rows: 1,
      cellWidthPt: 152, cellHeightPt: 84, displayScale: 2, cells: [])
    var config: [String: Any] = [
      "schemaVersion": 1, "backend": "winUi3", "platform": "windows", "scale": 2,
      "activity": "active", "appearance": "light", "sourceRevision": revision, "build": build,
      "centerPt": 1, "allowSimulatedReference": false, "samples": [:] as [String: Any],
    ]
    func blockers() throws -> [String] {
      let policy = try JSONDecoder().decode(GalleryAcceptancePolicy.self,
        from: JSONSerialization.data(withJSONObject: config))
      return policy.blockers(host: host, manifest: manifest)
    }
    XCTAssertEqual(try blockers(), [])
    config["backend"] = "native"
    XCTAssertTrue(try blockers().contains("backend-mismatch"))
    config["platform"] = "linux"
    config["appearance"] = "dark"
    config["build"] = build.merging(["binarySHA256": String(repeating: "b", count: 64)]) { _, new in new }
    let codes = try blockers()
    for code in ["platform-mismatch", "appearance-mismatch", "brightness-mismatch", "build-mismatch"] {
      XCTAssertTrue(codes.contains(code), code)
    }
  }
}
