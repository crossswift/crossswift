import Foundation
import UIParity
import XCTest

final class GalleryInteractionTests: XCTestCase {
  // MARK: - Real Linux Samples (Valid)

  func testRealLinuxValidButtonToggleAndStepperSamplesPass() throws {
    let validCases: [(name: String, eventsJSON: String, expectation: GalleryInteractionExpectation)] = [
      (
        "mobile.buttons.bordered.enabled",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": true, "event": "initial", "pid": 2441586, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "mobile.buttons.bordered.enabled", "status": "Activations: 0"}, {"activationCount": 1, "appearance": "light", "callbackCount": 1, "controlKind": "button", "enabled": true, "event": "change", "pid": 2441586, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "mobile.buttons.bordered.enabled", "status": "Activations: 1"}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "button", "enabled": true, "event": "reset", "pid": 2441586, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "mobile.buttons.bordered.enabled", "status": "Activations: 0"}]
        """,
        GalleryInteractionExpectation(
          specimenID: "mobile.buttons.bordered.enabled",
          appearance: .light,
          controlKind: "button",
          enabled: true,
          initialStatus: "Activations: 0",
          expectedChanges: [.init(status: "Activations: 1")]
        )
      ),
      (
        "mobile.buttons.bordered.disabled",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": false, "event": "initial", "pid": 2441737, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "mobile.buttons.bordered.disabled", "status": "Disabled"}, {"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": false, "event": "reset", "pid": 2441737, "resetCount": 1, "schemaVersion": 1, "sequence": 2, "specimenID": "mobile.buttons.bordered.disabled", "status": "Disabled"}]
        """,
        GalleryInteractionExpectation(
          specimenID: "mobile.buttons.bordered.disabled",
          appearance: .light,
          controlKind: "button",
          enabled: false,
          initialStatus: "Disabled",
          expectedChanges: []
        )
      ),
      (
        "desktop.buttons.bordered.enabled",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": true, "event": "initial", "pid": 2441955, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.buttons.bordered.enabled", "status": "Activations: 0"}, {"activationCount": 1, "appearance": "light", "callbackCount": 1, "controlKind": "button", "enabled": true, "event": "change", "pid": 2441955, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.buttons.bordered.enabled", "status": "Activations: 1"}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "button", "enabled": true, "event": "reset", "pid": 2441955, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "desktop.buttons.bordered.enabled", "status": "Activations: 0"}]
        """,
        GalleryInteractionExpectation(
          specimenID: "desktop.buttons.bordered.enabled",
          appearance: .light,
          controlKind: "button",
          enabled: true,
          initialStatus: "Activations: 0",
          expectedChanges: [.init(status: "Activations: 1")]
        )
      ),
      (
        "desktop.buttons.bordered.disabled",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": false, "event": "initial", "pid": 2442355, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.buttons.bordered.disabled", "status": "Disabled"}, {"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": false, "event": "reset", "pid": 2442355, "resetCount": 1, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.buttons.bordered.disabled", "status": "Disabled"}]
        """,
        GalleryInteractionExpectation(
          specimenID: "desktop.buttons.bordered.disabled",
          appearance: .light,
          controlKind: "button",
          enabled: false,
          initialStatus: "Disabled",
          expectedChanges: []
        )
      ),
      (
        "mobile.toggles.default.off",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "initial", "pid": 2445493, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "mobile.toggles.default.off", "status": "Value: Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "change", "pid": 2445493, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "mobile.toggles.default.off", "status": "Value: On", "toggleValue": true}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "reset", "pid": 2445493, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "mobile.toggles.default.off", "status": "Value: Off", "toggleValue": false}]
        """,
        GalleryInteractionExpectation(
          specimenID: "mobile.toggles.default.off",
          appearance: .light,
          controlKind: "toggle",
          enabled: true,
          initialStatus: "Value: Off",
          initialToggleValue: false,
          expectedChanges: [.init(status: "Value: On", toggleValue: true)]
        )
      ),
      (
        "mobile.toggles.switch.unlabeled.off",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "initial", "pid": 2445336, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "mobile.toggles.switch.unlabeled.off", "status": "Value: Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "change", "pid": 2445336, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "mobile.toggles.switch.unlabeled.off", "status": "Value: On", "toggleValue": true}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "reset", "pid": 2445336, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "mobile.toggles.switch.unlabeled.off", "status": "Value: Off", "toggleValue": false}]
        """,
        GalleryInteractionExpectation(
          specimenID: "mobile.toggles.switch.unlabeled.off",
          appearance: .light,
          controlKind: "toggle",
          enabled: true,
          initialStatus: "Value: Off",
          initialToggleValue: false,
          expectedChanges: [.init(status: "Value: On", toggleValue: true)]
        )
      ),
      (
        "desktop.toggles.checkbox.off",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "initial", "pid": 2463554, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.toggles.checkbox.off", "status": "Value: Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "change", "pid": 2463554, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.toggles.checkbox.off", "status": "Value: On", "toggleValue": true}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "reset", "pid": 2463554, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "desktop.toggles.checkbox.off", "status": "Value: Off", "toggleValue": false}]
        """,
        GalleryInteractionExpectation(
          specimenID: "desktop.toggles.checkbox.off",
          appearance: .light,
          controlKind: "toggle",
          enabled: true,
          initialStatus: "Value: Off",
          initialToggleValue: false,
          expectedChanges: [.init(status: "Value: On", toggleValue: true)]
        )
      ),
      (
        "desktop.toggles.default.off",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "initial", "pid": 2463708, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.toggles.default.off", "status": "Value: Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "change", "pid": 2463708, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.toggles.default.off", "status": "Value: On", "toggleValue": true}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "toggle", "enabled": true, "event": "reset", "pid": 2463708, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "desktop.toggles.default.off", "status": "Value: Off", "toggleValue": false}]
        """,
        GalleryInteractionExpectation(
          specimenID: "desktop.toggles.default.off",
          appearance: .light,
          controlKind: "toggle",
          enabled: true,
          initialStatus: "Value: Off",
          expectedChanges: [.init(status: "Value: On")]
        )
      ),
      (
        "desktop.toggles.default.off.disabled",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": false, "event": "initial", "pid": 2464085, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.toggles.default.off.disabled", "status": "Disabled \\u00b7 Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": false, "event": "reset", "pid": 2464085, "resetCount": 1, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.toggles.default.off.disabled", "status": "Disabled \\u00b7 Off", "toggleValue": false}]
        """,
        GalleryInteractionExpectation(
          specimenID: "desktop.toggles.default.off.disabled",
          appearance: .light,
          controlKind: "toggle",
          enabled: false,
          initialStatus: "Disabled · Off",
          initialToggleValue: false,
          expectedChanges: []
        )
      ),
      (
        "mobile.values.stepper.custom",
        """
        [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "stepper", "enabled": true, "event": "initial", "pid": 2445708, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "mobile.values.stepper.custom", "status": "Value: 100%"}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "stepper", "enabled": true, "event": "change", "pid": 2445708, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "mobile.values.stepper.custom", "status": "Value: 125%"}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "stepper", "enabled": true, "event": "reset", "pid": 2445708, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "mobile.values.stepper.custom", "status": "Value: 100%"}]
        """,
        GalleryInteractionExpectation(
          specimenID: "mobile.values.stepper.custom",
          appearance: .light,
          controlKind: "stepper",
          enabled: true,
          initialStatus: "Value: 100%",
          expectedChanges: [.init(status: "Value: 125%")]
        )
      ),
    ]

    for sample in validCases {
      let expectationData = try sample.expectation.jsonData(prettyPrinted: false)
      let report = try GalleryInteractionVerifier.verify(
        eventsData: Data(sample.eventsJSON.utf8),
        expectationData: expectationData
      )

      XCTAssertTrue(report.passed, "Expected valid sample \(sample.name) to pass, mismatches: \(report.mismatches)")
      XCTAssertEqual(report.mismatches, [], "Unexpected mismatches for \(sample.name)")
      XCTAssertEqual(report.verdictScope, GalleryInteractionReport.singleSpecimenRunScope)
      XCTAssertFalse(report.fullGalleryBehaviorVerified)
      XCTAssertEqual(report.summary.distinctPIDCount, 1)
      XCTAssertEqual(report.summary.observedInitialCount, 1)
      XCTAssertEqual(report.summary.observedResetCount, 1)
      XCTAssertEqual(report.summary.observedChangeCount, sample.expectation.expectedChanges.count)
      XCTAssertEqual(report.summary.finalCallbackCount, sample.expectation.expectedChanges.count)

      // Deterministic JSON output and Codable round-trip.
      let encodedA = try report.jsonData(prettyPrinted: true)
      let encodedB = try report.jsonData(prettyPrinted: true)
      XCTAssertEqual(encodedA, encodedB)
      XCTAssertEqual(try GalleryInteractionReport.decode(from: encodedA), report)
    }
  }

  func testMultiStepChangesAndDarkAppearancePass() throws {
    // 1) Multi-click button in dark mode.
    let multiButtonEvents = [
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "dark", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 5100),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "dark", controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 5100),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "dark", controlKind: "button", enabled: true, sequence: 3, event: .change, status: "Activations: 2", activationCount: 2, callbackCount: 2, resetCount: 0, pid: 5100),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "dark", controlKind: "button", enabled: true, sequence: 4, event: .change, status: "Activations: 3", activationCount: 3, callbackCount: 3, resetCount: 0, pid: 5100),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "dark", controlKind: "button", enabled: true, sequence: 5, event: .reset, status: "Activations: 0", activationCount: 0, callbackCount: 3, resetCount: 1, pid: 5100),
    ]
    let multiButtonExpectation = GalleryInteractionExpectation(
      specimenID: "desktop.buttons.bordered.enabled",
      appearance: .dark,
      controlKind: "button",
      enabled: true,
      initialStatus: "Activations: 0",
      expectedChanges: [
        .init(status: "Activations: 1", activationCount: 1),
        .init(status: "Activations: 2", activationCount: 2),
        .init(status: "Activations: 3", activationCount: 3),
      ]
    )
    let multiButtonReport = try GalleryInteractionVerifier.verify(
      events: multiButtonEvents, expectation: multiButtonExpectation)
    XCTAssertTrue(multiButtonReport.passed)
    XCTAssertEqual(multiButtonReport.summary.finalCallbackCount, 3)

    // 2) Multi-toggle off -> on -> off -> reset.
    let multiToggleEvents = [
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 5200),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 2, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: 5200),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 3, event: .change, status: "Value: Off", activationCount: 0, callbackCount: 2, resetCount: 0, toggleValue: false, pid: 5200),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 4, event: .reset, status: "Value: Off", activationCount: 0, callbackCount: 2, resetCount: 1, toggleValue: false, pid: 5200),
    ]
    let multiToggleExpectation = GalleryInteractionExpectation(
      specimenID: "desktop.toggles.checkbox.off",
      appearance: .dark,
      controlKind: "toggle",
      enabled: true,
      initialStatus: "Value: Off",
      initialToggleValue: false,
      expectedChanges: [
        .init(status: "Value: On", toggleValue: true),
        .init(status: "Value: Off", toggleValue: false),
      ]
    )
    let multiToggleReport = try GalleryInteractionVerifier.verify(
      events: multiToggleEvents, expectation: multiToggleExpectation)
    XCTAssertTrue(multiToggleReport.passed)
  }

  func testEnabledSwitchLabelClickExpectsNoChangeAndTrackClickExpectsChange() throws {
    // Real Linux record for clicking the text label of `desktop.toggles.switch.off` (no toggle change, matching macOS27 SwiftUI).
    let realLinuxLabelClickJSON = """
      [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "initial", "pid": 2463930, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.toggles.switch.off", "status": "Value: Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "reset", "pid": 2463930, "resetCount": 1, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.toggles.switch.off", "status": "Value: Off", "toggleValue": false}]
      """
    // Clicking the switch track toggles Off -> On -> Off.
    let trackClickEvents = [
      makeEvent(specimenID: "desktop.toggles.switch.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 2463931),
      makeEvent(specimenID: "desktop.toggles.switch.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 2, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: 2463931),
      makeEvent(specimenID: "desktop.toggles.switch.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 3, event: .reset, status: "Value: Off", activationCount: 0, callbackCount: 1, resetCount: 1, toggleValue: false, pid: 2463931),
    ]

    // 1) Explicit `expectsNoChange: true` allows enabled control with `expectedChanges: []` and passes on label click.
    let labelClickExpectationJSON = """
      {
        "appearance": "light",
        "controlKind": "toggle",
        "enabled": true,
        "expectedChanges": [],
        "expectsNoChange": true,
        "initialStatus": "Value: Off",
        "initialToggleValue": false,
        "schemaVersion": 1,
        "specimenID": "desktop.toggles.switch.off"
      }
      """
    let labelClickReport = try GalleryInteractionVerifier.verify(
      eventsData: Data(realLinuxLabelClickJSON.utf8),
      expectationData: Data(labelClickExpectationJSON.utf8)
    )
    XCTAssertTrue(labelClickReport.passed)
    XCTAssertEqual(labelClickReport.mismatches, [])
    XCTAssertEqual(labelClickReport.summary.observedChangeCount, 0)
    XCTAssertEqual(labelClickReport.summary.finalCallbackCount, 0)

    // 2) Negative: `expectsNoChange: true` must FAIL if an unexpected callback actually fires (track-click log).
    let noChangeExpectation = try GalleryInteractionExpectation.decode(from: Data(labelClickExpectationJSON.utf8))
    let unexpectedChangeReport = try GalleryInteractionVerifier.verify(
      events: trackClickEvents,
      expectation: noChangeExpectation
    )
    XCTAssertFalse(unexpectedChangeReport.passed)
    let unexpectedChangeCodes = Set(unexpectedChangeReport.mismatches.map(\.code))
    XCTAssertTrue(unexpectedChangeCodes.contains(.changeCountMismatch))
    XCTAssertTrue(unexpectedChangeCodes.contains(.finalCallbackCountMismatch))
    XCTAssertFalse(unexpectedChangeCodes.contains(.disabledControlChanged))

    // 3) Negative: `expectsNoChange: true` must FAIL if reset mutates status/toggleValue or forges callbackCount.
    let mutatedResetEvents = [
      makeEvent(specimenID: "desktop.toggles.switch.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 2463932),
      makeEvent(specimenID: "desktop.toggles.switch.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 2, event: .reset, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 1, toggleValue: true, pid: 2463932),
    ]
    let mutatedResetReport = try GalleryInteractionVerifier.verify(
      events: mutatedResetEvents,
      expectation: noChangeExpectation
    )
    XCTAssertFalse(mutatedResetReport.passed)
    let mutatedResetCodes = Set(mutatedResetReport.mismatches.map(\.code))
    XCTAssertTrue(mutatedResetCodes.contains(.resetStatusMismatch))
    XCTAssertTrue(mutatedResetCodes.contains(.resetToggleValueMismatch))
    XCTAssertTrue(mutatedResetCodes.contains(.resetCallbackCountMismatch))
    XCTAssertTrue(mutatedResetCodes.contains(.finalCallbackCountMismatch))

    // 4) Track-click expectation passes on track-click events (Off -> On -> Off).
    let trackClickExpectation = GalleryInteractionExpectation(
      specimenID: "desktop.toggles.switch.off",
      appearance: .light,
      controlKind: "toggle",
      enabled: true,
      initialStatus: "Value: Off",
      initialToggleValue: false,
      expectedChanges: [.init(status: "Value: On", toggleValue: true)]
    )
    let trackClickReport = try GalleryInteractionVerifier.verify(
      events: trackClickEvents,
      expectation: trackClickExpectation
    )
    XCTAssertTrue(trackClickReport.passed)
    XCTAssertEqual(trackClickReport.mismatches, [])

    // 5) Negative: track-click expectation fails when fed the 0-change label-click log.
    let trackClickMissingReport = try GalleryInteractionVerifier.verify(
      eventsData: Data(realLinuxLabelClickJSON.utf8),
      expectationData: try trackClickExpectation.jsonData(prettyPrinted: false)
    )
    XCTAssertFalse(trackClickMissingReport.passed)
    let missingCodes = Set(trackClickMissingReport.mismatches.map(\.code))
    XCTAssertTrue(missingCodes.contains(.changeCountMismatch))
    XCTAssertTrue(missingCodes.contains(.finalCallbackCountMismatch))

    // 6) Default rejection: enabled control with `expectedChanges: []` and omitted or false `expectsNoChange` is rejected.
    for flag: Bool? in [nil, false] {
      let accidentalEmpty = GalleryInteractionExpectation(
        specimenID: "desktop.toggles.switch.off",
        appearance: .light,
        controlKind: "toggle",
        enabled: true,
        initialStatus: "Value: Off",
        initialToggleValue: false,
        expectedChanges: [],
        expectsNoChange: flag
      )
      XCTAssertThrowsError(try accidentalEmpty.validate()) { error in
        guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
          XCTFail("Expected contradictoryExpectation(expectedChanges), got \(error)")
          return
        }
        XCTAssertEqual(field, "expectedChanges")
      }
    }

    // 7) Contradiction: `expectsNoChange: true` with non-empty `expectedChanges` or mismatched reset values is rejected.
    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "desktop.toggles.switch.off",
        appearance: .light,
        controlKind: "toggle",
        enabled: true,
        initialStatus: "Value: Off",
        initialToggleValue: false,
        expectedChanges: [.init(status: "Value: On", toggleValue: true)],
        expectsNoChange: true
      ).validate()
    ) { error in
      guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
        XCTFail("Expected contradictoryExpectation(expectsNoChange), got \(error)")
        return
      }
      XCTAssertEqual(field, "expectsNoChange")
    }

    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "desktop.toggles.switch.off",
        appearance: .light,
        controlKind: "toggle",
        enabled: true,
        initialStatus: "Value: Off",
        initialToggleValue: false,
        expectedChanges: [],
        resetStatus: "Value: On",
        expectsNoChange: true
      ).validate()
    ) { error in
      guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
        XCTFail("Expected contradictoryExpectation(resetStatus), got \(error)")
        return
      }
      XCTAssertEqual(field, "resetStatus")
    }

    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "desktop.toggles.default.off.disabled",
        appearance: .light,
        controlKind: "toggle",
        enabled: false,
        initialStatus: "Disabled · Off",
        initialToggleValue: false,
        expectedChanges: [],
        expectsNoChange: false
      ).validate()
    ) { error in
      guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
        XCTFail("Expected contradictoryExpectation(expectsNoChange), got \(error)")
        return
      }
      XCTAssertEqual(field, "expectsNoChange")
    }
  }

  // MARK: - Real Linux Negative Sample (Lost Callback on Labeled Switch Text Click)

  func testRealLinuxNegativeLabeledSwitchMissingCallbackFails() throws {
    let realLinuxNegativeJSON = """
      [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "initial", "pid": 2463930, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "desktop.toggles.switch.off", "status": "Value: Off", "toggleValue": false}, {"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "toggle", "enabled": true, "event": "reset", "pid": 2463930, "resetCount": 1, "schemaVersion": 1, "sequence": 2, "specimenID": "desktop.toggles.switch.off", "status": "Value: Off", "toggleValue": false}]
      """
    let expectation = GalleryInteractionExpectation(
      specimenID: "desktop.toggles.switch.off",
      appearance: .light,
      controlKind: "toggle",
      enabled: true,
      initialStatus: "Value: Off",
      initialToggleValue: false,
      expectedChanges: [.init(status: "Value: On", toggleValue: true)]
    )

    let report = try GalleryInteractionVerifier.verify(
      eventsData: Data(realLinuxNegativeJSON.utf8),
      expectationData: try expectation.jsonData(prettyPrinted: false)
    )

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.fullGalleryBehaviorVerified)
    XCTAssertEqual(report.summary.observedChangeCount, 0)
    XCTAssertEqual(report.summary.expectedChangeCount, 1)
    XCTAssertEqual(report.summary.finalCallbackCount, 0)
    let codes = Set(report.mismatches.map(\.code))
    XCTAssertTrue(codes.contains(.changeCountMismatch))
    XCTAssertTrue(codes.contains(.finalCallbackCountMismatch))
  }

  // MARK: - Cross-Process Splicing & Invalid PID

  func testRejectsCrossProcessSplicingAndInvalidPID() throws {
    let expectation = GalleryInteractionExpectation(
      specimenID: "mobile.buttons.bordered.enabled",
      appearance: .light,
      controlKind: "button",
      enabled: true,
      initialStatus: "Activations: 0",
      expectedChanges: [.init(status: "Activations: 1")]
    )

    // Spliced change event from another PID.
    let splicedChange = [
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 1001),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 2002),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 3, event: .reset, status: "Activations: 0", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 1001),
    ]
    let splicedReport = try GalleryInteractionVerifier.verify(
      events: splicedChange, expectation: expectation)
    XCTAssertFalse(splicedReport.passed)
    XCTAssertEqual(splicedReport.summary.distinctPIDCount, 2)
    XCTAssertTrue(
      splicedReport.mismatches.contains { $0.code == .pidMismatch && $0.eventIndex == 1 && $0.field == "pid" }
    )

    // Non-positive PID.
    let zeroPID = [
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 0),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 0),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 3, event: .reset, status: "Activations: 0", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 0),
    ]
    let zeroPIDReport = try GalleryInteractionVerifier.verify(
      events: zeroPID, expectation: expectation)
    XCTAssertFalse(zeroPIDReport.passed)
    XCTAssertTrue(zeroPIDReport.mismatches.contains { $0.code == .invalidPID && $0.eventIndex == 0 })
  }

  // MARK: - Forged Counters & Sequences

  func testRejectsForgedSequenceCallbackActivationAndResetCounters() throws {
    let buttonExpectation = GalleryInteractionExpectation(
      specimenID: "desktop.buttons.bordered.enabled",
      appearance: .light,
      controlKind: "button",
      enabled: true,
      initialStatus: "Activations: 0",
      expectedChanges: [.init(status: "Activations: 1")]
    )

    // 1) Non-contiguous sequence (1, 3, 4).
    let skippedSeq = [
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 3001),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 3, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 3001),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 4, event: .reset, status: "Activations: 0", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 3001),
    ]
    let skippedSeqReport = try GalleryInteractionVerifier.verify(
      events: skippedSeq, expectation: buttonExpectation)
    XCTAssertFalse(skippedSeqReport.passed)
    XCTAssertTrue(skippedSeqReport.mismatches.contains { $0.code == .sequenceMismatch && $0.eventIndex == 1 })
    XCTAssertTrue(skippedSeqReport.mismatches.contains { $0.code == .sequenceMismatch && $0.eventIndex == 2 })

    // 2) Forged callbackCount and activationCount on change + forged resetCount on reset.
    let forgedCounters = [
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 3002),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 2, callbackCount: 2, resetCount: 1, pid: 3002),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 3, event: .reset, status: "Activations: 0", activationCount: 1, callbackCount: 0, resetCount: 0, pid: 3002),
    ]
    let forgedReport = try GalleryInteractionVerifier.verify(
      events: forgedCounters, expectation: buttonExpectation)
    XCTAssertFalse(forgedReport.passed)
    let forgedCodes = Set(forgedReport.mismatches.map(\.code))
    XCTAssertTrue(forgedCodes.contains(.activationCountMismatch))
    XCTAssertTrue(forgedCodes.contains(.callbackCountMismatch))
    XCTAssertTrue(forgedCodes.contains(.resetCountMismatch))
    XCTAssertTrue(forgedCodes.contains(.resetCallbackCountMismatch))
    XCTAssertTrue(forgedCodes.contains(.finalCallbackCountMismatch))

    // 3) Reset erroneously increments cumulative callbackCount (1 -> 2).
    let resetIncrementsCallback = [
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 3003),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 3003),
      makeEvent(specimenID: "desktop.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 3, event: .reset, status: "Activations: 0", activationCount: 0, callbackCount: 2, resetCount: 1, pid: 3003),
    ]
    let resetIncReport = try GalleryInteractionVerifier.verify(
      events: resetIncrementsCallback, expectation: buttonExpectation)
    XCTAssertFalse(resetIncReport.passed)
    XCTAssertTrue(resetIncReport.mismatches.contains { $0.code == .resetCallbackCountMismatch && $0.eventIndex == 2 })

    // 4) Non-button (stepper) forging non-zero activationCount.
    let stepperExpectation = GalleryInteractionExpectation(
      specimenID: "mobile.values.stepper.custom",
      appearance: .light,
      controlKind: "stepper",
      enabled: true,
      initialStatus: "Value: 100%",
      expectedChanges: [.init(status: "Value: 125%")]
    )
    let forgedStepperAct = [
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 1, event: .initial, status: "Value: 100%", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 3004),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 2, event: .change, status: "Value: 125%", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 3004),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 3, event: .reset, status: "Value: 100%", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 3004),
    ]
    let forgedStepperReport = try GalleryInteractionVerifier.verify(
      events: forgedStepperAct, expectation: stepperExpectation)
    XCTAssertFalse(forgedStepperReport.passed)
    XCTAssertTrue(
      forgedStepperReport.mismatches.contains { $0.code == .activationCountMismatch && $0.eventIndex == 1 }
    )
  }

  // MARK: - Disabled Control Still Firing Callbacks

  func testRejectsDisabledControlWithCallbacksOrForgedCounters() throws {
    let disabledExpectation = GalleryInteractionExpectation(
      specimenID: "mobile.buttons.bordered.disabled",
      appearance: .light,
      controlKind: "button",
      enabled: false,
      initialStatus: "Disabled",
      expectedChanges: []
    )

    // 1) Disabled button still triggers a change callback.
    let disabledFired = [
      makeEvent(specimenID: "mobile.buttons.bordered.disabled", appearance: "light", controlKind: "button", enabled: false, sequence: 1, event: .initial, status: "Disabled", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 4001),
      makeEvent(specimenID: "mobile.buttons.bordered.disabled", appearance: "light", controlKind: "button", enabled: false, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 4001),
      makeEvent(specimenID: "mobile.buttons.bordered.disabled", appearance: "light", controlKind: "button", enabled: false, sequence: 3, event: .reset, status: "Disabled", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 4001),
    ]
    let firedReport = try GalleryInteractionVerifier.verify(
      events: disabledFired, expectation: disabledExpectation)
    XCTAssertFalse(firedReport.passed)
    let firedCodes = Set(firedReport.mismatches.map(\.code))
    XCTAssertTrue(firedCodes.contains(.disabledControlChanged))
    XCTAssertTrue(firedCodes.contains(.changeCountMismatch))
    XCTAssertTrue(firedCodes.contains(.finalCallbackCountMismatch))

    // 2) Disabled button has no change event but forged callbackCount on reset.
    let disabledForgedCallback = [
      makeEvent(specimenID: "mobile.buttons.bordered.disabled", appearance: "light", controlKind: "button", enabled: false, sequence: 1, event: .initial, status: "Disabled", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 4002),
      makeEvent(specimenID: "mobile.buttons.bordered.disabled", appearance: "light", controlKind: "button", enabled: false, sequence: 2, event: .reset, status: "Disabled", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 4002),
    ]
    let forgedDisabledReport = try GalleryInteractionVerifier.verify(
      events: disabledForgedCallback, expectation: disabledExpectation)
    XCTAssertFalse(forgedDisabledReport.passed)
    XCTAssertTrue(forgedDisabledReport.mismatches.contains { $0.code == .resetCallbackCountMismatch })
    XCTAssertTrue(forgedDisabledReport.mismatches.contains { $0.code == .finalCallbackCountMismatch })
  }

  // MARK: - Wrong Initial, Missing/Duplicate Reset, Out-of-Order Events

  func testRejectsWrongInitialResetAndEventOrdering() throws {
    let toggleExpectation = GalleryInteractionExpectation(
      specimenID: "desktop.toggles.checkbox.off",
      appearance: .light,
      controlKind: "toggle",
      enabled: true,
      initialStatus: "Value: Off",
      initialToggleValue: false,
      expectedChanges: [.init(status: "Value: On", toggleValue: true)]
    )

    // 1) Wrong initial status, wrong initial toggleValue, non-zero initial counters, and stuck reset state.
    let wrongInitialAndReset = [
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: On", activationCount: 1, callbackCount: 1, resetCount: 1, toggleValue: true, pid: 6001),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 2, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: 6001),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 3, event: .reset, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 1, toggleValue: true, pid: 6001),
    ]
    let wrongInitResetReport = try GalleryInteractionVerifier.verify(
      events: wrongInitialAndReset, expectation: toggleExpectation)
    XCTAssertFalse(wrongInitResetReport.passed)
    let codes1 = Set(wrongInitResetReport.mismatches.map(\.code))
    XCTAssertTrue(codes1.contains(.initialStatusMismatch))
    XCTAssertTrue(codes1.contains(.initialToggleValueMismatch))
    XCTAssertTrue(codes1.contains(.toggleValueUnchanged))
    XCTAssertTrue(codes1.contains(.resetStatusMismatch))
    XCTAssertTrue(codes1.contains(.resetToggleValueMismatch))

    // 2) Missing reset event.
    let missingReset = [
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 6002),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 2, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: 6002),
    ]
    let missingResetReport = try GalleryInteractionVerifier.verify(
      events: missingReset, expectation: toggleExpectation)
    XCTAssertFalse(missingResetReport.passed)
    XCTAssertTrue(missingResetReport.mismatches.contains { $0.code == .missingResetEvent })

    // 3) Change after reset + duplicate initial + duplicate reset.
    let disorderedEvents = [
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 6003),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 2, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 6003),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 3, event: .reset, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 1, toggleValue: false, pid: 6003),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 4, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 1, toggleValue: true, pid: 6003),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 5, event: .reset, status: "Value: Off", activationCount: 0, callbackCount: 1, resetCount: 2, toggleValue: false, pid: 6003),
    ]
    let disorderedReport = try GalleryInteractionVerifier.verify(
      events: disorderedEvents, expectation: toggleExpectation)
    XCTAssertFalse(disorderedReport.passed)
    let disorderedCodes = Set(disorderedReport.mismatches.map(\.code))
    XCTAssertTrue(disorderedCodes.contains(.duplicateInitialEvent))
    XCTAssertTrue(disorderedCodes.contains(.eventAfterReset))
    XCTAssertTrue(disorderedCodes.contains(.duplicateResetEvent))

    // 4) Missing initial event (starts directly with change).
    let missingInitial = [
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 1, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: 6004),
      makeEvent(specimenID: "desktop.toggles.checkbox.off", appearance: "light", controlKind: "toggle", enabled: true, sequence: 2, event: .reset, status: "Value: Off", activationCount: 0, callbackCount: 1, resetCount: 1, toggleValue: false, pid: 6004),
    ]
    let missingInitialReport = try GalleryInteractionVerifier.verify(
      events: missingInitial, expectation: toggleExpectation)
    XCTAssertFalse(missingInitialReport.passed)
    XCTAssertTrue(missingInitialReport.mismatches.contains { $0.code == .missingInitialEvent && $0.eventIndex == 0 })
  }

  // MARK: - Status Order, Lost/Extra Callbacks & Metadata Mismatches

  func testRejectsWrongStatusOrderLostOrExtraCallbacksAndMetadataMismatches() throws {
    let stepperExpectation = GalleryInteractionExpectation(
      specimenID: "mobile.values.stepper.custom",
      appearance: .light,
      controlKind: "stepper",
      enabled: true,
      initialStatus: "Value: 100%",
      expectedChanges: [
        .init(status: "Value: 125%"),
        .init(status: "Value: 150%"),
      ]
    )

    // 1) Reversed status order: 150% before 125%.
    let reversedOrder = [
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 1, event: .initial, status: "Value: 100%", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 7001),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 2, event: .change, status: "Value: 150%", activationCount: 0, callbackCount: 1, resetCount: 0, pid: 7001),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 3, event: .change, status: "Value: 125%", activationCount: 0, callbackCount: 2, resetCount: 0, pid: 7001),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 4, event: .reset, status: "Value: 100%", activationCount: 0, callbackCount: 2, resetCount: 1, pid: 7001),
    ]
    let reversedReport = try GalleryInteractionVerifier.verify(
      events: reversedOrder, expectation: stepperExpectation)
    XCTAssertFalse(reversedReport.passed)
    XCTAssertTrue(
      reversedReport.mismatches.contains { $0.code == .changeStatusMismatch && $0.eventIndex == 1 && $0.changeIndex == 0 }
    )
    XCTAssertTrue(
      reversedReport.mismatches.contains { $0.code == .changeStatusMismatch && $0.eventIndex == 2 && $0.changeIndex == 1 }
    )

    // 2) Lost second callback (1 observed vs 2 expected).
    let lostSecondCallback = [
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 1, event: .initial, status: "Value: 100%", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 7002),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 2, event: .change, status: "Value: 125%", activationCount: 0, callbackCount: 1, resetCount: 0, pid: 7002),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 3, event: .reset, status: "Value: 100%", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 7002),
    ]
    let lostReport = try GalleryInteractionVerifier.verify(
      events: lostSecondCallback, expectation: stepperExpectation)
    XCTAssertFalse(lostReport.passed)
    XCTAssertTrue(lostReport.mismatches.contains { $0.code == .changeCountMismatch })
    XCTAssertTrue(lostReport.mismatches.contains { $0.code == .finalCallbackCountMismatch })

    let lostReportJSON = try XCTUnwrap(String(data: try lostReport.jsonData(), encoding: .utf8))
    XCTAssertTrue(lostReportJSON.contains("\"eventIndex\" : null"))
    XCTAssertTrue(lostReportJSON.contains("\"change-count-mismatch\""))

    // 2b) Extra unexpected callback (3 observed vs 2 expected).
    let extraCallback = [
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 1, event: .initial, status: "Value: 100%", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 7004),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 2, event: .change, status: "Value: 125%", activationCount: 0, callbackCount: 1, resetCount: 0, pid: 7004),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 3, event: .change, status: "Value: 150%", activationCount: 0, callbackCount: 2, resetCount: 0, pid: 7004),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 4, event: .change, status: "Value: 175%", activationCount: 0, callbackCount: 3, resetCount: 0, pid: 7004),
      makeEvent(specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 5, event: .reset, status: "Value: 100%", activationCount: 0, callbackCount: 3, resetCount: 1, pid: 7004),
    ]
    let extraReport = try GalleryInteractionVerifier.verify(
      events: extraCallback, expectation: stepperExpectation)
    XCTAssertFalse(extraReport.passed)
    XCTAssertEqual(extraReport.summary.observedChangeCount, 3)
    XCTAssertEqual(extraReport.summary.expectedChangeCount, 2)
    XCTAssertTrue(extraReport.mismatches.contains { $0.code == .changeCountMismatch })
    XCTAssertTrue(extraReport.mismatches.contains { $0.code == .finalCallbackCountMismatch })

    // 3) Metadata mismatches: schemaVersion, specimenID, appearance, controlKind, enabled, unexpected toggleValue.
    let badMetadata = [
      makeEvent(schemaVersion: 2, specimenID: "wrong.specimen", appearance: "dark", controlKind: "button", enabled: false, sequence: 1, event: .initial, status: "Value: 100%", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 7003),
      makeEvent(schemaVersion: 1, specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 2, event: .change, status: "Value: 125%", activationCount: 0, callbackCount: 1, resetCount: 0, pid: 7003),
      makeEvent(schemaVersion: 1, specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 3, event: .change, status: "Value: 150%", activationCount: 0, callbackCount: 2, resetCount: 0, pid: 7003),
      makeEvent(schemaVersion: 1, specimenID: "mobile.values.stepper.custom", appearance: "light", controlKind: "stepper", enabled: true, sequence: 4, event: .reset, status: "Value: 100%", activationCount: 0, callbackCount: 2, resetCount: 1, pid: 7003),
    ]
    let badMetaReport = try GalleryInteractionVerifier.verify(
      events: badMetadata, expectation: stepperExpectation)
    XCTAssertFalse(badMetaReport.passed)
    let metaCodes = Set(badMetaReport.mismatches.map(\.code))
    XCTAssertTrue(metaCodes.contains(.schemaVersionMismatch))
    XCTAssertTrue(metaCodes.contains(.specimenIDMismatch))
    XCTAssertTrue(metaCodes.contains(.appearanceMismatch))
    XCTAssertTrue(metaCodes.contains(.controlKindMismatch))
    XCTAssertTrue(metaCodes.contains(.enabledMismatch))
    XCTAssertTrue(metaCodes.contains(.unexpectedToggleValue))
  }

  // MARK: - Sensitive Content Redaction

  func testSensitivePasswordsAndRawInputNeverLeakIntoDiagnosticsOrErrors() throws {
    let secret = "TopSecretPassphrase!987654"
    let secureExpectation = GalleryInteractionExpectation(
      specimenID: "mobile.textInputs.secureField.empty",
      appearance: .light,
      controlKind: "secureField",
      enabled: true,
      initialStatus: "Masked: empty",
      expectedChanges: [.init(status: "Masked: 26 chars")]
    )

    let leakyEvents = [
      makeEvent(specimenID: "mobile.textInputs.secureField.empty", appearance: "light", controlKind: "secureField", enabled: true, sequence: 1, event: .initial, status: "LeakInit:\(secret)", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 8001),
      makeEvent(specimenID: "mobile.textInputs.secureField.empty", appearance: "light", controlKind: "secureField", enabled: true, sequence: 2, event: .change, status: "Password: \(secret)", activationCount: 0, callbackCount: 1, resetCount: 0, pid: 8001),
      makeEvent(specimenID: "mobile.textInputs.secureField.empty", appearance: "light", controlKind: "secureField", enabled: true, sequence: 3, event: .reset, status: "LeakReset:\(secret)", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 8001),
    ]

    let report = try GalleryInteractionVerifier.verify(
      events: leakyEvents, expectation: secureExpectation)
    XCTAssertFalse(report.passed)
    let codes = Set(report.mismatches.map(\.code))
    XCTAssertEqual(codes, [.initialStatusMismatch, .changeStatusMismatch, .resetStatusMismatch])

    let reportJSON = try XCTUnwrap(String(data: try report.jsonData(prettyPrinted: true), encoding: .utf8))
    XCTAssertFalse(reportJSON.contains(secret))
    XCTAssertFalse(reportJSON.contains("TopSecret"))
    XCTAssertFalse(reportJSON.contains("LeakInit"))
    XCTAssertFalse(reportJSON.contains("LeakReset"))
    XCTAssertFalse(reportJSON.contains("Masked: 26 chars"))

    // Malformed JSON containing a secret must also never leak it through GalleryInteractionError.
    let malformedWithSecret = Data("[{\"event\": \"\(secret)\"}]".utf8)
    XCTAssertThrowsError(try GalleryInteractionVerifier.decodeEvents(from: malformedWithSecret)) { error in
      let message = String(describing: error)
      XCTAssertFalse(message.contains(secret))
      XCTAssertFalse(message.contains("TopSecret"))
    }
  }

  // MARK: - Invalid Inputs, Static Screenshots & Disk Round-Trip

  func testRejectsEmptyLogsStaticScreenshotsManifestsAndInvalidExpectations() throws {
    let validExpectation = GalleryInteractionExpectation(
      specimenID: "mobile.buttons.bordered.enabled",
      appearance: .light,
      controlKind: "button",
      enabled: true,
      initialStatus: "Activations: 0",
      expectedChanges: [.init(status: "Activations: 1")]
    )
    let validExpectationData = try validExpectation.jsonData(prettyPrinted: false)

    // 1) Empty events array.
    XCTAssertThrowsError(
      try GalleryInteractionVerifier.verify(events: [], expectation: validExpectation)
    ) { error in
      XCTAssertEqual(error as? GalleryInteractionError, .emptyEvents)
    }
    XCTAssertThrowsError(
      try GalleryInteractionVerifier.verify(eventsData: Data("[]".utf8), expectationData: validExpectationData)
    ) { error in
      XCTAssertEqual(error as? GalleryInteractionError, .emptyEvents)
    }

    // 2) Static PNG screenshot bytes must never pass or decode as events/expectation.
    let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00])
    XCTAssertThrowsError(
      try GalleryInteractionVerifier.verify(eventsData: pngBytes, expectationData: validExpectationData)
    ) { error in
      guard case GalleryInteractionError.invalidEventsJSON = error else {
        XCTFail("Expected invalidEventsJSON for PNG bytes, got \(error)")
        return
      }
    }
    XCTAssertThrowsError(
      try GalleryInteractionVerifier.decodeExpectation(from: pngBytes)
    ) { error in
      guard case GalleryInteractionError.invalidExpectationJSON = error else {
        XCTFail("Expected invalidExpectationJSON for PNG bytes, got \(error)")
        return
      }
    }

    // 3) Static gallery manifest JSON must not be accepted as events or expectation.
    let manifestJSON = Data(#"{"schemaVersion":1,"pageID":"desktop-buttons-light","cells":[]}"#.utf8)
    XCTAssertThrowsError(try GalleryInteractionVerifier.decodeEvents(from: manifestJSON)) { error in
      guard case GalleryInteractionError.invalidEventsJSON = error else {
        XCTFail("Expected invalidEventsJSON for manifest object, got \(error)")
        return
      }
    }
    XCTAssertThrowsError(try GalleryInteractionVerifier.decodeExpectation(from: manifestJSON)) { error in
      guard case GalleryInteractionError.invalidExpectationJSON = error else {
        XCTFail("Expected invalidExpectationJSON for manifest object, got \(error)")
        return
      }
    }

    // 4) Unknown event kind ("screenshot").
    let unknownEventJSON = Data("""
      [{"activationCount":0,"appearance":"light","callbackCount":0,"controlKind":"button","enabled":true,"event":"screenshot","pid":9001,"resetCount":0,"schemaVersion":1,"sequence":1,"specimenID":"mobile.buttons.bordered.enabled","status":"Activations: 0"}]
      """.utf8)
    XCTAssertThrowsError(try GalleryInteractionVerifier.decodeEvents(from: unknownEventJSON)) { error in
      guard case GalleryInteractionError.invalidEventsJSON = error else {
        XCTFail("Expected invalidEventsJSON for unknown event kind, got \(error)")
        return
      }
    }

    // 5) Expectation missing required expectedChanges field.
    let missingExpectedChangesJSON = Data("""
      {"schemaVersion":1,"specimenID":"mobile.buttons.bordered.enabled","appearance":"light","controlKind":"button","enabled":true,"initialStatus":"Activations: 0"}
      """.utf8)
    XCTAssertThrowsError(try GalleryInteractionVerifier.decodeExpectation(from: missingExpectedChangesJSON)) { error in
      guard case GalleryInteractionError.invalidExpectationJSON = error else {
        XCTFail("Expected invalidExpectationJSON when expectedChanges is omitted, got \(error)")
        return
      }
    }

    // 6) Unsupported schemaVersion & blank/contradictory expectations.
    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        schemaVersion: 2,
        specimenID: "mobile.buttons.bordered.enabled",
        appearance: .light,
        controlKind: "button",
        enabled: true,
        initialStatus: "Activations: 0",
        expectedChanges: [.init(status: "Activations: 1")]
      ).validate()
    ) { error in
      XCTAssertEqual(error as? GalleryInteractionError, .unsupportedExpectationSchemaVersion(2))
    }

    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "  ",
        appearance: .light,
        controlKind: "button",
        enabled: true,
        initialStatus: "Activations: 0",
        expectedChanges: [.init(status: "Activations: 1")]
      ).validate()
    ) { error in
      guard case GalleryInteractionError.invalidExpectationField(let field, _) = error else {
        XCTFail("Expected invalidExpectationField(specimenID), got \(error)")
        return
      }
      XCTAssertEqual(field, "specimenID")
    }

    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "mobile.buttons.bordered.disabled",
        appearance: .light,
        controlKind: "button",
        enabled: false,
        initialStatus: "Disabled",
        expectedChanges: [.init(status: "Activations: 1")]
      ).validate()
    ) { error in
      guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
        XCTFail("Expected contradictoryExpectation(expectedChanges), got \(error)")
        return
      }
      XCTAssertEqual(field, "expectedChanges")
    }

    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "mobile.buttons.bordered.enabled",
        appearance: .light,
        controlKind: "button",
        enabled: true,
        initialStatus: "Activations: 0",
        initialToggleValue: false,
        expectedChanges: [.init(status: "Activations: 1")]
      ).validate()
    ) { error in
      guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
        XCTFail("Expected contradictoryExpectation(initialToggleValue), got \(error)")
        return
      }
      XCTAssertEqual(field, "initialToggleValue")
    }

    XCTAssertThrowsError(
      try GalleryInteractionExpectation(
        specimenID: "desktop.toggles.checkbox.off",
        appearance: .light,
        controlKind: "toggle",
        enabled: true,
        initialStatus: "Value: Off",
        initialToggleValue: false,
        expectedChanges: [.init(status: "Value: Off", toggleValue: false)]
      ).validate()
    ) { error in
      guard case GalleryInteractionError.contradictoryExpectation(let field, _) = error else {
        XCTFail("Expected contradictoryExpectation(toggleValue), got \(error)")
        return
      }
      XCTAssertEqual(field, "expectedChanges[0].toggleValue")
    }

    // 7) File URL verification & unreadable files.
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-interaction-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let eventsURL = tempDir.appendingPathComponent("events.json")
    let expectationURL = tempDir.appendingPathComponent("expectation.json")
    let missingURL = tempDir.appendingPathComponent("missing.json")

    let sampleEventsJSON = """
      [{"activationCount": 0, "appearance": "light", "callbackCount": 0, "controlKind": "button", "enabled": true, "event": "initial", "pid": 9901, "resetCount": 0, "schemaVersion": 1, "sequence": 1, "specimenID": "mobile.buttons.bordered.enabled", "status": "Activations: 0"}, {"activationCount": 1, "appearance": "light", "callbackCount": 1, "controlKind": "button", "enabled": true, "event": "change", "pid": 9901, "resetCount": 0, "schemaVersion": 1, "sequence": 2, "specimenID": "mobile.buttons.bordered.enabled", "status": "Activations: 1"}, {"activationCount": 0, "appearance": "light", "callbackCount": 1, "controlKind": "button", "enabled": true, "event": "reset", "pid": 9901, "resetCount": 1, "schemaVersion": 1, "sequence": 3, "specimenID": "mobile.buttons.bordered.enabled", "status": "Activations: 0"}]
      """
    try Data(sampleEventsJSON.utf8).write(to: eventsURL)
    try validExpectationData.write(to: expectationURL)

    let diskReport = try GalleryInteractionVerifier.verify(
      eventsURL: eventsURL, expectationURL: expectationURL)
    XCTAssertTrue(diskReport.passed)

    XCTAssertThrowsError(
      try GalleryInteractionVerifier.verify(eventsURL: missingURL, expectationURL: expectationURL)
    ) { error in
      XCTAssertEqual(error as? GalleryInteractionError, .unreadableEventsFile(path: missingURL.path))
    }

    XCTAssertThrowsError(
      try GalleryInteractionVerifier.verify(eventsURL: eventsURL, expectationURL: missingURL)
    ) { error in
      XCTAssertEqual(error as? GalleryInteractionError, .unreadableExpectationFile(path: missingURL.path))
    }
  }

  // MARK: - Corrupted Extreme Counters (Overflow Safety) & Mixed Sessions

  func testExtremeCountersAndCorruptedIndicesNeverOverflowOrCrash() throws {
    let expectation = GalleryInteractionExpectation(
      specimenID: "mobile.buttons.bordered.enabled",
      appearance: .light,
      controlKind: "button",
      enabled: true,
      initialStatus: "Activations: 0",
      expectedChanges: [.init(status: "Activations: 1")]
    )

    // 1) Int.max counters on initial followed by change and reset must not trap on +1 arithmetic.
    let intMaxEvents = [
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: Int.max, event: .initial, status: "Activations: 0", activationCount: Int.max, callbackCount: Int.max, resetCount: Int.max, pid: Int.max),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: Int.max, event: .change, status: "Activations: 1", activationCount: Int.max, callbackCount: Int.max, resetCount: Int.max, pid: Int.max),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: Int.max, event: .reset, status: "Activations: 0", activationCount: Int.max, callbackCount: Int.max, resetCount: Int.max, pid: Int.max),
    ]
    let maxReport = try GalleryInteractionVerifier.verify(
      events: intMaxEvents, expectation: expectation)
    XCTAssertFalse(maxReport.passed)
    let maxCodes = Set(maxReport.mismatches.map(\.code))
    XCTAssertTrue(maxCodes.contains(.sequenceMismatch))
    XCTAssertTrue(maxCodes.contains(.activationCountMismatch))
    XCTAssertTrue(maxCodes.contains(.callbackCountMismatch))
    XCTAssertTrue(maxCodes.contains(.resetCountMismatch))
    XCTAssertTrue(maxCodes.contains(.resetCallbackCountMismatch))
    XCTAssertTrue(maxCodes.contains(.finalCallbackCountMismatch))
    XCTAssertEqual(try GalleryInteractionReport.decode(from: try maxReport.jsonData()), maxReport)

    // 2) Int.min values on pid, sequence, and counters must not trap.
    let intMinEvents = [
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: Int.min, event: .initial, status: "Activations: 0", activationCount: Int.min, callbackCount: Int.min, resetCount: Int.min, pid: Int.min),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: Int.min, event: .change, status: "Activations: 1", activationCount: Int.min, callbackCount: Int.min, resetCount: Int.min, pid: Int.min),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: Int.min, event: .reset, status: "Activations: 0", activationCount: Int.min, callbackCount: Int.min, resetCount: Int.min, pid: Int.min),
    ]
    let minReport = try GalleryInteractionVerifier.verify(
      events: intMinEvents, expectation: expectation)
    XCTAssertFalse(minReport.passed)
    let minCodes = Set(minReport.mismatches.map(\.code))
    XCTAssertTrue(minCodes.contains(.invalidPID))
    XCTAssertTrue(minCodes.contains(.sequenceMismatch))
    XCTAssertTrue(minCodes.contains(.activationCountMismatch))
    XCTAssertTrue(minCodes.contains(.callbackCountMismatch))
    XCTAssertTrue(minCodes.contains(.resetCountMismatch))

    // 3) Out-of-64-bit-range JSON integer is rejected as invalid JSON (CLI exit 2).
    let hugeCounterJSON = Data("""
      [{"activationCount":99999999999999999999999,"appearance":"light","callbackCount":0,"controlKind":"button","enabled":true,"event":"initial","pid":1001,"resetCount":0,"schemaVersion":1,"sequence":1,"specimenID":"mobile.buttons.bordered.enabled","status":"Activations: 0"}]
      """.utf8)
    XCTAssertThrowsError(try GalleryInteractionVerifier.decodeEvents(from: hugeCounterJSON)) { error in
      guard case GalleryInteractionError.invalidEventsJSON = error else {
        XCTFail("Expected invalidEventsJSON for integer overflow literal, got \(error)")
        return
      }
    }
  }

  func testRejectsMixedConcatenatedSessionsAndRedactsSensitiveIdentifiers() throws {
    let secret = "MixedSessionSecret#4242"
    let expectation = GalleryInteractionExpectation(
      specimenID: "mobile.buttons.bordered.enabled",
      appearance: .light,
      controlKind: "button",
      enabled: true,
      initialStatus: "Activations: 0",
      expectedChanges: [.init(status: "Activations: 1")]
    )

    // Two full runs concatenated into one array with a mixed control event carrying a sensitive string.
    let concatenated = [
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 1, event: .initial, status: "Activations: 0", activationCount: 0, callbackCount: 0, resetCount: 0, pid: 9101),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: 9101),
      makeEvent(specimenID: "mobile.buttons.bordered.enabled", appearance: "light", controlKind: "button", enabled: true, sequence: 3, event: .reset, status: "Activations: 0", activationCount: 0, callbackCount: 1, resetCount: 1, pid: 9101),
      makeEvent(specimenID: "other.\(secret)", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "SecretStatus:\(secret)", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: 9202),
      makeEvent(specimenID: "other.\(secret)", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 2, event: .change, status: "SecretStatus:\(secret)", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: 9202),
      makeEvent(specimenID: "other.\(secret)", appearance: "dark", controlKind: "toggle", enabled: true, sequence: 3, event: .reset, status: "SecretStatus:\(secret)", activationCount: 0, callbackCount: 1, resetCount: 1, toggleValue: false, pid: 9202),
    ]

    let report = try GalleryInteractionVerifier.verify(
      events: concatenated, expectation: expectation)
    XCTAssertFalse(report.passed)
    XCTAssertEqual(report.summary.distinctPIDCount, 2)
    XCTAssertEqual(report.summary.observedInitialCount, 2)
    XCTAssertEqual(report.summary.observedChangeCount, 2)
    XCTAssertEqual(report.summary.observedResetCount, 2)
    let codes = Set(report.mismatches.map(\.code))
    XCTAssertTrue(codes.contains(.duplicateInitialEvent))
    XCTAssertTrue(codes.contains(.eventAfterReset))
    XCTAssertTrue(codes.contains(.duplicateResetEvent))
    XCTAssertTrue(codes.contains(.pidMismatch))
    XCTAssertTrue(codes.contains(.specimenIDMismatch))
    XCTAssertTrue(codes.contains(.appearanceMismatch))
    XCTAssertTrue(codes.contains(.controlKindMismatch))
    XCTAssertTrue(codes.contains(.unexpectedToggleValue))
    XCTAssertTrue(codes.contains(.changeCountMismatch))

    let json = try XCTUnwrap(String(data: try report.jsonData(prettyPrinted: true), encoding: .utf8))
    XCTAssertFalse(json.contains(secret))
    XCTAssertFalse(json.contains("SecretStatus"))
  }

  // MARK: - Portability Hygiene

  func testGalleryInteractionFilesContainNoConditionalCompilationDirectives() throws {
    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // UIParityTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // UIParity
    let relativeFiles = [
      "Sources/UIParity/GalleryInteraction.swift",
      "Sources/UIParityCLI/main.swift",
      "Tests/UIParityTests/GalleryInteractionTests.swift",
    ]
    for relative in relativeFiles {
      let content = try String(
        contentsOf: packageRoot.appendingPathComponent(relative), encoding: .utf8)
      let hasDirective = content
        .split(separator: "\n", omittingEmptySubsequences: false)
        .contains { line in
          let trimmed = line.trimmingCharacters(in: .whitespaces)
          return trimmed.hasPrefix("#if ")
            || trimmed.hasPrefix("#elseif ")
            || trimmed == "#else"
            || trimmed == "#endif"
        }
      XCTAssertFalse(hasDirective, "\(relative) must not contain #if directives")
    }
  }

  // MARK: - Test Helpers

  private func makeEvent(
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
  ) -> GalleryInteractionEvent {
    GalleryInteractionEvent(
      schemaVersion: schemaVersion,
      specimenID: specimenID,
      appearance: appearance,
      controlKind: controlKind,
      enabled: enabled,
      sequence: sequence,
      event: event,
      status: status,
      activationCount: activationCount,
      callbackCount: callbackCount,
      resetCount: resetCount,
      toggleValue: toggleValue,
      pid: pid
    )
  }
}
