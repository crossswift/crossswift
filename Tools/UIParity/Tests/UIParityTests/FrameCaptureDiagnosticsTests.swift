import Foundation
import UIParityFrameDiagnostics
import XCTest

final class FrameCaptureDiagnosticsTests: XCTestCase {
  private struct TestHostMetadata: Decodable {
    let pid: Int
    let backend: String
    let capture: String
    let scaleFactor: Double
    let captureSucceeded: Bool?
    let captureFallbackReason: String?
    let captureError: String?
    let frameCapture: FrameCaptureMetadata?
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
}
