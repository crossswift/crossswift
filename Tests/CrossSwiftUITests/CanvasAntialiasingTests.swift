#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class CanvasAntialiasingTests: XCTestCase {
  private final class SupportedFakeCanvas: DesktopCanvasAntialiasingTarget {
    static func isAntialiasingControlSupported() -> Bool { true }

    private var storedAntialiased: Bool
    var acceptsSetAntialiased: Bool
    private(set) var isAntialiasedReadCount = 0
    private(set) var setAntialiasedCalls: [Bool] = []

    init(isAntialiased: Bool = true, acceptsSetAntialiased: Bool = true) {
      self.storedAntialiased = isAntialiased
      self.acceptsSetAntialiased = acceptsSetAntialiased
    }

    var isAntialiased: Bool {
      isAntialiasedReadCount += 1
      return storedAntialiased
    }

    func setAntialiased(_ isAntialiased: Bool) -> Bool {
      setAntialiasedCalls.append(isAntialiased)
      guard acceptsSetAntialiased else { return false }
      storedAntialiased = isAntialiased
      return true
    }
  }

  private final class UnsupportedFakeCanvas: DesktopCanvasAntialiasingTarget {
    static func isAntialiasingControlSupported() -> Bool { false }

    private(set) var isAntialiasedReadCount = 0
    private(set) var setAntialiasedCalls: [Bool] = []

    var isAntialiased: Bool {
      isAntialiasedReadCount += 1
      return true
    }

    func setAntialiased(_ isAntialiased: Bool) -> Bool {
      setAntialiasedCalls.append(isAntialiased)
      return false
    }
  }

  private let sampleFrame = CrossSwiftUIRuntime.CGRect(x: 0, y: 0, width: 56, height: 40)

  func testDefaultAntialiasedFreshCanvasSkipsRedundantNativeMutation() {
    let canvas = SupportedFakeCanvas(isAntialiased: true)
    let state = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: true,
      previous: nil,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      state,
      CanvasAntialiasingState(antialiased: true, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertFalse(state.usesPixelSnapFallback)
    XCTAssertTrue(canvas.setAntialiasedCalls.isEmpty)
    XCTAssertEqual(canvas.isAntialiasedReadCount, 0)
    XCTAssertFalse(state.needsRedrawOnScaleChange(stroke: nil))
    XCTAssertFalse(state.needsRedrawOnScaleChange(stroke: .inside))
    XCTAssertTrue(state.needsRedrawOnScaleChange(stroke: .center))
  }

  func testAliasedFillAndStrokeUseNativeControlWithoutPixelSnapping() {
    let canvas = SupportedFakeCanvas(isAntialiased: true)
    var drawing = NativeNodeProps().shapeDrawing
    drawing.box = .rectangle
    drawing.stroke = .inside
    drawing.antialiased = false
    let state = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: drawing.antialiased,
      previous: nil,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      state,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertEqual(canvas.setAntialiasedCalls, [false])
    XCTAssertFalse(canvas.isAntialiased)
    XCTAssertFalse(state.usesPixelSnapFallback)
    XCTAssertFalse(state.needsRedrawOnScaleChange(stroke: nil))
    XCTAssertFalse(state.needsRedrawOnScaleChange(stroke: .inside))
    XCTAssertTrue(state.needsRedrawOnScaleChange(stroke: .center))

    // Subpixel axis-aligned commands stay unsnapped when native antialiasing is disabled.
    let offset = 0.25
    let rawRect = Path(sampleFrame.offsetBy(dx: offset, dy: offset)).commands
    XCTAssertEqual(
      NativeAPICanvasAntialiasing.preparePathCommands(rawRect, drawing: drawing, antialiasing: state),
      rawRect
    )
    let rawCircle = Circle().path(in: sampleFrame).commands
    XCTAssertEqual(
      NativeAPICanvasAntialiasing.preparePathCommands(rawCircle, drawing: drawing, antialiasing: state),
      rawCircle
    )
  }

  func testRetainedCanvasFastPathAndTransitions() {
    let canvas = SupportedFakeCanvas(isAntialiased: true)

    let first = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: nil,
      wasRecycled: false,
      rasterScale: 1.5
    )
    XCTAssertEqual(canvas.setAntialiasedCalls, [false])

    // Unchanged desired flag on retained canvas makes zero additional native calls.
    let unchanged = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: first,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(unchanged, first)
    XCTAssertEqual(canvas.setAntialiasedCalls, [false])

    // Transition false -> true updates native CanvasView and invalidates state.
    let restored = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: true,
      previous: unchanged,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      restored,
      CanvasAntialiasingState(antialiased: true, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertNotEqual(restored, unchanged)
    XCTAssertEqual(canvas.setAntialiasedCalls, [false, true])
    XCTAssertTrue(canvas.isAntialiased)

    // Transition true -> false updates native CanvasView again.
    let aliasedAgain = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: restored,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      aliasedAgain,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertEqual(canvas.setAntialiasedCalls, [false, true, false])
  }

  func testUnsupportedBackendFallsBackToPixelSnappingAndScaleInvalidation() {
    let canvas = UnsupportedFakeCanvas()
    var drawing = NativeNodeProps().shapeDrawing
    drawing.antialiased = false

    let state1x = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: nil,
      wasRecycled: false,
      rasterScale: 1.0
    )
    XCTAssertEqual(
      state1x,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: false, fallbackSnapScale: 1.0)
    )
    XCTAssertTrue(state1x.usesPixelSnapFallback)
    XCTAssertTrue(state1x.needsRedrawOnScaleChange(stroke: nil))
    XCTAssertTrue(canvas.setAntialiasedCalls.isEmpty)
    XCTAssertEqual(canvas.isAntialiasedReadCount, 0)

    let offsetRect = Path(sampleFrame.offsetBy(dx: 0.5, dy: 0.5)).commands
    XCTAssertEqual(
      NativeAPICanvasAntialiasing.preparePathCommands(
        offsetRect,
        drawing: drawing,
        antialiasing: state1x
      ),
      Path(sampleFrame).commands
    )

    // Scale factor change updates fallbackSnapScale so CanvasDrawState redraws.
    let state2x = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: state1x,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      state2x,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: false, fallbackSnapScale: 2.0)
    )
    XCTAssertNotEqual(state2x, state1x)
    XCTAssertTrue(canvas.setAntialiasedCalls.isEmpty)

    // Antialiased default on unsupported backend does not snap or redraw on scale change.
    let antialiasedState = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: true,
      previous: state2x,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      antialiasedState,
      CanvasAntialiasingState(antialiased: true, usesNativeControl: false, fallbackSnapScale: nil)
    )
    XCTAssertFalse(antialiasedState.usesPixelSnapFallback)
    XCTAssertFalse(antialiasedState.needsRedrawOnScaleChange(stroke: nil))
  }

  func testSetAntialiasedReturningFalseFallsBackCleanly() {
    let canvas = SupportedFakeCanvas(isAntialiased: true, acceptsSetAntialiased: false)
    var drawing = NativeNodeProps().shapeDrawing
    drawing.antialiased = false

    let fallback = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: nil,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertEqual(
      fallback,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: false, fallbackSnapScale: 2.0)
    )
    XCTAssertEqual(canvas.setAntialiasedCalls, [false])
    XCTAssertTrue(fallback.usesPixelSnapFallback)
    XCTAssertTrue(fallback.needsRedrawOnScaleChange(stroke: nil))

    let offsetRect = Path(sampleFrame.offsetBy(dx: 0.25, dy: 0.25)).commands
    XCTAssertEqual(
      NativeAPICanvasAntialiasing.preparePathCommands(
        offsetRect,
        drawing: drawing,
        antialiasing: fallback
      ),
      Path(sampleFrame).commands
    )

    // Retained draw while in fallback mode updates scale without hammering setAntialiased.
    let rescaled = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: fallback,
      wasRecycled: false,
      rasterScale: 1.0
    )
    XCTAssertEqual(rescaled.fallbackSnapScale, 1.0)
    XCTAssertEqual(canvas.setAntialiasedCalls, [false])

    // Non-positive or NaN rasterScale normalizes to 1.0 to keep Equatable cache stable.
    let invalidScale = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: rescaled,
      wasRecycled: false,
      rasterScale: .nan
    )
    XCTAssertEqual(invalidScale.fallbackSnapScale, 1.0)
  }

  func testRecycledCanvasSynchronizesStaleNativeAntialiasingState() {
    // Recycled aliased canvas reused by a default antialiased node must restore `true`.
    let aliasedPooled = SupportedFakeCanvas(isAntialiased: false)
    let restored = NativeAPICanvasAntialiasing.resolveAndApply(
      on: aliasedPooled,
      desired: true,
      previous: nil,
      wasRecycled: true,
      rasterScale: 1.0
    )
    XCTAssertEqual(
      restored,
      CanvasAntialiasingState(antialiased: true, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertEqual(aliasedPooled.isAntialiasedReadCount, 1)
    XCTAssertEqual(aliasedPooled.setAntialiasedCalls, [true])
    XCTAssertTrue(aliasedPooled.isAntialiased)

    // Recycled canvas already matching `true` skips redundant `setAntialiased`.
    let matchingTrue = SupportedFakeCanvas(isAntialiased: true)
    let keptTrue = NativeAPICanvasAntialiasing.resolveAndApply(
      on: matchingTrue,
      desired: true,
      previous: nil,
      wasRecycled: true,
      rasterScale: 1.0
    )
    XCTAssertEqual(keptTrue.usesNativeControl, true)
    XCTAssertEqual(matchingTrue.isAntialiasedReadCount, 1)
    XCTAssertTrue(matchingTrue.setAntialiasedCalls.isEmpty)

    // Recycled canvas already matching `false` skips redundant `setAntialiased`.
    let matchingFalse = SupportedFakeCanvas(isAntialiased: false)
    let keptFalse = NativeAPICanvasAntialiasing.resolveAndApply(
      on: matchingFalse,
      desired: false,
      previous: nil,
      wasRecycled: true,
      rasterScale: 1.0
    )
    XCTAssertEqual(
      keptFalse,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertEqual(matchingFalse.isAntialiasedReadCount, 1)
    XCTAssertTrue(matchingFalse.setAntialiasedCalls.isEmpty)

    // Recycled antialiased canvas reused by an aliased node calls `setAntialiased(false)`.
    let antialiasedPooled = SupportedFakeCanvas(isAntialiased: true)
    let switchedFalse = NativeAPICanvasAntialiasing.resolveAndApply(
      on: antialiasedPooled,
      desired: false,
      previous: nil,
      wasRecycled: true,
      rasterScale: 1.0
    )
    XCTAssertEqual(
      switchedFalse,
      CanvasAntialiasingState(antialiased: false, usesNativeControl: true, fallbackSnapScale: nil)
    )
    XCTAssertEqual(antialiasedPooled.setAntialiasedCalls, [false])
  }

  @MainActor
  func testNativeCanvasViewAntialiasingTargetIntegration() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let canvas = NativeAPI.CanvasView.create() else {
      throw XCTSkip("NativeAPI.CanvasView.create() unavailable on this host")
    }
    defer { canvas.dispose() }

    let supported = NativeAPI.CanvasView.isAntialiasingControlSupported()
    let aliased = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: false,
      previous: nil,
      wasRecycled: false,
      rasterScale: 2.0
    )
    if supported {
      XCTAssertTrue(aliased.usesNativeControl)
      XCTAssertNil(aliased.fallbackSnapScale)
      XCTAssertFalse(canvas.isAntialiased)
    } else {
      XCTAssertFalse(aliased.usesNativeControl)
      XCTAssertEqual(aliased.fallbackSnapScale, 2.0)
    }

    let restored = NativeAPICanvasAntialiasing.resolveAndApply(
      on: canvas,
      desired: true,
      previous: aliased,
      wasRecycled: false,
      rasterScale: 2.0
    )
    XCTAssertNil(restored.fallbackSnapScale)
    if supported {
      XCTAssertTrue(restored.usesNativeControl)
      XCTAssertTrue(canvas.isAntialiased)
    }
  }
}
#endif
