import Foundation
import UIParityFrameDiagnostics
import XCTest

final class FrameCaptureDiagnosticsTests: XCTestCase {
  private struct TestHostMetadata: Decodable {
    let schemaVersion: Int?
    let pid: Int
    let backend: String
    let capture: String
    let scaleFactor: Double
    let hostWindowFocused: Bool?
    let captureSucceeded: Bool?
    let captureFallbackReason: String?
    let captureError: String?
    let sourceRevision: String?
    let os: HostOSMetadata?
    let build: HostBuildMetadata?
    let frameCapture: FrameCaptureMetadata?
  }

  private static func probeAppDirectoryURL() -> URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Examples/ProbeApp", isDirectory: true)
  }

  private func makeHostMetadataV2Data(
    environment: [String: String],
    hostWindowFocused: Bool = true,
    captureSucceeded: Bool = true,
    frameCapture: FrameCaptureMetadata? = nil,
    os: HostOSMetadata = HostOSMetadata.current()
  ) throws -> Data {
    let provenance = try HostCaptureProvenance.fromEnvironment(environment)
    var metadata: [String: Any] = [
      "pid": 1234,
      "backend": "winUi3",
      "requestedBackend": "winUi3",
      "capture": "directSnapshot",
      "scaleFactor": 1.5,
      "backendFellBack": false,
      "diagnosticsValid": true,
      "hostWindowFocused": hostWindowFocused,
      "captureSucceeded": captureSucceeded,
      "os": os.jsonObject,
    ]
    provenance.apply(to: &metadata)
    if let frameCapture {
      metadata["frameCapture"] = frameCapture.jsonObject
    }
    return try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])
  }

  func testMatchesRequestedFrameDespiteUnrelatedLaterEvents() {
    let result = FrameCaptureClassifier.resolveWait(
      targetViewId: 10,
      requestId: 42,
      pumpBatches: [
        [
          FrameNotificationRecord(
            viewId: 10,
            updateId: 42,
            presentedUpdateId: 42,
            requestedStage: .capturable,
            reachedStage: .capturable,
            status: .completed
          ),
          FrameNotificationRecord(
            viewId: 10,
            updateId: 43,
            presentedUpdateId: 43,
            requestedStage: .capturable,
            reachedStage: .painted,
            status: .coalesced
          ),
          FrameNotificationRecord(
            viewId: 99,
            updateId: 42,
            presentedUpdateId: 42,
            requestedStage: .capturable,
            reachedStage: .none,
            status: .windowHidden
          ),
        ]
      ]
    )

    XCTAssertEqual(result.outcome, .capturable)
    XCTAssertEqual(result.matched?.updateId, 42)
    XCTAssertEqual(result.matched?.reachedStage, FrameCaptureStage.capturable)
  }

  func testOnlyCompletedAtCapturableQualifiesNeverCoalesced() {
    XCTAssertEqual(
      FrameCaptureClassifier.classify(status: .completed, reachedStage: .capturable),
      .capturable
    )
    XCTAssertEqual(
      FrameCaptureClassifier.classify(status: .coalesced, reachedStage: .capturable),
      .failed
    )
    XCTAssertEqual(
      FrameCaptureClassifier.classify(status: .unsupported, reachedStage: .none),
      .unsupported
    )
    XCTAssertEqual(
      FrameCaptureClassifier.classify(status: .completed, reachedStage: .presented),
      .failed
    )
    XCTAssertEqual(
      FrameCaptureClassifier.classify(status: .windowHidden, reachedStage: .none),
      .failed
    )
    XCTAssertNil(
      FrameCaptureClassifier.classify(status: .none, reachedStage: .painted)
    )
  }

  func testReadsFinalEventAfterLastPumpBeforeDeclaringTimeout() {
    let resolvedOnLastPump = FrameCaptureClassifier.resolveWait(
      targetViewId: 10,
      requestId: 7,
      pumpBatches: [
        [],
        [
          FrameNotificationRecord(
            viewId: 10,
            updateId: 7,
            presentedUpdateId: 7,
            requestedStage: .capturable,
            reachedStage: .capturable,
            status: .completed
          )
        ],
      ]
    )
    XCTAssertEqual(resolvedOnLastPump.outcome, .capturable)
    XCTAssertEqual(resolvedOnLastPump.matched?.updateId, 7)

    let lateUnrelatedIds = FrameCaptureClassifier.resolveWait(
      targetViewId: 10,
      requestId: 7,
      pumpBatches: [
        [
          FrameNotificationRecord(
            viewId: 10,
            updateId: 7,
            presentedUpdateId: 6,
            requestedStage: .capturable,
            reachedStage: .painted,
            status: .none
          )
        ],
        [
          FrameNotificationRecord(
            viewId: 10,
            updateId: 8,
            presentedUpdateId: 8,
            requestedStage: .capturable,
            reachedStage: .capturable,
            status: .completed
          ),
          FrameNotificationRecord(
            viewId: 99,
            updateId: 7,
            presentedUpdateId: 7,
            requestedStage: .capturable,
            reachedStage: .capturable,
            status: .completed
          ),
        ],
      ]
    )
    XCTAssertEqual(lateUnrelatedIds.outcome, .timeout)
    XCTAssertEqual(lateUnrelatedIds.matched?.status, FrameNotificationStatus.none)
  }

  func testHostMetadataBackwardCompatibility() throws {
    let legacyJSON = """
    {
      "pid": 1234,
      "backend": "native",
      "capture": "directSnapshot",
      "scaleFactor": 2.0
    }
    """
    let legacy = try JSONDecoder().decode(TestHostMetadata.self, from: Data(legacyJSON.utf8))
    XCTAssertEqual(legacy.capture, "directSnapshot")
    XCTAssertNil(legacy.captureSucceeded)
    XCTAssertNil(legacy.frameCapture)
    XCTAssertNil(legacy.captureError)

    let failedJSON = """
    {
      "pid": 1234,
      "backend": "native",
      "capture": "platform",
      "scaleFactor": 2.0,
      "captureSucceeded": false,
      "captureFallbackReason": "timeout",
      "captureError": "directSnapshotRequired(reason: \\"timeout\\")",
      "frameCapture": {
        "outcome": "timeout",
        "featureSupport": "native",
        "guaranteedStage": "capturable",
        "requestedStage": "capturable",
        "requestId": 42,
        "timedOut": true,
        "cancelled": true
      }
    }
    """
    let failed = try JSONDecoder().decode(TestHostMetadata.self, from: Data(failedJSON.utf8))
    XCTAssertEqual(failed.captureSucceeded, false)
    XCTAssertEqual(failed.frameCapture?.outcome, .timeout)
    XCTAssertEqual(failed.frameCapture?.requestId, 42)
    XCTAssertEqual(failed.frameCapture?.timedOut, true)
    XCTAssertEqual(failed.frameCapture?.cancelled, true)
    XCTAssertNotNil(failed.captureError)

    let succeededJSON = """
    {
      "pid": 1234,
      "backend": "native",
      "capture": "directSnapshot",
      "scaleFactor": 2.0,
      "captureSucceeded": true,
      "frameCapture": {
        "outcome": "capturable",
        "featureSupport": "native",
        "guaranteedStage": "capturable",
        "requestedStage": "capturable",
        "requestId": 43,
        "matchedUpdateId": 43,
        "presentedUpdateId": 43,
        "reachedStage": "capturable",
        "status": "completed",
        "timedOut": false,
        "cancelled": false
      }
    }
    """
    let succeeded = try JSONDecoder().decode(TestHostMetadata.self, from: Data(succeededJSON.utf8))
    XCTAssertEqual(succeeded.captureSucceeded, true)
    XCTAssertNil(succeeded.captureError)
    XCTAssertEqual(succeeded.frameCapture?.outcome, .capturable)
    XCTAssertEqual(succeeded.frameCapture?.matchedUpdateId, 43)
  }

  func testMetadataJSONObjectRoundTrips() throws {
    let metadata = FrameCaptureMetadata(
      outcome: .capturable,
      featureSupport: "native",
      guaranteedStage: "capturable",
      requestedStage: "capturable",
      requestId: 9,
      matchedUpdateId: 9,
      presentedUpdateId: 9,
      reachedStage: "capturable",
      status: "completed",
      timedOut: false,
      cancelled: false
    )
    let data = try JSONSerialization.data(withJSONObject: metadata.jsonObject, options: [.sortedKeys])
    let decoded = try JSONDecoder().decode(FrameCaptureMetadata.self, from: data)
    XCTAssertEqual(decoded, metadata)
  }

  func testClosureWaitResolvesBeforeFirstPumpAndAfterLastPump() {
    var drainedBeforePump = false
    var pumpCalls = 0
    let immediate = FrameCaptureClassifier.resolveWait(
      targetViewId: 10,
      requestId: 5,
      maxPumps: 3,
      drainEvents: {
        guard !drainedBeforePump else { return [] }
        drainedBeforePump = true
        return [
          FrameNotificationRecord(
            viewId: 10,
            updateId: 5,
            presentedUpdateId: 5,
            requestedStage: .capturable,
            reachedStage: .capturable,
            status: .completed
          )
        ]
      },
      pump: {
        pumpCalls += 1
      }
    )
    XCTAssertEqual(immediate.outcome, .capturable)
    XCTAssertEqual(immediate.matched?.updateId, 5)
    XCTAssertEqual(pumpCalls, 0)

    var pending: [FrameNotificationRecord] = []
    var lastPumpCalls = 0
    let onLastPump = FrameCaptureClassifier.resolveWait(
      targetViewId: 10,
      requestId: 6,
      maxPumps: 2,
      drainEvents: {
        let batch = pending
        pending.removeAll()
        return batch
      },
      pump: {
        lastPumpCalls += 1
        if lastPumpCalls == 2 {
          pending = [
            FrameNotificationRecord(
              viewId: 10,
              updateId: 6,
              presentedUpdateId: 6,
              requestedStage: .capturable,
              reachedStage: .capturable,
              status: .completed
            )
          ]
        }
      }
    )
    XCTAssertEqual(onLastPump.outcome, .capturable)
    XCTAssertEqual(onLastPump.matched?.updateId, 6)
    XCTAssertEqual(lastPumpCalls, 2)
  }

  func testHostOSMetadataCurrentAndJSONRoundTrip() throws {
    let current = HostOSMetadata.current()
    XCTAssertTrue(["macOS", "linux", "windows", "unknown"].contains(current.platform))
    XCTAssertFalse(current.operatingSystemVersion.isEmpty)
    XCTAssertFalse(current.operatingSystemVersionString.isEmpty)

    let data = try JSONSerialization.data(withJSONObject: current.jsonObject, options: [.sortedKeys])
    let decoded = try JSONDecoder().decode(HostOSMetadata.self, from: data)
    XCTAssertEqual(decoded, current)
  }

  func testHostMetadataV2ProvenanceStandaloneAndFullEnvironment() throws {
    let sourceHash = String(repeating: "A1", count: 32)
    let binaryHash = String(repeating: "0f", count: 32)

    // Standalone run: missing provenance env vars are accepted cleanly.
    let standaloneData = try makeHostMetadataV2Data(
      environment: [:],
      hostWindowFocused: false,
      captureSucceeded: true
    )
    let standaloneRaw = try XCTUnwrap(
      JSONSerialization.jsonObject(with: standaloneData) as? [String: Any]
    )
    XCTAssertEqual(standaloneRaw["schemaVersion"] as? Int, 2)
    XCTAssertNil(standaloneRaw["sourceRevision"])
    let standaloneBuild = try XCTUnwrap(standaloneRaw["build"] as? [String: Any])
    XCTAssertTrue(standaloneBuild.isEmpty)

    let standalone = try JSONDecoder().decode(TestHostMetadata.self, from: standaloneData)
    XCTAssertEqual(standalone.schemaVersion, 2)
    XCTAssertEqual(standalone.hostWindowFocused, false)
    XCTAssertEqual(standalone.captureSucceeded, true)
    XCTAssertNil(standalone.sourceRevision)
    XCTAssertEqual(standalone.build, HostBuildMetadata())
    XCTAssertEqual(standalone.build?.isEmpty, true)
    XCTAssertNotNil(standalone.os)

    // Full environment: all provenance fields validated, trimmed, and lowercased.
    let frameMeta = FrameCaptureMetadata(
      outcome: .capturable,
      featureSupport: "native",
      guaranteedStage: "capturable",
      requestedStage: "capturable",
      requestId: 11,
      matchedUpdateId: 11,
      presentedUpdateId: 11,
      reachedStage: "capturable",
      status: "completed",
      timedOut: false,
      cancelled: false
    )
    let fullData = try makeHostMetadataV2Data(
      environment: [
        "PARITY_SOURCE_REVISION": "  B7ED9D6  ",
        "PARITY_NATIVEAPI_REVISION": "0123456789ABCDEF",
        "PARITY_CORE_REVISION": "fedcba9876543210",
        "PARITY_SOURCE_SHA256": " \(sourceHash)\n",
        "PARITY_BINARY_SHA256": binaryHash,
      ],
      hostWindowFocused: true,
      captureSucceeded: true,
      frameCapture: frameMeta
    )
    let full = try JSONDecoder().decode(TestHostMetadata.self, from: fullData)
    XCTAssertEqual(full.schemaVersion, 2)
    XCTAssertEqual(full.sourceRevision, "b7ed9d6")
    XCTAssertEqual(full.hostWindowFocused, true)
    XCTAssertEqual(full.captureSucceeded, true)
    XCTAssertEqual(full.frameCapture, frameMeta)
    XCTAssertEqual(
      full.build,
      HostBuildMetadata(
        nativeAPIRevision: "0123456789abcdef",
        coreRevision: "fedcba9876543210",
        sourceSHA256: sourceHash.lowercased(),
        binarySHA256: binaryHash.lowercased()
      )
    )
    try full.build?.validate()

    // Partial environment with whitespace-only omitted keys.
    let partialData = try makeHostMetadataV2Data(
      environment: [
        "PARITY_NATIVEAPI_REVISION": "abcdef1",
        "PARITY_CORE_REVISION": "   ",
        "PARITY_SOURCE_SHA256": "",
        "PARITY_BINARY_SHA256": binaryHash,
      ]
    )
    let partialRaw = try XCTUnwrap(
      JSONSerialization.jsonObject(with: partialData) as? [String: Any]
    )
    let partialBuild = try XCTUnwrap(partialRaw["build"] as? [String: String])
    XCTAssertEqual(
      partialBuild,
      [
        "nativeAPIRevision": "abcdef1",
        "binarySHA256": binaryHash.lowercased(),
      ]
    )
  }

  func testHostBuildMetadataRejectsMalformedRevisionsAndSHA256() {
    let validSHA256 = String(repeating: "a", count: 64)
    XCTAssertTrue(HostBuildMetadata.isValidGitSHA("b7ed9d6"))
    XCTAssertTrue(HostBuildMetadata.isValidGitSHA(String(repeating: "f", count: 40)))
    XCTAssertFalse(HostBuildMetadata.isValidGitSHA("b7ed9d"))
    XCTAssertFalse(HostBuildMetadata.isValidGitSHA(String(repeating: "f", count: 41)))
    XCTAssertFalse(HostBuildMetadata.isValidGitSHA("b7ed9dg"))

    XCTAssertTrue(HostBuildMetadata.isValidSHA256(validSHA256))
    XCTAssertFalse(HostBuildMetadata.isValidSHA256(""))
    XCTAssertFalse(HostBuildMetadata.isValidSHA256(String(repeating: "a", count: 63)))
    XCTAssertFalse(HostBuildMetadata.isValidSHA256(String(repeating: "a", count: 65)))
    XCTAssertFalse(HostBuildMetadata.isValidSHA256(String(repeating: "g", count: 64)))
    XCTAssertFalse(HostBuildMetadata.isValidSHA256("sha256:" + validSHA256))

    let badRevisions: [(String, String)] = [
      ("PARITY_SOURCE_REVISION", "123456"),
      ("PARITY_NATIVEAPI_REVISION", "not-a-sha"),
      ("PARITY_CORE_REVISION", String(repeating: "a", count: 41)),
    ]
    for (variable, value) in badRevisions {
      XCTAssertThrowsError(try HostCaptureProvenance.fromEnvironment([variable: value])) { error in
        XCTAssertEqual(error as? HostBuildMetadataError, .invalidGitRevision(variable: variable))
      }
    }

    let badHashes: [(String, String)] = [
      ("PARITY_SOURCE_SHA256", "not-a-sha256"),
      ("PARITY_SOURCE_SHA256", String(repeating: "0", count: 63)),
      ("PARITY_SOURCE_SHA256", String(repeating: "0", count: 65)),
      ("PARITY_SOURCE_SHA256", String(repeating: "a", count: 63) + "z"),
      ("PARITY_BINARY_SHA256", "sha256:" + validSHA256),
      ("PARITY_BINARY_SHA256", String(repeating: "a", count: 31) + " " + String(repeating: "b", count: 32)),
    ]
    for (variable, value) in badHashes {
      XCTAssertThrowsError(try HostCaptureProvenance.fromEnvironment([variable: value])) { error in
        XCTAssertEqual(error as? HostBuildMetadataError, .invalidSHA256(variable: variable))
      }
    }

    XCTAssertThrowsError(
      try HostBuildMetadata(sourceSHA256: "invalid").validate()
    ) { error in
      XCTAssertEqual(
        error as? HostBuildMetadataError,
        .invalidSHA256(variable: "PARITY_SOURCE_SHA256")
      )
    }
    XCTAssertThrowsError(
      try HostBuildMetadata(binarySHA256: "1234").validate()
    ) { error in
      XCTAssertEqual(
        error as? HostBuildMetadataError,
        .invalidSHA256(variable: "PARITY_BINARY_SHA256")
      )
    }
  }

  func testReferenceLegacyHostJSONWithoutSchemaVersionRemainsDecodable() throws {
    let referenceLegacyJSON = """
    {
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
      "windowActive": false
    }
    """
    let decoded = try JSONDecoder().decode(TestHostMetadata.self, from: Data(referenceLegacyJSON.utf8))
    XCTAssertNil(decoded.schemaVersion)
    XCTAssertNil(decoded.captureSucceeded)
    XCTAssertNil(decoded.build)
    XCTAssertEqual(decoded.hostWindowFocused, false)
    XCTAssertEqual(decoded.scaleFactor, 1.5)
  }

  func testNativeCaptureUsesSchemaVersion2OnHostJSONOnlyAndNoConditionalDirectives() throws {
    let probeRoot = Self.probeAppDirectoryURL()
    let captureSource = try String(
      contentsOf: probeRoot.appendingPathComponent("Desktop/NativeCapture.swift"),
      encoding: .utf8
    )
    let probeSource = try String(
      contentsOf: probeRoot.appendingPathComponent("Desktop/DesktopShapeProbe.swift"),
      encoding: .utf8
    )

    XCTAssertTrue(captureSource.contains("HostOSMetadata.current().jsonObject"))
    XCTAssertTrue(captureSource.contains("HostCaptureMetadataSchema.currentVersion"))
    XCTAssertTrue(captureSource.contains("provenance.apply(to: &metadata)"))
    XCTAssertTrue(captureSource.contains("name + \"-host.json\""))
    XCTAssertFalse(captureSource.contains("#if"))
    XCTAssertTrue(probeSource.contains("private static let interactiveSchemaVersion = 1"))
    XCTAssertTrue(probeSource.contains("schemaVersion: 1,"))
  }
}
