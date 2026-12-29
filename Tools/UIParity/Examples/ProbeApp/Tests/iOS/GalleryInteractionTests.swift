import Foundation
import XCTest

/// Real iOS Simulator interaction tests against `ProbeIOS` launched into `GallerySingleDemoView`
/// via `PARITY_GALLERY_DEMO` and `PARITY_GALLERY_APPEARANCE`.
///
/// All specimen IDs and status strings are derived directly from `GalleryCatalog`,
/// `GalleryValuesGroup`, `GalleryChoicesGroup`, `GalleryTextInputsGroup`, `GalleryContentGroup`,
/// `GalleryLayoutGroup`, `GalleryActionsGroup`, `GalleryNavigationGroup`,
/// `GalleryStateAndMotionGroup`, `GalleryCompositionGroup`, `GalleryButtonEventsGroup`,
/// and `GallerySingleDemoView` in `GalleryRenderer.swift`.
@MainActor
final class GalleryInteractionTests: XCTestCase {
  private static let launchTimeout: TimeInterval = 10
  private static let interactionTimeout: TimeInterval = 5
  private static let negativeWaitTimeout: TimeInterval = 1.0

  private struct DemoSession {
    let app: XCUIApplication
    let specimen: GallerySpecimen
    let appearance: GalleryAppearance
    let resetButton: XCUIElement
  }

  private struct SegmentedDemoSpec: Sendable {
    let pickerIdentifier, pickerLabel: String?
    let initialSegment, targetSegment, updatedStatus, initialInlineText, updatedInlineText: String
  }

  private struct EvidencePhase: Encodable, Sendable {
    let phase: String
    let status: String
    let screenshot: String
    let details: [String]
  }

  private struct InteractionEvidence: Encodable, Sendable {
    let schemaVersion: Int
    let runner: String
    let specimenID: String
    let appearance: String
    let controlKind: String
    let enabled: Bool
    let planIDs: [String]
    let phases: [EvidencePhase]
  }

  private enum InteractionPreconditionError: Error, CustomStringConvertible, Sendable {
    case missingSpecimen(String)
    case unexpectedSpecimenMetadata(String)
    case appDidNotReachForeground(String)
    case demoDidNotLoad(String)

    var description: String {
      switch self {
      case .missingSpecimen(let id):
        "Missing gallery specimen '\(id)' in GalleryCatalog."
      case .unexpectedSpecimenMetadata(let detail):
        "Unexpected gallery specimen metadata: \(detail)"
      case .appDidNotReachForeground(let id):
        "ProbeIOS did not reach foreground for specimen '\(id)'."
      case .demoDidNotLoad(let detail):
        "GallerySingleDemoView precondition failed: \(detail)"
      }
    }
  }

  // MARK: - Tests

  func testEnabledButtonActivatesOnceAndResets() async throws {
    let specimenID = "mobile.buttons.bordered.enabled"
    try await runDemo(specimenID: specimenID) { session in
      XCTAssertEqual(session.specimen.platform, .mobile)
      XCTAssertEqual(session.specimen.control.controlKind, "button")
      XCTAssertTrue(session.specimen.isEnabled)

      let initialStatus = session.app.staticTexts["Activations: 0"]
      XCTAssertTrue(
        initialStatus.waitForExistence(timeout: Self.interactionTimeout),
        "Expected initial button status 'Activations: 0' for \(specimenID)"
      )

      guard let button = try await waitForElement(timeout: .seconds(5), {
        resolveSpecimenButton(in: session.app, specimen: session.specimen)
      }) else {
        XCTFail("Missing enabled button control '\(session.specimen.title)' for \(specimenID)")
        return
      }
      XCTAssertTrue(button.isEnabled, "Expected \(specimenID) button to be enabled")
      XCTAssertTrue(button.isHittable, "Expected \(specimenID) button to be hittable")
      guard assertElementWithinAppBounds(button, in: session.app, description: "enabled button") else {
        return
      }

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "before")

      button.tap()

      let activatedStatus = session.app.staticTexts["Activations: 1"]
      XCTAssertTrue(
        activatedStatus.waitForExistence(timeout: Self.interactionTimeout),
        "Expected button status 'Activations: 1' after tapping \(specimenID) once"
      )
      XCTAssertFalse(
        session.app.staticTexts["Activations: 0"].exists,
        "Initial status 'Activations: 0' should be replaced after activation"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "after")

      guard try await tapReset(in: session) else { return }

      XCTAssertTrue(
        session.app.staticTexts["Activations: 0"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected button status 'Activations: 0' after tapping Reset for \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts["Activations: 1"].exists,
        "Activated status 'Activations: 1' should clear after Reset"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "reset")
    }
  }

  func testDisabledButtonIgnoresTap() async throws {
    let specimenID = "mobile.buttons.bordered.disabled"
    try await runDemo(specimenID: specimenID) { session in
      XCTAssertEqual(session.specimen.platform, .mobile)
      XCTAssertEqual(session.specimen.control.controlKind, "button")
      XCTAssertFalse(session.specimen.isEnabled)

      let disabledStatus = session.app.staticTexts["Disabled"]
      XCTAssertTrue(
        disabledStatus.waitForExistence(timeout: Self.interactionTimeout),
        "Expected initial status 'Disabled' for \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts["Activations: 1"].exists,
        "Disabled button should not display an activation count"
      )

      guard let button = try await waitForElement(timeout: .seconds(5), {
        resolveSpecimenButton(in: session.app, specimen: session.specimen)
      }) else {
        XCTFail("Missing disabled button control '\(session.specimen.title)' for \(specimenID)")
        return
      }
      XCTAssertFalse(button.isEnabled, "Expected \(specimenID) button to report isEnabled == false")
      guard assertElementWithinAppBounds(button, in: session.app, description: "disabled button") else {
        return
      }

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "before")

      if button.isHittable {
        button.tap()
      } else {
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      }

      XCTAssertFalse(
        session.app.staticTexts["Activations: 1"].waitForExistence(timeout: Self.negativeWaitTimeout),
        "Tapping disabled button \(specimenID) must not trigger activation"
      )
      XCTAssertTrue(
        session.app.staticTexts["Disabled"].exists,
        "Disabled status must remain 'Disabled' after tapping \(specimenID)"
      )
      XCTAssertFalse(
        button.isEnabled,
        "Disabled button \(specimenID) must remain disabled after tap attempt"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "after")

      guard try await tapReset(in: session) else { return }

      XCTAssertTrue(
        session.app.staticTexts["Disabled"].waitForExistence(timeout: Self.interactionTimeout),
        "Disabled status must remain 'Disabled' after Reset for \(specimenID)"
      )
      guard let refreshed = try await waitForElement(timeout: .seconds(5), {
        resolveSpecimenButton(in: session.app, specimen: session.specimen)
      }) else {
        XCTFail("Missing disabled button control after Reset for \(specimenID)")
        return
      }
      XCTAssertFalse(
        refreshed.isEnabled,
        "Disabled button \(specimenID) must remain disabled after Reset"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "reset")
    }
  }

  func testToggleSwitchesStateAndResets() async throws {
    let specimenID = "mobile.toggles.switch.unlabeled.off"
    try await runDemo(specimenID: specimenID) { session in
      XCTAssertEqual(session.specimen.platform, .mobile)
      XCTAssertEqual(session.specimen.control.controlKind, "toggle")
      XCTAssertEqual(session.specimen.control.initialIsOn, false)
      XCTAssertTrue(session.specimen.isEnabled)

      XCTAssertTrue(
        session.app.staticTexts["Value: Off"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected initial toggle status 'Value: Off' for \(specimenID)"
      )

      guard let toggleSwitch = try await waitForElement(timeout: .seconds(5), {
        resolveToggleSwitch(in: session.app, specimen: session.specimen)
      }) else {
        XCTFail("Missing switch control for \(specimenID)")
        return
      }
      XCTAssertTrue(toggleSwitch.isEnabled, "Expected \(specimenID) switch to be enabled")
      XCTAssertTrue(toggleSwitch.isHittable, "Expected \(specimenID) switch to be hittable")
      guard assertElementWithinAppBounds(toggleSwitch, in: session.app, description: "toggle switch") else {
        return
      }
      XCTAssertEqual(
        switchState(of: toggleSwitch),
        false,
        "Expected native switch value to start off for \(specimenID)"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "before")

      toggleSwitch.tap()

      XCTAssertTrue(
        session.app.staticTexts["Value: On"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected toggle status 'Value: On' after toggling \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts["Value: Off"].exists,
        "Initial status 'Value: Off' should be replaced after toggling on"
      )
      let switchedOn = try await waitUntil(timeout: .seconds(3)) {
        guard let refreshed = resolveToggleSwitch(in: session.app, specimen: session.specimen) else {
          return false
        }
        return switchState(of: refreshed) == true
      }
      XCTAssertTrue(switchedOn, "Expected native switch value to become on for \(specimenID)")

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "after")

      guard try await tapReset(in: session) else { return }

      XCTAssertTrue(
        session.app.staticTexts["Value: Off"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected toggle status 'Value: Off' after Reset for \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts["Value: On"].exists,
        "Status 'Value: On' should clear after Reset"
      )
      let resetOff = try await waitUntil(timeout: .seconds(3)) {
        guard let refreshed = resolveToggleSwitch(in: session.app, specimen: session.specimen) else {
          return false
        }
        return switchState(of: refreshed) == false
      }
      XCTAssertTrue(resetOff, "Expected native switch value to return to off after Reset")

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "reset")
    }
  }

  func testCustomStepperIncrementsValueAndResets() async throws {
    let specimenID = "mobile.values.stepper.custom"
    try await runDemo(specimenID: specimenID) { session in
      XCTAssertEqual(session.specimen.platform, .mobile)
      XCTAssertEqual(session.specimen.control.controlKind, "stepper")
      XCTAssertEqual(session.specimen.control.initialValueDescription, "Value: 100%")
      XCTAssertTrue(session.specimen.isEnabled)

      XCTAssertTrue(
        session.app.staticTexts["Value: 100%"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected initial stepper status 'Value: 100%' for \(specimenID)"
      )

      guard let incrementButton = try await waitForElement(timeout: .seconds(5), {
        resolveStepperIncrementButton(in: session.app, specimen: session.specimen)
      }) else {
        XCTFail("Missing stepper increment button for \(specimenID)")
        return
      }
      XCTAssertTrue(incrementButton.isEnabled, "Expected stepper increment button to be enabled")
      XCTAssertTrue(incrementButton.isHittable, "Expected stepper increment button to be hittable")
      guard assertElementWithinAppBounds(
        incrementButton,
        in: session.app,
        description: "stepper increment button"
      ) else {
        return
      }

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "before")

      incrementButton.tap()

      XCTAssertTrue(
        session.app.staticTexts["Value: 125%"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected stepper status 'Value: 125%' after incrementing \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts["Value: 100%"].exists,
        "Initial status 'Value: 100%' should update after incrementing"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "after")

      guard try await tapReset(in: session) else { return }

      XCTAssertTrue(
        session.app.staticTexts["Value: 100%"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected stepper status 'Value: 100%' after Reset for \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts["Value: 125%"].exists,
        "Incremented status 'Value: 125%' should clear after Reset"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "reset")
    }
  }

  func testTextFieldAcceptsTypedInputAndResets() async throws {
    let specimenID = "mobile.textInputs.textField.rounded.empty"
    let typedValue = "Alpha"
    let expectedAfterStatus = "Text: \"\(typedValue)\" (\(typedValue.count))"

    try await runDemo(specimenID: specimenID) { session in
      XCTAssertEqual(session.specimen.platform, .mobile)
      XCTAssertEqual(session.specimen.control.controlKind, "textField")
      XCTAssertEqual(session.specimen.control.initialValueDescription, "Empty")
      XCTAssertTrue(session.specimen.isEnabled)

      XCTAssertTrue(
        session.app.staticTexts["Empty"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected initial text input status 'Empty' for \(specimenID)"
      )

      guard let textField = try await waitForElement(timeout: .seconds(5), {
        resolveTextField(in: session.app, specimen: session.specimen)
      }) else {
        XCTFail("Missing text field control for \(specimenID)")
        return
      }
      XCTAssertTrue(textField.isEnabled, "Expected \(specimenID) text field to be enabled")
      XCTAssertTrue(textField.isHittable, "Expected \(specimenID) text field to be hittable")
      guard assertElementWithinAppBounds(textField, in: session.app, description: "text field") else {
        return
      }
      let initialFieldText = stringValue(of: textField)
      XCTAssertTrue(
        initialFieldText.isEmpty || initialFieldText == session.specimen.title,
        "Expected empty or prompt initial value for \(specimenID), got '\(initialFieldText)'"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "before")

      textField.tap()
      _ = session.app.keyboards.firstMatch.waitForExistence(timeout: 0.5)
      try await Task.sleep(for: .milliseconds(250))
      textField.typeText(typedValue)

      XCTAssertTrue(
        session.app.staticTexts[expectedAfterStatus].waitForExistence(timeout: Self.interactionTimeout),
        "Expected text input status '\(expectedAfterStatus)' after typing into \(specimenID)"
      )
      let nativeValueMatched = try await waitUntil(timeout: .seconds(3)) {
        guard let refreshed = resolveTextField(in: session.app, specimen: session.specimen) else {
          return false
        }
        return stringValue(of: refreshed) == typedValue
      }
      let actualNativeValue =
        resolveTextField(in: session.app, specimen: session.specimen).map { stringValue(of: $0) } ?? ""
      XCTAssertTrue(
        nativeValueMatched,
        "Expected native text field value '\(typedValue)', got '\(actualNativeValue)'"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "after")

      if !session.resetButton.isHittable {
        textField.typeText("\n")
        _ = try await waitUntil(timeout: .seconds(2)) {
          session.resetButton.isHittable
        }
      }
      guard try await tapReset(in: session) else { return }

      XCTAssertTrue(
        session.app.staticTexts["Empty"].waitForExistence(timeout: Self.interactionTimeout),
        "Expected text input status 'Empty' after Reset for \(specimenID)"
      )
      XCTAssertFalse(
        session.app.staticTexts[expectedAfterStatus].exists,
        "Typed status '\(expectedAfterStatus)' should clear after Reset"
      )
      let clearedNativeValue = try await waitUntil(timeout: .seconds(3)) {
        guard let refreshed = resolveTextField(in: session.app, specimen: session.specimen) else {
          return false
        }
        let current = stringValue(of: refreshed)
        return current.isEmpty || current == session.specimen.title
      }
      XCTAssertTrue(
        clearedNativeValue,
        "Expected native text field value to reset to empty or prompt after Reset"
      )

      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "reset")
    }
  }

  // MARK: - G15 Interactive Specimen Tests

  func testLandscapeWideReflowSwitchesViewportAndResets() async throws {
    let id = "mobile.layout.motion.landscapeWide"
    let initial = "Viewport: Portrait (Compact · 2 cols)", wide = "Viewport: Landscape (Wide · 4 cols)"
    @MainActor func tilesAligned(_ app: XCUIApplication, singleRow: Bool) -> Bool {
      let sp = matchingLabel("Sp", in: app.staticTexts), dr = matchingLabel("Dr", in: app.staticTexts)
      guard sp.exists && dr.exists else { return false }
      return singleRow ? abs(dr.frame.midY - sp.frame.midY) <= 4 : dr.frame.midY > sp.frame.midY + 4
    }
    try await runInteractiveDemo(specimenID: id, controlKind: "adaptiveLayout", initialStatus: initial) { s in
      assertTexts(["Port · 2C", "Compact", "Sp", "Dr"], in: s.app)
      XCTAssertTrue(tilesAligned(s.app, singleRow: false), "Expected 2-column portrait grid")
      return try await requireButton(in: s.app, specimenID: id, label: "Wide") != nil
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Wide", description: "Wide viewport toggle") else { return false }
      assertStatus(wide, replacing: initial, in: s.app)
      assertTexts(["Wide · 4C", "4 Col"], in: s.app)
      XCTAssertFalse(matchingLabel("Compact", in: s.app.staticTexts).exists)
      let tallButton = try await requireButton(in: s.app, specimenID: id, label: "Tall", timeout: .seconds(3))
      XCTAssertNotNil(tallButton)
      let singleRowReflow = try await waitUntil(timeout: .seconds(3)) { tilesAligned(s.app, singleRow: true) }
      XCTAssertTrue(singleRowReflow)
      return true
    } verifyReset: { s in
      assertStatus(initial, replacing: wide, in: s.app)
      assertTexts(["Port · 2C", "Compact"], in: s.app)
      let wideButton = try await requireButton(in: s.app, specimenID: id, label: "Wide", timeout: .seconds(3))
      XCTAssertNotNil(wideButton)
      let portraitReflow = try await waitUntil(timeout: .seconds(3)) { tilesAligned(s.app, singleRow: false) }
      XCTAssertTrue(portraitReflow)
    }
  }

  func testAutofillSubmitValidatesSchedulesAlertAndResets() async throws {
    let id = "mobile.composition.flows.form.autofillSubmit"
    let initial = "Form: Blank", failed = "Validation Failed: 4 errors"
    let autofilled = "Autofilled: Valid (0 errors)", scheduled = "Scheduled: Mobile UI Gallery 2.4 (High)"
    @MainActor func matchesForm(_ s: DemoSession, text expectedText: String?, audit: Bool) -> Bool {
      guard let f = resolveTextField(in: s.app, specimen: s.specimen),
            let t = resolveToggleSwitch(in: s.app, specimen: s.specimen) else { return false }
      let value = stringValue(of: f)
      return (expectedText.map { value == $0 } ?? (value.isEmpty || value == "Project Name")) && switchState(of: t) == audit
    }
    try await runInteractiveDemo(specimenID: id, controlKind: "flowForm", initialStatus: initial) { s in
      assertTexts(["Release Form"], in: s.app)
      guard try await waitUntil(timeout: .seconds(5), condition: { matchesForm(s, text: nil, audit: false) }),
            try await requireButton(in: s.app, specimenID: id, label: "Autofill Valid") != nil,
            try await requireButton(in: s.app, specimenID: id, label: "Validate & Schedule Release") != nil
      else { XCTFail("Missing initial form state for \(id)"); return false }
      return true
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Validate & Schedule Release", description: "Schedule (blank)") else { return false }
      assertStatus(failed, replacing: initial, in: s.app); assertTexts(["4 Need Attention"], in: s.app)
      XCTAssertFalse(matchingLabel("Release Scheduled", in: s.app.alerts).exists)
      guard try await tapButton(in: s.app, specimenID: id, label: "Autofill Valid", description: "Autofill Valid") else { return false }
      assertStatus(autofilled, replacing: failed, in: s.app)
      let filledForm = try await waitUntil(timeout: .seconds(3)) { matchesForm(s, text: "Mobile UI Gallery 2.4", audit: true) }
      XCTAssertTrue(filledForm)
      guard try await tapButton(in: s.app, specimenID: id, label: "Validate & Schedule Release", description: "Schedule (valid)") else { return false }
      let alert = matchingLabel("Release Scheduled", in: s.app.alerts)
      XCTAssertTrue(alert.waitForExistence(timeout: Self.interactionTimeout))
      XCTAssertTrue(matchingLabel("Mobile UI Gallery 2.4 is scheduled with High priority.", in: alert.staticTexts).waitForExistence(timeout: Self.interactionTimeout))
      guard try await tapControl(matchingLabel("OK", in: alert.buttons), in: s.app, description: "Release Scheduled OK button") else { return false }
      let alertDismissed = try await waitUntil(timeout: .seconds(3)) { !alert.exists }
      XCTAssertTrue(alertDismissed)
      assertStatus(scheduled, replacing: autofilled, in: s.app); assertTexts(["Validation Passed"], in: s.app)
      return true
    } verifyReset: { s in
      assertStatus(initial, replacing: scheduled, in: s.app); assertTexts(["Release Form"], in: s.app)
      XCTAssertFalse(matchingLabel("Validation Passed", in: s.app.staticTexts).exists)
      let clearedForm = try await waitUntil(timeout: .seconds(3)) { matchesForm(s, text: nil, audit: false) }
      XCTAssertTrue(clearedForm)
    }
  }

  /// Exercises the Zoom In button control on `mobile.stateAndMotion.gesture.dragPinch`
  /// (testing the scale button, not a two-finger pinch gesture).
  func testDragPinchZoomInButtonStepsScaleAndResets() async throws {
    let id = "mobile.stateAndMotion.gesture.dragPinch"
    let initial = "Offset: (0, 0) · Scale: 100%", zoomed = "Offset: (0, 0) · Scale: 120% (#1)"
    try await runInteractiveDemo(specimenID: id, controlKind: "gesture", initialStatus: initial) { s in
      assertTexts(["dx:0 100%"], in: s.app)
      let zoomOut = try await requireButton(in: s.app, specimenID: id, label: "Zoom Out")
      let resetCanvas = try await requireButton(in: s.app, specimenID: id, label: "Reset Canvas")
      XCTAssertNotNil(zoomOut); XCTAssertNotNil(resetCanvas)
      return try await requireButton(in: s.app, specimenID: id, label: "Zoom In") != nil
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Zoom In", description: "Zoom In button") else { return false }
      assertStatus(zoomed, replacing: initial, in: s.app); assertTexts(["dx:0 120%"], in: s.app)
      XCTAssertFalse(matchingLabel("dx:0 100%", in: s.app.staticTexts).exists)
      return true
    } verifyReset: { s in
      assertStatus(initial, replacing: zoomed, in: s.app); assertTexts(["dx:0 100%"], in: s.app)
      XCTAssertFalse(matchingLabel("dx:0 120%", in: s.app.staticTexts).exists)
    }
  }

  func testDragPinchOrbPressDragReboundsAndResets() async throws {
    let id = "mobile.stateAndMotion.gesture.dragPinch", initial = "Offset: (0, 0) · Scale: 100%"
    let drop1 = "Rebounded · Scale: 100% · Drops: 1", drop2 = "Rebounded · Scale: 100% · Drops: 2"
    try await runInteractiveDemo(specimenID: id, controlKind: "gesture", initialStatus: initial, screenshotSuffix: "drag") { s in
      assertTexts(["dx:0 100%"], in: s.app)
      return try await requireDragPinchOrb(in: s.app, specimenID: id) != nil
    } interactAndVerifyAfter: { s in
      guard let orb = try await requireDragPinchOrb(in: s.app, specimenID: id) else { return false }
      let restCenter = CGPoint(x: orb.frame.midX, y: orb.frame.midY)
      for (dir, prev, next) in [(CGFloat(1), initial, drop1), (CGFloat(-1), drop1, drop2)] {
        guard try await dragOrb(in: s.app, specimenID: id, direction: dir) else { return false }
        assertStatus(next, replacing: prev, in: s.app); assertTexts(["dx:0 100%"], in: s.app)
        let rebounded = try await waitUntil(timeout: .seconds(2)) {
          guard let cur = resolveDragPinchOrb(in: s.app, specimenID: id) else { return false }
          return abs(cur.frame.midX - restCenter.x) <= 4 && abs(cur.frame.midY - restCenter.y) <= 4
        }
        XCTAssertTrue(rebounded, "Expected Drag / Pinch orb to rebound to \(restCenter)")
      }
      return true
    } verifyReset: { s in
      assertStatus(initial, replacing: drop2, in: s.app); assertTexts(["dx:0 100%"], in: s.app)
      XCTAssertFalse(matchingLabel(drop1, in: s.app.staticTexts).exists)
    }
  }

  func testDragPinchOrbTwoFingerPinchClampsAndResets() async throws {
    let id = "mobile.stateAndMotion.gesture.dragPinch", initial = "Offset: (0, 0) · Scale: 100%"
    try await runInteractiveDemo(specimenID: id, controlKind: "gesture", initialStatus: initial, screenshotSuffix: "pinch") { s in
      assertTexts(["dx:0 100%"], in: s.app)
      return try await requireDragPinchOrb(in: s.app, specimenID: id) != nil
    } interactAndVerifyAfter: { s in
      guard try await pinchOrbToBound(in: s.app, specimenID: id, phase: "zoom-in", target: 160, scale: 2.2, velocity: 1.0),
            try await pinchOrbToBound(in: s.app, specimenID: id, phase: "zoom-out", target: 75, scale: 0.35, velocity: -1.0) else { return false }
      XCTAssertFalse(matchingLabel(initial, in: s.app.staticTexts).exists)
      XCTAssertFalse(matchingLabel("dx:0 100%", in: s.app.staticTexts).exists)
      return true
    } verifyReset: { s in
      XCTAssertTrue(matchingLabel(initial, in: s.app.staticTexts).waitForExistence(timeout: Self.interactionTimeout))
      assertTexts(["dx:0 100%"], in: s.app); XCTAssertEqual(currentScalePercent(in: s.app)?.percent, 100)
      XCTAssertFalse(matchingLabel("dx:0 75%", in: s.app.staticTexts).exists)
      XCTAssertFalse(s.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Scale: 75%")).firstMatch.exists)
    }
  }

  func testThemeAccentAndDensityUpdatesSelectionAndResets() async throws {
    let id = "mobile.composition.theme.accentDensity.interactive"
    let initial = "Accent: Blue (System Blue) · Density: Comfortable"
    let coral = "Accent: Coral (#F26657) · Density: Comfortable", compact = "Accent: Coral (#F26657) · Density: Compact"
    try await runInteractiveDemo(specimenID: id, controlKind: "themePanel", initialStatus: initial) { s in
      assertTexts(["System Blue", "Comfortable"], in: s.app)
      guard try await requireButton(in: s.app, specimenID: id, label: "Coral accent", identifier: "swatch:accent.coral") != nil,
            let picker = try await requirePicker(in: s.app, specimenID: id, identifier: "picker:Density", label: "Density") else { return false }
      XCTAssertTrue(matchingLabel("Comfort", in: picker.buttons).isSelected)
      return true
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Coral accent", identifier: "swatch:accent.coral", description: "Coral swatch"),
            let picker = try await requirePicker(in: s.app, specimenID: id, identifier: "picker:Density", label: "Density") else { return false }
      assertStatus(coral, replacing: initial, in: s.app); assertTexts(["#F26657"], in: s.app)
      guard try await selectSegment("Compact", in: picker, app: s.app, description: "Compact density") else { return false }
      assertStatus(compact, replacing: coral, in: s.app)
      XCTAssertFalse(matchingLabel("Comfortable", in: s.app.staticTexts).exists)
      return true
    } verifyReset: { s in
      assertStatus(initial, replacing: compact, in: s.app); assertTexts(["System Blue", "Comfortable"], in: s.app)
      XCTAssertFalse(matchingLabel("#F26657", in: s.app.staticTexts).exists)
      let comfortSelected = try await waitUntil(timeout: .seconds(3)) {
        guard let picker = resolveSegmentedControl(in: s.app, specimenID: id, identifier: "picker:Density", label: "Density") else { return false }
        return matchingLabel("Comfort", in: picker.buttons).isSelected
      }
      XCTAssertTrue(comfortSelected)
    }
  }

  func testThemeAppearanceOverrideSwitchesSchemeAndResets() async throws {
    try await runSegmentedSelectionDemo(specimenID: "mobile.composition.theme.appearance.overrideScheme", controlKind: "themePanel", initialStatus: "Appearance: System") { appearance in
      let host = appearance == .dark ? "Dark" : "Light", target = appearance == .dark ? "Light" : "Dark"
      return SegmentedDemoSpec(pickerIdentifier: "picker:Appearance", pickerLabel: "Appearance", initialSegment: "Sys", targetSegment: target, updatedStatus: "Appearance: \(target) · Effective: \(target)", initialInlineText: "Style: \(host) · System", updatedInlineText: "Style: \(target) · \(target)")
    }
  }

  func testAPIUsageDisclosureCollapsesRestoresAndResets() async throws {
    let id = "mobile.buttons.apiUsage.collapseAndFeedback"
    let initial = "Expanded · Snapshot API · Toggles: 0 · Taps: 0"
    let collapsed = "Collapsed · Snapshot API · Toggles: 1 · Taps: 0", restored = "Expanded · Snapshot API · Toggles: 2 · Taps: 0"
    try await runInteractiveDemo(specimenID: id, controlKind: "apiUsage", initialStatus: initial) { s in
      guard try await requireElement(description: "Swift API Usage", { resolveDisclosureControl(in: s.app, specimenID: id, label: "Swift API Usage") }) != nil,
            let snapshot = try await requireButton(in: s.app, specimenID: id, label: "Snapshot API") else { return false }
      return assertElementWithinAppBounds(snapshot, in: s.app, description: "Snapshot API button")
    } interactAndVerifyAfter: { s in
      guard try await tapDisclosure(in: s.app, specimenID: id, label: "Swift API Usage", description: "Swift API Usage (collapse)") else { return false }
      assertStatus(collapsed, replacing: initial, in: s.app)
      let snapshotHidden = try await waitUntil(timeout: .seconds(3)) { resolveControlButton(in: s.app, specimenID: id, label: "Snapshot API") == nil }
      XCTAssertTrue(snapshotHidden)
      return true
    } beforeReset: { s in
      guard try await tapDisclosure(in: s.app, specimenID: id, label: "Swift API Usage", description: "Swift API Usage (restore)") else { return false }
      assertStatus(restored, replacing: collapsed, in: s.app)
      guard let snapshot = try await requireButton(in: s.app, specimenID: id, label: "Snapshot API") else { return false }
      return assertElementWithinAppBounds(snapshot, in: s.app, description: "restored Snapshot API button")
    } verifyReset: { s in
      assertStatus(initial, replacing: restored, in: s.app)
      let resetSnapshot = try await requireButton(in: s.app, specimenID: id, label: "Snapshot API")
      XCTAssertNotNil(resetSnapshot)
    }
  }

  func testSegmentedModePickerSelectsOptionAndResets() async throws {
    let spec = SegmentedDemoSpec(pickerIdentifier: nil, pickerLabel: "Mode", initialSegment: "Std", targetSegment: "Custom", updatedStatus: "Selected: Custom (#1)", initialInlineText: "Mode: Std", updatedInlineText: "Mode: Custom")
    try await runSegmentedSelectionDemo(specimenID: "mobile.choices.picker.segmented.interactive", controlKind: "picker", initialStatus: "Selected: Std") { _ in spec }
  }

  // MARK: - Expanded Native Flow & Overlay Interaction Tests

  func testInteractiveListSwipeCompletesTaskAndResets() async throws {
    let id = "mobile.composition.flows.list.swipeActions"
    let initial = "Pinned: 1 · Done: 0 · Archived: 0"
    let completed = "Complete task-0 · Pinned: 1 · Done: 1 · Archived: 0"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "flowList",
      expectedPlanID: "mobile/flows/interactive-list/row/swipe-actions",
      initialStatus: initial
    ) { s in
      assertTexts(["1 Pin", "0 Done", "0 Arch", "Sheet contrast"], in: s.app)
      guard let row = try await requireElement(description: "swipe row task-0", {
        resolveSwipeRow(in: s.app, specimenID: id, rowIdentifier: "row:task-0", rowTitle: "Sheet contrast")
      }), assertElementWithinAppBounds(row, in: s.app, description: "swipe row task-0") else { return nil }
      return ["pills=1 Pin,0 Done,0 Arch", "row=Sheet contrast"]
    } interactAndVerifyAfter: { s in
      guard try await performLeadingSwipe(
        specimenID: id,
        rowIdentifier: "row:task-0",
        rowTitle: "Sheet contrast",
        expectedStatus: completed,
        actionLabel: "Complete",
        in: s.app
      ) else { return nil }
      assertStatus(completed, replacing: initial, in: s.app)
      assertTexts(["1 Pin", "1 Done", "0 Arch"], in: s.app)
      XCTAssertFalse(matchingLabel("0 Done", in: s.app.staticTexts).exists)
      let observed = matchingLabel(completed, in: s.app.staticTexts).label
      return (observed, ["pills=1 Pin,1 Done,0 Arch", "action=Complete"])
    } verifyReset: { s in
      assertStatus(initial, replacing: completed, in: s.app)
      assertTexts(["1 Pin", "0 Done", "0 Arch", "Sheet contrast"], in: s.app)
      XCTAssertFalse(matchingLabel("1 Done", in: s.app.staticTexts).exists)
      return ["pills=1 Pin,0 Done,0 Arch", "row=Sheet contrast"]
    }
  }

  func testQuickJumpNavigationPushesReturnsAndResets() async throws {
    let id = "mobile.navigation.catalog.quickJump"
    let initial = "Route: Catalog", pushedPickers = "Pushed: Pickers", pushedSheets = "Pushed: Sheets"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "navigationStack",
      expectedPlanID: "mobile/catalog/tab/quick-jump/push-detail",
      initialStatus: initial
    ) { s in
      guard try await requireButton(in: s.app, specimenID: id, label: "Buttons") != nil,
            try await requireButton(in: s.app, specimenID: id, label: "Pickers") != nil,
            try await requireButton(in: s.app, specimenID: id, label: "Sheets") != nil else { return nil }
      XCTAssertNil(resolveHittableButton(in: s.app, specimenID: id, label: "Back"))
      return ["chips=Buttons,Pickers,Sheets", "backVisible=false"]
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Pickers", description: "Pickers quick-jump chip") else { return nil }
      assertStatus(pushedPickers, replacing: initial, in: s.app)
      assertTexts(["Pickers"], in: s.app)
      let rootHidden = try await waitUntil(timeout: .seconds(3)) {
        resolveControlButton(in: s.app, specimenID: id, label: "Buttons") == nil
      }
      XCTAssertTrue(rootHidden, "Expected root quick-jump chips hidden after pushing Pickers")
      guard let backButton = try await requireElement(description: "Back button on Pickers destination", {
        resolveHittableButton(in: s.app, specimenID: id, label: "Back")
      }), try await tapControl(backButton, in: s.app, description: "Back button") else { return nil }
      assertStatus(initial, replacing: pushedPickers, in: s.app)
      guard try await requireButton(in: s.app, specimenID: id, label: "Buttons") != nil,
            try await tapButton(in: s.app, specimenID: id, label: "Sheets", description: "Sheets quick-jump chip") else { return nil }
      assertStatus(pushedSheets, replacing: initial, in: s.app)
      assertTexts(["Sheets"], in: s.app)
      let sheetsPushed = try await waitUntil(timeout: .seconds(3)) {
        resolveControlButton(in: s.app, specimenID: id, label: "Buttons") == nil
      }
      XCTAssertTrue(sheetsPushed, "Expected root quick-jump chips hidden after pushing Sheets")
      guard try await requireElement(description: "Back button on Sheets destination", {
        resolveHittableButton(in: s.app, specimenID: id, label: "Back")
      }) != nil else { return nil }
      let observed = matchingLabel(pushedSheets, in: s.app.staticTexts).label
      return (observed, ["pushed=Pickers", "returned=Route: Catalog", "finalPushed=Sheets"])
    } verifyReset: { s in
      assertStatus(initial, replacing: pushedSheets, in: s.app)
      guard try await requireButton(in: s.app, specimenID: id, label: "Buttons") != nil,
            try await requireButton(in: s.app, specimenID: id, label: "Pickers") != nil,
            try await requireButton(in: s.app, specimenID: id, label: "Sheets") != nil else { return nil }
      return ["chips=Buttons,Pickers,Sheets"]
    }
  }

  func testSubtaskInspectorTogglesBlockerVerifiesAndResets() async throws {
    let id = "mobile.composition.flows.subtask.editVerify"
    let initial = "Subtask: In Progress · Blocker"
    let clearedBlocker = "Subtask: In Progress · Normal"
    let verified = "Verified & Returned: Verify sheet detents · Cleared"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "flowInspector",
      expectedPlanID: "mobile/flows/subtask/inspector/edit-and-verify",
      initialStatus: initial
    ) { s in
      assertTexts(["Blocker"], in: s.app)
      XCTAssertFalse(matchingLabel("Normal", in: s.app.staticTexts).exists)
      guard let titleField = try await requireElement(description: "Subtask Title field", {
        resolveTextField(in: s.app, specimen: s.specimen)
      }), let blockerSwitch = try await requireElement(description: "Release Blocker switch", {
        resolveToggleSwitch(in: s.app, specimen: s.specimen)
      }), let verifyButton = try await requireButton(in: s.app, specimenID: id, label: "Mark Verified & Return") else { return nil }
      let titleText = stringValue(of: titleField)
      XCTAssertEqual(titleText, "Verify sheet detents")
      XCTAssertEqual(switchState(of: blockerSwitch), true)
      XCTAssertTrue(verifyButton.isEnabled)
      return ["title=\(titleText)", "blocker=true", "verifyEnabled=true"]
    } interactAndVerifyAfter: { s in
      guard let blockerSwitch = try await requireElement(description: "Release Blocker switch", {
        resolveToggleSwitch(in: s.app, specimen: s.specimen)
      }), try await flipSwitch(blockerSwitch, to: false, in: s.app, description: "Release Blocker switch") else { return nil }
      assertStatus(clearedBlocker, replacing: initial, in: s.app)
      assertTexts(["Normal"], in: s.app)
      XCTAssertFalse(matchingLabel("Blocker", in: s.app.staticTexts).exists)
      guard try await tapButton(in: s.app, specimenID: id, label: "Mark Verified & Return", description: "Mark Verified & Return button") else { return nil }
      assertStatus(verified, replacing: clearedBlocker, in: s.app)
      let disabledAfterVerify = try await waitUntil(timeout: .seconds(3)) {
        guard let button = resolveControlButton(in: s.app, specimenID: id, label: "Mark Verified & Return") else { return false }
        return !button.isEnabled
      }
      XCTAssertTrue(disabledAfterVerify, "Expected Mark Verified & Return button disabled after verification")
      let observed = matchingLabel(verified, in: s.app.staticTexts).label
      return (observed, ["blocker=false", "pill=Normal", "verifyEnabled=false"])
    } verifyReset: { s in
      assertStatus(initial, replacing: verified, in: s.app)
      assertTexts(["Blocker"], in: s.app)
      XCTAssertFalse(matchingLabel("Normal", in: s.app.staticTexts).exists)
      let blockerRestored = try await waitUntil(timeout: .seconds(3)) {
        guard let sw = resolveToggleSwitch(in: s.app, specimen: s.specimen) else { return false }
        return switchState(of: sw) == true
      }
      XCTAssertTrue(blockerRestored, "Expected Release Blocker switch restored to on after Reset")
      let verifyRestored = try await waitUntil(timeout: .seconds(3)) {
        resolveControlButton(in: s.app, specimenID: id, label: "Mark Verified & Return")?.isEnabled == true
      }
      XCTAssertTrue(verifyRestored, "Expected Mark Verified & Return button re-enabled after Reset")
      return ["blocker=true", "pill=Blocker", "verifyEnabled=true"]
    }
  }

  func testInspectorSheetConfiguresAppliesAndResets() async throws {
    let id = "mobile.composition.inspector.sheetDetents"
    let initial = "Sheet: Closed · Medium"
    let applied = "Applied: Sys · Coral · Compact · Opaque"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "sheet",
      expectedPlanID: "mobile/shared/inspector-sheet/sheet/configure-and-apply",
      initialStatus: initial
    ) { s in
      assertTexts(["Inspector", "Medium"], in: s.app)
      XCTAssertFalse(matchingLabel("Apply Settings", in: s.app.buttons).exists)
      guard try await requireButton(in: s.app, specimenID: id, label: "Open") != nil else { return nil }
      return ["detent=Medium", "sheetPresented=false"]
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Open", description: "Open Inspector Sheet button") else { return nil }
      let applyButton = matchingLabel("Apply Settings", in: s.app.buttons)
      XCTAssertTrue(applyButton.waitForExistence(timeout: Self.interactionTimeout), "Expected Inspector Sheet Apply Settings button")
      XCTAssertTrue(matchingLabel("Done", in: s.app.buttons).waitForExistence(timeout: Self.interactionTimeout), "Expected Inspector Sheet Done button")
      let coralButton = matchingLabel("Coral", in: s.app.buttons)
      guard coralButton.waitForExistence(timeout: Self.interactionTimeout),
            try await tapControl(coralButton, in: s.app, description: "Coral accent swatch in sheet") else { return nil }
      guard let compactSwitch = try await requireElement(description: "Compact Row Density switch", {
        resolveLabeledSwitch(in: s.app, label: "Compact Row Density")
      }), try await flipSwitch(compactSwitch, to: true, in: s.app, description: "Compact Row Density switch") else { return nil }
      guard let backdropSwitch = try await requireElement(description: "Translucent Sheet Backdrop switch", {
        resolveLabeledSwitch(in: s.app, label: "Translucent Sheet Backdrop")
      }), try await flipSwitch(backdropSwitch, to: false, in: s.app, description: "Translucent Sheet Backdrop switch") else { return nil }
      guard try await tapControl(applyButton, in: s.app, description: "Apply Settings button") else { return nil }
      let sheetDismissed = try await waitUntil(timeout: .seconds(3)) { !applyButton.exists }
      XCTAssertTrue(sheetDismissed, "Expected Inspector Sheet to dismiss after tapping Apply Settings")
      assertStatus(applied, replacing: initial, in: s.app)
      guard try await requireButton(in: s.app, specimenID: id, label: "Open") != nil else { return nil }
      let observed = matchingLabel(applied, in: s.app.staticTexts).label
      return (observed, ["accent=Coral", "compact=true", "backdrop=false", "sheetDismissed=true"])
    } verifyReset: { s in
      assertStatus(initial, replacing: applied, in: s.app)
      assertTexts(["Inspector", "Medium"], in: s.app)
      XCTAssertFalse(matchingLabel("Apply Settings", in: s.app.buttons).exists)
      return ["detent=Medium", "sheetPresented=false"]
    }
  }

  func testCatalogSearchFiltersLiveAndResets() async throws {
    let id = "mobile.content.catalogSearch.filtered"
    let initial = "Query: empty · 13 items (6 cats)"
    let query = "Picker"
    let filtered = "Query: \"Picker\" · 4 items (1 cat)"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "catalogSearch",
      expectedPlanID: "mobile/catalog/tab/search/filtered",
      initialStatus: initial
    ) { s in
      assertTexts(["Catalog · 13", "Buttons & Styles", "Menus & ControlGroup"], in: s.app)
      XCTAssertFalse(matchingLabel("Clear Search", in: s.app.buttons).exists)
      guard let field = try await requireElement(description: "Catalog search field", {
        resolveTextField(in: s.app, specimen: s.specimen)
      }), assertElementWithinAppBounds(field, in: s.app, description: "Catalog search field") else { return nil }
      XCTAssertTrue(field.isEnabled && field.isHittable)
      let raw = stringValue(of: field)
      XCTAssertTrue(raw.isEmpty || raw == "Search…", "Expected empty or prompt search field, got '\(raw)'")
      return ["header=Catalog · 13", "clearVisible=false"]
    } interactAndVerifyAfter: { s in
      guard let field = try await requireElement(description: "Catalog search field", {
        resolveTextField(in: s.app, specimen: s.specimen)
      }), assertElementWithinAppBounds(field, in: s.app, description: "Catalog search field") else { return nil }
      field.tap()
      _ = s.app.keyboards.firstMatch.waitForExistence(timeout: 0.5)
      try await Task.sleep(for: .milliseconds(250))
      field.typeText(query)
      assertStatus(filtered, replacing: initial, in: s.app)
      assertTexts(["Selection & Pickers · 4", "Toggles & Switches", "Sliders & Steppers"], in: s.app)
      XCTAssertFalse(matchingLabel("Catalog · 13", in: s.app.staticTexts).exists)
      XCTAssertFalse(matchingLabel("Buttons & Styles", in: s.app.staticTexts).exists)
      XCTAssertTrue(matchingLabel("Clear Search", in: s.app.buttons).waitForExistence(timeout: Self.interactionTimeout))
      let nativeMatched = try await waitUntil(timeout: .seconds(3)) {
        resolveTextField(in: s.app, specimen: s.specimen).map { stringValue(of: $0) == query } ?? false
      }
      XCTAssertTrue(nativeMatched, "Expected search field value '\(query)'")
      let observed = matchingLabel(filtered, in: s.app.staticTexts).label
      return (observed, ["header=Selection & Pickers · 4", "query=\(query)", "clearVisible=true"])
    } beforeReset: { s in
      if !s.resetButton.isHittable, let field = resolveTextField(in: s.app, specimen: s.specimen) {
        field.typeText("\n")
        _ = try await waitUntil(timeout: .seconds(2)) { s.resetButton.isHittable }
      }
      return true
    } verifyReset: { s in
      assertStatus(initial, replacing: filtered, in: s.app)
      assertTexts(["Catalog · 13", "Buttons & Styles", "Menus & ControlGroup"], in: s.app)
      XCTAssertFalse(matchingLabel("Selection & Pickers · 4", in: s.app.staticTexts).exists)
      XCTAssertFalse(matchingLabel("Clear Search", in: s.app.buttons).exists)
      let clearedField = try await waitUntil(timeout: .seconds(3)) {
        guard let field = resolveTextField(in: s.app, specimen: s.specimen) else { return false }
        let current = stringValue(of: field)
        return current.isEmpty || current == "Search…"
      }
      XCTAssertTrue(clearedField, "Expected search field cleared after Reset")
      return ["header=Catalog · 13", "clearVisible=false"]
    }
  }

  func testRoleMenuSelectsDestructiveActionAndResets() async throws {
    let id = "mobile.actions.menu.role.default"
    let initial = "Role: Editor", updated = "Role: Viewer (#1)"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "menu",
      expectedPlanID: "mobile/catalog/menus/role-menu/open-and-select",
      initialStatus: initial
    ) { s in
      guard let trigger = try await requireElement(description: "Role menu trigger", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Role: Editor")
      }), assertElementWithinAppBounds(trigger, in: s.app, description: "Role menu trigger") else { return nil }
      XCTAssertFalse(matchingLabel("Revoke Access", in: s.app.buttons).exists)
      return ["trigger=\(trigger.label)", "menuOpen=false"]
    } interactAndVerifyAfter: { s in
      guard let trigger = try await requireElement(description: "Role menu trigger", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Role: Editor")
      }), try await tapControl(trigger, in: s.app, description: "Role menu trigger") else { return nil }
      XCTAssertTrue(matchingLabel("Reviewer", in: s.app.buttons).waitForExistence(timeout: Self.interactionTimeout), "Expected Reviewer menu item")
      let revokeItem = matchingLabel("Revoke Access", in: s.app.buttons)
      XCTAssertTrue(revokeItem.waitForExistence(timeout: Self.interactionTimeout), "Expected destructive Revoke Access menu item")
      guard try await tapControl(revokeItem, in: s.app, description: "Revoke Access menu item") else { return nil }
      let menuDismissed = try await waitUntil(timeout: .seconds(3)) { !revokeItem.exists }
      XCTAssertTrue(menuDismissed, "Expected Role menu to dismiss after selecting Revoke Access")
      assertStatus(updated, replacing: initial, in: s.app)
      guard let updatedTrigger = try await requireElement(description: "updated Role: Viewer trigger", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Role: Viewer")
      }) else { return nil }
      let observed = matchingLabel(updated, in: s.app.staticTexts).label
      return (observed, ["selected=Revoke Access", "trigger=\(updatedTrigger.label)"])
    } verifyReset: { s in
      assertStatus(initial, replacing: updated, in: s.app)
      guard let restoredTrigger = try await requireElement(description: "restored Role: Editor trigger", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Role: Editor")
      }) else { return nil }
      return ["trigger=\(restoredTrigger.label)"]
    }
  }

  func testQualitySliderDragsCommitsAndResets() async throws {
    let id = "mobile.values.slider.quality.interactive"
    let initial = "Live: 60 fps · Committed: 60 fps (#0)"
    let statusFor: (Int) -> String = { "Live: \($0) fps · Committed: \($0) fps (#1)" }
    var stepped = 0
    var updated = ""
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "slider",
      expectedPlanID: "mobile/catalog/sliders/controls/adjust",
      initialStatus: initial
    ) { s in
      assertTexts(["Live 60 fps", "Set 60"], in: s.app)
      guard let slider = try await requireElement(description: "Quality slider", {
        resolveStageElement(in: s.app, specimenID: id) { $0.sliders }
      }), try await requireHittable(slider, in: s.app, description: "Quality slider") else {
        return nil
      }
      return ["inline=Live 60 fps,Set 60", "value=\(stringValue(of: slider))"]
    } interactAndVerifyAfter: { s in
      guard let slider = try await requireElement(description: "Quality slider", {
        resolveStageElement(in: s.app, specimenID: id) { $0.sliders }
      }), try await dragSlider(
        slider,
        in: s.app,
        from: 1.0 / 3.0,
        to: 1.05,
        description: "Quality slider"
      ) else {
        return nil
      }
      try await expectUntil("Expected Quality slider release commit at 90 or 120 fps (#1)") {
        [120, 90].contains { matchingLabel(statusFor($0), in: s.app.staticTexts).exists }
      }
      guard let v = [120, 90].first(where: {
        matchingLabel(statusFor($0), in: s.app.staticTexts).exists
      }) else {
        return nil
      }
      stepped = v
      updated = statusFor(v)
      assertStatus(updated, replacing: initial, in: s.app)
      assertTexts(["Live \(v) fps", "Set \(v)"], in: s.app)
      XCTAssertFalse(matchingLabel("Live 60 fps", in: s.app.staticTexts).exists)
      XCTAssertFalse(matchingLabel("Set 60", in: s.app.staticTexts).exists)
      return (updated, ["committed=\(v) fps", "inline=Live \(v) fps,Set \(v)"])
    } verifyReset: { s in
      assertStatus(initial, replacing: updated, in: s.app)
      assertTexts(["Live 60 fps", "Set 60"], in: s.app)
      XCTAssertFalse(matchingLabel("Live \(stepped) fps", in: s.app.staticTexts).exists)
      XCTAssertFalse(matchingLabel("Set \(stepped)", in: s.app.staticTexts).exists)
      return ["inline=Live 60 fps,Set 60"]
    }
  }

  func testProgressSliderDragsUpdatesProgressAndResets() async throws {
    let id = "mobile.values.progress.slider.interactive"
    let initial = "Progress: 72% · Idle"
    var updatedPct = 0
    var updated = ""
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "progress",
      expectedPlanID: "mobile/catalog/progress/slider/adjust-progress",
      initialStatus: initial
    ) { s in
      assertTexts(["Upload", "72%"], in: s.app)
      guard let slider = try await requireElement(description: "Archive Upload slider", {
        resolveStageElement(in: s.app, specimenID: id) { $0.sliders }
      }), let bar = try await requireElement(description: "Archive Upload progress bar", {
        resolveStageElement(in: s.app, specimenID: id) { $0.progressIndicators }
      }), try await requireHittable(slider, in: s.app, description: "Archive Upload slider"),
        assertElementWithinAppBounds(bar, in: s.app, description: "Archive Upload progress bar")
      else {
        return nil
      }
      XCTAssertEqual(percentValue(of: bar), 72, "Expected initial progress bar at 72%")
      return ["inline=Upload,72%", "progress=72%"]
    } interactAndVerifyAfter: { s in
      guard let slider = try await requireElement(description: "Archive Upload slider", {
        resolveStageElement(in: s.app, specimenID: id) { $0.sliders }
      }), try await dragSlider(
        slider,
        in: s.app,
        from: 0.72,
        to: 0.12,
        description: "Archive Upload slider"
      ) else {
        return nil
      }
      let statusEl = s.app.staticTexts.matching(
        NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Progress: ", "Commit #1")
      ).firstMatch
      XCTAssertTrue(
        statusEl.waitForExistence(timeout: Self.interactionTimeout),
        "Expected committed progress status"
      )
      guard statusEl.exists, let pct = parsePercent(in: statusEl.label) else {
        XCTFail("Unparseable progress status '\(statusEl.label)'")
        return nil
      }
      XCTAssertTrue((0..<60).contains(pct), "Expected dragged progress below 60%, got \(pct)%")
      updatedPct = pct
      updated = statusEl.label
      assertStatus(updated, replacing: initial, in: s.app)
      assertTexts(["Upload", "\(pct)%"], in: s.app)
      XCTAssertFalse(matchingLabel("72%", in: s.app.staticTexts).exists)
      try await expectUntil("Expected ProgressView synced to \(pct)%") {
        resolveStageElement(in: s.app, specimenID: id) { $0.progressIndicators }
          .flatMap { percentValue(of: $0) }
          .map { abs($0 - pct) <= 1 } ?? false
      }
      return (updated, ["inline=Upload,\(pct)%", "progress=\(pct)%"])
    } verifyReset: { s in
      assertStatus(initial, replacing: updated, in: s.app)
      assertTexts(["Upload", "72%"], in: s.app)
      XCTAssertFalse(matchingLabel("\(updatedPct)%", in: s.app.staticTexts).exists)
      try await expectUntil("Expected ProgressView reset to 72%") {
        resolveStageElement(in: s.app, specimenID: id) { $0.progressIndicators }
          .flatMap { percentValue(of: $0) }
          .map { abs($0 - 72) <= 1 } ?? false
      }
      return ["inline=Upload,72%", "progress=72%"]
    }
  }

  func testRootTabsSwitchTabsAndResets() async throws {
    let id = "mobile.navigation.root.tabsSwitch"
    let initial = "Tab: Cat"
    let flowStatus = "Tab: Flow"
    let motionStatus = "Tab: Mot"
    let themeStatus = "Tab: Thm"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "tabView",
      expectedPlanID: "mobile/root/tabs/switch-tab",
      initialStatus: initial
    ) { s in
      assertTexts(["Catalog"], in: s.app)
      guard let tabBar = try await requireElement(description: "root tab bar", {
        resolveStageElement(in: s.app, specimenID: id) { $0.tabBars }
      }), assertElementWithinAppBounds(tabBar, in: s.app, description: "root tab bar") else {
        return nil
      }
      for title in ["Cat", "Flow", "Mot", "Thm"] {
        XCTAssertTrue(
          matchingLabel(title, in: tabBar.buttons).waitForExistence(timeout: Self.interactionTimeout),
          "Expected tab button '\(title)'"
        )
      }
      XCTAssertTrue(matchingLabel("Cat", in: tabBar.buttons).isSelected)
      XCTAssertFalse(matchingLabel("Flow", in: tabBar.buttons).isSelected)
      XCTAssertFalse(matchingLabel("Mot", in: tabBar.buttons).isSelected)
      XCTAssertFalse(matchingLabel("Thm", in: tabBar.buttons).isSelected)
      return ["tabs=Cat,Flow,Mot,Thm", "selected=Cat", "page=Catalog"]
    } interactAndVerifyAfter: { s in
      let transitions: [(tab: String, page: String, prevTab: String, prevPage: String, status: String, prevStatus: String)] = [
        ("Flow", "Flows", "Cat", "Catalog", flowStatus, initial),
        ("Mot", "Motion", "Flow", "Flows", motionStatus, flowStatus),
        ("Thm", "Theme", "Mot", "Motion", themeStatus, motionStatus),
      ]
      for step in transitions {
        guard let tabBar = try await requireElement(description: "root tab bar", {
          resolveStageElement(in: s.app, specimenID: id) { $0.tabBars }
        }) else {
          return nil
        }
        let button = matchingLabel(step.tab, in: tabBar.buttons)
        guard try await tapControl(button, in: s.app, description: "\(step.tab) tab button") else {
          return nil
        }
        assertStatus(step.status, replacing: step.prevStatus, in: s.app)
        assertTexts([step.page], in: s.app)
        XCTAssertFalse(matchingLabel(step.prevPage, in: s.app.staticTexts).exists)
        try await expectUntil("Expected \(step.tab) tab selected") {
          resolveStageElement(in: s.app, specimenID: id) { $0.tabBars }.map {
            matchingLabel(step.tab, in: $0.buttons).isSelected
              && !matchingLabel(step.prevTab, in: $0.buttons).isSelected
          } ?? false
        }
      }
      return (themeStatus, ["visited=Flow,Mot,Thm", "selected=Thm", "page=Theme"])
    } verifyReset: { s in
      assertStatus(initial, replacing: themeStatus, in: s.app)
      assertTexts(["Catalog"], in: s.app)
      XCTAssertFalse(matchingLabel("Theme", in: s.app.staticTexts).exists)
      try await expectUntil("Expected Cat tab selected after Reset") {
        resolveStageElement(in: s.app, specimenID: id) { $0.tabBars }.map {
          matchingLabel("Cat", in: $0.buttons).isSelected
            && !matchingLabel("Thm", in: $0.buttons).isSelected
        } ?? false
      }
      return ["selected=Cat", "page=Catalog"]
    }
  }

  func testInlineChannelPickerScrollsSelectsAndResets() async throws {
    let id = "mobile.choices.picker.inline.interactive"
    let initial = "Selected: Beta"
    let updated = "Selected: Stable (#1)"
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "picker",
      expectedPlanID: "mobile/catalog/pickers/controls/select-options",
      initialStatus: initial
    ) { s in
      guard let wheel = try await requireElement(description: "inline Channel picker wheel", {
        resolveStageElement(in: s.app, specimenID: id) { $0.pickerWheels }
      }), try await requireHittable(wheel, in: s.app, description: "inline Channel picker wheel") else {
        return nil
      }
      let raw = stringValue(of: wheel)
      XCTAssertTrue(raw.hasPrefix("Beta"), "Expected initial wheel 'Beta', got '\(raw)'")
      return ["wheel=\(raw)"]
    } interactAndVerifyAfter: { s in
      guard let wheel = try await requireElement(description: "inline Channel picker wheel", {
        resolveStageElement(in: s.app, specimenID: id) { $0.pickerWheels }
      }), try await scrollPickerWheelToNextRow(
        wheel,
        specimenID: id,
        expectedStatus: updated,
        in: s.app
      ) else {
        return nil
      }
      assertStatus(updated, replacing: initial, in: s.app)
      try await expectUntil("Expected inline picker wheel value 'Stable'") {
        resolveStageElement(in: s.app, specimenID: id) { $0.pickerWheels }
          .map { stringValue(of: $0).hasPrefix("Stable") } ?? false
      }
      let current = resolveStageElement(in: s.app, specimenID: id) { $0.pickerWheels }
        .map { stringValue(of: $0) } ?? ""
      return (updated, ["wheel=\(current)"])
    } verifyReset: { s in
      assertStatus(initial, replacing: updated, in: s.app)
      try await expectUntil("Expected inline picker wheel value 'Beta' after Reset") {
        resolveStageElement(in: s.app, specimenID: id) { $0.pickerWheels }
          .map { stringValue(of: $0).hasPrefix("Beta") } ?? false
      }
      let current = resolveStageElement(in: s.app, specimenID: id) { $0.pickerWheels }
        .map { stringValue(of: $0) } ?? ""
      return ["wheel=\(current)"]
    }
  }

  func testHeroCompactExpandsAndResets() async throws {
    let id = "mobile.stateAndMotion.motion.heroCompact"
    let initial = "Hero: Compact"
    let expanded = "Hero: Expanded"
    let subtitle = "Spring 0.42s · ζ 0.76"
    @MainActor func hasExpandedSubtitle(_ app: XCUIApplication) -> Bool {
      let inCard = resolveMenuTriggerButton(in: app, specimenID: id, expectedPrefix: "Matched Hero")?
        .label.contains(subtitle) == true
      return inCard || matchingLabel(subtitle, in: app.staticTexts).exists
    }
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "animation",
      expectedPlanID: "mobile/motion/hero-card/expanded",
      initialStatus: initial
    ) { s in
      guard let card = try await requireElement(description: "Matched Hero card", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Matched Hero")
      }), try await requireHittable(card, in: s.app, description: "Matched Hero card") else {
        return nil
      }
      XCTAssertFalse(hasExpandedSubtitle(s.app))
      return ["label=\(card.label)", "subtitle=false"]
    } interactAndVerifyAfter: { s in
      guard let card = try await requireElement(description: "Matched Hero card", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Matched Hero")
      }), try await tapControl(card, in: s.app, description: "Matched Hero card (expand)") else {
        return nil
      }
      assertStatus(expanded, replacing: initial, in: s.app)
      try await expectUntil("Expected expanded hero subtitle '\(subtitle)'") {
        hasExpandedSubtitle(s.app)
      }

      guard let expandedCard = try await requireElement(description: "Matched Hero card", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Matched Hero")
      }), try await tapControl(expandedCard, in: s.app, description: "Matched Hero card (collapse)") else {
        return nil
      }
      assertStatus(initial, replacing: expanded, in: s.app)
      try await expectUntil("Expected hero subtitle to clear on collapse") {
        !hasExpandedSubtitle(s.app)
      }

      guard let collapsedCard = try await requireElement(description: "Matched Hero card", {
        resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Matched Hero")
      }), try await tapControl(collapsedCard, in: s.app, description: "Matched Hero card (re-expand)") else {
        return nil
      }
      assertStatus(expanded, replacing: initial, in: s.app)
      try await expectUntil("Expected expanded hero subtitle '\(subtitle)' on re-expand") {
        hasExpandedSubtitle(s.app)
      }
      try await Task.sleep(for: .milliseconds(450))
      return (expanded, ["roundTrip=Compact->Expanded->Compact->Expanded", "subtitle=true"])
    } verifyReset: { s in
      assertStatus(initial, replacing: expanded, in: s.app)
      try await expectUntil("Expected hero subtitle cleared after Reset") {
        !hasExpandedSubtitle(s.app)
          && resolveMenuTriggerButton(in: s.app, specimenID: id, expectedPrefix: "Matched Hero") != nil
      }
      return ["subtitle=false"]
    }
  }

  func testFormControlsIconsToggleHidesIconsAndResets() async throws {
    let id = "mobile.content.formControls.iconsOff"
    let initial = "Icons: On · Label"
    let iconsOff = "Icons: Off · Plain Text"
    @MainActor func hasFormControlsRow(_ app: XCUIApplication) -> Bool {
      if matchingLabel("Concurrency", in: app.staticTexts).exists
        && matchingLabel("Swift 6", in: app.staticTexts).exists {
        return true
      }
      let concurrencyElements = app.descendants(matching: .any)
        .matching(NSPredicate(format: "label CONTAINS %@", "Concurrency"))
        .allElementsBoundByIndex
      return concurrencyElements.contains {
        $0.exists && ($0.label.contains("Swift 6") || stringValue(of: $0) == "Swift 6")
      }
    }
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "labeledContent",
      expectedPlanID: "mobile/catalog/form-controls/inspector/icons-off",
      initialStatus: initial
    ) { s in
      assertTexts(["Icons"], in: s.app)
      try await expectUntil("Expected Concurrency / Swift 6 LabeledContent row") {
        hasFormControlsRow(s.app)
      }
      guard let iconsSwitch = try await requireElement(description: "Icons switch", {
        resolveLabeledOrStageSwitch(in: s.app, specimen: s.specimen, label: "Icons")
      }), try await requireHittable(iconsSwitch, in: s.app, description: "Icons switch") else {
        return nil
      }
      XCTAssertEqual(switchState(of: iconsSwitch), true, "Expected Icons switch initially on")
      return ["icons=true", "row=Concurrency/Swift 6"]
    } interactAndVerifyAfter: { s in
      guard let iconsSwitch = try await requireElement(description: "Icons switch", {
        resolveLabeledOrStageSwitch(in: s.app, specimen: s.specimen, label: "Icons")
      }), try await flipSwitch(iconsSwitch, to: false, in: s.app, description: "Icons switch") else {
        return nil
      }
      assertStatus(iconsOff, replacing: initial, in: s.app)
      assertTexts(["Icons"], in: s.app)
      try await expectUntil("Expected Concurrency / Swift 6 row after turning Icons off") {
        hasFormControlsRow(s.app)
      }
      let observed = matchingLabel(iconsOff, in: s.app.staticTexts).label
      return (observed, ["icons=false", "row=Concurrency/Swift 6"])
    } verifyReset: { s in
      assertStatus(initial, replacing: iconsOff, in: s.app)
      assertTexts(["Icons"], in: s.app)
      try await expectUntil("Expected Concurrency / Swift 6 row after Reset") {
        hasFormControlsRow(s.app)
      }
      try await expectUntil("Expected Icons switch restored to on after Reset") {
        resolveLabeledOrStageSwitch(in: s.app, specimen: s.specimen, label: "Icons")
          .flatMap { switchState(of: $0) } == true
      }
      return ["icons=true", "row=Concurrency/Swift 6"]
    }
  }

  func testBadgesIconsToggleHidesIconsAndResets() async throws {
    let id = "mobile.content.badges.iconsOff"
    let initial = "Icons: On (3 pills)"
    let iconsOff = "Icons: Off (text only)"
    var beforeGap: CGFloat = 0
    @MainActor func badgePillGap(_ app: XCUIApplication) -> CGFloat? {
      let verified = matchingLabel("Verified", in: app.staticTexts)
      let beta = matchingLabel("Beta", in: app.staticTexts)
      guard verified.exists && beta.exists,
            !verified.frame.isEmpty && !beta.frame.isEmpty,
            abs(beta.frame.midY - verified.frame.midY) <= 4 else { return nil }
      return beta.frame.minX - verified.frame.maxX
    }
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "badge",
      expectedPlanID: "mobile/catalog/badges/inspector/icons-off",
      initialStatus: initial
    ) { s in
      assertTexts(["Icons", "Verified", "Beta", "3 Warnings"], in: s.app)
      guard let iconsSwitch = try await requireElement(description: "Icons switch", {
        resolveLabeledOrStageSwitch(in: s.app, specimen: s.specimen, label: "Icons")
      }), try await requireHittable(iconsSwitch, in: s.app, description: "Icons switch") else {
        return nil
      }
      XCTAssertEqual(switchState(of: iconsSwitch), true, "Expected Icons switch initially on")
      guard let gap = badgePillGap(s.app) else {
        XCTFail("Expected Verified and Beta pills on the same row for \(id)")
        return nil
      }
      XCTAssertGreaterThan(gap, 0, "Expected Beta pill positioned to the right of Verified")
      beforeGap = gap
      return ["icons=true", "pills=Verified,Beta,3 Warnings", "gap=\(Int(gap.rounded()))pt"]
    } interactAndVerifyAfter: { s in
      guard let iconsSwitch = try await requireElement(description: "Icons switch", {
        resolveLabeledOrStageSwitch(in: s.app, specimen: s.specimen, label: "Icons")
      }), try await flipSwitch(iconsSwitch, to: false, in: s.app, description: "Icons switch") else {
        return nil
      }
      assertStatus(iconsOff, replacing: initial, in: s.app)
      assertTexts(["Icons", "Verified", "Beta", "3 Warnings"], in: s.app)
      try await expectUntil("Expected Beta pill text to shift closer to Verified after hiding icons") {
        badgePillGap(s.app).map { $0 > 0 && beforeGap - $0 >= 4 } ?? false
      }
      let afterGap = badgePillGap(s.app) ?? 0
      let observed = matchingLabel(iconsOff, in: s.app.staticTexts).label
      return (observed, ["icons=false", "pills=Verified,Beta,3 Warnings", "gap=\(Int(afterGap.rounded()))pt"])
    } verifyReset: { s in
      assertStatus(initial, replacing: iconsOff, in: s.app)
      assertTexts(["Icons", "Verified", "Beta", "3 Warnings"], in: s.app)
      try await expectUntil("Expected Icons switch restored to on after Reset") {
        resolveLabeledOrStageSwitch(in: s.app, specimen: s.specimen, label: "Icons")
          .flatMap { switchState(of: $0) } == true
      }
      try await expectUntil("Expected Beta pill gap restored after Reset") {
        badgePillGap(s.app).map { abs($0 - beforeGap) <= 2 } ?? false
      }
      let resetGap = badgePillGap(s.app) ?? 0
      return ["icons=true", "pills=Verified,Beta,3 Warnings", "gap=\(Int(resetGap.rounded()))pt"]
    }
  }

  func testLazyVGridCompactReflowTogglesColumnsAndResets() async throws {
    let id = "mobile.layout.lazyVGrid.compactReflow"
    let initial = "Grid: Regular · Portrait (2 cols)"
    let compactPortrait = "Grid: Compact · Portrait (3 cols)"
    let compactWide = "Grid: Compact · Wide (4 cols)"
    @MainActor func matchesColumns(_ app: XCUIApplication, _ columns: Int) -> Bool {
      let a = matchingLabel("A", in: app.staticTexts)
      let b = matchingLabel("B", in: app.staticTexts)
      let c = matchingLabel("C", in: app.staticTexts)
      let d = matchingLabel("D", in: app.staticTexts)
      guard a.exists && b.exists && c.exists && d.exists else { return false }
      let sameRow: (XCUIElement, XCUIElement) -> Bool = { abs($0.frame.midY - $1.frame.midY) <= 4 }
      let below: (XCUIElement, XCUIElement) -> Bool = { $0.frame.midY > $1.frame.midY + 4 }
      switch columns {
      case 2:
        return sameRow(a, b) && b.frame.midX > a.frame.midX
          && below(c, a) && sameRow(c, d) && d.frame.midX > c.frame.midX
      case 3:
        return sameRow(a, b) && sameRow(a, c)
          && b.frame.midX > a.frame.midX && c.frame.midX > b.frame.midX
          && below(d, a)
      case 4:
        return sameRow(a, b) && sameRow(a, c) && sameRow(a, d)
          && b.frame.midX > a.frame.midX && c.frame.midX > b.frame.midX && d.frame.midX > c.frame.midX
      default:
        return false
      }
    }
    try await runEvidencedDemo(
      specimenID: id,
      controlKind: "lazyVGrid",
      expectedPlanID: "mobile/catalog/grids/inspector/compact-reflow",
      initialStatus: initial
    ) { s in
      assertTexts(["2C", "A", "B", "C", "D"], in: s.app)
      guard try await requireButton(in: s.app, specimenID: id, label: "Compact") != nil,
            try await requireButton(in: s.app, specimenID: id, label: "Wide") != nil else {
        return nil
      }
      try await expectUntil("Expected initial 2-column grid layout") {
        matchesColumns(s.app, 2)
      }
      return ["badge=2C", "columns=2"]
    } interactAndVerifyAfter: { s in
      guard try await tapButton(in: s.app, specimenID: id, label: "Compact", description: "Compact chip toggle") else {
        return nil
      }
      assertStatus(compactPortrait, replacing: initial, in: s.app)
      assertTexts(["3C"], in: s.app)
      XCTAssertFalse(matchingLabel("2C", in: s.app.staticTexts).exists)
      try await expectUntil("Expected 3-column grid layout after tapping Compact") {
        matchesColumns(s.app, 3)
      }
      guard try await tapButton(in: s.app, specimenID: id, label: "Wide", description: "Wide chip toggle") else {
        return nil
      }
      assertStatus(compactWide, replacing: compactPortrait, in: s.app)
      assertTexts(["4C"], in: s.app)
      XCTAssertFalse(matchingLabel("3C", in: s.app.staticTexts).exists)
      try await expectUntil("Expected 4-column single-row grid layout after tapping Wide") {
        matchesColumns(s.app, 4)
      }
      let observed = matchingLabel(compactWide, in: s.app.staticTexts).label
      return (observed, ["steps=2C->3C->4C", "badge=4C", "columns=4"])
    } verifyReset: { s in
      assertStatus(initial, replacing: compactWide, in: s.app)
      assertTexts(["2C", "A", "B", "C", "D"], in: s.app)
      XCTAssertFalse(matchingLabel("4C", in: s.app.staticTexts).exists)
      XCTAssertFalse(matchingLabel("3C", in: s.app.staticTexts).exists)
      try await expectUntil("Expected 2-column grid layout restored after Reset") {
        matchesColumns(s.app, 2)
      }
      return ["badge=2C", "columns=2"]
    }
  }

  // MARK: - Demo Session Harness

  private func runDemo(
    specimenID: String,
    screenshotSuffix: String? = nil,
    _ body: (DemoSession) async throws -> Void
  ) async throws {
    try GalleryCatalog.validate()
    guard let specimen = GalleryCatalog.specimen(id: specimenID) else {
      throw InteractionPreconditionError.missingSpecimen(specimenID)
    }
    guard specimen.platform == .mobile else {
      throw InteractionPreconditionError.unexpectedSpecimenMetadata(
        "Specimen '\(specimenID)' has platform '\(specimen.platform.rawValue)', expected 'mobile'."
      )
    }

    let appearance = try GalleryAppearance.parse(
      ProcessInfo.processInfo.environment["PARITY_GALLERY_APPEARANCE"]
    ) ?? .light

    let app = XCUIApplication()
    app.launchEnvironment["PARITY_SHAPE_CHART"] = ""
    app.launchEnvironment["PARITY_GALLERY_PAGE"] = ""
    app.launchEnvironment["PARITY_GALLERY_DEMO"] = specimen.id
    app.launchEnvironment["PARITY_GALLERY_APPEARANCE"] = appearance.rawValue

    let failuresBefore = testRun?.failureCount ?? 0
    let unexpectedBefore = testRun?.unexpectedExceptionCount ?? 0
    var succeeded = false

    app.launch()
    defer {
      if !succeeded {
        attachFailureEvidence(of: app, specimenID: specimen.id, suffix: screenshotSuffix)
      }
      app.terminate()
    }

    guard app.wait(for: .runningForeground, timeout: Self.launchTimeout) else {
      throw InteractionPreconditionError.appDidNotReachForeground(specimen.id)
    }
    XCTAssertEqual(app.state, .runningForeground)

    let idLabel = matchingLabel(specimen.id, in: app.staticTexts)
    guard idLabel.waitForExistence(timeout: Self.launchTimeout) else {
      throw InteractionPreconditionError.demoDidNotLoad(
        "Specimen header '\(specimen.id)' did not appear."
      )
    }
    XCTAssertFalse(
      matchingLabel("Unknown gallery specimen", in: app.staticTexts).exists,
      "ProbeIOS rendered unknown specimen fallback for \(specimen.id)"
    )

    let summaryLabel = matchingLabel(specimen.summary, in: app.staticTexts)
    guard summaryLabel.waitForExistence(timeout: Self.interactionTimeout) else {
      throw InteractionPreconditionError.demoDidNotLoad(
        "Specimen summary '\(specimen.summary)' did not appear."
      )
    }

    guard let resetButton = try await waitForElement(timeout: .seconds(5), {
      resolveDemoResetButton(in: app)
    }) else {
      throw InteractionPreconditionError.demoDidNotLoad(
        "Reset button did not appear for \(specimen.id)."
      )
    }

    let session = DemoSession(
      app: app,
      specimen: specimen,
      appearance: appearance,
      resetButton: resetButton
    )
    try await body(session)

    let failuresAfter = testRun?.failureCount ?? 0
    let unexpectedAfter = testRun?.unexpectedExceptionCount ?? 0
    succeeded = (failuresAfter == failuresBefore) && (unexpectedAfter == unexpectedBefore)
  }

  private func tapReset(
    in session: DemoSession,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> Bool {
    let resetButton = session.resetButton
    guard resetButton.waitForExistence(timeout: Self.interactionTimeout) else {
      XCTFail("Missing Reset button for \(session.specimen.id)", file: file, line: line)
      return false
    }
    XCTAssertTrue(resetButton.isEnabled, "Reset button should be enabled", file: file, line: line)
    let hittable = try await waitUntil(timeout: .seconds(2)) { resetButton.isHittable }
    XCTAssertTrue(hittable, "Reset button should be hittable", file: file, line: line)
    guard hittable, assertElementWithinAppBounds(
      resetButton,
      in: session.app,
      description: "Reset button",
      file: file,
      line: line
    ) else {
      return false
    }
    resetButton.tap()
    return true
  }

  private func runInteractiveDemo(
    specimenID: String, controlKind: String, initialStatus: String, screenshotSuffix: String? = nil, file: StaticString = #filePath, line: UInt = #line,
    verifyBefore: @MainActor (DemoSession) async throws -> Bool, interactAndVerifyAfter: @MainActor (DemoSession) async throws -> Bool,
    beforeReset: @MainActor (DemoSession) async throws -> Bool = { _ in true }, verifyReset: @MainActor (DemoSession) async throws -> Void
  ) async throws {
    try await runDemo(specimenID: specimenID, screenshotSuffix: screenshotSuffix) { session in
      XCTAssertEqual(session.specimen.platform, .mobile, file: file, line: line)
      XCTAssertEqual(session.specimen.control.controlKind, controlKind, file: file, line: line)
      XCTAssertEqual(session.specimen.control.initialValueDescription, initialStatus, file: file, line: line)
      XCTAssertTrue(session.specimen.isEnabled, file: file, line: line)
      guard matchingLabel(initialStatus, in: session.app.staticTexts).waitForExistence(timeout: Self.interactionTimeout) else {
        XCTFail("Expected initial status '\(initialStatus)' for \(specimenID)", file: file, line: line); return
      }
      guard try await verifyBefore(session) else { return }
      attachAppScreenshot(of: session.app, specimenID: specimenID, suffix: screenshotSuffix, state: "before", file: file, line: line)
      guard try await interactAndVerifyAfter(session) else { return }
      attachAppScreenshot(of: session.app, specimenID: specimenID, suffix: screenshotSuffix, state: "after", file: file, line: line)
      guard try await beforeReset(session), try await tapReset(in: session, file: file, line: line) else { return }
      try await verifyReset(session)
      attachAppScreenshot(of: session.app, specimenID: specimenID, suffix: screenshotSuffix, state: "reset", file: file, line: line)
    }
  }

  private func runEvidencedDemo(
    specimenID: String,
    controlKind: String,
    expectedPlanID: String,
    initialStatus: String,
    file: StaticString = #filePath,
    line: UInt = #line,
    verifyBefore: @MainActor (DemoSession) async throws -> [String]?,
    interactAndVerifyAfter: @MainActor (DemoSession) async throws -> (status: String, details: [String])?,
    beforeReset: @MainActor (DemoSession) async throws -> Bool = { _ in true },
    verifyReset: @MainActor (DemoSession) async throws -> [String]?
  ) async throws {
    try await runDemo(specimenID: specimenID) { session in
      XCTAssertEqual(session.specimen.platform, .mobile, file: file, line: line)
      XCTAssertEqual(session.specimen.control.controlKind, controlKind, file: file, line: line)
      XCTAssertEqual(session.specimen.control.initialValueDescription, initialStatus, file: file, line: line)
      XCTAssertTrue(session.specimen.isEnabled, file: file, line: line)
      XCTAssertTrue(
        session.specimen.planIDs.contains(expectedPlanID),
        "Expected specimen \(specimenID) to bind plan '\(expectedPlanID)'",
        file: file,
        line: line
      )
      let initialElement = matchingLabel(initialStatus, in: session.app.staticTexts)
      guard initialElement.waitForExistence(timeout: Self.interactionTimeout) else {
        XCTFail("Expected initial status '\(initialStatus)' for \(specimenID)", file: file, line: line)
        return
      }
      let observedBeforeStatus = initialElement.label
      guard let beforeDetails = try await verifyBefore(session) else { return }
      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "before", file: file, line: line)

      guard let afterResult = try await interactAndVerifyAfter(session) else { return }
      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "after", file: file, line: line)

      guard try await beforeReset(session), try await tapReset(in: session, file: file, line: line) else { return }
      guard let resetDetails = try await verifyReset(session) else { return }
      let resetElement = matchingLabel(initialStatus, in: session.app.staticTexts)
      let observedResetStatus = resetElement.exists ? resetElement.label : ""
      XCTAssertEqual(observedResetStatus, initialStatus, "Expected observed reset status to match '\(initialStatus)'", file: file, line: line)
      attachAppScreenshot(of: session.app, specimenID: specimenID, state: "reset", file: file, line: line)

      let evidence = InteractionEvidence(
        schemaVersion: 1,
        runner: "xcuitest-ios",
        specimenID: session.specimen.id,
        appearance: session.appearance.rawValue,
        controlKind: session.specimen.control.controlKind,
        enabled: session.specimen.isEnabled,
        planIDs: session.specimen.planIDs,
        phases: [
          EvidencePhase(phase: "before", status: observedBeforeStatus, screenshot: "\(specimenID)-before.png", details: beforeDetails),
          EvidencePhase(phase: "after", status: afterResult.status, screenshot: "\(specimenID)-after.png", details: afterResult.details),
          EvidencePhase(phase: "reset", status: observedResetStatus, screenshot: "\(specimenID)-reset.png", details: resetDetails),
        ]
      )
      try attachInteractionEvidence(evidence, specimenID: specimenID, file: file, line: line)
    }
  }

  private func runSegmentedSelectionDemo(
    specimenID: String, controlKind: String, initialStatus: String, file: StaticString = #filePath, line: UInt = #line,
    makeSpec: @MainActor (GalleryAppearance) -> SegmentedDemoSpec
  ) async throws {
    try await runInteractiveDemo(specimenID: specimenID, controlKind: controlKind, initialStatus: initialStatus, file: file, line: line) { s in
      let spec = makeSpec(s.appearance)
      assertTexts([spec.initialInlineText], in: s.app, file: file, line: line)
      guard let picker = try await requirePicker(in: s.app, specimenID: specimenID, identifier: spec.pickerIdentifier, label: spec.pickerLabel, file: file, line: line) else { return false }
      XCTAssertTrue(matchingLabel(spec.initialSegment, in: picker.buttons).isSelected, file: file, line: line)
      return true
    } interactAndVerifyAfter: { s in
      let spec = makeSpec(s.appearance)
      guard let picker = try await requirePicker(in: s.app, specimenID: specimenID, identifier: spec.pickerIdentifier, label: spec.pickerLabel, file: file, line: line),
            try await selectSegment(spec.targetSegment, in: picker, app: s.app, description: "\(spec.targetSegment) segment", file: file, line: line) else { return false }
      assertStatus(spec.updatedStatus, replacing: initialStatus, in: s.app, file: file, line: line)
      assertTexts([spec.updatedInlineText], in: s.app, file: file, line: line)
      return true
    } verifyReset: { s in
      let spec = makeSpec(s.appearance)
      assertStatus(initialStatus, replacing: spec.updatedStatus, in: s.app, file: file, line: line)
      assertTexts([spec.initialInlineText], in: s.app, file: file, line: line)
      let restoredSegment = try await waitUntil(timeout: .seconds(3)) {
        guard let picker = resolveSegmentedControl(in: s.app, specimenID: specimenID, identifier: spec.pickerIdentifier, label: spec.pickerLabel) else { return false }
        return matchingLabel(spec.initialSegment, in: picker.buttons).isSelected
      }
      XCTAssertTrue(restoredSegment, "Expected '\(spec.initialSegment)' segment selected after Reset", file: file, line: line)
    }
  }

  private func assertTexts(_ texts: [String], in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for text in texts { XCTAssertTrue(matchingLabel(text, in: app.staticTexts).waitForExistence(timeout: Self.interactionTimeout), "Expected '\(text)'", file: file, line: line) }
  }

  private func assertStatus(_ expected: String, replacing previous: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(matchingLabel(expected, in: app.staticTexts).waitForExistence(timeout: Self.interactionTimeout), "Expected status '\(expected)'", file: file, line: line)
    XCTAssertFalse(matchingLabel(previous, in: app.staticTexts).exists, "Previous status '\(previous)' should clear", file: file, line: line)
  }

  private func tapControl(_ element: XCUIElement, in app: XCUIApplication, description: String, file: StaticString = #filePath, line: UInt = #line) async throws -> Bool {
    XCTAssertTrue(element.exists && element.isEnabled, "Expected \(description) enabled", file: file, line: line)
    let hittable = try await waitUntil(timeout: .seconds(2)) { element.isHittable }
    XCTAssertTrue(hittable, "Expected \(description) hittable", file: file, line: line)
    guard hittable, assertElementWithinAppBounds(element, in: app, description: description, file: file, line: line) else { return false }
    element.tap(); return true
  }

  private func selectSegment(_ title: String, in picker: XCUIElement, app: XCUIApplication, description: String, file: StaticString = #filePath, line: UInt = #line) async throws -> Bool {
    let segment = matchingLabel(title, in: picker.buttons)
    guard segment.waitForExistence(timeout: Self.interactionTimeout) else { XCTFail("Missing segment '\(title)'", file: file, line: line); return false }
    guard try await tapControl(segment, in: app, description: description, file: file, line: line) else { return false }
    let selected = try await waitUntil(timeout: .seconds(3)) { segment.isSelected }
    XCTAssertTrue(selected, "Expected \(description) selected", file: file, line: line)
    return selected
  }

  // MARK: - Element Resolution & Validation

  private static func stageIdentifier(for specimenID: String) -> String { "gallery-demo-\(specimenID)" }

  private func matchingLabel(_ label: String, in query: XCUIElementQuery) -> XCUIElement {
    query.matching(NSPredicate(format: "label == %@", label)).firstMatch
  }

  private func matchingIdentifier(_ identifier: String, in query: XCUIElementQuery) -> XCUIElement? {
    guard !identifier.isEmpty else { return nil }
    return query.matching(NSPredicate(format: "identifier == %@", identifier)).firstMatch
  }

  private func requireElement(timeout: Duration = .seconds(5), description: String, file: StaticString = #filePath, line: UInt = #line, _ resolve: () -> XCUIElement?) async throws -> XCUIElement? {
    let found = try await waitForElement(timeout: timeout, resolve)
    if found == nil { XCTFail("Missing \(description)", file: file, line: line) }
    return found
  }

  private func requireButton(in app: XCUIApplication, specimenID: String, label: String, identifier: String? = nil, timeout: Duration = .seconds(5), file: StaticString = #filePath, line: UInt = #line) async throws -> XCUIElement? {
    try await requireElement(timeout: timeout, description: "button '\(label)' for \(specimenID)", file: file, line: line) { resolveControlButton(in: app, specimenID: specimenID, label: label, identifier: identifier) }
  }

  private func requirePicker(in app: XCUIApplication, specimenID: String, identifier: String? = nil, label: String? = nil, file: StaticString = #filePath, line: UInt = #line) async throws -> XCUIElement? {
    try await requireElement(description: "segmented picker for \(specimenID)", file: file, line: line) { resolveSegmentedControl(in: app, specimenID: specimenID, identifier: identifier, label: label) }
  }

  private func tapButton(in app: XCUIApplication, specimenID: String, label: String, identifier: String? = nil, description: String, file: StaticString = #filePath, line: UInt = #line) async throws -> Bool {
    guard let button = try await requireButton(in: app, specimenID: specimenID, label: label, identifier: identifier, file: file, line: line) else { return false }
    return try await tapControl(button, in: app, description: description, file: file, line: line)
  }

  private func tapDisclosure(in app: XCUIApplication, specimenID: String, label: String, description: String, file: StaticString = #filePath, line: UInt = #line) async throws -> Bool {
    guard let disclosure = try await requireElement(description: "disclosure '\(label)'", file: file, line: line, { resolveDisclosureControl(in: app, specimenID: specimenID, label: label) }) else { return false }
    return try await tapControl(disclosure, in: app, description: description, file: file, line: line)
  }

  private func resolveDemoResetButton(in app: XCUIApplication) -> XCUIElement? {
    let query = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Reset", "button:Reset"))
    let matches = query.allElementsBoundByIndex.filter(\.exists)
    if matches.count == 1 { return query.firstMatch }
    if matches.count > 1 { return matches.max { $0.frame.midY < $1.frame.midY } }
    let fallback = matchingLabel("Reset", in: app.buttons)
    return fallback.exists ? fallback : nil
  }

  private func resolveControlButton(in app: XCUIApplication, specimenID: String, label: String, identifier: String? = nil) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimenID)
    let stageContainer = matchingIdentifier(stageID, in: app.otherElements)
    return [
      identifier.flatMap { matchingIdentifier($0, in: app.buttons) },
      stageContainer.map { matchingLabel(label, in: $0.buttons) },
      app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", stageID, label)).firstMatch,
      matchingLabel(label, in: app.buttons),
    ].compactMap { $0 }.first { $0.exists }
  }

  private func resolveHittableButton(in app: XCUIApplication, specimenID: String, label: String) -> XCUIElement? {
    let stage = matchingIdentifier(Self.stageIdentifier(for: specimenID), in: app.otherElements)
    let pred = NSPredicate(format: "label == %@", label)
    let appBounds = app.frame.insetBy(dx: -1, dy: -1)
    let scopes: [XCUIElementQuery] = [stage?.buttons, app.buttons, app.navigationBars.buttons].compactMap { $0 }
    for query in scopes {
      let matches = query.matching(pred).allElementsBoundByIndex.filter {
        $0.exists && $0.isEnabled && !$0.frame.isEmpty && appBounds.contains($0.frame)
      }
      if let hittable = matches.first(where: \.isHittable) { return hittable }
    }
    return nil
  }

  private func resolveMenuTriggerButton(in app: XCUIApplication, specimenID: String, expectedPrefix: String) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimenID)
    let stage = matchingIdentifier(stageID, in: app.otherElements)
    let pred = NSPredicate(format: "label == %@ OR label CONTAINS %@", expectedPrefix, expectedPrefix)
    let stagePred = NSPredicate(format: "identifier == %@ AND (label == %@ OR label CONTAINS %@)", stageID, expectedPrefix, expectedPrefix)
    return [
      stage?.buttons.matching(pred).firstMatch,
      app.buttons.matching(stagePred).firstMatch,
      app.buttons.matching(pred).firstMatch,
    ].compactMap { $0 }.first { $0.exists && $0.label != "Reset" }
  }

  private func resolveLabeledSwitch(in app: XCUIApplication, label: String) -> XCUIElement? {
    let candidates = [
      matchingLabel(label, in: app.switches),
      app.switches.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch,
    ]
    for candidate in candidates where candidate.exists {
      let nested = candidate.switches.firstMatch
      return nested.exists ? nested : candidate
    }
    return nil
  }

  private func resolveLabeledOrStageSwitch(
    in app: XCUIApplication,
    specimen: GallerySpecimen,
    label: String
  ) -> XCUIElement? {
    resolveLabeledSwitch(in: app, label: label) ?? resolveToggleSwitch(in: app, specimen: specimen)
  }

  private func flipSwitch(
    _ element: XCUIElement,
    to expected: Bool,
    in app: XCUIApplication,
    description: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> Bool {
    XCTAssertTrue(element.exists && element.isEnabled, "Expected \(description) enabled", file: file, line: line)
    let hittable = try await waitUntil(timeout: .seconds(2)) { element.isHittable }
    XCTAssertTrue(hittable, "Expected \(description) hittable", file: file, line: line)
    guard hittable, assertElementWithinAppBounds(element, in: app, description: description, file: file, line: line) else {
      return false
    }
    XCTAssertEqual(switchState(of: element), !expected, "Expected \(description) initial state \(!expected)", file: file, line: line)
    if element.frame.width > 80 {
      let knobDX = max(0.5, (element.frame.width - 26.0) / element.frame.width)
      let knobCoord = element.coordinate(withNormalizedOffset: CGVector(dx: knobDX, dy: 0.5))
      guard app.frame.contains(knobCoord.screenPoint) else {
        XCTFail("Expected \(description) switch knob \(knobCoord.screenPoint) within ProbeIOS frame \(app.frame)", file: file, line: line)
        return false
      }
      knobCoord.tap()
    } else {
      element.tap()
    }
    var flipped = try await waitUntil(timeout: .seconds(2)) { switchState(of: element) == expected }
    if !flipped {
      element.tap()
      flipped = try await waitUntil(timeout: .seconds(2)) { switchState(of: element) == expected }
    }
    XCTAssertTrue(flipped, "Expected \(description) to switch to \(expected)", file: file, line: line)
    return flipped
  }

  private func resolveSwipeRow(in app: XCUIApplication, specimenID: String, rowIdentifier: String, rowTitle: String) -> XCUIElement? {
    let stage = matchingIdentifier(Self.stageIdentifier(for: specimenID), in: app.otherElements)
    let cellPred = NSPredicate(format: "identifier == %@ OR label == %@", rowIdentifier, rowTitle)
    let candidates: [XCUIElement?] = [
      stage?.cells.containing(cellPred).firstMatch,
      app.cells.containing(cellPred).firstMatch,
      stage.flatMap { matchingIdentifier(rowIdentifier, in: $0.descendants(matching: .any)) },
      matchingIdentifier(rowIdentifier, in: app.descendants(matching: .any)),
      stage.map { matchingLabel(rowTitle, in: $0.staticTexts) },
      matchingLabel(rowTitle, in: app.staticTexts),
    ]
    return candidates.compactMap { $0 }.first { $0.exists && !$0.frame.isNull && !$0.frame.isEmpty }
  }

  private func performLeadingSwipe(
    specimenID: String,
    rowIdentifier: String,
    rowTitle: String,
    expectedStatus: String,
    actionLabel: String,
    in app: XCUIApplication,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> Bool {
    guard let row = try await requireElement(
      description: "swipe row '\(rowTitle)' for \(specimenID)",
      file: file,
      line: line,
      { resolveSwipeRow(in: app, specimenID: specimenID, rowIdentifier: rowIdentifier, rowTitle: rowTitle) }
    ), assertElementWithinAppBounds(row, in: app, description: "swipe row '\(rowTitle)'", file: file, line: line) else {
      return false
    }
    let stage = matchingIdentifier(Self.stageIdentifier(for: specimenID), in: app.otherElements)
    let stageRect = (stage?.exists == true && !(stage?.frame.isEmpty ?? true)) ? stage!.frame : row.frame
    let swipeRect = row.frame.width >= 100 ? row.frame : CGRect(
      x: stageRect.minX + 3,
      y: row.frame.minY,
      width: max(row.frame.width, stageRect.width - 6),
      height: row.frame.height
    )
    let appFrame = app.frame
    let startPoint = CGPoint(x: swipeRect.minX + min(14, swipeRect.width * 0.12), y: row.frame.midY)
    let endPoint = CGPoint(x: swipeRect.maxX - min(10, swipeRect.width * 0.08), y: row.frame.midY)
    let valid = !appFrame.isNull && !appFrame.isEmpty
      && [startPoint, endPoint].allSatisfy { $0.x.isFinite && $0.y.isFinite && appFrame.contains($0) }
    XCTAssertTrue(valid, "Expected leading swipe points \(startPoint) -> \(endPoint) within ProbeIOS frame \(appFrame)", file: file, line: line)
    guard valid else { return false }

    let origin = app.coordinate(withNormalizedOffset: .zero)
    let start = origin.withOffset(CGVector(dx: startPoint.x - appFrame.minX, dy: startPoint.y - appFrame.minY))
    let end = origin.withOffset(CGVector(dx: endPoint.x - appFrame.minX, dy: endPoint.y - appFrame.minY))
    start.press(forDuration: 0.05, thenDragTo: end)

    let settled = try await waitUntil(timeout: .seconds(2)) {
      matchingLabel(expectedStatus, in: app.staticTexts).exists
        || matchingLabel(actionLabel, in: app.buttons).exists
    }
    if matchingLabel(expectedStatus, in: app.staticTexts).exists { return true }
    if settled, matchingLabel(actionLabel, in: app.buttons).exists {
      return try await tapControl(matchingLabel(actionLabel, in: app.buttons), in: app, description: "\(actionLabel) swipe action", file: file, line: line)
    }
    row.swipeRight()
    let fallbackSettled = try await waitUntil(timeout: .seconds(2)) {
      matchingLabel(expectedStatus, in: app.staticTexts).exists
        || matchingLabel(actionLabel, in: app.buttons).exists
    }
    if matchingLabel(expectedStatus, in: app.staticTexts).exists { return true }
    if fallbackSettled, matchingLabel(actionLabel, in: app.buttons).exists {
      return try await tapControl(matchingLabel(actionLabel, in: app.buttons), in: app, description: "\(actionLabel) swipe action (fallback)", file: file, line: line)
    }
    XCTFail("Leading swipe on '\(rowTitle)' did not trigger '\(actionLabel)' for \(specimenID)", file: file, line: line)
    return false
  }

  private func resolveSegmentedControl(in app: XCUIApplication, specimenID: String, identifier: String? = nil, label: String? = nil) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimenID)
    let stageContainer = matchingIdentifier(stageID, in: app.otherElements)
    return [
      identifier.flatMap { matchingIdentifier($0, in: app.segmentedControls) },
      label.flatMap { $0.isEmpty ? nil : matchingLabel($0, in: app.segmentedControls) },
      matchingIdentifier(stageID, in: app.segmentedControls),
      stageContainer?.segmentedControls.firstMatch,
      app.segmentedControls.firstMatch,
    ].compactMap { $0 }.first { $0.exists }
  }

  private func resolveDisclosureControl(in app: XCUIApplication, specimenID: String, label: String) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimenID), prefix = "\(label),"
    let stageContainer = matchingIdentifier(stageID, in: app.otherElements)
    let stagePred = NSPredicate(format: "identifier == %@ AND (label == %@ OR label BEGINSWITH %@)", stageID, label, prefix)
    let labelPred = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", label, prefix)
    return [
      app.buttons.matching(stagePred).firstMatch,
      stageContainer?.buttons.matching(labelPred).firstMatch,
      app.buttons.matching(labelPred).firstMatch,
      stageContainer.map { matchingLabel(label, in: $0.staticTexts) },
      matchingLabel(label, in: app.staticTexts),
    ].compactMap { $0 }.first { $0.exists }
  }

  private func resolveSpecimenButton(
    in app: XCUIApplication,
    specimen: GallerySpecimen
  ) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimen.id)

    let exactPredicate = NSPredicate(
      format: "identifier == %@ AND label == %@",
      stageID,
      specimen.title
    )
    let exactMatch = app.buttons.matching(exactPredicate).firstMatch
    if exactMatch.exists {
      return exactMatch
    }

    if let byStageID = matchingIdentifier(stageID, in: app.buttons),
       byStageID.exists && byStageID.label != "Reset" {
      return byStageID
    }

    if let stageContainer = matchingIdentifier(stageID, in: app.otherElements), stageContainer.exists {
      let labeledInStage = matchingLabel(specimen.title, in: stageContainer.buttons)
      if !specimen.title.isEmpty && labeledInStage.exists {
        return labeledInStage
      }
      let firstInStage = stageContainer.buttons.firstMatch
      if firstInStage.exists && firstInStage.label != "Reset" {
        return firstInStage
      }
    }

    if !specimen.title.isEmpty && specimen.title != "Reset" {
      let byTitle = matchingLabel(specimen.title, in: app.buttons)
      if byTitle.exists {
        return byTitle
      }
    }
    return nil
  }

  private func resolveToggleSwitch(
    in app: XCUIApplication,
    specimen: GallerySpecimen
  ) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimen.id)
    let candidates: [XCUIElement] = [
      matchingIdentifier(stageID, in: app.switches),
      matchingIdentifier(stageID, in: app.otherElements)?.switches.firstMatch,
      specimen.title.isEmpty ? nil : matchingLabel(specimen.title, in: app.switches),
      app.switches.firstMatch,
    ].compactMap { $0 }
    for candidate in candidates where candidate.exists {
      let nestedSwitch = candidate.switches.firstMatch
      if nestedSwitch.exists {
        return nestedSwitch
      }
      return candidate
    }
    return nil
  }

  private func resolveStepperIncrementButton(
    in app: XCUIApplication,
    specimen: GallerySpecimen
  ) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimen.id)

    if let suffixedIncrement = matchingIdentifier("\(stageID)-Increment", in: app.buttons),
       suffixedIncrement.exists {
      return suffixedIncrement
    }

    let stageIncrementPredicate = NSPredicate(
      format: "identifier CONTAINS[c] %@ AND identifier CONTAINS[c] %@",
      stageID,
      "increment"
    )
    let stageIncrement = app.buttons.matching(stageIncrementPredicate).firstMatch
    if stageIncrement.exists {
      return stageIncrement
    }

    let stepperCandidates: [XCUIElement] = [
      matchingIdentifier(stageID, in: app.steppers),
      matchingIdentifier(stageID, in: app.otherElements)?.steppers.firstMatch,
      app.steppers.firstMatch,
    ].compactMap { $0 }
    for stepper in stepperCandidates where stepper.exists {
      if let increment = pickIncrementButton(from: stepper.buttons.allElementsBoundByIndex) {
        return increment
      }
    }

    if let stageContainer = matchingIdentifier(stageID, in: app.otherElements), stageContainer.exists {
      if let increment = pickIncrementButton(from: stageContainer.buttons.allElementsBoundByIndex) {
        return increment
      }
    }

    return pickIncrementButton(from: app.buttons.allElementsBoundByIndex)
  }

  private func pickIncrementButton(from buttons: [XCUIElement]) -> XCUIElement? {
    let nonReset = buttons.filter { element in
      element.exists && element.label != "Reset" && element.identifier != "Reset"
    }
    if let explicit = nonReset.first(where: { element in
      let id = element.identifier.lowercased()
      let label = element.label.lowercased()
      return id.contains("increment") || label.contains("increment") || label == "+" || label.contains("+")
    }) {
      return explicit
    }
    if nonReset.count == 2 {
      return nonReset.max { $0.frame.midX < $1.frame.midX }
    }
    return nil
  }

  private func resolveTextField(
    in app: XCUIApplication,
    specimen: GallerySpecimen
  ) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimen.id)
    let candidates: [XCUIElement] = [
      matchingIdentifier(stageID, in: app.textFields),
      matchingIdentifier(stageID, in: app.otherElements)?.textFields.firstMatch,
      specimen.title.isEmpty ? nil : matchingLabel(specimen.title, in: app.textFields),
      app.textFields.firstMatch,
    ].compactMap { $0 }
    return candidates.first { $0.exists }
  }

  private func assertElementWithinAppBounds(
    _ element: XCUIElement,
    in app: XCUIApplication,
    description: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) -> Bool {
    guard element.exists else {
      XCTFail("Expected \(description) to exist before checking bounds", file: file, line: line)
      return false
    }
    let appFrame = app.frame
    let elementFrame = element.frame
    let appValid = !appFrame.isNull && !appFrame.isEmpty && appFrame.width > 0 && appFrame.height > 0
    let elementValid =
      !elementFrame.isNull && !elementFrame.isEmpty && elementFrame.width > 0 && elementFrame.height > 0
    let centerPoint = CGPoint(x: elementFrame.midX, y: elementFrame.midY)
    let contained =
      appValid
      && elementValid
      && appFrame.insetBy(dx: -1, dy: -1).contains(elementFrame)
      && appFrame.contains(centerPoint)

    XCTAssertTrue(
      contained,
      "Expected \(description) frame \(elementFrame) to lie within ProbeIOS frame \(appFrame)",
      file: file,
      line: line
    )
    return contained
  }

  // MARK: - Gesture Helpers

  private func resolveDragPinchOrb(in app: XCUIApplication, specimenID: String) -> XCUIElement? {
    let stage = matchingIdentifier(Self.stageIdentifier(for: specimenID), in: app.otherElements)
    let scope = (stage?.exists == true) ? stage : nil, pred = NSPredicate(format: "label == %@", "Drag / Pinch")
    let matches = [scope?.otherElements, scope?.staticTexts, app.otherElements, app.staticTexts].compactMap { $0 }
      .flatMap { $0.matching(pred).allElementsBoundByIndex }
      .filter { $0.exists && !$0.frame.isNull && !$0.frame.isEmpty && $0.frame.width <= 150 && $0.frame.height <= 60 }
    let pool = matches.filter(\.isHittable)
    return (pool.isEmpty ? matches : pool).max { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }
  }

  private func requireDragPinchOrb(in app: XCUIApplication, specimenID: String, file: StaticString = #filePath, line: UInt = #line) async throws -> XCUIElement? {
    guard let orb = try await requireElement(description: "Drag / Pinch orb for \(specimenID)", file: file, line: line, { resolveDragPinchOrb(in: app, specimenID: specimenID) }) else { return nil }
    let hittable = try await waitUntil(timeout: .seconds(2)) { orb.isHittable }
    XCTAssertTrue(hittable, "Expected Drag / Pinch orb hittable for \(specimenID)", file: file, line: line)
    return (hittable && assertElementWithinAppBounds(orb, in: app, description: "Drag / Pinch orb", file: file, line: line)) ? orb : nil
  }

  private func dragOrb(in app: XCUIApplication, specimenID: String, direction: CGFloat, file: StaticString = #filePath, line: UInt = #line) async throws -> Bool {
    guard let orb = try await requireDragPinchOrb(in: app, specimenID: specimenID, file: file, line: line) else { return false }
    let start = orb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let end = start.withOffset(CGVector(dx: direction * max(24, min(34, orb.frame.width * 0.5)), dy: direction * 4))
    let appFrame = app.frame
    let valid = !appFrame.isNull && !appFrame.isEmpty && [start.screenPoint, end.screenPoint].allSatisfy { $0.x.isFinite && $0.y.isFinite && appFrame.contains($0) }
    XCTAssertTrue(valid, "Expected drag points \(start.screenPoint) -> \(end.screenPoint) within ProbeIOS frame \(appFrame)", file: file, line: line)
    guard valid else { return false }
    start.press(forDuration: 0.15, thenDragTo: end); return true
  }

  private func currentScalePercent(in app: XCUIApplication) -> (status: String, percent: Int)? {
    let el = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Scale: ")).firstMatch
    guard el.exists, let r = el.label.range(of: "Scale: "),
          let end = el.label[r.upperBound...].firstIndex(of: "%"),
          let pct = Int(el.label[r.upperBound..<end]) else { return nil }
    return (el.label, pct)
  }

  private func pinchOrbToBound(
    in app: XCUIApplication, specimenID: String, phase: String, target: Int, scale: CGFloat, velocity: CGFloat,
    maxAttempts: Int = 3, file: StaticString = #filePath, line: UInt = #line
  ) async throws -> Bool {
    let stageEl = matchingIdentifier(Self.stageIdentifier(for: specimenID), in: app.otherElements)
    let stageFrame = (stageEl?.exists == true) ? stageEl?.frame : nil
    var log = ["phase=\(phase) target=\(target)% appFrame=\(app.frame) stageFrame=\(String(describing: stageFrame))"]
    @MainActor func failWithLog(_ message: String, _ lines: [String]) -> Bool {
      let a = XCTAttachment(data: Data(lines.joined(separator: "\n").utf8), uniformTypeIdentifier: "public.plain-text")
      a.name = "\(Self.attachmentPrefix(for: specimenID, suffix: "pinch"))-diagnostics.txt"; a.lifetime = .keepAlways; add(a)
      XCTFail(message, file: file, line: line); return false
    }
    var moved = false
    for attempt in 1...maxAttempts {
      guard let orb = try await requireDragPinchOrb(in: app, specimenID: specimenID, file: file, line: line),
            let before = currentScalePercent(in: app) else {
        log.append("attempt=\(attempt) missing orb or Scale status")
        return failWithLog("Pinch \(phase) precondition failed on attempt \(attempt) for \(specimenID)", log)
      }
      let orbFrame = orb.frame, orbType = orb.elementType.rawValue
      orb.pinch(withScale: scale, velocity: velocity)
      _ = try await waitUntil(timeout: .seconds(2)) {
        guard let cur = currentScalePercent(in: app) else { return false }
        return cur.status != before.status && (cur.status.contains("(#") || cur.status.hasPrefix("Rebounded"))
      }
      let after = currentScalePercent(in: app)
      let inlineEl = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "dx:")).firstMatch
      log.append("attempt=\(attempt) scale=\(scale) vel=\(velocity) orbType=\(orbType) orbFrame=\(orbFrame) before='\(before.status)' after='\(after?.status ?? "<missing>")' inline='\(inlineEl.exists ? inlineEl.label : "<missing>")'")
      guard let after else { return failWithLog("Missing Scale status after pinch \(phase) attempt \(attempt)", log) }
      XCTAssertTrue((75...160).contains(after.percent), "Released scale \(after.percent)% outside 75...160% bounds", file: file, line: line)
      let stepped = scale > 1 ? after.percent > before.percent : after.percent < before.percent
      guard stepped else {
        log.append("diagnosis: \(after.status.hasPrefix("Rebounded") ? "DragGesture fired without MagnifyGesture change" : "no MagnifyGesture scale change (target area may be too small for simulator pinch)")")
        break
      }
      moved = true
      let synced = matchingLabel("dx:0 \(after.percent)%", in: app.staticTexts).waitForExistence(timeout: Self.interactionTimeout)
      XCTAssertTrue(synced, "Expected inline readout 'dx:0 \(after.percent)%' after pinch \(phase)", file: file, line: line)
      try await Task.sleep(for: .milliseconds(350))
      if after.percent == target { return moved && synced }
    }
    let last = currentScalePercent(in: app)?.status ?? "<missing>"
    log.append("summary: pinch \(phase) did not reach \(target)% (moved=\(moved), last='\(last)')")
    return failWithLog("Real two-finger pinch \(phase) did not reach \(target)% on \(specimenID); last status: '\(last)'", log)
  }

  private func expectUntil(
    _ message: String,
    timeout: Duration = .seconds(3),
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
  ) async throws {
    let ok = try await waitUntil(timeout: timeout, condition: condition)
    XCTAssertTrue(ok, message, file: file, line: line)
  }

  private func resolveStageElement(
    in app: XCUIApplication,
    specimenID: String,
    _ query: (XCUIElement) -> XCUIElementQuery
  ) -> XCUIElement? {
    let stageID = Self.stageIdentifier(for: specimenID)
    let stage = matchingIdentifier(stageID, in: app.otherElements)
    return [
      matchingIdentifier(stageID, in: query(app)),
      stage.map { query($0).firstMatch },
      query(app).firstMatch,
    ].compactMap { $0 }.first { $0.exists }
  }

  private func requireHittable(
    _ element: XCUIElement,
    in app: XCUIApplication,
    description: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> Bool {
    XCTAssertTrue(
      element.exists && element.isEnabled,
      "Expected \(description) enabled",
      file: file,
      line: line
    )
    let hittable = try await waitUntil(timeout: .seconds(2)) { element.isHittable }
    XCTAssertTrue(hittable, "Expected \(description) hittable", file: file, line: line)
    return hittable && assertElementWithinAppBounds(
      element,
      in: app,
      description: description,
      file: file,
      line: line
    )
  }

  private func dragSlider(
    _ slider: XCUIElement,
    in app: XCUIApplication,
    from startT: CGFloat,
    to endT: CGFloat,
    description: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> Bool {
    guard try await requireHittable(slider, in: app, description: description, file: file, line: line) else {
      return false
    }
    let frame = slider.frame
    let inset = min(16.0, frame.width * 0.15)
    let span = max(1.0, frame.width - inset * 2)
    let startDX = max(0.05, min(0.95, (inset + startT * span) / frame.width))
    let endDX = max(0.05, min(0.95, (inset + endT * span) / frame.width))
    let start = slider.coordinate(withNormalizedOffset: CGVector(dx: startDX, dy: 0.5))
    let end = slider.coordinate(withNormalizedOffset: CGVector(dx: endDX, dy: 0.5))
    let bounds = frame.insetBy(dx: -1, dy: -1)
    let valid = [start.screenPoint, end.screenPoint].allSatisfy {
      $0.x.isFinite && $0.y.isFinite && bounds.contains($0) && app.frame.contains($0)
    }
    XCTAssertTrue(
      valid,
      "Expected \(description) drag within slider \(frame) and app \(app.frame)",
      file: file,
      line: line
    )
    guard valid else { return false }
    start.press(forDuration: 0.12, thenDragTo: end)
    return true
  }

  private func scrollPickerWheelToNextRow(
    _ wheel: XCUIElement,
    specimenID: String,
    expectedStatus: String,
    in app: XCUIApplication,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> Bool {
    guard try await requireHittable(wheel, in: app, description: "picker wheel", file: file, line: line) else {
      return false
    }
    let stage = matchingIdentifier(Self.stageIdentifier(for: specimenID), in: app.otherElements)
    let clipped = (stage?.exists == true && !(stage?.frame.isEmpty ?? true))
      ? wheel.frame.intersection(stage!.frame)
      : wheel.frame
    let rect = (clipped.isNull || clipped.isEmpty) ? wheel.frame : clipped
    let appFrame = app.frame
    let dy = min(26.0, min(rect.height, 80.0) * 0.34)
    let startPoint = CGPoint(x: rect.midX, y: rect.midY + dy)
    let endPoint = CGPoint(x: rect.midX, y: rect.midY - dy)
    let bounds = rect.insetBy(dx: -1, dy: -1)
    let valid = [startPoint, endPoint].allSatisfy {
      $0.x.isFinite && $0.y.isFinite && bounds.contains($0) && appFrame.contains($0)
    }
    XCTAssertTrue(valid, "Expected wheel drag within \(rect) and \(appFrame)", file: file, line: line)
    guard valid else { return false }
    let origin = app.coordinate(withNormalizedOffset: .zero)
    @MainActor func coord(_ p: CGPoint) -> XCUICoordinate {
      origin.withOffset(CGVector(dx: p.x - appFrame.minX, dy: p.y - appFrame.minY))
    }
    coord(startPoint).press(forDuration: 0.08, thenDragTo: coord(endPoint))
    if matchingLabel(expectedStatus, in: app.staticTexts).waitForExistence(timeout: 2.0) {
      return true
    }
    let rowPoint = CGPoint(x: rect.midX, y: rect.midY + min(30.0, min(rect.height, 80.0) * 0.38))
    guard bounds.contains(rowPoint), appFrame.contains(rowPoint) else { return false }
    coord(rowPoint).tap()
    return matchingLabel(expectedStatus, in: app.staticTexts).waitForExistence(timeout: Self.interactionTimeout)
  }

  private func parsePercent(in raw: String) -> Int? {
    guard let pctIdx = raw.firstIndex(of: "%") else { return nil }
    let head = raw[..<pctIdx].trimmingCharacters(in: .whitespaces)
    let digits = String(head.reversed().prefix { $0.isNumber || $0 == "." }.reversed())
    return Double(digits).map { Int($0.rounded()) }
  }

  private func percentValue(of element: XCUIElement) -> Int? {
    guard element.exists else { return nil }
    if let number = element.value as? NSNumber {
      let raw = number.doubleValue
      return Int((raw <= 1 ? raw * 100 : raw).rounded())
    }
    return (element.value as? String).flatMap { parsePercent(in: $0) }
  }

  // MARK: - Native Control Value Helpers

  private func switchState(of element: XCUIElement) -> Bool? {
    guard element.exists else { return nil }
    if let number = element.value as? NSNumber {
      return number.boolValue
    }
    guard let raw = (element.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
      return nil
    }
    switch raw {
    case "1", "true", "on":
      return true
    case "0", "false", "off":
      return false
    default:
      return nil
    }
  }

  private func stringValue(of element: XCUIElement) -> String {
    guard element.exists else { return "" }
    return (element.value as? String) ?? ""
  }

  // MARK: - Bounded Waiting

  private func waitForElement(
    timeout: Duration,
    pollInterval: Duration = .milliseconds(100),
    _ resolver: () -> XCUIElement?
  ) async throws -> XCUIElement? {
    if let resolved = resolver(), resolved.exists {
      return resolved
    }
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
      try await Task.sleep(for: pollInterval)
      if let resolved = resolver(), resolved.exists {
        return resolved
      }
    }
    if let resolved = resolver(), resolved.exists {
      return resolved
    }
    return nil
  }

  private func waitUntil(
    timeout: Duration,
    pollInterval: Duration = .milliseconds(100),
    condition: () -> Bool
  ) async throws -> Bool {
    if condition() {
      return true
    }
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
      try await Task.sleep(for: pollInterval)
      if condition() {
        return true
      }
    }
    return condition()
  }

  // MARK: - XCResult Attachments

  private static func attachmentPrefix(for specimenID: String, suffix: String? = nil) -> String {
    suffix.flatMap { $0.isEmpty ? nil : "\(specimenID)-\($0)" } ?? specimenID
  }

  private func attachAppScreenshot(
    of app: XCUIApplication,
    specimenID: String,
    suffix: String? = nil,
    state: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    let prefix = Self.attachmentPrefix(for: specimenID, suffix: suffix)
    let png = app.screenshot().pngRepresentation
    XCTAssertFalse(
      png.isEmpty,
      "Expected non-empty PNG screenshot for \(prefix)-\(state)",
      file: file,
      line: line
    )
    let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
    attachment.name = "\(prefix)-\(state).png"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func attachInteractionEvidence(
    _ evidence: InteractionEvidence,
    specimenID: String,
    suffix: String? = nil,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let prefix = Self.attachmentPrefix(for: specimenID, suffix: suffix)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(evidence)
    XCTAssertFalse(
      data.isEmpty,
      "Expected non-empty JSON evidence for \(prefix)",
      file: file,
      line: line
    )
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
    attachment.name = "\(prefix)-evidence.json"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func attachFailureEvidence(of app: XCUIApplication, specimenID: String, suffix: String? = nil) {
    guard app.state != .notRunning else { return }
    let prefix = Self.attachmentPrefix(for: specimenID, suffix: suffix)
    let png = app.screenshot().pngRepresentation
    if !png.isEmpty {
      let screenshotAttachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      screenshotAttachment.name = "\(prefix)-failure.png"
      screenshotAttachment.lifetime = .keepAlways
      add(screenshotAttachment)
    }
    let hierarchyData = Data(app.debugDescription.utf8)
    let hierarchyAttachment = XCTAttachment(
      data: hierarchyData,
      uniformTypeIdentifier: "public.plain-text"
    )
    hierarchyAttachment.name = "\(prefix)-failure-hierarchy.txt"
    hierarchyAttachment.lifetime = .keepAlways
    add(hierarchyAttachment)
  }
}
