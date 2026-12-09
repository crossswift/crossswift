import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

/// Mirrors the cross-platform adapter pattern used by `WebLeafMeasurer`,
/// `AndroidLeafMeasurer`, and `HarmonyLeafMeasurer`: bounded 2048 text / 512
/// control two-generation caches over a platform single-line measurer, plus
/// uncached fallback when the host measurement context is transiently absent.
private final class BridgeStyleLeafMeasurer: LeafMeasurer {
  var isHostContextReady: Bool = true
  var scaleFactor: Double = 1.0
  private(set) var textMissCount = 0
  private(set) var controlMissCount = 0
  private(set) var singleLineCalls = 0

  private let textCache = TwoGenerationCache<TextMeasureRequest, Size>(generationLimit: 2048)
  private let controlCache = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: 512)
  private let nativeMeasurer: DeterministicLeafMeasurer
  private let uncachedFallback: DeterministicLeafMeasurer

  init(metrics: TextMetrics = .default) {
    self.nativeMeasurer = DeterministicLeafMeasurer(metrics: metrics)
    self.uncachedFallback = DeterministicLeafMeasurer(metrics: metrics)
    self.nativeMeasurer.singleLineTextMeasurer = { [weak self] text, font in
      guard let self else {
        return Size(width: Double(text.count) * 8, height: Double(font.size))
      }
      self.singleLineCalls += 1
      let charWidth = 7.5 * self.scaleFactor
      let lineHeight = Double(font.size) * 1.25 * self.scaleFactor
      return Size(width: Double(text.count) * charWidth, height: lineHeight)
    }
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    guard isHostContextReady else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.measureText(request)
    }
    if let cached = textCache.value(forKey: request) {
      return cached
    }
    textMissCount += 1
    let size = nativeMeasurer.measureText(request)
    textCache.setValue(size, forKey: request)
    return size
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    guard isHostContextReady else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.measureControl(request)
    }
    if let cached = controlCache.value(forKey: request) {
      return cached
    }
    controlMissCount += 1
    let size = nativeMeasurer.measureControl(request)
    controlCache.setValue(size, forKey: request)
    return size
  }

  func invalidateCaches() {
    textCache.removeAll()
    controlCache.removeAll()
    nativeMeasurer.invalidateCaches()
    uncachedFallback.invalidateCaches()
  }
}

final class LeafMeasurerAndDeltaAlignmentTests: XCTestCase {
  func testBridgeLeafMeasurerWrapsCachesAndInvalidatesCleanly() {
    let measurer = BridgeStyleLeafMeasurer()
    let engine = LayoutEngine(leafMeasurer: measurer)

    let singleLine = TextMeasureRequest(
      text: "Cross-platform SwiftUI layout alignment",
      font: .body,
      maxWidth: nil,
      lineLimit: nil,
      lineSpacing: 4,
      tracking: 0.5
    )
    let wrapped = TextMeasureRequest(
      text: "Cross-platform SwiftUI layout alignment",
      font: .body,
      maxWidth: 110,
      lineLimit: 3,
      lineSpacing: 4,
      tracking: 0.5
    )

    let s1 = measurer.measureText(singleLine)
    let w1 = measurer.measureText(wrapped)
    XCTAssertGreaterThan(w1.height, s1.height)
    XCTAssertLessThanOrEqual(w1.width, 110 + 0.01)
    let missesAfterFirst = measurer.textMissCount
    XCTAssertEqual(missesAfterFirst, 2)

    // Repeat queries hit the 2048-entry two-generation cache.
    XCTAssertEqual(measurer.measureText(singleLine), s1)
    XCTAssertEqual(measurer.measureText(wrapped), w1)
    XCTAssertEqual(measurer.textMissCount, missesAfterFirst)

    // Control measurement caches separately (cap 512) and uses host text metrics.
    let btnReq = ControlMeasureRequest(kind: .button, label: "Continue", font: .body)
    let b1 = measurer.measureControl(btnReq)
    XCTAssertGreaterThan(b1.width, 0)
    XCTAssertEqual(measurer.controlMissCount, 1)
    XCTAssertEqual(measurer.measureControl(btnReq), b1)
    XCTAssertEqual(measurer.controlMissCount, 1)

    // DPI / font-scale change + invalidateMeasurements clears both caches and recomputes.
    measurer.scaleFactor = 1.5
    engine.invalidateMeasurements()
    let s2 = measurer.measureText(singleLine)
    let b2 = measurer.measureControl(btnReq)
    XCTAssertGreaterThan(s2.width, s1.width)
    XCTAssertGreaterThan(b2.width, b1.width)
    XCTAssertEqual(measurer.textMissCount, missesAfterFirst + 1)
    XCTAssertEqual(measurer.controlMissCount, 2)
  }

  func testPreContextFallbackDoesNotPoisonBridgeLeafMeasurerCache() {
    let measurer = BridgeStyleLeafMeasurer()
    measurer.isHostContextReady = false
    let req = TextMeasureRequest(text: "Hello Android", font: .body)

    let preContext = measurer.measureText(req)
    XCTAssertEqual(measurer.textMissCount, 0)
    XCTAssertEqual(measurer.singleLineCalls, 0)

    // Once host context attaches, measurement runs through native primitive and caches.
    measurer.isHostContextReady = true
    measurer.scaleFactor = 2.0
    let postContext = measurer.measureText(req)
    XCTAssertGreaterThan(postContext.width, preContext.width)
    XCTAssertEqual(measurer.textMissCount, 1)
    XCTAssertGreaterThan(measurer.singleLineCalls, 0)

    // Subsequent queries hit the cache with zero additional platform calls.
    let callsBefore = measurer.singleLineCalls
    XCTAssertEqual(measurer.measureText(req), postContext)
    XCTAssertEqual(measurer.singleLineCalls, callsBefore)
  }

  @MainActor
  func testPaintOnlyUpdateTriggersZeroLeafRemeasurementsAndEmitsDeltaBatch() async {
    StateRegistry.shared.reset()
    let measurer = BridgeStyleLeafMeasurer()

    struct PaintOnlyModel {
      var accent = false
    }
    var model = PaintOnlyModel()

    func makeView() -> AnyView {
      AnyView(
        VStack(alignment: .leading, spacing: 8) {
          Text("Consistent Layout Label")
            .foregroundColor(model.accent ? .blue : .red)
            .opacity(model.accent ? 0.85 : 1.0)
          Button("Save") {}
        }
        .padding(12)
      )
    }

    let backend = FakeNativeBackend()
    backend.leafMeasurer = measurer
    let renderer = NativeRenderer(
      backend: backend,
      root: makeView(),
      usesEngineLayout: true
    )
    renderer.resize(to: Size(width: 260, height: 140))
    renderer.mount()

    let initialBatch = renderer.encodeTreeDelta()
    XCTAssertEqual(initialBatch.mode, .full)
    XCTAssertFalse(initialBatch.upserts.isEmpty)

    // Unchanged pass produces `.noop`.
    let noopBatch = renderer.encodeTreeDelta()
    XCTAssertEqual(noopBatch.mode, .noop)
    XCTAssertTrue(noopBatch.upserts.isEmpty)

    let textMissesBefore = measurer.textMissCount
    let controlMissesBefore = measurer.controlMissCount

    // Paint-only state update must produce `.delta` without re-measuring text or controls.
    model.accent = true
    renderer.setRoot(makeView())
    renderer.renderIfNeeded()
    let deltaBatch = renderer.encodeTreeDelta()
    XCTAssertEqual(deltaBatch.mode, .delta)
    XCTAssertEqual(measurer.textMissCount, textMissesBefore)
    XCTAssertEqual(measurer.controlMissCount, controlMissesBefore)
    XCTAssertFalse(deltaBatch.upserts.isEmpty)

    // Session generation bump forces `.full` resync snapshot.
    let nextGen = renderer.bumpBridgeSessionGeneration()
    let resyncBatch = renderer.encodeTreeDelta()
    XCTAssertEqual(resyncBatch.mode, .full)
    XCTAssertEqual(resyncBatch.sessionGeneration, nextGen)
  }
}
