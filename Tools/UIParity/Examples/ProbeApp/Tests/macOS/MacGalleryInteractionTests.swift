import AppKit
import QuartzCore
@preconcurrency import ScreenCaptureKit
import SwiftUI
import UIParity
import XCTest

@MainActor
final class MacGalleryInteractionTests: XCTestCase {
  private static let windowSize = CGSize(width: 440, height: 560)

  private struct GuardError: Error, CustomStringConvertible, Sendable {
    let description: String
  }

  private nonisolated static func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw GuardError(description: message) }
  }

  private struct ClickRecord: Encodable {
    let target: String, x: Double, y: Double, hitView: String, eventNumber: Int, dispatchedQueuedMouseUp: Bool
  }

  private struct KeyRecord: Encodable {
    let target: String, label: String, keyCode: UInt16
    let firstResponderBefore: String, firstResponderAfter: String
  }

  private struct DragRecord: Encodable {
    let target, hitView: String; let startX, startY, endX, endY: Double; let eventNumber, dispatchedQueuedCount: Int
  }

  private enum StageVisualExpectation {
    case unchanged
    case changedAndReset(minChannelDelta: Int)
    case resetOnly
    case custom
  }

  /// Thresholds for locating rendered desktop controls directly from own-stage light-mode pixels.
  /// Relies on minimum RGB channel (not blue tint) so grayscale, unfocused, and disabled states work uniformly.
  private enum StagePixelDetection {
    /// Track pixels drop below pure white `#FFFFFF` (covers both blue fill and light-gray disabled tracks).
    static let trackMaxChannel = 244
    /// Interior of the white slider thumb stays near pure white `#FFFFFF`.
    static let knobMinChannel = 248
    /// Slider track rows cover >= 45% of stage width (excluding the white thumb) and span >= 65% of stage width;
    /// header text rows and stepped tick-dot rows stay well below 35%.
    static let trackMinCoverageRatio = 0.45
    static let trackMinSpanRatio = 0.65
    /// Valid white thumb interior width in logical points on desktop sliders.
    static let knobMinWidthPt = 8.0
    static let knobMaxWidthPt = 36.0
    /// Allowed deviation between pixel-measured initial thumb travel fraction and catalog initial fraction.
    static let initialKnobFractionTolerance = 0.10
    /// Small endpoint overshoot past the rendered track edge (clamped inside stage) to reach 0% / 100% cleanly.
    static let sliderEndOvershootPt: CGFloat = 4
    static let stageEdgeInsetPt: CGFloat = 2
    /// Half-window (in physical pixels) around the expected endpoint thumb center when verifying post-drag pixels.
    static let postDragKnobSearchRadiusPx = 6
    /// Segmented control bar fills >= 65% of stage width with light-gray surface (`min(R, G, B) <= 246`).
    static let segmentedBarMaxChannel = 246
    static let segmentedBarMinCoverageRatio = 0.65
    static let segmentedBarMinHeightPt = 14.0
    /// Minimum top-strip luminance contrast (0...255) distinguishing the selected pill from an unselected segment.
    static let segmentedSelectionMinLumaDelta = 6.0
    /// Minimum height (px) for the inline readout sub-region below the segmented control bar.
    static let segmentedReadoutMinHeightPx: CGFloat = 20
    /// Consecutive-frame stability check to avoid capturing mid-animation frames on macOS 27 controls.
    static let stableFrameMaxAttempts = 8
    static let stableFrameRequiredConsecutiveMatches = 2
    static let stableFrameInterval: Duration = .milliseconds(150)
    /// Brief settle after parking the in-window pointer at the neutral position before stability sampling.
    static let pointerParkSettleInterval: Duration = .milliseconds(50)
    /// Minimum margin (pt) kept between the parked neutral pointer position and stage/Reset bounds.
    static let neutralPointerInsetPt: CGFloat = 8
  }

  private struct SnapshotSamplingCondition: Equatable, Sendable {
    let pointerPoint: NSPoint
    let requiredConsecutiveMatches: Int
    let maxAttempts: Int
    let interval: Duration
  }

  private struct ConsecutiveFrameStabilizer: Sendable {
    let requiredConsecutiveMatches: Int
    let maxAttempts: Int
    private(set) var attempts = 0
    private(set) var consecutiveMatches = 0

    init(
      requiredConsecutiveMatches: Int = StagePixelDetection.stableFrameRequiredConsecutiveMatches,
      maxAttempts: Int = StagePixelDetection.stableFrameMaxAttempts
    ) throws {
      try MacGalleryInteractionTests.require(
        requiredConsecutiveMatches >= 1 && maxAttempts >= requiredConsecutiveMatches,
        "Invalid stability config: required=\(requiredConsecutiveMatches), maxAttempts=\(maxAttempts)")
      self.requiredConsecutiveMatches = requiredConsecutiveMatches
      self.maxAttempts = maxAttempts
    }

    var isSettled: Bool { consecutiveMatches >= requiredConsecutiveMatches }
    var canAttempt: Bool { !isSettled && attempts < maxAttempts }

    mutating func record(isIdenticalToPrevious: Bool) throws {
      try MacGalleryInteractionTests.require(
        canAttempt,
        "Stability check exceeded maxAttempts=\(maxAttempts)")
      attempts += 1
      if isIdenticalToPrevious {
        consecutiveMatches += 1
      } else {
        consecutiveMatches = 0
      }
    }
  }

  private nonisolated static func resolveNeutralPointerPoint(
    in hostRect: NSRect,
    avoiding stage: NSRect,
    resetRect: NSRect
  ) throws -> NSPoint {
    let inset = StagePixelDetection.neutralPointerInsetPt
    try require(
      hostRect.width > inset * 2 && hostRect.height > inset * 2,
      "Host rect \(hostRect) too small for neutral pointer inset \(inset)")
    let candidates = [
      NSPoint(x: hostRect.minX + inset, y: hostRect.minY + inset),
      NSPoint(x: hostRect.maxX - inset, y: hostRect.minY + inset),
      NSPoint(x: hostRect.minX + inset, y: hostRect.maxY - inset),
      NSPoint(x: hostRect.maxX - inset, y: hostRect.maxY - inset),
    ]
    let stageGuard = stage.insetBy(dx: -inset, dy: -inset)
    let resetGuard = resetRect.insetBy(dx: -inset, dy: -inset)
    for point in candidates {
      if hostRect.contains(point), !stageGuard.contains(point), !resetGuard.contains(point) {
        return point
      }
    }
    throw GuardError(
      description: "No neutral pointer position inside host \(hostRect) outside stage \(stage) and reset \(resetRect)")
  }

  private nonisolated static func verifyUniformSamplingConditions(
    _ conditions: [String: SnapshotSamplingCondition],
    phases: [String]
  ) throws {
    guard let firstPhase = phases.first else {
      throw GuardError(description: "Expected at least one sampling phase")
    }
    guard let baseline = conditions[firstPhase] else {
      throw GuardError(description: "Missing sampling condition for phase '\(firstPhase)'")
    }
    try require(
      baseline.requiredConsecutiveMatches >= StagePixelDetection.stableFrameRequiredConsecutiveMatches
        && baseline.maxAttempts >= baseline.requiredConsecutiveMatches
        && baseline.interval > .zero,
      "Invalid baseline sampling condition for phase '\(firstPhase)': \(baseline)")
    for phase in phases.dropFirst() {
      guard let current = conditions[phase] else {
        throw GuardError(description: "Missing sampling condition for phase '\(phase)'")
      }
      try require(
        current.pointerPoint == baseline.pointerPoint,
        "Sampling pointer position drifted between '\(firstPhase)' (\(baseline.pointerPoint)) and '\(phase)' (\(current.pointerPoint))")
      try require(
        current == baseline,
        "Sampling stability condition drifted between '\(firstPhase)' (\(baseline)) and '\(phase)' (\(current))")
    }
  }

  private struct StageBitmap {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(image: CGImage, region: CGRect) throws {
      let w = Int(region.width.rounded())
      let h = Int(region.height.rounded())
      try MacGalleryInteractionTests.require(w > 0 && h > 0, "Invalid stage bitmap size \(w)x\(h)")
      let cropped = try XCTUnwrap(image.cropping(to: region), "Failed to crop stage region \(region)")
      var buffer = [UInt8](repeating: 0, count: w * h * 4)
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
      let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
      let drew = buffer.withUnsafeMutableBytes { raw -> Bool in
        guard let base = raw.baseAddress,
              let ctx = CGContext(
                data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: colorSpace, bitmapInfo: bitmapInfo)
        else { return false }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
      }
      try MacGalleryInteractionTests.require(drew, "Failed to rasterize stage bitmap")
      self.width = w
      self.height = h
      self.bytes = buffer
    }

    func rgb(x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
      let idx = (y * width + x) * 4
      return (Int(bytes[idx]), Int(bytes[idx + 1]), Int(bytes[idx + 2]))
    }

    func minChannel(x: Int, y: Int) -> Int {
      let c = rgb(x: x, y: y)
      return min(c.r, min(c.g, c.b))
    }

    func meanLuma(xRange: Range<Int>, yRange: Range<Int>) -> Double {
      let xs = max(0, xRange.lowerBound)..<min(width, xRange.upperBound)
      let ys = max(0, yRange.lowerBound)..<min(height, yRange.upperBound)
      guard !xs.isEmpty, !ys.isEmpty else { return 255 }
      var sum = 0.0
      var count = 0
      for y in ys {
        for x in xs {
          let c = rgb(x: x, y: y)
          sum += 0.2126 * Double(c.r) + 0.7152 * Double(c.g) + 0.0722 * Double(c.b)
          count += 1
        }
      }
      return count > 0 ? sum / Double(count) : 255
    }
  }

  private struct StageSliderGeometry {
    let trackCenterY: Int
    let trackMinX: Int
    let trackMaxX: Int
    let knobCenterX: Double
    let knobHalfWidthPx: Double
    let knobFraction: Double
  }

  private struct StageSegmentedBarGeometry {
    let barMinX: Int
    let barMaxX: Int
    let barMinY: Int
    let barMaxY: Int
    let leftStripLuma: Double
    let rightStripLuma: Double

    var barWidth: Int { barMaxX - barMinX + 1 }
    var barMidY: Int { (barMinY + barMaxY) / 2 }
  }

  private struct StagePixelEvidence: Encodable {
    let stageRegionPx: [Double]
    let beforeVsAfter: PixelDifference
    let beforeVsReset: PixelDifference
  }

  private struct ReviewRecord: Encodable {
    let caseName, specimenID, appearance, delivery, targetDiscovery, captureSource, windowPlacement, activeAppearance: String
    let displayScale: Double
    let windowSizePt: [Double]
    let windowIgnoresMouseEvents, windowIsKey: Bool
    let clicks: [ClickRecord]
    let drags: [DragRecord]?
    let keys: [KeyRecord]?
    let events: [GalleryInteractionEvent]
    let stagePixels: StagePixelEvidence?
    let verification: GalleryInteractionReport
  }

  private struct StageButtonStep: Sendable {
    let targetLabel: String
    let expectedLabels: [String]
    let expectedButtonCount: Int
    let buttonIndex: Int
    let expectedStatus: String
  }

  private struct StageButtonSequenceCase: Sendable {
    let specimenID: String
    let caseName: String
    let planID: String
    let controlKind: String
    let initialStatus: String
    let steps: [StageButtonStep]
  }

  private enum StageButtonMatch {
    case button(NSButton, point: NSPoint, discovery: String)
    case rect(NSRect, point: NSPoint, discovery: String)

    var point: NSPoint {
      switch self {
      case .button(_, let point, _), .rect(_, let point, _): return point
      }
    }

    var discovery: String {
      switch self {
      case .button(_, _, let discovery), .rect(_, _, let discovery): return discovery
      }
    }
  }

  func testFlowLayoutAddTagAppendsAndResets() async throws {
    await runStageButtonSequenceCase(.init(
      specimenID: "desktop.layout.flowLayout.addTag",
      caseName: "flow-layout-add-tag",
      planID: "desktop/custom-layout/flow-layout/add-tag",
      controlKind: "customLayout",
      initialStatus: "Tags: 3 (Mac)",
      steps: [
        .init(
          targetLabel: "flow-add-tag-1",
          expectedLabels: ["Add Tag"],
          expectedButtonCount: 2,
          buttonIndex: 0,
          expectedStatus: "Tags: 4 (Tag #1)"),
        .init(
          targetLabel: "flow-add-tag-2",
          expectedLabels: ["Add Tag"],
          expectedButtonCount: 2,
          buttonIndex: 0,
          expectedStatus: "Tags: 5 (Tag #2)"),
      ]))
  }

  func testFlowLayoutResizeSpacingReflowsAndResets() async throws {
    await runStageButtonSequenceCase(.init(
      specimenID: "desktop.layout.flowLayout.resizeSpacing",
      caseName: "flow-layout-resize-spacing",
      planID: "desktop/custom-layout/flow-layout/narrow-wide-spacing",
      controlKind: "customLayout",
      initialStatus: "Flow: 138pt · spacing 4",
      steps: [
        .init(
          targetLabel: "flow-narrow-spacing",
          expectedLabels: ["Narrow"],
          expectedButtonCount: 1,
          buttonIndex: 0,
          expectedStatus: "Flow: 84pt · spacing 8"),
      ]))
  }

  func testDeterminateProgressAdvancesResetsAndRestores() async throws {
    await runStageButtonSequenceCase(.init(
      specimenID: "desktop.values.progress.advanceReset",
      caseName: "progress-advance-reset",
      planID: "desktop/progress-status/determinate/advance-and-reset",
      controlKind: "progress",
      initialStatus: "Progress: 65%",
      steps: [
        .init(
          targetLabel: "progress-advance-15",
          expectedLabels: ["+15%", "Advance +15%"],
          expectedButtonCount: 2,
          buttonIndex: 0,
          expectedStatus: "Progress: 80% (#1)"),
        .init(
          targetLabel: "progress-stage-reset",
          expectedLabels: ["Reset"],
          expectedButtonCount: 2,
          buttonIndex: 1,
          expectedStatus: "Progress: 0% (reset #2)"),
      ]))
  }

  private func runStageButtonSequenceCase(_ spec: StageButtonSequenceCase) async {
    let expectation = GalleryInteractionExpectation(
      specimenID: spec.specimenID, appearance: .light, controlKind: spec.controlKind, enabled: true,
      initialStatus: spec.initialStatus,
      expectedChanges: spec.steps.map { .init(status: $0.expectedStatus, activationCount: 0) },
      resetStatus: spec.initialStatus)
    await runActionCase(
      spec.specimenID, spec.caseName, expectation,
      stageVisual: .changedAndReset(minChannelDelta: 20),
      stabilizeStageFrames: true,
      perform: { s in
        try Self.require(
          s.specimen.id == spec.specimenID && s.specimen.isEnabled
            && s.specimen.control.controlKind == spec.controlKind
            && s.specimen.planIDs.contains(spec.planID),
          "Specimen metadata/plan mismatch for \(spec.specimenID)")
        try Self.require(
          s.events.count == 1 && s.events[0].event == .initial && s.events[0].status == spec.initialStatus,
          "Expected single initial event '\(spec.initialStatus)', got count=\(s.events.count) status='\(s.events.first?.status ?? "nil")'")
        var discoveries: [String] = []
        for (idx, step) in spec.steps.enumerated() {
          let resetRect = try s.requireResetRect()
          let match = try locateStageButton(in: s, step: step)
          discoveries.append(match.discovery)
          s.targetDiscovery = discoveries.joined(separator: ";")
          try await s.click(point: match.point, label: step.targetLabel, expectEventCount: idx + 2) { hitView in
            switch match {
            case .button(let button, _, _):
              try Self.require(hitView.isDescendant(of: button), "Click for \(step.targetLabel) must hit target NSButton")
            case .rect:
              let hitRect = s.windowRect(of: hitView)
              try Self.require(
                !hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect),
                "Click for \(step.targetLabel) must not hit Reset control")
            }
          }
          XCTAssertEqual(s.events.count, idx + 2, "[\(spec.caseName)] unexpected event count after \(step.targetLabel)")
          XCTAssertEqual(s.events.last?.event, .change)
          XCTAssertEqual(s.events.last?.status, step.expectedStatus)
          XCTAssertEqual(s.events.last?.activationCount, 0)
          XCTAssertEqual(s.events.last?.callbackCount, idx + 1)
        }
      },
      afterReset: { s in
        XCTAssertTrue(
          s.events.allSatisfy {
            $0.specimenID == spec.specimenID && $0.controlKind == spec.controlKind && $0.enabled
          },
          "[\(spec.caseName)] event identity metadata drifted")
        XCTAssertEqual(s.events.count, spec.steps.count + 2, "[\(spec.caseName)] unexpected event count after reset")
        XCTAssertEqual(s.events.last?.event, .reset)
        XCTAssertEqual(s.events.last?.status, spec.initialStatus)
        XCTAssertEqual(s.events.last?.activationCount, 0)
        XCTAssertEqual(s.events.last?.callbackCount, spec.steps.count)
        XCTAssertEqual(s.events.last?.resetCount, 1)
        if let firstStep = spec.steps.first {
          _ = try locateStageButton(in: s, step: firstStep)
        }
      })
  }

  private func locateStageButton(in s: Session, step: StageButtonStep) throws -> StageButtonMatch {
    let resetRect = try s.requireResetRect()
    let stage = s.stageRect(above: resetRect)
    let bounds = stage.insetBy(dx: -4, dy: -4)

    var buttons: [NSButton] = []
    var stack: [NSView] = [s.hostView]
    while let current = stack.popLast() {
      guard !current.isHidden else { continue }
      stack.append(contentsOf: current.subviews)
      guard let button = current as? NSButton else { continue }
      let rect = s.windowRect(of: button)
      if !rect.isEmpty, bounds.contains(rect), !resetRect.intersects(rect) {
        buttons.append(button)
      }
    }
    buttons.sort { s.windowRect(of: $0).minX < s.windowRect(of: $1).minX }

    if !buttons.isEmpty {
      try Self.require(
        buttons.count == step.expectedButtonCount && buttons.indices.contains(step.buttonIndex),
        "Expected \(step.expectedButtonCount) stage NSButton(s) for \(step.targetLabel), found \(buttons.count)")
      let button = buttons[step.buttonIndex]
      let labels = [button.title, button.accessibilityLabel(), button.accessibilityTitle()]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      if !labels.isEmpty {
        try Self.require(
          labels.contains { step.expectedLabels.contains($0) },
          "Stage NSButton[\(step.buttonIndex)] labels \(labels) did not match \(step.expectedLabels) for \(step.targetLabel)")
      }
      try Self.require(button.isEnabled, "Expected enabled stage NSButton for \(step.targetLabel)")
      let point = s.center(of: s.windowRect(of: button))
      try Self.require(
        stage.contains(point) && !resetRect.insetBy(dx: -4, dy: -4).contains(point),
        "Stage NSButton point \(point) invalid for \(step.targetLabel)")
      let discovery = labels.isEmpty
        ? "host-nsbutton-index-\(step.buttonIndex):\(step.targetLabel)"
        : "host-nsbutton-label:\(step.targetLabel)"
      return .button(button, point: point, discovery: discovery)
    }

    var rects: [NSRect] = []
    var viewStack = s.hostView.subviews
    while let view = viewStack.popLast() {
      guard !view.isHidden, !(view is NSProgressIndicator) else { continue }
      viewStack.append(contentsOf: view.subviews)
      let r = s.windowRect(of: view)
      guard !r.isEmpty, bounds.contains(r), !resetRect.intersects(r),
            r.width >= 12, r.width <= 110, r.height >= 12, r.height <= 32 else { continue }
      if let idx = rects.firstIndex(where: { abs($0.midX - r.midX) <= 2 && abs($0.midY - r.midY) <= 2 }) {
        if r.width * r.height < rects[idx].width * rects[idx].height { rects[idx] = r }
      } else {
        rects.append(r)
      }
    }
    rects.sort { $0.minX < $1.minX }
    try Self.require(
      rects.count == step.expectedButtonCount && rects.indices.contains(step.buttonIndex),
      "Expected \(step.expectedButtonCount) stage button rect(s) for \(step.targetLabel) in \(stage), found \(rects.count): \(rects)")
    let rect = rects[step.buttonIndex]
    let point = s.center(of: rect)
    try Self.require(
      stage.contains(point) && !resetRect.insetBy(dx: -4, dy: -4).contains(point),
      "Stage button rect point \(point) invalid for \(step.targetLabel)")
    return .rect(rect, point: point, discovery: "host-stage-button-rect-\(step.buttonIndex):\(step.targetLabel)")
  }

  func testEnabledButtonActivatesAndResets() async throws {
    let id = "desktop.buttons.bordered.enabled"
    await runCase(id, "enabled-button", .init(
      specimenID: id, appearance: .light, controlKind: "button", enabled: true,
      initialStatus: "Activations: 0", expectedChanges: [.init(status: "Activations: 1", activationCount: 1)],
      resetStatus: "Activations: 0"), stageVisual: .resetOnly) { s in
      try Self.require(s.specimen.isEnabled, "Expected enabled specimen")
      return (s.center(of: try s.requireCenteredStageControlRect()), "button", 2, nil)
    } afterClick: { s in
      XCTAssertEqual(s.events.last?.event, .change)
      XCTAssertEqual(s.events.last?.activationCount, 1)
    }
  }

  func testDisabledButtonIgnoresClickAndResets() async throws {
    let id = "desktop.buttons.bordered.disabled"
    await runCase(id, "disabled-button", .init(
      specimenID: id, appearance: .light, controlKind: "button", enabled: false,
      initialStatus: "Disabled", expectedChanges: [], resetStatus: "Disabled"), stageVisual: .unchanged) { s in
      try Self.require(!s.specimen.isEnabled, "Expected disabled specimen")
      return (s.center(of: try s.requireCenteredStageControlRect()), "disabled-button", nil, nil)
    } afterClick: { s in
      XCTAssertEqual(s.events.count, 1, "Disabled button must not fire change callbacks")
    }
  }

  func testSwitchLabelClickDoesNotToggleAndResets() async throws {
    let id = "desktop.toggles.switch.off"
    await runCase(id, "switch-label", .init(
      specimenID: id, appearance: .light, controlKind: "toggle", enabled: true,
      initialStatus: "Value: Off", initialToggleValue: false, expectedChanges: [],
      resetStatus: "Value: Off", resetToggleValue: false, expectsNoChange: true), stageVisual: .unchanged) { s in
      let sw = try s.requireSwitch()
      let rect = s.windowRect(of: sw)
      let stage = s.stageRect(above: try s.requireResetRect())
      let point = NSPoint(x: rect.minX - 26, y: rect.midY)
      try Self.require(sw.state == .off, "Expected switch to start off")
      try Self.require(stage.contains(point) && point.x < rect.minX - 4, "Label click must stay inside stage and left of switch track")
      return (point, "switch-label", nil, {
        try Self.require(!$0.isDescendant(of: sw), "Label click must not hit NSSwitch track")
      })
    } afterClick: { s in
      XCTAssertEqual(s.events.count, 1, "Switch label click must not toggle state on macOS")
      XCTAssertEqual(try s.requireSwitch().state, .off)
    } afterReset: { s in
      XCTAssertEqual(try s.requireSwitch().state, .off)
    }
  }

  func testSwitchTrackClickTogglesAndResets() async throws {
    let id = "desktop.toggles.switch.off"
    await runCase(id, "switch-track", .init(
      specimenID: id, appearance: .light, controlKind: "toggle", enabled: true,
      initialStatus: "Value: Off", initialToggleValue: false,
      expectedChanges: [.init(status: "Value: On", toggleValue: true)],
      resetStatus: "Value: Off", resetToggleValue: false), stageVisual: .changedAndReset(minChannelDelta: 20)) { s in
      let sw = try s.requireSwitch()
      try Self.require(sw.isEnabled && sw.state == .off, "Expected enabled off NSSwitch")
      return (s.center(of: s.windowRect(of: sw)), "switch-track", 2, {
        try Self.require($0.isDescendant(of: sw), "Track click must hit NSSwitch")
      })
    } afterClick: { s in
      XCTAssertEqual(try s.requireSwitch().state, .on)
      XCTAssertEqual(s.events.last?.toggleValue, true)
    } afterReset: { s in
      XCTAssertEqual(try s.requireSwitch().state, .off)
      XCTAssertEqual(s.events.last?.toggleValue, false)
    }
  }

  func testCheckboxClickTogglesAndResets() async throws {
    let id = "desktop.toggles.checkbox.off"
    await runCase(id, "checkbox", .init(
      specimenID: id, appearance: .light, controlKind: "toggle", enabled: true,
      initialStatus: "Value: Off", initialToggleValue: false,
      expectedChanges: [.init(status: "Value: On", toggleValue: true)],
      resetStatus: "Value: Off", resetToggleValue: false), stageVisual: .changedAndReset(minChannelDelta: 20)) { s in
      try Self.require(s.specimen.isEnabled && s.events.first?.toggleValue == false, "Expected enabled off checkbox")
      return (s.center(of: try s.requireCenteredStageControlRect()), "checkbox", 2, nil)
    } afterClick: { s in
      XCTAssertEqual(s.events.last?.event, .change)
      XCTAssertEqual(s.events.last?.toggleValue, true)
    } afterReset: { s in
      XCTAssertEqual(s.events.last?.toggleValue, false)
    }
  }

  func testTapCardIncrementsAndResets() async throws {
    let id = "desktop.stateAndMotion.gesture.tap"
    await runCase(id, "tap-card", .init(
      specimenID: id, appearance: .light, controlKind: "gesture", enabled: true,
      initialStatus: "Taps: 0", expectedChanges: [.init(status: "Taps: 1", activationCount: 0)],
      resetStatus: "Taps: 0"), stageVisual: .changedAndReset(minChannelDelta: 20)) { s in
      let stage = s.stageRect(above: try s.requireResetRect())
      return (s.center(of: stage), "tap-card", 2, nil)
    } afterClick: { s in
      XCTAssertEqual(s.events.last?.event, .change)
      XCTAssertEqual(s.events.last?.status, "Taps: 1")
    }
  }

  func testTrimRingAdjustStepsAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.visuals.trimRing.adjust",
      caseName: "trim-ring-adjust",
      controlKind: "shape",
      enabled: true,
      targetLabel: "trim-inc",
      stageOffsetTopLeft: CGPoint(x: 100, y: 41),
      initialStatus: "Trim: 0.72 (72% · 259°)",
      expectedChanges: ["Trim: 0.77 (77% · 277°) · Step #1"],
      resetStatus: "Trim: 0.72 (72% · 259°)",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testTrimRingQuarterAdjustStepsAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.visuals.trimRing.quarterAdjust",
      caseName: "trim-ring-quarter",
      controlKind: "shape",
      enabled: true,
      targetLabel: "trim-quarter-inc",
      stageOffsetTopLeft: CGPoint(x: 100, y: 41),
      initialStatus: "Trim: 0.25 (25% · 90°)",
      expectedChanges: ["Trim: 0.30 (30% · 108°) · Step #1"],
      resetStatus: "Trim: 0.25 (25% · 90°)",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testShadowOpacityAdjustStepsRadiusAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.visuals.shadowOpacity.adjust",
      caseName: "shadow-opacity-adjust",
      controlKind: "effect",
      enabled: true,
      targetLabel: "shadow-radius-inc",
      stageOffsetTopLeft: CGPoint(x: 101, y: 42),
      initialStatus: "Shadow: 8pt · α 0.90",
      expectedChanges: ["Shadow: 10pt · α 0.90 · Step #1"],
      resetStatus: "Shadow: 8pt · α 0.90",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testShadowRadiusAdjustStepsAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.visuals.shadowRadius.adjust",
      caseName: "shadow-radius-adjust",
      controlKind: "effect",
      enabled: true,
      targetLabel: "radius-plus-two",
      stageOffsetTopLeft: CGPoint(x: 55, y: 41),
      initialStatus: "Shadow: 8pt (y 3.2pt)",
      expectedChanges: ["Shadow: 10pt (y 4.0pt) · Step #1"],
      resetStatus: "Shadow: 8pt (y 3.2pt)",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testCardOpacityAdjustStepsAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.visuals.cardOpacity.adjust",
      caseName: "card-opacity-adjust",
      controlKind: "effect",
      enabled: true,
      targetLabel: "opacity-dec",
      stageOffsetTopLeft: CGPoint(x: 35, y: 41),
      initialStatus: "Opacity: 0.90 (90%)",
      expectedChanges: ["Opacity: 0.80 (80%) · Step #1"],
      resetStatus: "Opacity: 0.90 (90%)",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testUserDefaultsSaveAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.stateAndMotion.userDefaults.saveReload",
      caseName: "user-defaults-save",
      controlKind: "userDefaults",
      enabled: true,
      targetLabel: "prefs-save",
      stageOffsetTopLeft: CGPoint(x: 29, y: 46),
      initialStatus: "Stored: unloaded · Draft: \"Note v1\"",
      expectedChanges: ["Saved: \"Note v1\" (#1)"],
      resetStatus: "Stored: unloaded · Draft: \"Note v1\"",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testUserDefaultsDisabledIgnoresSaveAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.stateAndMotion.userDefaults.disabled",
      caseName: "user-defaults-disabled",
      controlKind: "userDefaults",
      enabled: false,
      targetLabel: "prefs-save-disabled",
      stageOffsetTopLeft: CGPoint(x: 29, y: 46),
      initialStatus: "Disabled · Stored: unloaded · Draft: \"Note v1\"",
      expectedChanges: [],
      resetStatus: "Disabled · Stored: unloaded · Draft: \"Note v1\"",
      stageVisual: .unchanged))
  }

  func testShortcutCmdRButtonRunsAndResets() async throws {
    await runStageOffsetCase(.init(
      specimenID: "desktop.actions.keyboard.shortcutCmdR",
      caseName: "shortcut-cmd-r",
      controlKind: "commandList",
      enabled: true,
      targetLabel: "run-cmd-r",
      stageOffsetTopLeft: CGPoint(x: 32, y: 13),
      initialStatus: "Selected: Build Project · Run: idle",
      preClickStatus: "Selected: Build Project · Run: idle · Focus: on",
      clearedFocusStatus: "Selected: Build Project · Run: idle · Focus: off",
      expectedChanges: [
        "Selected: Build Project · Run: idle · Focus: on",
        "Selected: Build Project · Run: idle · Focus: off",
        "Executed: Build Project (#1)",
      ],
      resetStatus: "Selected: Build Project · Run: idle",
      stageVisual: .changedAndReset(minChannelDelta: 20)))
  }

  func testRoundedTextFieldTypesAndResets() async throws {
    let id = "desktop.textInputs.textField.rounded.empty"
    await runCase(id, "textfield-rounded-type", .init(
      specimenID: id, appearance: .light, controlKind: "textField", enabled: true,
      initialStatus: "Empty",
      expectedChanges: [
        .init(status: "Text: [redacted] (1 chars)", activationCount: 0),
        .init(status: "Text: [redacted] (2 chars)", activationCount: 0),
      ],
      resetStatus: "Empty"),
      stageVisual: .changedAndReset(minChannelDelta: 20),
      prepareBefore: { s in
        let stage = s.stageRect(above: try s.requireResetRect())
        let field = try s.requireStageTextField(in: stage)
        try Self.require(
          s.specimen.isEnabled && field.isEnabled && field.isEditable && field.stringValue.isEmpty,
          "Expected enabled empty editable NSTextField before capture")
        try await s.clearWindowFocus()
        try Self.require(
          field.currentEditor() == nil && s.window.firstResponder === s.window,
          "Expected NSTextField unfocused before initial capture")
        try Self.require(
          s.events.count == 1 && s.events[0].event == .initial && s.events[0].status == "Empty",
          "Expected single initial Empty event before capture, got \(s.events.count)")
      },
      beforeReset: { s in
        let stage = s.stageRect(above: try s.requireResetRect())
        let field = try s.requireStageTextField(in: stage)
        try await s.clearWindowFocus()
        XCTAssertNil(field.currentEditor(), "Field editor should resign before clicking Reset")
        XCTAssertEqual(field.stringValue, "42")
        XCTAssertEqual(s.events.count, 3, "Defocusing before Reset must not emit extra callbacks")
      }) { s in
      let stage = s.stageRect(above: try s.requireResetRect())
      let field = try s.requireStageTextField(in: stage)
      try Self.require(field.currentEditor() == nil, "Expected NSTextField unfocused before click")
      return (s.center(of: s.windowRect(of: field)), "textfield-focus", nil, {
        try Self.require($0.isDescendant(of: field), "Focus click must hit target NSTextField")
      })
    } afterClick: { s in
      let stage = s.stageRect(above: try s.requireResetRect())
      let field = try s.requireStageTextField(in: stage)
      let editor = try XCTUnwrap(
        field.currentEditor() as? NSTextView,
        "Clicking enabled NSTextField must activate its NSTextView field editor")
      try Self.require(editor.window === s.window, "Active field editor must belong to own test window")
      try Self.require(editor.isDescendant(of: field), "Active field editor must live inside target NSTextField")
      try Self.require(s.window.firstResponder === editor, "Own NSWindow firstResponder must be the active field editor")
      XCTAssertEqual(s.events.count, 1, "Focusing empty TextField without typing must not emit change events")

      let point = s.center(of: s.windowRect(of: field))
      let validateEditor: @MainActor (NSResponder?) throws -> Void = { responder in
        try Self.require(
          responder === editor && field.currentEditor() === editor && editor.window === s.window,
          "Key event requires active NSTextView field editor inside own NSWindow")
      }

      try await s.sendKey(
        characters: "4", keyCode: 0x15, label: "digit-4", target: "textfield-editor",
        at: point, expectEventCount: 2, validateResponder: validateEditor)
      XCTAssertEqual(editor.string, "4")
      XCTAssertEqual(s.events.count, 2)
      XCTAssertEqual(s.events.last?.event, .change)
      XCTAssertEqual(s.events.last?.status, "Text: [redacted] (1 chars)")
      XCTAssertEqual(s.events.last?.activationCount, 0)
      XCTAssertEqual(s.events.last?.callbackCount, 1)

      try await s.sendKey(
        characters: "2", keyCode: 0x13, label: "digit-2", target: "textfield-editor",
        at: point, expectEventCount: 3, validateResponder: validateEditor)
      XCTAssertEqual(editor.string, "42")
      XCTAssertEqual(s.events.count, 3)
      XCTAssertEqual(s.events.last?.event, .change)
      XCTAssertEqual(s.events.last?.status, "Text: [redacted] (2 chars)")
      XCTAssertEqual(s.events.last?.activationCount, 0)
      XCTAssertEqual(s.events.last?.callbackCount, 2)
    } afterReset: { s in
      try await s.clearWindowFocus()
      let stage = s.stageRect(above: try s.requireResetRect())
      let resetField = try s.requireStageTextField(in: stage)
      XCTAssertEqual(resetField.stringValue, "")
      XCTAssertNil(resetField.currentEditor(), "Reset NSTextField must remain unfocused for clean reset capture")
      XCTAssertTrue(s.window.firstResponder === s.window)
      XCTAssertEqual(s.events.count, 4)
      XCTAssertEqual(s.events.last?.event, .reset)
      XCTAssertEqual(s.events.last?.status, "Empty")
      XCTAssertEqual(s.events.last?.callbackCount, 2)
      XCTAssertEqual(s.events.last?.resetCount, 1)
    }
  }

  func testDisabledTextFieldIgnoresTypingAndResets() async throws {
    let id = "desktop.textInputs.textField.rounded.disabled"
    let expectedStatus = "Disabled · Text: [redacted] (8 chars)"
    await runCase(id, "textfield-rounded-disabled", .init(
      specimenID: id, appearance: .light, controlKind: "textField", enabled: false,
      initialStatus: expectedStatus, expectedChanges: [], resetStatus: expectedStatus),
      stageVisual: .unchanged,
      prepareBefore: { s in
        let stage = s.stageRect(above: try s.requireResetRect())
        let field = try s.requireStageTextField(in: stage)
        try Self.require(
          !s.specimen.isEnabled && !field.isEnabled && field.stringValue == "Archived",
          "Expected disabled NSTextField with initial value Archived")
        try await s.clearWindowFocus()
        try Self.require(
          field.currentEditor() == nil && s.window.firstResponder === s.window,
          "Expected disabled NSTextField unfocused before initial capture")
      }) { s in
      let resetRect = try s.requireResetRect()
      let stage = s.stageRect(above: resetRect)
      let field = try s.requireStageTextField(in: stage)
      return (s.center(of: s.windowRect(of: field)), "disabled-textfield", nil, { hitView in
        let hitRect = s.windowRect(of: hitView)
        try Self.require(
          !hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect),
          "Disabled text field click must not hit Reset control")
      })
    } afterClick: { s in
      let stage = s.stageRect(above: try s.requireResetRect())
      let field = try s.requireStageTextField(in: stage)
      XCTAssertNil(field.currentEditor(), "Disabled NSTextField must not activate a field editor on click")
      XCTAssertTrue(s.window.firstResponder === s.window, "Disabled NSTextField click must leave own NSWindow unfocused")
      XCTAssertEqual(field.stringValue, "Archived")
      XCTAssertEqual(s.events.count, 1, "Disabled NSTextField click must not fire change callbacks")

      let point = s.center(of: s.windowRect(of: field))
      let validateUnfocused: @MainActor (NSResponder?) throws -> Void = { responder in
        try Self.require(
          responder === s.window && field.currentEditor() == nil,
          "Disabled NSTextField must remain unfocused before key events")
      }
      try await s.sendKey(
        characters: "4", keyCode: 0x15, label: "digit-4", target: "disabled-textfield",
        at: point, expectEventCount: nil, validateResponder: validateUnfocused)
      try await s.sendKey(
        characters: "2", keyCode: 0x13, label: "digit-2", target: "disabled-textfield",
        at: point, expectEventCount: nil, validateResponder: validateUnfocused)

      XCTAssertNil(field.currentEditor(), "Disabled NSTextField must not activate a field editor on key events")
      XCTAssertTrue(s.window.firstResponder === s.window)
      XCTAssertEqual(field.stringValue, "Archived")
      XCTAssertEqual(s.events.count, 1, "Disabled NSTextField must ignore key events")
    } afterReset: { s in
      try await s.clearWindowFocus()
      let stage = s.stageRect(above: try s.requireResetRect())
      let resetField = try s.requireStageTextField(in: stage)
      XCTAssertFalse(resetField.isEnabled)
      XCTAssertNil(resetField.currentEditor())
      XCTAssertEqual(resetField.stringValue, "Archived")
      XCTAssertTrue(s.window.firstResponder === s.window)
      XCTAssertEqual(s.events.count, 2)
      XCTAssertEqual(s.events.last?.event, .reset)
      XCTAssertEqual(s.events.last?.status, expectedStatus)
      XCTAssertEqual(s.events.last?.callbackCount, 0)
      XCTAssertEqual(s.events.last?.resetCount, 1)
    }
  }

  func testProminentButtonActivatesAndResets() async throws { await runPlanClickCase("prominent-button") }
  func testLineNumbersCheckboxTogglesAndResets() async throws { await runPlanClickCase("checkbox-line-numbers") }
  func testDarkSidebarSwitchTrackTogglesAndResets() async throws { await runPlanClickCase("switch-dark-sidebar") }
  func testFormatControlGroupFirstSegmentActivatesAndResets() async throws { await runPlanClickCase("control-group-format") }
  func testShellDarkModeSwitchTogglesAndResets() async throws { await runPlanClickCase("shell-dark-mode-switch") }
  func testContinuousSliderDragCommitsAndResets() async throws { await runSliderDragCase("slider-continuous-drag") }
  func testSteppedSliderDragCommitsAndResets() async throws { await runSliderDragCase("slider-stepped-drag") }
  func testDisabledSliderIgnoresDragAndResets() async throws { await runSliderDragCase("slider-disabled-drag") }

  func testSegmentedPickerSelectsColumnsAndResets() async throws {
    let id = "desktop.choices.picker.segmented.interactive"
    let plan = "desktop/pickers/segmented/select"
    let initial = "Selected: Icons [0]"
    let changed = "Selected: Columns [2] (#1)"
    let expectation = GalleryInteractionExpectation(
      specimenID: id, appearance: .light, controlKind: "picker", enabled: true,
      initialStatus: initial, expectedChanges: [.init(status: changed, activationCount: 0)], resetStatus: initial)

    await runActionCase(
      id, "picker-segmented-columns", expectation,
      stageVisual: .custom,
      stabilizeStageFrames: true,
      perform: { s in
        try Self.require(
          s.specimen.isEnabled && s.specimen.control.controlKind == "picker" && s.specimen.planIDs.contains(plan),
          "Picker metadata/plan mismatch for \(id)")
        let resetRect = try s.requireResetRect()
        let stage = s.stageRect(above: resetRect)
        let before = try XCTUnwrap(s.beforeImage, "Missing before image for segmented picker")
        let beforeBar = try s.detectStageSegmentedBar(in: before, stage: stage)
        try Self.require(
          beforeBar.rightStripLuma - beforeBar.leftStripLuma >= StagePixelDetection.segmentedSelectionMinLumaDelta,
          "Expected left segment 'Icons' initially darker than 'Columns' (L=\(beforeBar.leftStripLuma), R=\(beforeBar.rightStripLuma))")

        if let seg = s.findStageSegmentedControl(in: stage, avoiding: resetRect) {
          try Self.require(seg.isEnabled && seg.segmentCount == 3 && seg.selectedSegment == 0, "Expected enabled 3-segment picker at 0")
          let clickPoint = try s.segmentCenter(of: seg, index: 2)
          try Self.require(stage.contains(clickPoint), "Segmented picker click \(clickPoint) outside stage \(stage)")
          s.targetDiscovery = "host-nssegmentedcontrol-segment-2"
          try await s.click(point: clickPoint, label: "picker-segment-columns", expectEventCount: 2) { hitView in
            try Self.require(hitView.isDescendant(of: seg), "Segment click must hit NSSegmentedControl")
          }
        } else {
          let xPx = Double(beforeBar.barMinX) + Double(beforeBar.barWidth) * (5.0 / 6.0)
          let clickPoint = NSPoint(
            x: stage.minX + CGFloat(xPx / s.scale),
            y: stage.maxY - CGFloat(Double(beforeBar.barMidY) / s.scale))
          try Self.require(stage.contains(clickPoint), "Segmented picker click \(clickPoint) outside stage \(stage)")
          s.targetDiscovery = "stage-pixel-segmented-bar-segment-2"
          try await s.click(point: clickPoint, label: "picker-segment-columns", expectEventCount: 2) { hitView in
            let hitRect = s.windowRect(of: hitView)
            try Self.require(
              !hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect),
              "Segmented picker click must not hit Reset control")
          }
        }

        XCTAssertEqual(s.events.count, 2)
        XCTAssertEqual(s.events.last?.event, .change)
        XCTAssertEqual(s.events.last?.status, changed)
        XCTAssertEqual(s.events.last?.callbackCount, 1)
        if let seg = s.findStageSegmentedControl(in: stage, avoiding: resetRect) {
          XCTAssertEqual(seg.selectedSegment, 2)
        }
      },
      afterReset: { s in
        let resetRect = try s.requireResetRect()
        let stage = s.stageRect(above: resetRect)
        XCTAssertEqual(s.events.count, 3)
        XCTAssertEqual(s.events.last?.event, .reset)
        XCTAssertEqual(s.events.last?.status, initial)
        XCTAssertEqual(s.events.last?.callbackCount, 1)
        XCTAssertEqual(s.events.last?.resetCount, 1)
        if let seg = s.findStageSegmentedControl(in: stage, avoiding: resetRect) {
          XCTAssertEqual(seg.selectedSegment, 0)
        }
      },
      verifyStageImages: { s, stage, before, after, reset in
        let stageRegion = try s.stagePixelRegion(in: before, stage: stage)
        let beforeBar = try s.detectStageSegmentedBar(in: before, stage: stage)
        let afterBar = try s.detectStageSegmentedBar(in: after, stage: stage)
        let resetBar = try s.detectStageSegmentedBar(in: reset, stage: stage)

        XCTAssertGreaterThanOrEqual(
          beforeBar.rightStripLuma - beforeBar.leftStripLuma, StagePixelDetection.segmentedSelectionMinLumaDelta,
          "[picker-segmented-columns] expected Icons darker than Columns before click")
        XCTAssertGreaterThanOrEqual(
          afterBar.leftStripLuma - afterBar.rightStripLuma, StagePixelDetection.segmentedSelectionMinLumaDelta,
          "[picker-segmented-columns] expected Columns darker than Icons after click")
        XCTAssertGreaterThanOrEqual(
          resetBar.rightStripLuma - resetBar.leftStripLuma, StagePixelDetection.segmentedSelectionMinLumaDelta,
          "[picker-segmented-columns] expected Icons darker than Columns after reset")

        let beforeVsAfter = try PixelMeasurements.difference(
          reference: before, actual: after, referenceRegion: stageRegion, actualRegion: stageRegion)
        let afterVsReset = try PixelMeasurements.difference(
          reference: after, actual: reset, referenceRegion: stageRegion, actualRegion: stageRegion)
        XCTAssertGreaterThan(beforeVsAfter.changedPixels, 0, "[picker-segmented-columns] stage did not change after click")
        XCTAssertGreaterThanOrEqual(beforeVsAfter.maximumChannelDelta, 20)
        XCTAssertGreaterThan(afterVsReset.changedPixels, 0, "[picker-segmented-columns] stage did not change on reset")
        XCTAssertGreaterThanOrEqual(afterVsReset.maximumChannelDelta, 20)

        let readoutOffsetPx = CGFloat(max(beforeBar.barMaxY, max(afterBar.barMaxY, resetBar.barMaxY)) + 2)
        let readoutHeight = stageRegion.height - readoutOffsetPx
        try Self.require(
          readoutHeight >= StagePixelDetection.segmentedReadoutMinHeightPx,
          "Insufficient segmented readout region height \(readoutHeight)")
        let readoutRegion = CGRect(
          x: stageRegion.minX, y: stageRegion.minY + readoutOffsetPx,
          width: stageRegion.width, height: readoutHeight)
        let readoutBeforeVsAfter = try PixelMeasurements.difference(
          reference: before, actual: after, referenceRegion: readoutRegion, actualRegion: readoutRegion)
        let readoutBeforeVsReset = try PixelMeasurements.difference(
          reference: before, actual: reset, referenceRegion: readoutRegion, actualRegion: readoutRegion)
        XCTAssertGreaterThan(readoutBeforeVsAfter.changedPixels, 0, "[picker-segmented-columns] inline readout did not update")
        XCTAssertGreaterThanOrEqual(readoutBeforeVsAfter.maximumChannelDelta, 20)
        XCTAssertTrue(
          readoutBeforeVsReset.isIdentical,
          "[picker-segmented-columns] inline readout did not return to before frame after reset (\(readoutBeforeVsReset.changedPixels) changed px)")
      })
  }

  func testListFormSelectRowAndResets() async throws {
    let id = "desktop.composition.listForm.selectRow", plan = "desktop/list-form/list/select-row"
    let initial = "Selected: README.md", changed = "Selected: Package.swift"
    let exp = GalleryInteractionExpectation(
      specimenID: id, appearance: .light, controlKind: "composedList", enabled: true,
      initialStatus: initial, expectedChanges: [.init(status: changed, activationCount: 0)], resetStatus: initial)
    var initialSelectedRow: Int?
    await runActionCase(
      id, "list-form-select-row", exp, stageVisual: .changedAndReset(minChannelDelta: 20), stabilizeStageFrames: true,
      prepareBefore: { s in
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        try Self.require(
          s.specimen.isEnabled && s.specimen.control.controlKind == "composedList" && s.specimen.planIDs.contains(plan),
          "List metadata/plan mismatch for \(id)")
        try await s.clearWindowFocus()
        let table = try requireStageTableView(in: s, stage: stage, avoiding: resetRect)
        try Self.require(table.selectedRow >= 1, "Expected initial selected row >= 1 for README.md, got \(table.selectedRow)")
        initialSelectedRow = table.selectedRow
        try Self.require(
          s.events.count == 1 && s.events[0].event == .initial && s.events[0].status == initial,
          "Expected single initial event '\(initial)' before capture")
      },
      beforeReset: { s in
        try await s.clearWindowFocus()
        XCTAssertEqual(s.events.count, 2, "Defocusing list before Reset must not emit extra callbacks")
      },
      perform: { s in
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        let table = try requireStageTableView(in: s, stage: stage, avoiding: resetRect)
        let startRow = try XCTUnwrap(initialSelectedRow, "Missing initial selected row")
        let targetRow = startRow - 1
        try Self.require(targetRow >= 0 && targetRow < table.numberOfRows, "Target row \(targetRow) out of bounds \(table.numberOfRows)")
        let visibleRow = table.rect(ofRow: targetRow).intersection(table.visibleRect)
        let rowWinRect = table.convert(visibleRow, to: nil).intersection(stage)
        try Self.require(!rowWinRect.isEmpty && rowWinRect.height >= 6, "Target row \(targetRow) not visible in stage \(stage)")
        s.targetDiscovery = "host-nstableview-row-\(targetRow)"
        try await s.click(point: s.center(of: rowWinRect), label: "list-select-package-swift", expectEventCount: 2) {
          try Self.require($0.isDescendant(of: table), "Row click must hit NSTableView")
        }
        XCTAssertEqual(table.selectedRow, targetRow)
        XCTAssertEqual(s.events.count, 2); XCTAssertEqual(s.events.last?.event, .change)
        XCTAssertEqual(s.events.last?.status, changed); XCTAssertEqual(s.events.last?.activationCount, 0)
        XCTAssertEqual(s.events.last?.callbackCount, 1)
      },
      afterReset: { s in
        try await s.clearWindowFocus()
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        let resetTable = try requireStageTableView(in: s, stage: stage, avoiding: resetRect)
        XCTAssertEqual(resetTable.selectedRow, initialSelectedRow)
        XCTAssertEqual(s.events.count, 3); XCTAssertEqual(s.events.last?.event, .reset)
        XCTAssertEqual(s.events.last?.status, initial); XCTAssertEqual(s.events.last?.callbackCount, 1)
        XCTAssertEqual(s.events.last?.resetCount, 1)
      })
  }

  func testListFormEditSettingsAndResets() async throws {
    let id = "desktop.composition.listForm.editSettings", plan = "desktop/list-form/form/edit-settings"
    let initialName = "DesktopUIGallery", updatedName = "DesktopUIGallery2"
    let initial = "Form: \(initialName) · Diag Off · Stable", changed = "Form: \(updatedName) · Diag Off · Stable"
    let exp = GalleryInteractionExpectation(
      specimenID: id, appearance: .light, controlKind: "composedForm", enabled: true,
      initialStatus: initial, expectedChanges: [.init(status: changed, activationCount: 0)], resetStatus: initial)
    await runActionCase(
      id, "list-form-edit-settings", exp, stageVisual: .changedAndReset(minChannelDelta: 20),
      prepareBefore: { s in
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        try Self.require(
          s.specimen.isEnabled && s.specimen.control.controlKind == "composedForm" && s.specimen.planIDs.contains(plan),
          "Form metadata/plan mismatch for \(id)")
        let field = try requireEditableStageTextField(in: s, stage: stage, avoiding: resetRect)
        try Self.require(
          field.isEnabled && field.isEditable && field.stringValue == initialName,
          "Expected enabled editable NSTextField initialized to '\(initialName)', got '\(field.stringValue)'")
        try await s.clearWindowFocus()
        try Self.require(field.currentEditor() == nil && s.window.firstResponder === s.window, "Expected form NSTextField unfocused before capture")
        try Self.require(
          s.events.count == 1 && s.events[0].event == .initial && s.events[0].status == initial,
          "Expected single initial event '\(initial)' before capture")
      },
      beforeReset: { s in
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        let field = try requireEditableStageTextField(in: s, stage: stage, avoiding: resetRect)
        try await s.clearWindowFocus()
        XCTAssertNil(field.currentEditor(), "Form field editor should resign before clicking Reset")
        XCTAssertEqual(field.stringValue, updatedName)
        XCTAssertEqual(s.events.count, 2, "Defocusing form TextField before Reset must not emit extra callbacks")
      },
      perform: { s in
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        let field = try requireEditableStageTextField(in: s, stage: stage, avoiding: resetRect)
        let vis = try visibleWindowRect(of: field, in: stage)
        let clickPoint = s.center(of: vis)
        s.targetDiscovery = "host-form-editable-nstextfield"
        try await s.click(point: clickPoint, label: "settings-app-name-focus", expectEventCount: nil) {
          try Self.require($0.isDescendant(of: field), "Focus click must hit form Application Name NSTextField")
        }
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "Clicking form NSTextField must activate its field editor")
        try Self.require(editor.window === s.window && editor.isDescendant(of: field) && s.window.firstResponder === editor, "Active field editor must belong to own test window")
        XCTAssertEqual(editor.string, initialName)
        XCTAssertEqual(s.events.count, 1, "Focusing form TextField without editing must not emit change events")

        let validateEditor: @MainActor (NSResponder?) throws -> Void = { responder in
          try Self.require(
            responder === editor && field.currentEditor() === editor && editor.window === s.window,
            "Key event requires active NSTextView field editor inside own NSWindow")
        }
        try await s.sendKey(
          characters: "\u{F701}", keyCode: 0x7D, label: "move-end", target: "settings-app-name",
          at: clickPoint, expectEventCount: nil, validateResponder: validateEditor)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: initialName.utf16.count, length: 0))
        XCTAssertEqual(s.events.count, 1, "Moving caret to end must not emit change events")

        try await s.sendKey(
          characters: "2", keyCode: 0x13, label: "digit-2", target: "settings-app-name",
          at: clickPoint, expectEventCount: 2, validateResponder: validateEditor)
        XCTAssertEqual(editor.string, updatedName)
        XCTAssertEqual(s.events.count, 2); XCTAssertEqual(s.events.last?.event, .change)
        XCTAssertEqual(s.events.last?.status, changed); XCTAssertEqual(s.events.last?.activationCount, 0)
        XCTAssertEqual(s.events.last?.callbackCount, 1)
      },
      afterReset: { s in
        try await s.clearWindowFocus()
        let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
        let resetField = try requireEditableStageTextField(in: s, stage: stage, avoiding: resetRect)
        XCTAssertEqual(resetField.stringValue, initialName)
        XCTAssertNil(resetField.currentEditor(), "Reset form NSTextField must remain unfocused")
        XCTAssertTrue(s.window.firstResponder === s.window)
        XCTAssertEqual(s.events.count, 3); XCTAssertEqual(s.events.last?.event, .reset)
        XCTAssertEqual(s.events.last?.status, initial); XCTAssertEqual(s.events.last?.callbackCount, 1)
        XCTAssertEqual(s.events.last?.resetCount, 1)
      })
  }

  func testMuteAudioButtonToggleTogglesAndResets() async throws {
    let id = "desktop.toggles.button.muteAudio", plan = "desktop/toggles/button-toggle/toggle-on"
    let caseName = "toggle-button-mute-audio"
    let initial = "Mute Audio: Off", changed = "Mute Audio: On"
    let exp = GalleryInteractionExpectation(
      specimenID: id, appearance: .light, controlKind: "toggle", enabled: true,
      initialStatus: initial, expectedChanges: [.init(status: changed, activationCount: 0)], resetStatus: initial)
    var session: Session?
    var attachedBefore = false
    defer { session?.close() }
    do {
      try GalleryCatalog.validate()
      let specimen = try XCTUnwrap(GalleryCatalog.specimen(id: id), "Missing \(id)")
      try Self.require(
        specimen.platform == .desktop && specimen.isEnabled
          && specimen.control.controlKind == "toggle" && specimen.planIDs.contains(plan),
        "Button toggle metadata/plan mismatch for \(id)")
      XCTAssertNil(specimen.control.initialIsOn, "Custom button-toggle specimen emits nil toggleValue in GallerySingleDemoView")
      let s = try Session(specimen: specimen, caseName: caseName, testCase: self)
      session = s
      try await s.pump(until: { s.events.count >= 1 && s.findResetRect() != nil }, timeout: .seconds(2), settle: .milliseconds(350))
      try await s.clearWindowFocus()
      try await s.prepareCapture()
      let beforeImage = try await s.attachSnapshot("before")
      s.recordBeforeImage(beforeImage)
      attachedBefore = true

      let resetRect = try s.requireResetRect(), stage = s.stageRect(above: resetRect)
      XCTAssertEqual(s.events.count, 1); XCTAssertEqual(s.events.first?.event, .initial)
      XCTAssertEqual(s.events.first?.status, initial); XCTAssertNil(s.events.first?.toggleValue)

      if let button = findStageButton(in: s, stage: stage, avoiding: resetRect) {
        try Self.require(button.isEnabled && button.state == .off, "Expected enabled off NSButton for Mute Audio toggle")
        s.targetDiscovery = "host-nsbutton-toggle"
        try await s.click(point: s.center(of: s.windowRect(of: button)), label: "mute-audio-toggle", expectEventCount: 2) {
          try Self.require($0.isDescendant(of: button), "Toggle click must hit Mute Audio NSButton")
        }
        XCTAssertEqual(button.state, .on)
      } else {
        let rect = (try? s.requireCenteredStageControlRect()) ?? stage
        s.targetDiscovery = "stage-centered-button-toggle"
        try await s.click(point: s.center(of: rect), label: "mute-audio-toggle", expectEventCount: 2) { hitView in
          let hitRect = s.windowRect(of: hitView)
          try Self.require(!hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect), "Toggle click must not hit Reset")
        }
      }
      XCTAssertEqual(s.events.count, 2); XCTAssertEqual(s.events.last?.event, .change)
      XCTAssertEqual(s.events.last?.status, changed); XCTAssertEqual(s.events.last?.activationCount, 0)
      XCTAssertEqual(s.events.last?.callbackCount, 1); XCTAssertNil(s.events.last?.toggleValue)
      let afterImage = try await s.attachStableSnapshot("after", stage: stage)

      try await s.click(point: s.center(of: try s.requireResetRect()), label: "reset", expectEventCount: 3)
      try await s.clearWindowFocus()
      if let resetButton = findStageButton(in: s, stage: stage, avoiding: try s.requireResetRect()) {
        XCTAssertEqual(resetButton.state, .off)
      }
      XCTAssertEqual(s.events.count, 3); XCTAssertEqual(s.events.last?.event, .reset)
      XCTAssertEqual(s.events.last?.status, initial); XCTAssertEqual(s.events.last?.callbackCount, 1)
      XCTAssertEqual(s.events.last?.resetCount, 1); XCTAssertNil(s.events.last?.toggleValue)
      let resetImage = try await s.attachStableSnapshot("reset", stage: stage)

      let stageEvidence = try s.compareStage(stage: stage, before: beforeImage, after: afterImage, reset: resetImage)
      let report = try GalleryInteractionVerifier.verify(events: s.events, expectation: exp)
      try attachReviewArtifacts(for: s, report: report, stagePixels: stageEvidence)
      XCTAssertEqual(report.summary.observedInitialCount, 1)
      XCTAssertEqual(report.summary.observedChangeCount, 1)
      XCTAssertEqual(report.summary.observedResetCount, 1)
      XCTAssertEqual(report.summary.finalCallbackCount, 1)
      XCTAssertEqual(report.summary.distinctPIDCount, 1)
      // GallerySingleDemoView emits nil toggleValue for custom-spec controls (initialIsOn == nil),
      // so verifier must report only missingToggleValue per event and zero other mismatches.
      XCTAssertEqual(report.mismatches.map(\.code), Array(repeating: .missingToggleValue, count: s.events.count))
      XCTAssertEqual(report.mismatches.map(\.eventIndex), Array(s.events.indices))
      assertStageVisual(.changedAndReset(minChannelDelta: 20), evidence: stageEvidence, caseName: caseName)
    } catch {
      if let s = session {
        if !attachedBefore { _ = try? await s.attachSnapshot("before") }
        s.attachViewDiagnostics("failure")
      }
      XCTFail("[\(caseName)] \(error)")
    }
  }

  private func requireStageTableView(
    in s: Session, stage: NSRect, avoiding resetRect: NSRect
  ) throws -> NSTableView {
    let bounds = stage.insetBy(dx: -4, dy: -4)
    var found: [NSTableView] = [], stack: [NSView] = [s.hostView]
    while let current = stack.popLast() {
      stack.append(contentsOf: current.subviews)
      guard !current.isHidden, let table = current as? NSTableView else { continue }
      let vis = table.convert(table.visibleRect, to: nil)
      if !vis.isEmpty, bounds.contains(vis), !resetRect.intersects(vis) { found.append(table) }
    }
    try Self.require(found.count == 1, "Expected 1 stage NSTableView in \(stage), found \(found.count)")
    return try XCTUnwrap(found.first)
  }

  private func requireEditableStageTextField(
    in s: Session, stage: NSRect, avoiding resetRect: NSRect
  ) throws -> NSTextField {
    let bounds = stage.insetBy(dx: -4, dy: -4)
    var found: [NSTextField] = [], stack: [NSView] = [s.hostView]
    while let current = stack.popLast() {
      stack.append(contentsOf: current.subviews)
      guard !current.isHidden, let field = current as? NSTextField, field.isEditable else { continue }
      let vis = field.convert(field.visibleRect, to: nil)
      if !vis.isEmpty, bounds.contains(vis), !resetRect.intersects(vis) { found.append(field) }
    }
    try Self.require(found.count == 1, "Expected 1 editable stage NSTextField in \(stage), found \(found.count)")
    return try XCTUnwrap(found.first)
  }

  private func visibleWindowRect(of view: NSView, in stage: NSRect) throws -> NSRect {
    let vis = view.convert(view.visibleRect, to: nil).intersection(stage)
    try Self.require(!vis.isEmpty && vis.width >= 4 && vis.height >= 4, "Visible rect \(vis) for \(type(of: view)) outside stage \(stage)")
    return vis
  }

  private func findStageButton(
    in s: Session, stage: NSRect, avoiding resetRect: NSRect
  ) -> NSButton? {
    let bounds = stage.insetBy(dx: -4, dy: -4)
    var found: [NSButton] = [], stack: [NSView] = [s.hostView]
    while let current = stack.popLast() {
      stack.append(contentsOf: current.subviews)
      guard !current.isHidden, let button = current as? NSButton else { continue }
      let rect = s.windowRect(of: button)
      if !rect.isEmpty, bounds.contains(rect), !resetRect.intersects(rect) { found.append(button) }
    }
    return found.count == 1 ? found.first : nil
  }

  private func attachReviewArtifacts(
    for s: Session, report: GalleryInteractionReport, stagePixels: StagePixelEvidence
  ) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let review = ReviewRecord(
      caseName: s.caseName, specimenID: s.specimen.id, appearance: GalleryAppearance.light.rawValue,
      delivery: "in-process NSWindow.sendEvent only", targetDiscovery: s.targetDiscovery,
      captureSource: "ScreenCaptureKit.currentProcess.desktopIndependentWindow",
      windowPlacement: "centered-orderBack-nonKey", activeAppearance: "simulated controlActiveState.key",
      displayScale: s.scale, windowSizePt: [Double(Self.windowSize.width), Double(Self.windowSize.height)],
      windowIgnoresMouseEvents: s.window.ignoresMouseEvents, windowIsKey: s.window.isKeyWindow,
      clicks: s.clicks, drags: s.drags.isEmpty ? nil : s.drags, keys: s.keys.isEmpty ? nil : s.keys,
      events: s.events, stagePixels: stagePixels, verification: report)
    for (name, data) in [
      ("\(s.caseName)-events.json", try encoder.encode(s.events)),
      ("\(s.caseName)-review.json", try encoder.encode(review)),
    ] {
      let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
      attachment.name = name; attachment.lifetime = .keepAlways
      add(attachment)
    }
  }

  func testCustomStepperIncrementsDecrementsAndResets() async throws {
    let id = "desktop.values.stepper.zoom.interactive", plan = "desktop/sliders-steppers/custom-stepper/increment"
    let initial = "Value: 100% (50...200)", changes = ["Value: 125% (50...200 #1)", "Value: 150% (50...200 #2)", "Value: 125% (50...200 #3)"]
    let exp = GalleryInteractionExpectation(
      specimenID: id, appearance: .light, controlKind: "stepper", enabled: true, initialStatus: initial,
      expectedChanges: changes.map { .init(status: $0, activationCount: 0) }, resetStatus: initial)
    await runActionCase(id, "stepper-zoom-inc-dec", exp, stageVisual: .changedAndReset(minChannelDelta: 20)) { s in
      try Self.require(s.specimen.isEnabled && s.specimen.planIDs.contains(plan), "Stepper metadata/plan mismatch")
      s.targetDiscovery = "host-nsstepper-halves"
      for (idx, step) in [(true, "stepper-inc-1"), (true, "stepper-inc-2"), (false, "stepper-dec-1")].enumerated() {
        let stepper = try s.requireStageView(NSStepper.self)
        try Self.require(stepper.isEnabled, "Expected enabled NSStepper before \(step.1)")
        let r = s.windowRect(of: stepper), pt = NSPoint(x: r.midX, y: r.minY + r.height * (step.0 ? 0.75 : 0.25))
        try await s.click(point: pt, label: step.1, expectEventCount: idx + 2) { try Self.require($0.isDescendant(of: stepper), "Stepper click must hit NSStepper") }
        XCTAssertEqual(s.events.count, idx + 2); XCTAssertEqual(s.events.last?.event, .change)
        XCTAssertEqual(s.events.last?.status, changes[idx]); XCTAssertEqual(s.events.last?.callbackCount, idx + 1)
      }
    } afterReset: { s in
      XCTAssertEqual(s.events.count, 5); XCTAssertEqual(s.events.last?.event, .reset); XCTAssertEqual(s.events.last?.status, initial)
      XCTAssertEqual(s.events.last?.callbackCount, 3); XCTAssertEqual(s.events.last?.resetCount, 1)
    }
  }

  func testNeutralPointerPositionAvoidsStageAndResetDeterministically() throws {
    let hostRect = NSRect(origin: .zero, size: Self.windowSize)
    let stage = NSRect(x: 144, y: 370, width: 152, height: 84)
    let resetRect = NSRect(x: 360, y: 320, width: 64, height: 24)
    let inset = StagePixelDetection.neutralPointerInsetPt

    let beforePoint = try Self.resolveNeutralPointerPoint(in: hostRect, avoiding: stage, resetRect: resetRect)
    let afterPoint = try Self.resolveNeutralPointerPoint(in: hostRect, avoiding: stage, resetRect: resetRect)
    let resetPoint = try Self.resolveNeutralPointerPoint(in: hostRect, avoiding: stage, resetRect: resetRect)

    XCTAssertEqual(beforePoint, afterPoint)
    XCTAssertEqual(beforePoint, resetPoint)
    XCTAssertTrue(hostRect.contains(beforePoint))
    XCTAssertFalse(stage.insetBy(dx: -inset, dy: -inset).contains(beforePoint))
    XCTAssertFalse(resetRect.insetBy(dx: -inset, dy: -inset).contains(beforePoint))

    let bottomLeftBlocked = NSRect(x: 0, y: 0, width: 40, height: 40)
    let fallbackPoint = try Self.resolveNeutralPointerPoint(
      in: hostRect, avoiding: bottomLeftBlocked, resetRect: resetRect)
    XCTAssertEqual(fallbackPoint, NSPoint(x: hostRect.maxX - inset, y: hostRect.minY + inset))

    XCTAssertThrowsError(
      try Self.resolveNeutralPointerPoint(in: hostRect, avoiding: hostRect, resetRect: resetRect))
    XCTAssertThrowsError(
      try Self.resolveNeutralPointerPoint(in: NSRect(x: 0, y: 0, width: 10, height: 10), avoiding: stage, resetRect: resetRect))
  }

  func testConsecutiveFrameStabilizerRequiresConsecutiveMatchesAndBoundsAttempts() throws {
    var immediate = try ConsecutiveFrameStabilizer()
    XCTAssertTrue(immediate.canAttempt)
    try immediate.record(isIdenticalToPrevious: true)
    XCTAssertFalse(immediate.isSettled, "Single identical interval must not settle prematurely")
    XCTAssertTrue(immediate.canAttempt)
    try immediate.record(isIdenticalToPrevious: true)
    XCTAssertTrue(immediate.isSettled)
    XCTAssertFalse(immediate.canAttempt)
    XCTAssertEqual(immediate.attempts, 2)
    XCTAssertEqual(immediate.consecutiveMatches, 2)

    var lateChange = try ConsecutiveFrameStabilizer()
    try lateChange.record(isIdenticalToPrevious: true)
    XCTAssertEqual(lateChange.consecutiveMatches, 1)
    try lateChange.record(isIdenticalToPrevious: false)
    XCTAssertEqual(lateChange.consecutiveMatches, 0, "Any differing frame must reset consecutive match count")
    XCTAssertFalse(lateChange.isSettled)
    try lateChange.record(isIdenticalToPrevious: true)
    XCTAssertFalse(lateChange.isSettled)
    try lateChange.record(isIdenticalToPrevious: true)
    XCTAssertTrue(lateChange.isSettled)
    XCTAssertEqual(lateChange.attempts, 4)

    var unsettled = try ConsecutiveFrameStabilizer()
    for index in 0..<StagePixelDetection.stableFrameMaxAttempts {
      try unsettled.record(isIdenticalToPrevious: index.isMultiple(of: 2))
    }
    XCTAssertFalse(unsettled.isSettled)
    XCTAssertFalse(unsettled.canAttempt)
    XCTAssertEqual(unsettled.attempts, StagePixelDetection.stableFrameMaxAttempts)
    XCTAssertThrowsError(try unsettled.record(isIdenticalToPrevious: true))

    XCTAssertThrowsError(try ConsecutiveFrameStabilizer(requiredConsecutiveMatches: 0, maxAttempts: 4))
    XCTAssertThrowsError(try ConsecutiveFrameStabilizer(requiredConsecutiveMatches: 3, maxAttempts: 2))
  }

  func testUniformSamplingConditionsRejectsPointerOrStabilityDrift() throws {
    let base = SnapshotSamplingCondition(
      pointerPoint: NSPoint(x: 8, y: 8),
      requiredConsecutiveMatches: StagePixelDetection.stableFrameRequiredConsecutiveMatches,
      maxAttempts: StagePixelDetection.stableFrameMaxAttempts,
      interval: StagePixelDetection.stableFrameInterval)
    let phases = ["before", "after", "reset"]

    XCTAssertNoThrow(
      try Self.verifyUniformSamplingConditions(["before": base, "after": base, "reset": base], phases: phases))

    XCTAssertThrowsError(
      try Self.verifyUniformSamplingConditions(["after": base, "reset": base], phases: phases))

    let driftedPointer = SnapshotSamplingCondition(
      pointerPoint: NSPoint(x: 35, y: 41),
      requiredConsecutiveMatches: base.requiredConsecutiveMatches,
      maxAttempts: base.maxAttempts,
      interval: base.interval)
    XCTAssertThrowsError(
      try Self.verifyUniformSamplingConditions(["before": base, "after": driftedPointer, "reset": base], phases: phases))

    let driftedStability = SnapshotSamplingCondition(
      pointerPoint: base.pointerPoint,
      requiredConsecutiveMatches: base.requiredConsecutiveMatches + 1,
      maxAttempts: base.maxAttempts,
      interval: base.interval)
    XCTAssertThrowsError(
      try Self.verifyUniformSamplingConditions(["before": base, "after": base, "reset": driftedStability], phases: phases))
  }

  // MARK: - Isolated Local-Event Session

  private enum PlanClickTarget { case centeredControl(String), switchTrack(String), controlGroupFirstSegment(String) }

  private struct PlanClickCase {
    let caseName, specimenID, planID, controlKind: String
    let target: PlanClickTarget
    let initialStatus, changedStatus: String
    var toggle: (initial: Bool, changed: Bool)? = nil
    var activations = 0
    let stageVisual: StageVisualExpectation
  }

  private static let planClickCases: [PlanClickCase] = [
    .init(caseName: "prominent-button", specimenID: "desktop.buttons.borderedProminent.enabled",
          planID: "desktop/buttons/standard-styles/tap-action", controlKind: "button",
          target: .centeredControl("prominent-button"),
          initialStatus: "Activations: 0", changedStatus: "Activations: 1", activations: 1, stageVisual: .resetOnly),
    .init(caseName: "checkbox-line-numbers", specimenID: "desktop.toggles.checkbox.lineNumbers",
          planID: "desktop/toggles/checkbox/toggle-on", controlKind: "toggle",
          target: .centeredControl("checkbox-line-numbers"),
          initialStatus: "Value: Off", changedStatus: "Value: On", toggle: (initial: false, changed: true),
          stageVisual: .changedAndReset(minChannelDelta: 20)),
    .init(caseName: "switch-dark-sidebar", specimenID: "desktop.toggles.switch.darkSidebar",
          planID: "desktop/toggles/switch/toggle-on", controlKind: "toggle",
          target: .switchTrack("switch-dark-sidebar"),
          initialStatus: "Value: Off", changedStatus: "Value: On", toggle: (initial: false, changed: true),
          stageVisual: .changedAndReset(minChannelDelta: 20)),
    .init(caseName: "control-group-format", specimenID: "desktop.buttons.controlGroup.format",
          planID: "desktop/buttons/control-group/tap-segment", controlKind: "controlGroup",
          target: .controlGroupFirstSegment("control-group-bold"),
          initialStatus: "ControlGroup: none", changedStatus: "ControlGroup: Bold (1)", stageVisual: .resetOnly),
    .init(caseName: "shell-dark-mode-switch", specimenID: "desktop.composition.shell.darkModeToggle",
          planID: "desktop/root/shell/dark-mode-toggle", controlKind: "shellHeader",
          target: .switchTrack("shell-dark-switch"),
          initialStatus: "Dark: Off", changedStatus: "Dark: On", stageVisual: .changedAndReset(minChannelDelta: 20)),
  ]

  private func runPlanClickCase(_ caseName: String) async {
    guard let spec = Self.planClickCases.first(where: { $0.caseName == caseName }) else {
      XCTFail("Missing PlanClickCase '\(caseName)'"); return
    }
    let expectation = GalleryInteractionExpectation(
      specimenID: spec.specimenID, appearance: .light, controlKind: spec.controlKind, enabled: true,
      initialStatus: spec.initialStatus, initialToggleValue: spec.toggle?.initial,
      expectedChanges: [.init(status: spec.changedStatus, toggleValue: spec.toggle?.changed, activationCount: spec.activations)],
      resetStatus: spec.initialStatus, resetToggleValue: spec.toggle?.initial)
    await runCase(spec.specimenID, spec.caseName, expectation, stageVisual: spec.stageVisual) { s in
      try Self.require(
        s.specimen.isEnabled && s.specimen.control.controlKind == spec.controlKind && s.specimen.planIDs.contains(spec.planID),
        "Specimen \(spec.specimenID) metadata/plan mismatch (plan=\(spec.planID))")
      if let initialToggle = spec.toggle?.initial {
        try Self.require(s.events.first?.toggleValue == initialToggle, "Unexpected initial toggleValue")
      }
      switch spec.target {
      case .centeredControl(let label):
        return (s.center(of: try s.requireCenteredStageControlRect()), label, 2, nil)
      case .switchTrack(let label):
        let sw = try s.requireSwitch()
        try Self.require(sw.isEnabled && sw.state == .off, "Expected enabled off NSSwitch")
        return (s.center(of: s.windowRect(of: sw)), label, 2, {
          try Self.require($0.isDescendant(of: sw), "Track click must hit NSSwitch")
        })
      case .controlGroupFirstSegment(let label):
        let resetRect = try s.requireResetRect()
        let target = try s.requireStageControlGroupFirstSegment(in: s.stageRect(above: resetRect), avoiding: resetRect)
        return (target.point, label, 2, target.validateHit)
      }
    } afterClick: { s in
      XCTAssertEqual(s.events.count, 2, "[\(spec.caseName)] expected initial + change events")
      XCTAssertEqual(s.events.last?.event, .change); XCTAssertEqual(s.events.last?.status, spec.changedStatus)
      XCTAssertEqual(s.events.last?.activationCount, spec.activations); XCTAssertEqual(s.events.last?.callbackCount, 1)
      XCTAssertEqual(s.events.last?.toggleValue, spec.toggle?.changed)
      if case .switchTrack = spec.target { XCTAssertEqual(try s.requireSwitch().state, .on) }
    } afterReset: { s in
      XCTAssertEqual(s.events.count, 3, "[\(spec.caseName)] expected initial + change + reset events")
      XCTAssertEqual(s.events.last?.event, .reset); XCTAssertEqual(s.events.last?.status, spec.initialStatus)
      XCTAssertEqual(s.events.last?.activationCount, 0); XCTAssertEqual(s.events.last?.callbackCount, 1)
      XCTAssertEqual(s.events.last?.resetCount, 1); XCTAssertEqual(s.events.last?.toggleValue, spec.toggle?.initial)
      if case .switchTrack = spec.target { XCTAssertEqual(try s.requireSwitch().state, .off) }
    }
  }

  private enum SliderDragMode: Sendable {
    case continuousPercent(initial: Int, target: Int, range: ClosedRange<Int>)
    case steppedCommit(initial: Int, target: Int, range: ClosedRange<Int>, step: Int)

    var initialValue: Int {
      switch self { case .continuousPercent(let v, _, _), .steppedCommit(let v, _, _, _): return v }
    }
    var targetValue: Int {
      switch self { case .continuousPercent(_, let t, _), .steppedCommit(_, let t, _, _): return t }
    }
    var validRange: ClosedRange<Int> {
      switch self { case .continuousPercent(_, _, let r), .steppedCommit(_, _, let r, _): return r }
    }
    var stepSize: Int? {
      if case .steppedCommit(_, _, _, let step) = self { return step }
      return nil
    }
  }

  private enum ParsedSliderChange {
    case editing(value: Int, committed: Int?, commits: Int?)
    case committed(value: Int, committed: Int, commits: Int)
  }

  private struct SliderDragCase: Sendable {
    let caseName: String
    let specimenID: String
    let planID: String
    let label: String
    let initialStatus: String
    let changedStatus: String?
    let enabled: Bool
    let dragToMax: Bool
    let initialFrac: Double
    let mode: SliderDragMode?
  }

  private static let sliderDragCases: [SliderDragCase] = [
    .init(
      caseName: "slider-continuous-drag",
      specimenID: "desktop.values.slider.continuous.interactive",
      planID: "desktop/sliders-steppers/continuous-slider/adjust",
      label: "continuous-slider-drag",
      initialStatus: "Value: 62% · Idle",
      changedStatus: "Value: 0% · Commit #1",
      enabled: true,
      dragToMax: false,
      initialFrac: 0.62,
      mode: .continuousPercent(initial: 62, target: 0, range: 0...100)),
    .init(
      caseName: "slider-stepped-drag",
      specimenID: "desktop.values.slider.stepped.commit",
      planID: "desktop/sliders-steppers/stepped-slider/commit",
      label: "stepped-slider-drag",
      initialStatus: "Live: 40 · Committed: 40 (#0)",
      changedStatus: "Live: 100 · Committed: 100 (#1)",
      enabled: true,
      dragToMax: true,
      initialFrac: 0.40,
      mode: .steppedCommit(initial: 40, target: 100, range: 0...100, step: 10)),
    .init(
      caseName: "slider-disabled-drag",
      specimenID: "desktop.values.slider.disabled",
      planID: "desktop/sliders-steppers/all-controls/default",
      label: "disabled-slider-drag",
      initialStatus: "Disabled · Value: 35%",
      changedStatus: nil,
      enabled: false,
      dragToMax: true,
      initialFrac: 0.35,
      mode: nil),
  ]

  private nonisolated static func parseExactInt(_ raw: Substring) -> Int? {
    guard !raw.isEmpty, raw.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(raw), String(value) == raw else {
      return nil
    }
    return value
  }

  private nonisolated static func splitOnce(_ text: Substring, by separator: String) -> (Substring, Substring)? {
    guard let range = text.range(of: separator) else { return nil }
    let rhs = text[range.upperBound...]
    guard rhs.range(of: separator) == nil else { return nil }
    return (text[..<range.lowerBound], rhs)
  }

  private nonisolated static func parseSliderChange(_ status: String, mode: SliderDragMode) throws -> ParsedSliderChange {
    let text = Substring(status)
    switch mode {
    case .continuousPercent:
      guard text.hasPrefix("Value: ") else { throw GuardError(description: "Unexpected continuous slider status prefix") }
      let body = text.dropFirst("Value: ".count)
      if body.hasSuffix("% · Editing"), let value = parseExactInt(body.dropLast("% · Editing".count)) {
        return .editing(value: value, committed: nil, commits: nil)
      }
      if let (lhs, rhs) = splitOnce(body, by: "% · Commit #"),
         let value = parseExactInt(lhs), let commits = parseExactInt(rhs) {
        return .committed(value: value, committed: value, commits: commits)
      }
      throw GuardError(description: "Unrecognized continuous slider change status")
    case .steppedCommit:
      guard text.hasPrefix("Live: "), text.hasSuffix(")") else {
        throw GuardError(description: "Unexpected stepped slider status envelope")
      }
      let body = text.dropFirst("Live: ".count).dropLast()
      if let (lhs, rhs) = splitOnce(body, by: " · Editing (Committed: "),
         let (commRaw, countRaw) = splitOnce(rhs, by: " #"),
         let value = parseExactInt(lhs), let committed = parseExactInt(commRaw), let commits = parseExactInt(countRaw) {
        return .editing(value: value, committed: committed, commits: commits)
      }
      if let (lhs, rhs) = splitOnce(body, by: " · Committed: "),
         let (commRaw, countRaw) = splitOnce(rhs, by: " (#"),
         let value = parseExactInt(lhs), let committed = parseExactInt(commRaw), let commits = parseExactInt(countRaw) {
        return .committed(value: value, committed: committed, commits: commits)
      }
      throw GuardError(description: "Unrecognized stepped slider change status")
    }
  }

  private nonisolated static func formatCanonicalSliderChange(_ change: ParsedSliderChange, mode: SliderDragMode) -> String {
    switch (mode, change) {
    case (.continuousPercent, .editing(let value, _, _)):
      return "Value: \(value)% · Editing"
    case (.continuousPercent, .committed(let value, _, let commits)):
      return "Value: \(value)% · Commit #\(commits)"
    case (.steppedCommit(let initial, _, _, _), .editing(let value, let committed, let commits)):
      return "Live: \(value) · Editing (Committed: \(committed ?? initial) #\(commits ?? 0))"
    case (.steppedCommit, .committed(let value, let committed, let commits)):
      return "Live: \(value) · Committed: \(committed) (#\(commits))"
    }
  }

  /// Proves full drag-trajectory invariants before constructing a canonical `GalleryInteractionExpectation`.
  private nonisolated static func proveSliderDragExpectation(
    events: [GalleryInteractionEvent],
    spec: SliderDragCase,
    mode: SliderDragMode
  ) throws -> GalleryInteractionExpectation {
    let expectedPID = Int(ProcessInfo.processInfo.processIdentifier)
    try require(expectedPID > 0, "Invalid current process pid")
    try require(events.count >= 5, "[\(spec.caseName)] expected initial + editing updates + commit + reset, got \(events.count)")
    for (index, event) in events.enumerated() {
      try require(
        event.pid == expectedPID && event.sequence == index + 1
          && event.specimenID == spec.specimenID && event.appearance == GalleryAppearance.light.rawValue
          && event.controlKind == "slider" && event.enabled
          && event.activationCount == 0 && event.toggleValue == nil,
        "[\(spec.caseName)] envelope/pid/sequence invariant failed at index \(index)")
    }
    guard let first = events.first, let last = events.last else {
      throw GuardError(description: "[\(spec.caseName)] empty slider event log")
    }
    let changes = Array(events.dropFirst().dropLast())
    try require(
      first.event == .initial && first.status == spec.initialStatus && first.callbackCount == 0 && first.resetCount == 0,
      "[\(spec.caseName)] invalid initial slider event")
    try require(
      last.event == .reset && last.status == spec.initialStatus
        && last.callbackCount == changes.count && last.resetCount == 1,
      "[\(spec.caseName)] invalid reset slider event")
    for (idx, event) in changes.enumerated() {
      try require(
        event.event == .change && event.callbackCount == idx + 1 && event.resetCount == 0,
        "[\(spec.caseName)] invalid change counter at change[\(idx)]")
    }

    let parsed = try changes.map { try parseSliderChange($0.status, mode: mode) }
    guard let finalCommit = parsed.last else {
      throw GuardError(description: "[\(spec.caseName)] missing final slider commit")
    }
    let initial = mode.initialValue
    let target = mode.targetValue
    let travelBounds = min(initial, target)...max(initial, target)
    var editingValues: [Int] = []
    for item in parsed.dropLast() {
      guard case .editing(let value, let committed, let commits) = item else {
        throw GuardError(description: "[\(spec.caseName)] premature commit before drag release")
      }
      try require(mode.validRange.contains(value) && travelBounds.contains(value), "[\(spec.caseName)] editing value \(value) out of range")
      if let step = mode.stepSize {
        try require((value - mode.validRange.lowerBound) % step == 0, "[\(spec.caseName)] stepped value \(value) off step \(step)")
      }
      if case .steppedCommit = mode {
        try require(committed == initial && commits == 0, "[\(spec.caseName)] committed value changed during drag")
      }
      editingValues.append(value)
    }

    try require(editingValues.count >= 2, "[\(spec.caseName)] expected >= 2 editing updates, got \(editingValues.count)")
    try require(
      editingValues.contains { $0 != initial && $0 != target },
      "[\(spec.caseName)] drag skipped all intermediate values: \(editingValues)")
    try require(editingValues.last == target, "[\(spec.caseName)] editing did not reach target \(target): \(editingValues)")
    if target < initial {
      try require(editingValues[0] <= initial, "[\(spec.caseName)] initial editing value moved opposite drag direction")
      for idx in 0..<(editingValues.count - 1) {
        try require(editingValues[idx] > editingValues[idx + 1], "[\(spec.caseName)] non-monotonic decreasing drag: \(editingValues)")
      }
    } else {
      try require(editingValues[0] >= initial, "[\(spec.caseName)] initial editing value moved opposite drag direction")
      for idx in 0..<(editingValues.count - 1) {
        try require(editingValues[idx] < editingValues[idx + 1], "[\(spec.caseName)] non-monotonic increasing drag: \(editingValues)")
      }
    }

    guard case .committed(let commitValue, let committed, let commits) = finalCommit,
          commitValue == target && committed == target && commits == 1 else {
      throw GuardError(description: "[\(spec.caseName)] final commit invariant failed")
    }

    let expectedChanges = parsed.map {
      GalleryInteractionExpectedChange(status: formatCanonicalSliderChange($0, mode: mode), activationCount: 0)
    }
    return GalleryInteractionExpectation(
      specimenID: spec.specimenID,
      appearance: .light,
      controlKind: "slider",
      enabled: true,
      initialStatus: spec.initialStatus,
      expectedChanges: expectedChanges,
      resetStatus: spec.initialStatus)
  }

  private func runSliderDragCase(_ caseName: String) async {
    guard let spec = Self.sliderDragCases.first(where: { $0.caseName == caseName }) else {
      XCTFail("Missing SliderDragCase '\(caseName)'")
      return
    }
    let staticExpectation = GalleryInteractionExpectation(
      specimenID: spec.specimenID,
      appearance: .light,
      controlKind: "slider",
      enabled: spec.enabled,
      initialStatus: spec.initialStatus,
      expectedChanges: spec.changedStatus.map { [.init(status: $0, activationCount: 0)] } ?? [],
      resetStatus: spec.initialStatus)
    let visual: StageVisualExpectation = spec.enabled ? .changedAndReset(minChannelDelta: 20) : .unchanged
    let resolveExpectation: (@MainActor (Session) throws -> GalleryInteractionExpectation)? = spec.mode.map { mode in
      { @MainActor s in try Self.proveSliderDragExpectation(events: s.events, spec: spec, mode: mode) }
    }

    await runActionCase(
      spec.specimenID, spec.caseName, staticExpectation,
      stageVisual: visual,
      stabilizeStageFrames: true,
      perform: { s in
        try Self.require(
          s.specimen.isEnabled == spec.enabled && s.specimen.control.controlKind == "slider"
            && s.specimen.planIDs.contains(spec.planID),
          "Slider metadata/plan mismatch for \(spec.specimenID)")
        let resetRect = try s.requireResetRect()
        let stage = s.stageRect(above: resetRect)
        let beforeImage = try XCTUnwrap(s.beforeImage, "Missing before image for slider \(spec.caseName)")
        let slider = try s.detectStageSlider(in: beforeImage, stage: stage)
        try Self.require(
          abs(slider.knobFraction - spec.initialFrac) <= StagePixelDetection.initialKnobFractionTolerance,
          "Detected thumb fraction \(slider.knobFraction) differs from expected \(spec.initialFrac)")

        let start = NSPoint(
          x: stage.minX + CGFloat(slider.knobCenterX / s.scale),
          y: stage.maxY - CGFloat(Double(slider.trackCenterY) / s.scale))
        let trackMinWinX = stage.minX + CGFloat(Double(slider.trackMinX) / s.scale)
        let trackMaxWinX = stage.minX + CGFloat(Double(slider.trackMaxX) / s.scale)
        let endX = spec.dragToMax
          ? min(stage.maxX - StagePixelDetection.stageEdgeInsetPt, trackMaxWinX + StagePixelDetection.sliderEndOvershootPt)
          : max(stage.minX + StagePixelDetection.stageEdgeInsetPt, trackMinWinX - StagePixelDetection.sliderEndOvershootPt)
        let end = NSPoint(x: endX, y: start.y)
        try Self.require(
          stage.contains(start) && stage.contains(end)
            && !resetRect.insetBy(dx: -4, dy: -4).contains(start)
            && !resetRect.insetBy(dx: -4, dy: -4).contains(end),
          "Slider drag endpoints \(start)->\(end) invalid for stage \(stage)")

        s.targetDiscovery = "stage-pixel-slider-track-thumb"
        try await s.drag(from: start, to: end, label: spec.label, expectEventCount: spec.enabled ? 4 : nil) { hitView in
          let hitRect = s.windowRect(of: hitView)
          try Self.require(
            !hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect),
            "Slider drag must not hit Reset control")
        }
        if let commitStatus = spec.changedStatus, s.events.last?.status != commitStatus {
          try await s.pump(until: { s.events.last?.status == commitStatus }, timeout: .seconds(2), settle: .milliseconds(250))
        }
        if spec.enabled {
          XCTAssertGreaterThanOrEqual(s.events.count, 4)
          XCTAssertEqual(s.events.last?.event, .change)
          XCTAssertEqual(s.events.last?.status, spec.changedStatus)
          XCTAssertEqual(s.events.last?.callbackCount, s.events.count - 1)
        } else {
          XCTAssertEqual(s.events.count, 1)
          XCTAssertEqual(s.events.last?.event, .initial)
          XCTAssertEqual(s.events.last?.status, spec.initialStatus)
          XCTAssertEqual(s.events.last?.callbackCount, 0)
        }
      },
      afterReset: { s in
        if spec.enabled {
          XCTAssertGreaterThanOrEqual(s.events.count, 5)
          XCTAssertEqual(s.events.last?.callbackCount, s.events.count - 2)
        } else {
          XCTAssertEqual(s.events.count, 2)
          XCTAssertEqual(s.events.last?.callbackCount, 0)
        }
        XCTAssertEqual(s.events.last?.event, .reset)
        XCTAssertEqual(s.events.last?.status, spec.initialStatus)
        XCTAssertEqual(s.events.last?.resetCount, 1)
      },
      resolveExpectation: resolveExpectation,
      verifyStageImages: { s, stage, beforeImage, afterImage, _ in
        let beforeSlider = try s.detectStageSlider(in: beforeImage, stage: stage)
        let region = try s.stagePixelRegion(in: afterImage, stage: stage)
        let afterBitmap = try StageBitmap(image: afterImage, region: region)
        let oldX = Int(beforeSlider.knobCenterX.rounded())
        let y = beforeSlider.trackCenterY
        if spec.enabled {
          XCTAssertLessThanOrEqual(
            afterBitmap.minChannel(x: oldX, y: y), StagePixelDetection.trackMaxChannel,
            "[\(spec.caseName)] expected previous thumb position to uncover track after drag")
          let halfWidth = Int(beforeSlider.knobHalfWidthPx.rounded())
          let targetX = spec.dragToMax ? beforeSlider.trackMaxX - halfWidth : beforeSlider.trackMinX + halfWidth
          let searchStart = max(0, targetX - StagePixelDetection.postDragKnobSearchRadiusPx)
          let searchEnd = min(afterBitmap.width - 1, targetX + StagePixelDetection.postDragKnobSearchRadiusPx)
          let foundWhiteThumbAtTarget = (searchStart...searchEnd).contains {
            afterBitmap.minChannel(x: $0, y: y) >= StagePixelDetection.knobMinChannel
          }
          XCTAssertTrue(
            foundWhiteThumbAtTarget,
            "[\(spec.caseName)] expected white thumb near target endpoint x=\(targetX) after drag")
        } else {
          XCTAssertGreaterThanOrEqual(
            afterBitmap.minChannel(x: oldX, y: y), StagePixelDetection.knobMinChannel,
            "[\(spec.caseName)] expected disabled slider thumb to remain unchanged at x=\(oldX)")
        }
      })
  }

  private struct StageOffsetCase {
    let specimenID, caseName, controlKind: String
    let enabled: Bool
    let targetLabel: String
    let stageOffsetTopLeft: CGPoint
    let initialStatus: String
    let preClickStatus: String?
    let clearedFocusStatus: String?
    let expectedChanges: [String]
    let resetStatus: String
    let stageVisual: StageVisualExpectation

    init(
      specimenID: String, caseName: String, controlKind: String, enabled: Bool,
      targetLabel: String, stageOffsetTopLeft: CGPoint, initialStatus: String,
      preClickStatus: String? = nil, clearedFocusStatus: String? = nil,
      expectedChanges: [String], resetStatus: String,
      stageVisual: StageVisualExpectation
    ) {
      self.specimenID = specimenID; self.caseName = caseName; self.controlKind = controlKind
      self.enabled = enabled; self.targetLabel = targetLabel
      self.stageOffsetTopLeft = stageOffsetTopLeft; self.initialStatus = initialStatus
      self.preClickStatus = preClickStatus; self.clearedFocusStatus = clearedFocusStatus
      self.expectedChanges = expectedChanges; self.resetStatus = resetStatus
      self.stageVisual = stageVisual
    }
  }

  private func runStageOffsetCase(_ spec: StageOffsetCase) async {
    let expectation = GalleryInteractionExpectation(
      specimenID: spec.specimenID, appearance: .light, controlKind: spec.controlKind,
      enabled: spec.enabled, initialStatus: spec.initialStatus,
      expectedChanges: spec.expectedChanges.map { .init(status: $0, activationCount: 0) },
      resetStatus: spec.resetStatus)
    let expectedBeforeClickCount = 1 + (spec.preClickStatus == nil ? 0 : 1) + (spec.clearedFocusStatus == nil ? 0 : 1)
    let expectedBeforeClickStatus = spec.clearedFocusStatus ?? spec.preClickStatus ?? spec.initialStatus
    await runCase(spec.specimenID, spec.caseName, expectation, stageVisual: spec.stageVisual, prepareBefore: { s in
      guard let clearedFocusStatus = spec.clearedFocusStatus else { return }
      if let preClickStatus = spec.preClickStatus {
        try Self.require(
          s.events.count == 2 && s.events[0].event == .initial && s.events[0].status == spec.initialStatus
            && s.events[1].event == .change && s.events[1].status == preClickStatus,
          "Expected natural initial + focus-on before clearing focus, got count=\(s.events.count) statuses=\(s.events.map(\.status))")
      }
      try await s.clearWindowFocus(expectEventCount: s.events.count + 1)
      try Self.require(
        s.events.count == expectedBeforeClickCount && s.events.last?.event == .change
          && s.events.last?.status == clearedFocusStatus,
        "Expected unfocused status '\(clearedFocusStatus)' after makeFirstResponder(nil), got count=\(s.events.count) status='\(s.events.last?.status ?? "nil")'")
    }) { s in
      try Self.require(
        s.specimen.id == spec.specimenID && s.specimen.control.controlKind == spec.controlKind
          && s.specimen.isEnabled == spec.enabled,
        "Specimen identity mismatch for \(spec.specimenID): kind=\(s.specimen.control.controlKind) enabled=\(s.specimen.isEnabled)")
      try Self.require(
        s.events.count == expectedBeforeClickCount && s.events.last?.status == expectedBeforeClickStatus,
        "Expected pre-click status '\(expectedBeforeClickStatus)' with \(expectedBeforeClickCount) events, got count=\(s.events.count) status='\(s.events.last?.status ?? "nil")'")
      if spec.clearedFocusStatus != nil {
        try Self.require(
          s.window.firstResponder === s.window,
          "Expected own NSWindow unfocused before click, got \(String(describing: s.window.firstResponder))")
      }
      let resetRect = try s.requireResetRect()
      let stage = s.stageRect(above: resetRect)
      let point = try s.stageRelativePoint(spec.stageOffsetTopLeft, in: stage, avoiding: resetRect)
      let offsetTag = "stage-relative-offset(\(Int(spec.stageOffsetTopLeft.x)),\(Int(spec.stageOffsetTopLeft.y)))"
      s.targetDiscovery = spec.clearedFocusStatus == nil ? offsetTag : "\(offsetTag);prefocus-cleared"
      let expectCount: Int? = spec.enabled ? (s.events.count + 1) : nil
      return (point, spec.targetLabel, expectCount, { hitView in
        let hitRect = s.windowRect(of: hitView)
        try Self.require(
          !hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect),
          "Click for \(spec.targetLabel) must not hit Reset control")
      })
    } afterClick: { s in
      XCTAssertTrue(
        s.events.allSatisfy {
          $0.specimenID == spec.specimenID && $0.controlKind == spec.controlKind && $0.enabled == spec.enabled
        },
        "[\(spec.caseName)] event identity metadata drifted")
      if spec.enabled {
        XCTAssertEqual(s.events.count, spec.expectedChanges.count + 1, "[\(spec.caseName)] unexpected event count after click")
        XCTAssertEqual(s.events.last?.event, .change)
        XCTAssertEqual(s.events.last?.status, spec.expectedChanges.last)
        XCTAssertEqual(s.events.last?.activationCount, 0)
        XCTAssertEqual(s.events.last?.callbackCount, spec.expectedChanges.count)
      } else {
        XCTAssertEqual(s.events.count, 1, "[\(spec.caseName)] disabled control must not fire change callbacks")
        XCTAssertEqual(s.events.last?.event, .initial)
        XCTAssertEqual(s.events.last?.status, spec.initialStatus)
        XCTAssertEqual(s.events.last?.callbackCount, 0)
      }
    } afterReset: { s in
      XCTAssertEqual(s.events.count, spec.expectedChanges.count + 2, "[\(spec.caseName)] unexpected event count after reset")
      XCTAssertEqual(s.events.last?.event, .reset)
      XCTAssertEqual(s.events.last?.specimenID, spec.specimenID)
      XCTAssertEqual(s.events.last?.controlKind, spec.controlKind)
      XCTAssertEqual(s.events.last?.enabled, spec.enabled)
      XCTAssertEqual(s.events.last?.status, spec.resetStatus)
      XCTAssertEqual(s.events.last?.callbackCount, spec.expectedChanges.count)
      XCTAssertEqual(s.events.last?.resetCount, 1)
      if spec.clearedFocusStatus != nil {
        XCTAssertTrue(
          s.window.firstResponder === s.window,
          "[\(spec.caseName)] expected own NSWindow to remain unfocused after reset")
      }
    }
  }

  private typealias TargetSpec = (point: NSPoint, label: String, expectCount: Int?, validateHit: ((NSView) throws -> Void)?)

  private func runCase(
    _ specimenID: String, _ caseName: String, _ expectation: GalleryInteractionExpectation, stageVisual: StageVisualExpectation,
    prepareBefore: @MainActor (Session) async throws -> Void = { _ in }, beforeReset: @MainActor (Session) async throws -> Void = { _ in },
    locate: @MainActor (Session) throws -> TargetSpec, afterClick: @MainActor (Session) async throws -> Void,
    afterReset: @MainActor (Session) async throws -> Void = { _ in }
  ) async {
    await runActionCase(specimenID, caseName, expectation, stageVisual: stageVisual, prepareBefore: prepareBefore, beforeReset: beforeReset, perform: { s in
      let t = try locate(s)
      try await s.click(point: t.point, label: t.label, expectEventCount: t.expectCount, validateHit: t.validateHit)
      try await afterClick(s)
    }, afterReset: afterReset)
  }

  private func runActionCase(
    _ specimenID: String, _ caseName: String, _ expectation: GalleryInteractionExpectation, stageVisual: StageVisualExpectation,
    stabilizeStageFrames: Bool = true,
    prepareBefore: @MainActor (Session) async throws -> Void = { _ in },
    beforeReset: @MainActor (Session) async throws -> Void = { _ in },
    perform: @MainActor (Session) async throws -> Void,
    afterReset: @MainActor (Session) async throws -> Void = { _ in },
    resolveExpectation: (@MainActor (Session) throws -> GalleryInteractionExpectation)? = nil,
    verifyStageImages: (@MainActor (Session, NSRect, CGImage, CGImage, CGImage) throws -> Void)? = nil
  ) async {
    var session: Session?
    var attachedBefore = false
    defer { session?.close() }
    do {
      try Self.require(stabilizeStageFrames, "All interaction cases must enforce consecutive stage stability")
      try GalleryCatalog.validate()
      let specimen = try XCTUnwrap(GalleryCatalog.specimen(id: specimenID), "Missing \(specimenID)")
      try Self.require(specimen.platform == .desktop, "Expected desktop specimen, got \(specimen.platform)")
      let s = try Session(specimen: specimen, caseName: caseName, testCase: self)
      session = s
      try await s.pump(until: { s.events.count >= 1 && s.findResetRect() != nil }, timeout: .seconds(2), settle: .milliseconds(350))
      try await prepareBefore(s)
      try await s.prepareCapture()
      let resetRect = try s.requireResetRect()
      let stage = s.stageRect(above: resetRect)
      let beforeImage = try await s.attachStablePhaseSnapshot("before", stage: stage, resetRect: resetRect)
      s.recordBeforeImage(beforeImage)
      attachedBefore = true
      try Self.require(s.events.first?.event == .initial, "Missing initial callback for \(specimenID)")
      try await perform(s)
      let afterImage = try await s.attachStablePhaseSnapshot("after", stage: stage, resetRect: try s.requireResetRect())
      try await beforeReset(s)
      try await s.click(point: s.center(of: try s.requireResetRect()), label: "reset", expectEventCount: s.events.count + 1)
      try await afterReset(s)
      let resetImage = try await s.attachStablePhaseSnapshot("reset", stage: stage, resetRect: try s.requireResetRect())
      try s.verifyUniformSamplingConditions(phases: ["before", "after", "reset"])
      let stageEvidence = try s.compareStage(stage: stage, before: beforeImage, after: afterImage, reset: resetImage)
      try verifyStageImages?(s, stage, beforeImage, afterImage, resetImage)
      let resolvedExpectation = try resolveExpectation?(s) ?? expectation
      try s.verifyAndAttach(resolvedExpectation, stagePixels: stageEvidence)
      assertStageVisual(stageVisual, evidence: stageEvidence, caseName: caseName)
    } catch {
      if let s = session {
        if !attachedBefore { _ = try? await s.attachSnapshot("before") }
        s.attachViewDiagnostics("failure")
      }
      XCTFail("[\(caseName)] \(error)")
    }
  }

  private func assertStageVisual(_ expected: StageVisualExpectation, evidence: StagePixelEvidence, caseName: String) {
    switch expected {
    case .unchanged:
      XCTAssertTrue(
        evidence.beforeVsAfter.isIdentical,
        "[\(caseName)] expected unchanged stage after click, got \(evidence.beforeVsAfter.changedPixels) changed px")
      XCTAssertTrue(
        evidence.beforeVsReset.isIdentical,
        "[\(caseName)] expected stage unchanged after reset, got \(evidence.beforeVsReset.changedPixels) changed px")
    case .changedAndReset(let minDelta):
      XCTAssertGreaterThan(
        evidence.beforeVsAfter.changedPixels, 0,
        "[\(caseName)] stage pixels did not change after click")
      XCTAssertGreaterThanOrEqual(
        evidence.beforeVsAfter.maximumChannelDelta, minDelta,
        "[\(caseName)] stage max channel delta \(evidence.beforeVsAfter.maximumChannelDelta) < \(minDelta)")
      XCTAssertTrue(
        evidence.beforeVsReset.isIdentical,
        "[\(caseName)] stage did not return to before frame after reset (\(evidence.beforeVsReset.changedPixels) changed px)")
    case .resetOnly:
      XCTAssertTrue(
        evidence.beforeVsReset.isIdentical,
        "[\(caseName)] stage did not match before frame after reset (\(evidence.beforeVsReset.changedPixels) changed px)")
    case .custom:
      break
    }
  }

  @MainActor
  private final class EventRecorder {
    private(set) var events: [GalleryInteractionEvent] = []
    func record(_ snapshot: GallerySingleDemoView.InteractionSnapshot) {
      let kind: GalleryInteractionEventKind = switch snapshot.event {
      case .initial: .initial
      case .change: .change
      case .reset: .reset
      }
      events.append(GalleryInteractionEvent(
        specimenID: snapshot.specimenID, appearance: snapshot.appearance.rawValue,
        controlKind: snapshot.controlKind, enabled: snapshot.isEnabled, sequence: events.count + 1,
        event: kind, status: snapshot.visibleStatus, activationCount: snapshot.activationCount,
        callbackCount: snapshot.callbackCount, resetCount: snapshot.resetCount,
        toggleValue: snapshot.toggleValue, pid: Int(ProcessInfo.processInfo.processIdentifier)))
    }
  }

  @MainActor
  private final class Session {
    let specimen: GallerySpecimen, caseName: String, window: NSWindow, hostView: NSView, scale: Double
    unowned let testCase: MacGalleryInteractionTests
    private let recorder = EventRecorder()
    private let configuration = SCStreamConfiguration()
    private var filter: SCContentFilter?
    private var capturedWindowNumber: Int?
    private(set) var clicks: [ClickRecord] = []
    private(set) var drags: [DragRecord] = []
    private(set) var keys: [KeyRecord] = []
    private(set) var beforeImage: CGImage?
    private(set) var samplingConditions: [String: SnapshotSamplingCondition] = [:]
    var targetDiscovery = "host-nsview-layout"
    private var nextEventNumber = 1
    var events: [GalleryInteractionEvent] { recorder.events }

    func recordBeforeImage(_ image: CGImage) { beforeImage = image }

    init(specimen: GallerySpecimen, caseName: String, testCase: MacGalleryInteractionTests) throws {
      _ = NSApplication.shared
      self.specimen = specimen; self.caseName = caseName; self.testCase = testCase
      let window = NSWindow(
        contentRect: CGRect(origin: .zero, size: windowSize), styleMask: .borderless,
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false; window.ignoresMouseEvents = true; window.hasShadow = false
      window.appearance = NSAppearance(named: .aqua); window.backgroundColor = .white
      let recorder = self.recorder
      let root = GallerySingleDemoView(specimen: specimen, appearance: .light) { recorder.record($0) }
        .frame(width: windowSize.width, height: windowSize.height, alignment: .top)
        .environment(\.controlActiveState, .key)
      let hosting = NSHostingView(rootView: root)
      hosting.frame = CGRect(origin: .zero, size: windowSize)
      window.contentView = hosting
      window.center(); window.orderBack(nil); window.layoutIfNeeded(); window.displayIfNeeded()
      self.window = window; self.hostView = hosting; self.scale = Double(window.backingScaleFactor)
      do { try verifyWindowIsolation() } catch { close(); throw error }
    }

    func close() { window.orderOut(nil); window.contentView = nil; window.close() }
    func windowRect(of view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
    func center(of rect: NSRect) -> NSPoint { NSPoint(x: rect.midX, y: rect.midY) }

    private func verifyWindowIsolation() throws {
      try MacGalleryInteractionTests.require(
        window.contentView === hostView && hostView.window === window && window.windowNumber > 0,
        "Test window/contentView ownership invalid")
      try MacGalleryInteractionTests.require(
        window.ignoresMouseEvents && !window.isKeyWindow && !window.hasShadow,
        "Test window must ignore mouse events, have no shadow, and remain non-key")
      try MacGalleryInteractionTests.require(
        window.frame.size == windowSize && scale > 0 && Double(window.backingScaleFactor) == scale,
        "Test window size/scale changed unexpectedly")
      if let capturedWindowNumber {
        try MacGalleryInteractionTests.require(
          capturedWindowNumber == window.windowNumber,
          "Captured windowNumber \(capturedWindowNumber) no longer matches test window \(window.windowNumber)")
      }
    }

    func prepareCapture() async throws {
      try verifyWindowIsolation()
      let clock = ContinuousClock(), deadline = clock.now.advanced(by: .seconds(2))
      var target: SCWindow?
      while target == nil {
        let content = try await SCShareableContent.currentProcess
        target = content.windows.first { $0.windowID == window.windowNumber }
        if target != nil || clock.now >= deadline { break }
        try await Task.sleep(for: .milliseconds(50))
      }
      let ownedWindow = try XCTUnwrap(target, "Missing own test window \(window.windowNumber) in SCShareableContent.currentProcess")
      if let pid = ownedWindow.owningApplication?.processID {
        try MacGalleryInteractionTests.require(
          pid == ProcessInfo.processInfo.processIdentifier,
          "SCWindow pid \(pid) does not match current process")
      }
      filter = SCContentFilter(desktopIndependentWindow: ownedWindow)
      capturedWindowNumber = window.windowNumber
      configuration.width = Int((Double(windowSize.width) * scale).rounded())
      configuration.height = Int((Double(windowSize.height) * scale).rounded())
      configuration.showsCursor = false
      configuration.ignoreShadowsSingleWindow = true
    }

    func click(point: NSPoint, label: String, expectEventCount: Int?, validateHit: ((NSView) throws -> Void)? = nil) async throws {
      try verifyWindowIsolation()
      try MacGalleryInteractionTests.require(windowRect(of: hostView).contains(point), "Click \(label) at \(point) outside host bounds")
      let hitPoint = hostView.superview?.convert(point, from: nil) ?? point
      let hitView = try XCTUnwrap(hostView.hitTest(hitPoint), "No hitView for \(label) at \(point)")
      try MacGalleryInteractionTests.require(hitView.window === window, "hitView for \(label) not owned by test window")
      try validateHit?(hitView)
      let app = NSApplication.shared
      let number = nextEventNumber; nextEventNumber += 1
      let now = ProcessInfo.processInfo.systemUptime
      let down = try mouseEvent(.leftMouseDown, at: point, time: now, number: number)
      let up = try mouseEvent(.leftMouseUp, at: point, time: now + 0.07, number: number)
      app.postEvent(up, atStart: true)
      window.sendEvent(down)
      var dispatchedQueuedUp = false
      if let peeked = app.nextEvent(matching: .leftMouseUp, until: nil, inMode: .default, dequeue: false),
         peeked.window === window, peeked.windowNumber == window.windowNumber, peeked.eventNumber == number,
         let queued = app.nextEvent(matching: .leftMouseUp, until: nil, inMode: .default, dequeue: true)
      {
        try MacGalleryInteractionTests.require(
          queued.window === window && queued.windowNumber == window.windowNumber,
          "Dequeued mouseUp not owned by test window")
        window.sendEvent(queued)
        dispatchedQueuedUp = true
      }
      clicks.append(ClickRecord(
        target: label, x: Double(point.x), y: Double(point.y),
        hitView: String(describing: type(of: hitView)), eventNumber: number,
        dispatchedQueuedMouseUp: dispatchedQueuedUp))
      if let expected = expectEventCount {
        try await pump(until: { self.events.count >= expected }, timeout: .seconds(2), settle: .milliseconds(500))
      } else {
        try await settle(for: .milliseconds(500))
      }
      try verifyWindowIsolation()
    }

    func drag(
      from start: NSPoint,
      to end: NSPoint,
      label: String,
      steps: Int = 4,
      expectEventCount: Int?,
      validateHit: ((NSView) throws -> Void)? = nil
    ) async throws {
      try verifyWindowIsolation()
      let hostRect = windowRect(of: hostView)
      try MacGalleryInteractionTests.require(
        hostRect.contains(start) && hostRect.contains(end),
        "Drag \(label) \(start)->\(end) outside host bounds")
      let hitPoint = hostView.superview?.convert(start, from: nil) ?? start
      let hitView = try XCTUnwrap(hostView.hitTest(hitPoint), "No hitView for \(label) at \(start)")
      try MacGalleryInteractionTests.require(
        hitView.window === window,
        "hitView for \(label) not owned by test window")
      try validateHit?(hitView)
      let app = NSApplication.shared
      let number = nextEventNumber
      nextEventNumber += 1
      let now = ProcessInfo.processInfo.systemUptime
      let stepCount = max(1, steps)
      let down = try mouseEvent(.leftMouseDown, at: start, time: now, number: number)
      var dragEvents: [NSEvent] = []
      for step in 1...stepCount {
        let fraction = CGFloat(step) / CGFloat(stepCount)
        let point = NSPoint(
          x: start.x + (end.x - start.x) * fraction,
          y: start.y + (end.y - start.y) * fraction)
        dragEvents.append(try mouseEvent(.leftMouseDragged, at: point, time: now + 0.02 * Double(step), number: number))
      }
      let up = try mouseEvent(.leftMouseUp, at: end, time: now + 0.02 * Double(stepCount + 1), number: number)
      app.postEvent(down, atStart: true)
      guard let peekDown = app.nextEvent(matching: .leftMouseDown, until: nil, inMode: .default, dequeue: false),
            peekDown.window === window, peekDown.windowNumber == window.windowNumber, peekDown.eventNumber == number,
            let queuedDown = app.nextEvent(matching: .leftMouseDown, until: nil, inMode: .default, dequeue: true)
      else {
        throw GuardError(description: "Failed to dequeue own mouseDown for \(label)")
      }
      app.postEvent(up, atStart: true)
      for dragEvent in dragEvents.reversed() {
        app.postEvent(dragEvent, atStart: true)
      }
      window.sendEvent(queuedDown)
      var dispatched = 0
      while let peeked = app.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: nil, inMode: .default, dequeue: false),
            peeked.window === window, peeked.windowNumber == window.windowNumber, peeked.eventNumber == number,
            let queued = app.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: nil, inMode: .default, dequeue: true)
      {
        try MacGalleryInteractionTests.require(
          queued.window === window && queued.windowNumber == window.windowNumber,
          "Dequeued drag/up event not owned by test window")
        window.sendEvent(queued)
        dispatched += 1
      }
      drags.append(DragRecord(
        target: label,
        hitView: String(describing: type(of: hitView)),
        startX: Double(start.x), startY: Double(start.y),
        endX: Double(end.x), endY: Double(end.y),
        eventNumber: number,
        dispatchedQueuedCount: dispatched))
      if let expected = expectEventCount {
        try await pump(until: { self.events.count >= expected }, timeout: .seconds(2), settle: .milliseconds(500))
      } else {
        try await settle(for: .milliseconds(500))
      }
      try verifyWindowIsolation()
    }

    func sendKey(
      characters: String,
      keyCode: UInt16,
      label: String,
      target: String,
      at point: NSPoint,
      expectEventCount: Int?,
      validateResponder: (@MainActor (NSResponder?) throws -> Void)? = nil
    ) async throws {
      try verifyWindowIsolation()
      try MacGalleryInteractionTests.require(
        windowRect(of: hostView).contains(point),
        "Key target \(label) at \(point) outside host bounds")
      let responderBefore = window.firstResponder
      try validateResponder?(responderBefore)
      let now = ProcessInfo.processInfo.systemUptime
      let down = try keyEvent(.keyDown, characters: characters, keyCode: keyCode, at: point, time: now)
      let up = try keyEvent(.keyUp, characters: characters, keyCode: keyCode, at: point, time: now + 0.03)
      window.sendEvent(down)
      window.sendEvent(up)
      let responderAfter = window.firstResponder
      keys.append(KeyRecord(
        target: target,
        label: label,
        keyCode: keyCode,
        firstResponderBefore: responderBefore.map { String(describing: type(of: $0)) } ?? "nil",
        firstResponderAfter: responderAfter.map { String(describing: type(of: $0)) } ?? "nil"))
      if let expected = expectEventCount {
        try await pump(until: { self.events.count >= expected }, timeout: .seconds(2), settle: .milliseconds(500))
      } else {
        try await settle(for: .milliseconds(500))
      }
      try verifyWindowIsolation()
    }

    func attachSnapshot(_ phase: String) async throws -> CGImage {
      let image = try await captureWindowImage()
      try attachPNG(image, phase: phase)
      return image
    }

    func attachStablePhaseSnapshot(
      _ phase: String,
      stage: NSRect,
      resetRect: NSRect
    ) async throws -> CGImage {
      let pointerPoint = try await parkPointerAtNeutralPosition(
        phase: phase, stage: stage, resetRect: resetRect)
      let image = try await attachStableSnapshot(phase, stage: stage)
      samplingConditions[phase] = SnapshotSamplingCondition(
        pointerPoint: pointerPoint,
        requiredConsecutiveMatches: StagePixelDetection.stableFrameRequiredConsecutiveMatches,
        maxAttempts: StagePixelDetection.stableFrameMaxAttempts,
        interval: StagePixelDetection.stableFrameInterval)
      return image
    }

    func verifyUniformSamplingConditions(phases: [String]) throws {
      try MacGalleryInteractionTests.verifyUniformSamplingConditions(samplingConditions, phases: phases)
    }

    private func parkPointerAtNeutralPosition(
      phase: String,
      stage: NSRect,
      resetRect: NSRect
    ) async throws -> NSPoint {
      try verifyWindowIsolation()
      let neutralPoint = try MacGalleryInteractionTests.resolveNeutralPointerPoint(
        in: windowRect(of: hostView), avoiding: stage, resetRect: resetRect)
      if let baseline = samplingConditions["before"] {
        try MacGalleryInteractionTests.require(
          neutralPoint == baseline.pointerPoint,
          "Neutral pointer position \(neutralPoint) for \(caseName)-\(phase) drifted from before \(baseline.pointerPoint)")
      }
      let eventsBefore = events.count
      let number = nextEventNumber
      nextEventNumber += 1
      let moveEvent = try mouseEvent(
        .mouseMoved, at: neutralPoint, time: ProcessInfo.processInfo.systemUptime, number: number)
      window.sendEvent(moveEvent)
      try await settle(for: StagePixelDetection.pointerParkSettleInterval)
      try verifyWindowIsolation()
      try MacGalleryInteractionTests.require(
        events.count == eventsBefore,
        "Parking neutral pointer for \(caseName)-\(phase) emitted unexpected interaction events")
      return neutralPoint
    }

    func attachStableSnapshot(_ phase: String, stage: NSRect) async throws -> CGImage {
      var previous = try await captureWindowImage()
      let region = try stagePixelRegion(in: previous, stage: stage)
      var stabilizer = try ConsecutiveFrameStabilizer()
      while stabilizer.canAttempt {
        try await settle(for: StagePixelDetection.stableFrameInterval)
        let current = try await captureWindowImage()
        let diff = try PixelMeasurements.difference(
          reference: previous, actual: current, referenceRegion: region, actualRegion: region)
        try stabilizer.record(isIdenticalToPrevious: diff.isIdentical)
        previous = current
      }
      try MacGalleryInteractionTests.require(
        stabilizer.isSettled,
        "Stage did not visually settle for \(caseName)-\(phase) within \(stabilizer.maxAttempts) checks (required \(stabilizer.requiredConsecutiveMatches) consecutive identical intervals)")
      try attachPNG(previous, phase: phase)
      return previous
    }

    private func captureWindowImage() async throws -> CGImage {
      try verifyWindowIsolation()
      flushDisplay()
      let image = try await SCScreenshotManager.captureImage(
        contentFilter: try XCTUnwrap(filter, "SCContentFilter not prepared"),
        configuration: configuration)
      try MacGalleryInteractionTests.require(
        image.width == configuration.width && image.height == configuration.height,
        "Captured image \(image.width)x\(image.height) != expected \(configuration.width)x\(configuration.height)")
      return image
    }

    private func attachPNG(_ image: CGImage, phase: String) throws {
      let png = try ShapeCaptureTests.pngData(image)
      XCTAssertFalse(png.isEmpty)
      let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      attachment.name = "\(caseName)-\(phase).png"; attachment.lifetime = .keepAlways
      testCase.add(attachment)
    }

    func compareStage(stage: NSRect, before: CGImage, after: CGImage, reset: CGImage) throws -> StagePixelEvidence {
      let region = try stagePixelRegion(in: before, stage: stage)
      let beforeVsAfter = try PixelMeasurements.difference(
        reference: before, actual: after, referenceRegion: region, actualRegion: region)
      let beforeVsReset = try PixelMeasurements.difference(
        reference: before, actual: reset, referenceRegion: region, actualRegion: region)
      return StagePixelEvidence(
        stageRegionPx: [Double(region.minX), Double(region.minY), Double(region.width), Double(region.height)],
        beforeVsAfter: beforeVsAfter, beforeVsReset: beforeVsReset)
    }

    func stagePixelRegion(in image: CGImage, stage: NSRect) throws -> CGRect {
      let hostRect = windowRect(of: hostView)
      let expectedW = Int((Double(hostRect.width) * scale).rounded())
      let expectedH = Int((Double(hostRect.height) * scale).rounded())
      try MacGalleryInteractionTests.require(
        image.width == expectedW && image.height == expectedH,
        "Image \(image.width)x\(image.height) does not match host \(hostRect.size) at scale \(scale)")
      let region = CGRect(
        x: ((Double(stage.minX) - Double(hostRect.minX)) * scale).rounded(),
        y: ((Double(hostRect.maxY) - Double(stage.maxY)) * scale).rounded(),
        width: (Double(stage.width) * scale).rounded(),
        height: (Double(stage.height) * scale).rounded())
      try MacGalleryInteractionTests.require(
        region.minX >= 0 && region.minY >= 0 && region.width > 0 && region.height > 0
          && region.maxX <= CGFloat(image.width) && region.maxY <= CGFloat(image.height),
        "Stage pixel region \(region) out of bounds for \(image.width)x\(image.height)")
      return region
    }

    func attachViewDiagnostics(_ phase: String) {
      let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
      var lines = ["case=\(caseName) specimen=\(specimen.id) windowFrame=\(window.frame) hostBounds=\(hostView.bounds) scale=\(scale) firstResponder=\(responder) events=\(events.count)"]
      func walk(_ view: NSView, depth: Int) {
        lines.append("\(String(repeating: "  ", count: depth))\(type(of: view)) win=\(windowRect(of: view)) hidden=\(view.isHidden)")
        for child in view.subviews where lines.count < 100 { walk(child, depth: depth + 1) }
      }
      walk(hostView, depth: 0)
      for event in events {
        lines.append("event[\(event.sequence)] kind=\(event.event.rawValue) cb=\(event.callbackCount) rst=\(event.resetCount) enabled=\(event.enabled) status=\(event.status)")
      }
      let attachment = XCTAttachment(data: Data(lines.joined(separator: "\n").utf8), uniformTypeIdentifier: "public.plain-text")
      attachment.name = "\(caseName)-\(phase)-views.txt"; attachment.lifetime = .keepAlways
      testCase.add(attachment)
    }

    func verifyAndAttach(_ expectation: GalleryInteractionExpectation, stagePixels: StagePixelEvidence?) throws {
      let report = try GalleryInteractionVerifier.verify(events: events, expectation: expectation)
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let review = ReviewRecord(
        caseName: caseName, specimenID: specimen.id, appearance: GalleryAppearance.light.rawValue,
        delivery: "in-process NSWindow.sendEvent only", targetDiscovery: targetDiscovery,
        captureSource: "ScreenCaptureKit.currentProcess.desktopIndependentWindow",
        windowPlacement: "centered-orderBack-nonKey",
        activeAppearance: "simulated controlActiveState.key",
        displayScale: scale,
        windowSizePt: [Double(windowSize.width), Double(windowSize.height)],
        windowIgnoresMouseEvents: window.ignoresMouseEvents, windowIsKey: window.isKeyWindow,
        clicks: clicks, drags: drags.isEmpty ? nil : drags, keys: keys.isEmpty ? nil : keys, events: events, stagePixels: stagePixels, verification: report)
      for (name, data) in [
        ("\(caseName)-events.json", try encoder.encode(events)),
        ("\(caseName)-review.json", try encoder.encode(review)),
      ] {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = name; attachment.lifetime = .keepAlways
        testCase.add(attachment)
      }
      XCTAssertTrue(report.passed, "\(caseName) failed verification: \(report.mismatches)")
      XCTAssertEqual(report.mismatches, [])
    }

    func pump(until condition: () -> Bool = { false }, timeout: Duration = .milliseconds(500), settle settleDuration: Duration = .milliseconds(500)) async throws {
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: timeout)
      while clock.now < deadline {
        flushDisplay()
        if condition() {
          try await settle(for: settleDuration)
          return
        }
        try await Task.sleep(for: .milliseconds(30))
      }
      flushDisplay()
    }

    func settle(for duration: Duration) async throws {
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: duration)
      while clock.now < deadline {
        flushDisplay()
        try await Task.sleep(for: .milliseconds(50))
      }
      flushDisplay()
    }

    private func flushDisplay() {
      hostView.layoutSubtreeIfNeeded()
      window.layoutIfNeeded()
      window.displayIfNeeded()
      CATransaction.flush()
    }

    func clearWindowFocus(expectEventCount: Int? = nil) async throws {
      try verifyWindowIsolation()
      let resigned = window.makeFirstResponder(nil)
      try MacGalleryInteractionTests.require(
        resigned && window.firstResponder === window,
        "Own NSWindow.makeFirstResponder(nil) did not clear focus (resigned=\(resigned), firstResponder=\(String(describing: window.firstResponder)))")
      if let expectEventCount {
        try await pump(until: { self.events.count >= expectEventCount }, timeout: .seconds(2), settle: .milliseconds(350))
      } else {
        try await settle(for: .milliseconds(350))
      }
      try verifyWindowIsolation()
      try MacGalleryInteractionTests.require(
        window.firstResponder === window,
        "Own NSWindow did not stay unfocused after settle (firstResponder=\(String(describing: window.firstResponder)))")
    }

    func stageRect(above resetRect: NSRect) -> NSRect {
      let hostRect = windowRect(of: hostView)
      let centerY = resetRect.maxY + 14 + 12 + GalleryLayout.cellHeightPt / 2
      return NSRect(
        x: hostRect.midX - GalleryLayout.cellWidthPt / 2,
        y: centerY - GalleryLayout.cellHeightPt / 2,
        width: GalleryLayout.cellWidthPt, height: GalleryLayout.cellHeightPt)
    }

    func stageRelativePoint(_ offsetTopLeft: CGPoint, in stage: NSRect, avoiding resetRect: NSRect) throws -> NSPoint {
      try MacGalleryInteractionTests.require(
        abs(stage.width - GalleryLayout.cellWidthPt) <= 0.5
          && abs(stage.height - GalleryLayout.cellHeightPt) <= 0.5,
        "Unexpected stage size \(stage.size), expected \(GalleryLayout.cellSize)")
      try MacGalleryInteractionTests.require(
        offsetTopLeft.x > 0 && offsetTopLeft.x < stage.width
          && offsetTopLeft.y > 0 && offsetTopLeft.y < stage.height,
        "Stage-relative offset \(offsetTopLeft) outside stage size \(stage.size)")
      let point = NSPoint(x: stage.minX + offsetTopLeft.x, y: stage.maxY - offsetTopLeft.y)
      try MacGalleryInteractionTests.require(
        stage.contains(point),
        "Converted point \(point) outside stage \(stage)")
      try MacGalleryInteractionTests.require(
        windowRect(of: hostView).contains(point),
        "Converted point \(point) outside host bounds")
      try MacGalleryInteractionTests.require(
        !resetRect.insetBy(dx: -4, dy: -4).contains(point),
        "Converted point \(point) must not overlap Reset \(resetRect)")
      return point
    }

    private func resetRectCandidates() -> [NSRect] {
      let minRightX = windowRect(of: hostView).midX + GalleryLayout.cellWidthPt / 2
      return uniqueSubviewRects { $0.minX > minRightX && (30...120).contains($0.width) && (14...40).contains($0.height) }
    }

    func findResetRect() -> NSRect? {
      let matches = resetRectCandidates()
      return matches.count == 1 ? matches[0] : nil
    }

    func requireResetRect() throws -> NSRect {
      let matches = resetRectCandidates()
      try MacGalleryInteractionTests.require(matches.count == 1, "Expected 1 Reset rect on right row, found \(matches.count): \(matches)")
      return matches[0]
    }

    func requireCenteredStageControlRect() throws -> NSRect {
      let stage = stageRect(above: try requireResetRect())
      let matches = uniqueSubviewRects { r in
        stage.insetBy(dx: -1, dy: -1).contains(r)
          && r.width >= 20 && r.width < stage.width - 4
          && r.height >= 12 && r.height < stage.height - 4
          && abs(r.midX - stage.midX) <= 8 && abs(r.midY - stage.midY) <= 8
      }
      try MacGalleryInteractionTests.require(
        matches.count == 1,
        "Expected 1 centered stage control rect in \(stage), found \(matches.count): \(matches)")
      return matches[0]
    }

    func requireSwitch() throws -> NSSwitch {
      var switches: [NSSwitch] = [], stack: [NSView] = [hostView]
      while let current = stack.popLast() {
        if let sw = current as? NSSwitch, !sw.isHidden, !windowRect(of: sw).isEmpty { switches.append(sw) }
        stack.append(contentsOf: current.subviews)
      }
      try MacGalleryInteractionTests.require(switches.count == 1, "Expected 1 NSSwitch, found \(switches.count)")
      return try XCTUnwrap(switches.first)
    }

    func requireStageTextField(in stage: NSRect) throws -> NSTextField {
      let stageBounds = stage.insetBy(dx: -2, dy: -2)
      var fields: [NSTextField] = [], stack: [NSView] = [hostView]
      while let current = stack.popLast() {
        if let field = current as? NSTextField, !field.isHidden {
          let rect = windowRect(of: field)
          if !rect.isEmpty, stageBounds.contains(rect) { fields.append(field) }
        }
        stack.append(contentsOf: current.subviews)
      }
      try MacGalleryInteractionTests.require(
        fields.count == 1,
        "Expected 1 stage NSTextField in \(stage), found \(fields.count)")
      return try XCTUnwrap(fields.first)
    }

    func requireStageControlGroupFirstSegment(
      in stage: NSRect, avoiding resetRect: NSRect
    ) throws -> (point: NSPoint, validateHit: (NSView) throws -> Void) {
      let bounds = stage.insetBy(dx: -4, dy: -4)
      var segmented: [NSSegmentedControl] = [], buttons: [NSButton] = [], stack: [NSView] = [hostView]
      while let current = stack.popLast() {
        stack.append(contentsOf: current.subviews)
        guard !current.isHidden else { continue }
        let rect = windowRect(of: current)
        guard !rect.isEmpty, bounds.contains(rect), !resetRect.intersects(rect) else { continue }
        if let seg = current as? NSSegmentedControl { segmented.append(seg) }
        else if let button = current as? NSButton { buttons.append(button) }
      }
      if segmented.count == 1, let seg = segmented.first {
        try MacGalleryInteractionTests.require(
          seg.isEnabled && seg.segmentCount == 3,
          "Expected enabled 3-segment NSSegmentedControl, got enabled=\(seg.isEnabled) count=\(seg.segmentCount)")
        let rect = windowRect(of: seg), w0 = seg.width(forSegment: 0)
        let x = w0 > 0 ? rect.minX + min(w0, rect.width / 3) * 0.5 : rect.minX + rect.width * 0.14
        targetDiscovery = "host-nssegmentedcontrol-segment-0"
        return (NSPoint(x: x, y: rect.midY), {
          try MacGalleryInteractionTests.require($0.isDescendant(of: seg), "Segment click must hit NSSegmentedControl")
        })
      }
      if buttons.count == 3 {
        let first = buttons.sorted { windowRect(of: $0).minX < windowRect(of: $1).minX }[0]
        try MacGalleryInteractionTests.require(first.isEnabled, "Expected enabled first ControlGroup NSButton")
        targetDiscovery = "host-controlgroup-nsbutton-0"
        return (center(of: windowRect(of: first)), {
          try MacGalleryInteractionTests.require($0.isDescendant(of: first), "Segment click must hit first ControlGroup NSButton")
        })
      }
      let notReset: (NSView) throws -> Void = { hitView in
        let hitRect = self.windowRect(of: hitView)
        try MacGalleryInteractionTests.require(
          !hitRect.isEmpty && !resetRect.insetBy(dx: -2, dy: -2).contains(hitRect),
          "Segment click must not hit Reset control")
      }
      let rects = uniqueSubviewRects { r in
        bounds.contains(r) && !resetRect.intersects(r)
          && r.width >= 18 && r.width < stage.width - 4 && r.height >= 12 && r.height < stage.height - 4
      }.sorted { $0.minX < $1.minX }
      if rects.count == 3 { targetDiscovery = "host-controlgroup-rect-0"; return (center(of: rects[0]), notReset) }
      let groupRect = try requireCenteredStageControlRect()
      targetDiscovery = "host-controlgroup-centered-segment-0"
      return (NSPoint(x: groupRect.minX + groupRect.width * 0.14, y: groupRect.midY), notReset)
    }

    func requireStageView<T: NSView>(_ type: T.Type) throws -> T {
      let resetRect = try requireResetRect(), bounds = stageRect(above: resetRect).insetBy(dx: -4, dy: -4)
      var found: [T] = [], stack: [NSView] = [hostView]
      while let current = stack.popLast() {
        stack.append(contentsOf: current.subviews)
        guard !current.isHidden, let match = current as? T else { continue }
        let r = windowRect(of: match); if !r.isEmpty, bounds.contains(r), !resetRect.intersects(r) { found.append(match) }
      }
      try MacGalleryInteractionTests.require(found.count == 1, "Expected 1 stage \(T.self), found \(found.count)")
      return try XCTUnwrap(found.first)
    }

    func findStageSegmentedControl(in stage: NSRect, avoiding resetRect: NSRect) -> NSSegmentedControl? {
      let bounds = stage.insetBy(dx: -16, dy: -8)
      var found: [NSSegmentedControl] = []
      var stack: [NSView] = [hostView]
      while let current = stack.popLast() {
        stack.append(contentsOf: current.subviews)
        guard !current.isHidden, let seg = current as? NSSegmentedControl else { continue }
        let r = windowRect(of: seg)
        if !r.isEmpty, bounds.contains(r), !resetRect.intersects(r) {
          found.append(seg)
        }
      }
      return found.count == 1 ? found.first : nil
    }

    func detectStageSlider(in image: CGImage, stage: NSRect) throws -> StageSliderGeometry {
      let region = try stagePixelRegion(in: image, stage: stage)
      let bitmap = try StageBitmap(image: image, region: region)
      let minCount = Int(Double(bitmap.width) * StagePixelDetection.trackMinCoverageRatio)
      let minSpan = Int(Double(bitmap.width) * StagePixelDetection.trackMinSpanRatio)

      var qualifyingRows: [Int] = []
      for y in 0..<bitmap.height {
        var firstX: Int?
        var lastX: Int?
        var count = 0
        for x in 0..<bitmap.width where bitmap.minChannel(x: x, y: y) <= StagePixelDetection.trackMaxChannel {
          if firstX == nil { firstX = x }
          lastX = x
          count += 1
        }
        if let lo = firstX, let hi = lastX, count >= minCount, (hi - lo + 1) >= minSpan {
          qualifyingRows.append(y)
        }
      }
      guard let band = Self.longestContiguousBand(in: qualifyingRows) else {
        throw GuardError(description: "Could not locate rendered slider track in stage bitmap")
      }
      let trackCenterY = (band.lowerBound + band.upperBound) / 2

      var trackMinX: Int?
      var trackMaxX: Int?
      for x in 0..<bitmap.width where bitmap.minChannel(x: x, y: trackCenterY) <= StagePixelDetection.trackMaxChannel {
        if trackMinX == nil { trackMinX = x }
        trackMaxX = x
      }
      guard let minX = trackMinX, let maxX = trackMaxX, (maxX - minX + 1) >= minSpan else {
        throw GuardError(description: "Slider track row \(trackCenterY) span too narrow")
      }

      var bestRun: ClosedRange<Int>?
      var currentStart: Int?
      for x in minX...maxX {
        if bitmap.minChannel(x: x, y: trackCenterY) >= StagePixelDetection.knobMinChannel {
          if currentStart == nil { currentStart = x }
        } else if let start = currentStart {
          let run = start...(x - 1)
          if run.count > (bestRun?.count ?? 0) { bestRun = run }
          currentStart = nil
        }
      }
      if let start = currentStart {
        let run = start...maxX
        if run.count > (bestRun?.count ?? 0) { bestRun = run }
      }
      guard let knobRun = bestRun else {
        throw GuardError(description: "Could not locate white slider thumb along track row \(trackCenterY)")
      }
      let knobWidthPt = Double(knobRun.count) / scale
      try MacGalleryInteractionTests.require(
        knobWidthPt >= StagePixelDetection.knobMinWidthPt && knobWidthPt <= StagePixelDetection.knobMaxWidthPt,
        "Unexpected rendered slider thumb width \(knobWidthPt)pt on row \(trackCenterY)")
      let knobCenterX = Double(knobRun.lowerBound + knobRun.upperBound) * 0.5
      let knobHalfWidthPx = Double(knobRun.count) * 0.5
      let travelSpan = max(1.0, Double(maxX - minX) - knobHalfWidthPx * 2)
      let knobFraction = (knobCenterX - (Double(minX) + knobHalfWidthPx)) / travelSpan
      return StageSliderGeometry(
        trackCenterY: trackCenterY,
        trackMinX: minX,
        trackMaxX: maxX,
        knobCenterX: knobCenterX,
        knobHalfWidthPx: knobHalfWidthPx,
        knobFraction: knobFraction)
    }

    func detectStageSegmentedBar(in image: CGImage, stage: NSRect) throws -> StageSegmentedBarGeometry {
      let region = try stagePixelRegion(in: image, stage: stage)
      let bitmap = try StageBitmap(image: image, region: region)
      let minCount = Int(Double(bitmap.width) * StagePixelDetection.segmentedBarMinCoverageRatio)

      var qualifyingRows: [Int] = []
      for y in 0..<bitmap.height {
        var count = 0
        for x in 0..<bitmap.width where bitmap.minChannel(x: x, y: y) <= StagePixelDetection.segmentedBarMaxChannel {
          count += 1
        }
        if count >= minCount {
          qualifyingRows.append(y)
        }
      }
      guard let band = Self.longestContiguousBand(in: qualifyingRows) else {
        throw GuardError(description: "Could not locate rendered segmented control bar in stage bitmap")
      }
      let barHeightPt = Double(band.count) / scale
      try MacGalleryInteractionTests.require(
        barHeightPt >= StagePixelDetection.segmentedBarMinHeightPt,
        "Rendered segmented bar height \(barHeightPt)pt below minimum")
      let midY = (band.lowerBound + band.upperBound) / 2

      var barMinX: Int?
      var barMaxX: Int?
      for x in 0..<bitmap.width where bitmap.minChannel(x: x, y: midY) <= StagePixelDetection.segmentedBarMaxChannel {
        if barMinX == nil { barMinX = x }
        barMaxX = x
      }
      guard let minX = barMinX, let maxX = barMaxX, (maxX - minX + 1) >= minCount else {
        throw GuardError(description: "Rendered segmented bar horizontal span invalid on row \(midY)")
      }
      let barWidth = maxX - minX + 1
      let cornerInset = max(8, barWidth / 12)
      let stripMinY = band.lowerBound + 2
      let stripMaxY = min(band.upperBound - 1, band.lowerBound + max(4, band.count / 4))
      let leftRange = (minX + cornerInset)..<(minX + barWidth / 3 - 4)
      let rightRange = (maxX - barWidth / 3 + 4)..<(maxX - cornerInset)
      try MacGalleryInteractionTests.require(
        !leftRange.isEmpty && !rightRange.isEmpty && stripMinY < stripMaxY,
        "Invalid segmented bar strip sampling geometry (bar=\(minX)...\(maxX), y=\(band.lowerBound)...\(band.upperBound))")
      let leftLuma = bitmap.meanLuma(xRange: leftRange, yRange: stripMinY..<stripMaxY)
      let rightLuma = bitmap.meanLuma(xRange: rightRange, yRange: stripMinY..<stripMaxY)
      return StageSegmentedBarGeometry(
        barMinX: minX,
        barMaxX: maxX,
        barMinY: band.lowerBound,
        barMaxY: band.upperBound,
        leftStripLuma: leftLuma,
        rightStripLuma: rightLuma)
    }

    private static func longestContiguousBand(in sortedRows: [Int]) -> ClosedRange<Int>? {
      guard var start = sortedRows.first else { return nil }
      var previous = start
      var best = start...start
      for row in sortedRows.dropFirst() {
        if row == previous + 1 {
          previous = row
        } else {
          if (previous - start) > (best.upperBound - best.lowerBound) {
            best = start...previous
          }
          start = row
          previous = row
        }
      }
      if (previous - start) > (best.upperBound - best.lowerBound) {
        best = start...previous
      }
      return best
    }

    func segmentCenter(of seg: NSSegmentedControl, index: Int) throws -> NSPoint {
      try MacGalleryInteractionTests.require((0..<seg.segmentCount).contains(index), "Segment \(index) out of range")
      let rect = windowRect(of: seg)
      let widths = (0..<seg.segmentCount).map { seg.width(forSegment: $0) }
      let frac = widths.allSatisfy({ $0 > 0 })
        ? (widths.prefix(index).reduce(0, +) + widths[index] * 0.5) / widths.reduce(0, +)
        : (CGFloat(index) + 0.5) / CGFloat(seg.segmentCount)
      return NSPoint(x: rect.minX + rect.width * frac, y: rect.midY)
    }

    private func uniqueSubviewRects(matching predicate: (NSRect) -> Bool) -> [NSRect] {
      let hostRect = windowRect(of: hostView)
      var rects: [NSRect] = [], stack = hostView.subviews
      while let view = stack.popLast() {
        stack.append(contentsOf: view.subviews)
        guard !view.isHidden else { continue }
        let r = windowRect(of: view)
        guard !r.isEmpty, hostRect.insetBy(dx: -1, dy: -1).contains(r), predicate(r) else { continue }
        if !rects.contains(where: { Self.sameRect($0, r) }) { rects.append(r) }
      }
      return rects
    }

    private static func sameRect(_ a: NSRect, _ b: NSRect) -> Bool {
      abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
        && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, time: TimeInterval, number: Int) throws -> NSEvent {
      let clickCount = type == .mouseMoved ? 0 : 1
      let pressure: Float = (type == .leftMouseUp || type == .mouseMoved) ? 0 : 1
      let event = try XCTUnwrap(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: time,
        windowNumber: window.windowNumber, context: nil, eventNumber: number,
        clickCount: clickCount, pressure: pressure))
      try MacGalleryInteractionTests.require(
        event.window === window && event.windowNumber == window.windowNumber,
        "NSEvent not bound to test window")
      return event
    }

    private func keyEvent(
      _ type: NSEvent.EventType,
      characters: String,
      keyCode: UInt16,
      at point: NSPoint,
      time: TimeInterval
    ) throws -> NSEvent {
      let event = try XCTUnwrap(NSEvent.keyEvent(
        with: type, location: point, modifierFlags: [], timestamp: time,
        windowNumber: window.windowNumber, context: nil,
        characters: characters, charactersIgnoringModifiers: characters,
        isARepeat: false, keyCode: keyCode))
      try MacGalleryInteractionTests.require(
        event.window === window && event.windowNumber == window.windowNumber,
        "Key NSEvent not bound to test window")
      return event
    }
  }
}
