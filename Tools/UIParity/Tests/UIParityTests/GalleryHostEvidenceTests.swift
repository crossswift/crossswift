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
}
