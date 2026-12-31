import ImageIO
import SwiftUI
import UIParity
import XCTest

/// Capture gallery control charts via the same platform capture adapter as ShapeCaptureTests.
/// Select pages via PARITY_GALLERY_PAGE or PARITY_GALLERY_PAGES (comma-separated IDs, "all",
/// "desktop", or "mobile"). Defaults to the current host platform's pages.
@MainActor
final class GalleryCaptureTests: XCTestCase {
  func testGalleryCatalogMetadata() throws {
    try GalleryCatalog.validate()
    XCTAssertEqual(GalleryLayout.canvasSize, CGSize(width: 304, height: 672))
    XCTAssertEqual(GalleryLayout.columns, 2)
    XCTAssertEqual(GalleryLayout.rows, 8)
    XCTAssertEqual(GalleryLayout.cellSize, CGSize(width: 152, height: 84))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "desktop.buttons.bordered.enabled"))
    XCTAssertNotNil(GalleryCatalog.page(id: "desktop-buttons-light"))
    XCTAssertNotNil(GalleryCatalog.page(id: "mobile-toggles-dark"))
    XCTAssertNotNil(GalleryCatalog.page(id: "desktop-values-light"))
    XCTAssertNotNil(GalleryCatalog.page(id: "desktop-values-dark"))
    XCTAssertNotNil(GalleryCatalog.page(id: "mobile-values-light"))
    XCTAssertNotNil(GalleryCatalog.page(id: "mobile-values-dark"))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "desktop.values.slider.continuous"))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "desktop.values.stepper.custom"))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "desktop.values.progress.default"))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "mobile.values.slider.stepped"))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "mobile.values.stepper.numeric"))
    XCTAssertNotNil(GalleryCatalog.specimen(id: "mobile.values.progress.default"))

    // Every registered group may dynamically add pages; enforce invariants across all registered templates.
    let registeredGroups: [any GalleryGroup.Type] = [
      GalleryValuesGroup.self,
      GalleryChoicesGroup.self,
      GalleryTextInputsGroup.self,
      GalleryContentGroup.self,
      GalleryLayoutGroup.self,
      GalleryActionsGroup.self,
      GalleryNavigationGroup.self,
      GalleryVisualsGroup.self,
      GalleryStateAndMotionGroup.self,
      GalleryCompositionGroup.self,
    ]
    let catalogTemplatesBySlug = Dictionary(
      uniqueKeysWithValues: GalleryCatalog.templates.map { ($0.slug, $0) }
    )
    var seenGroupIDs: Set<String> = []
    for group in registeredGroups {
      XCTAssertFalse(group.groupID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      XCTAssertTrue(seenGroupIDs.insert(group.groupID).inserted)
      for template in group.templates {
        XCTAssertEqual(template.category.rawValue, group.groupID)
        XCTAssertEqual(catalogTemplatesBySlug[template.slug], template)
      }
    }

    XCTAssertEqual(
      GalleryCatalog.pages.count,
      GalleryCatalog.templates.count * GalleryAppearance.allCases.count
    )
    var seenGlobalSpecimenIDs: Set<String> = []
    for template in GalleryCatalog.templates {
      XCTAssertFalse(template.specimens.isEmpty, "Registered template \(template.slug) must not be empty")
      XCTAssertLessThanOrEqual(template.specimens.count, GalleryLayout.capacity)
      for appearance in GalleryAppearance.allCases {
        let pageID = "\(template.slug)-\(appearance.rawValue)"
        let resolvedPage = try XCTUnwrap(GalleryCatalog.page(id: pageID))
        XCTAssertEqual(resolvedPage.template, template)
        XCTAssertEqual(resolvedPage.appearance, appearance)
      }
      var seenTemplateStates: Set<String> = []
      for specimen in template.specimens {
        XCTAssertTrue(seenGlobalSpecimenIDs.insert(specimen.id).inserted)
        XCTAssertEqual(GalleryCatalog.specimen(id: specimen.id), specimen)
        XCTAssertFalse(specimen.variant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertFalse(specimen.state.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let stateKey = "\(specimen.control.controlKind)|\(specimen.variant)|\(specimen.state)"
        XCTAssertTrue(
          seenTemplateStates.insert(stateKey).inserted,
          "Duplicate state '\(stateKey)' in \(template.slug)"
        )
      }
    }

    // Verify Choices group registration across light/dark, Picker/DatePicker, and selected/disabled states.
    XCTAssertFalse(GalleryChoicesGroup.templates.isEmpty)
    let choicesPlatforms = Set(GalleryChoicesGroup.templates.map(\.platform))
    XCTAssertEqual(choicesPlatforms, [.desktop, .mobile])
    for slug in ["desktop-choices", "mobile-choices"] {
      XCTAssertNotNil(GalleryCatalog.page(id: "\(slug)-light"))
      XCTAssertNotNil(GalleryCatalog.page(id: "\(slug)-dark"))
    }
    let choicesSpecimens = GalleryChoicesGroup.templates.flatMap(\.specimens)
    XCTAssertTrue(choicesSpecimens.contains { $0.control.controlKind == "picker" })
    XCTAssertTrue(choicesSpecimens.contains { $0.control.controlKind == "datePicker" })
    XCTAssertTrue(choicesSpecimens.contains { !$0.isEnabled })
    XCTAssertTrue(choicesSpecimens.contains { $0.isEnabled && $0.state == "first" })
    XCTAssertTrue(choicesSpecimens.contains { $0.isEnabled && $0.state == "mid" })
    XCTAssertTrue(choicesSpecimens.contains { $0.isEnabled && $0.state == "last" })
    let desktopSegmentedFirst = try XCTUnwrap(
      GalleryCatalog.specimen(id: "desktop.choices.picker.segmented.first")
    )
    XCTAssertTrue(desktopSegmentedFirst.isEnabled)
    XCTAssertNotNil(desktopSegmentedFirst.control.initialValueDescription)
    let desktopDateDisabled = try XCTUnwrap(
      GalleryCatalog.specimen(id: "desktop.choices.datePicker.date.disabled")
    )
    XCTAssertFalse(desktopDateDisabled.isEnabled)
    let mobileDateDefault = try XCTUnwrap(
      GalleryCatalog.specimen(id: "mobile.choices.datePicker.date.default")
    )
    XCTAssertEqual(mobileDateDefault.control.controlKind, "datePicker")
    XCTAssertTrue(mobileDateDefault.isEnabled)

    let catalogData = try GalleryCatalog.manifestJSONData()
    let decoded = try JSONDecoder().decode(GalleryCatalogManifest.self, from: catalogData)
    XCTAssertEqual(decoded.pages.count, GalleryCatalog.pages.count)
    for page in decoded.pages {
      XCTAssertEqual(page.canvasWidthPt, 304)
      XCTAssertEqual(page.canvasHeightPt, 672)
      XCTAssertEqual(page.columns, 2)
      XCTAssertEqual(page.rows, 8)
      XCTAssertEqual(page.cellWidthPt, 152)
      XCTAssertEqual(page.cellHeightPt, 84)
      XCTAssertFalse(page.cells.isEmpty)
    }

    let desktopButtonsPage = try XCTUnwrap(decoded.pages.first { $0.pageID == "desktop-buttons-light" })
    let borderedCell = try XCTUnwrap(
      desktopButtonsPage.cells.first { $0.id == "desktop.buttons.bordered.enabled" }
    )
    XCTAssertEqual(borderedCell.planIDs, ["desktop/buttons/standard-styles/default"])

    let desktopValuesPage = try XCTUnwrap(decoded.pages.first { $0.pageID == "desktop-values-light" })
    XCTAssertEqual(desktopValuesPage.cells.count, 16)
    let continuousSliderCell = try XCTUnwrap(
      desktopValuesPage.cells.first { $0.id == "desktop.values.slider.continuous" }
    )
    XCTAssertEqual(continuousSliderCell.planIDs, ["desktop/sliders-steppers/all-controls/default"])
    let zeroSliderCell = try XCTUnwrap(
      desktopValuesPage.cells.first { $0.id == "desktop.values.slider.zero" }
    )
    XCTAssertNil(zeroSliderCell.planIDs)

    let desktopChoicesLight = try XCTUnwrap(decoded.pages.first { $0.pageID == "desktop-choices-light" })
    let desktopChoicesDark = try XCTUnwrap(decoded.pages.first { $0.pageID == "desktop-choices-dark" })
    let mobileChoicesLight = try XCTUnwrap(decoded.pages.first { $0.pageID == "mobile-choices-light" })
    let mobileChoicesDark = try XCTUnwrap(decoded.pages.first { $0.pageID == "mobile-choices-dark" })
    for choicesPage in [desktopChoicesLight, desktopChoicesDark, mobileChoicesLight, mobileChoicesDark] {
      XCTAssertEqual(choicesPage.category, "choices")
      XCTAssertTrue(choicesPage.cells.contains { $0.controlKind == "picker" })
      XCTAssertTrue(choicesPage.cells.contains { $0.controlKind == "datePicker" })
      XCTAssertTrue(choicesPage.cells.contains { !$0.isEnabled })
    }
    let desktopChoicesSegCell = try XCTUnwrap(
      desktopChoicesLight.cells.first { $0.id == "desktop.choices.picker.segmented.first" }
    )
    XCTAssertEqual(desktopChoicesSegCell.controlKind, "picker")
    XCTAssertEqual(desktopChoicesSegCell.style, "segmented")
    XCTAssertEqual(desktopChoicesSegCell.planIDs, ["desktop/pickers/all-styles/default"])
    let desktopChoicesLastCell = try XCTUnwrap(
      desktopChoicesLight.cells.first { $0.id == "desktop.choices.picker.segmented.last" }
    )
    XCTAssertNil(desktopChoicesLastCell.planIDs)
    let mobileChoicesDateCell = try XCTUnwrap(
      mobileChoicesLight.cells.first { $0.id == "mobile.choices.datePicker.date.default" }
    )
    XCTAssertEqual(mobileChoicesDateCell.controlKind, "datePicker")
    XCTAssertEqual(mobileChoicesDateCell.planIDs, ["mobile/catalog/date-picker/stage/default"])
    let mobileChoicesDisabledDateCell = try XCTUnwrap(
      mobileChoicesDark.cells.first { $0.id == "mobile.choices.datePicker.date.disabled" }
    )
    XCTAssertFalse(mobileChoicesDisabledDateCell.isEnabled)
    XCTAssertNil(mobileChoicesDisabledDateCell.planIDs)

    let choicesSpecimenData = try mobileDateDefault.manifestJSONData(
      appearance: .light,
      displayScale: 3
    )
    let decodedChoicesSpecimen = try JSONDecoder().decode(
      GallerySpecimenManifest.self,
      from: choicesSpecimenData
    )
    XCTAssertEqual(decodedChoicesSpecimen.specimenID, mobileDateDefault.id)
    XCTAssertEqual(decodedChoicesSpecimen.appearance, "light")
    XCTAssertEqual(decodedChoicesSpecimen.cell.category, "choices")
    XCTAssertEqual(decodedChoicesSpecimen.cell.controlKind, "datePicker")
    XCTAssertEqual(decodedChoicesSpecimen.cell.planIDs, ["mobile/catalog/date-picker/stage/default"])

    let sample = try XCTUnwrap(GalleryCatalog.specimen(id: "desktop.buttons.bordered.enabled"))
    let activity = GalleryWindowActivityInfo(
      requested: .active,
      effective: .active,
      mode: .simulatedControlActiveState,
      isSimulated: true
    )
    let specimenData = try sample.manifestJSONData(
      appearance: .dark,
      displayScale: 2,
      windowActivity: activity
    )
    let decodedSpecimen = try JSONDecoder().decode(GallerySpecimenManifest.self, from: specimenData)
    XCTAssertEqual(decodedSpecimen.specimenID, sample.id)
    XCTAssertEqual(decodedSpecimen.appearance, "dark")
    XCTAssertEqual(decodedSpecimen.backgroundHex, "#000000")
    XCTAssertEqual(decodedSpecimen.canvasWidthPt, 152)
    XCTAssertEqual(decodedSpecimen.canvasHeightPt, 84)
    XCTAssertEqual(decodedSpecimen.windowActivity, activity)
    XCTAssertEqual(decodedSpecimen.cell.planIDs, ["desktop/buttons/standard-styles/default"])
  }

  func testGalleryCatalogValidationRules() throws {
    let validSpecimen = try XCTUnwrap(GalleryCatalog.specimen(id: "desktop.values.slider.continuous"))
    let validTemplate = GalleryPageTemplate(
      slug: "desktop-values-check",
      title: "Check",
      platform: .desktop,
      category: .values,
      specimens: [validSpecimen]
    )
    try GalleryCatalog.validate(templates: [validTemplate])

    // Reject empty pages.
    let emptyPage = GalleryPageTemplate(
      slug: "desktop-empty",
      title: "Empty",
      platform: .desktop,
      category: .values,
      specimens: []
    )
    XCTAssertThrowsError(try GalleryCatalog.validate(templates: [emptyPage]))

    // Reject duplicate specimen IDs within a page and across pages.
    let duplicateWithinPage = GalleryPageTemplate(
      slug: "desktop-dup-inner",
      title: "Dup Inner",
      platform: .desktop,
      category: .values,
      specimens: [validSpecimen, validSpecimen]
    )
    XCTAssertThrowsError(try GalleryCatalog.validate(templates: [duplicateWithinPage]))

    let secondTemplateSameSpecimen = GalleryPageTemplate(
      slug: "desktop-dup-cross",
      title: "Dup Cross",
      platform: .desktop,
      category: .values,
      specimens: [validSpecimen]
    )
    XCTAssertThrowsError(try GalleryCatalog.validate(templates: [validTemplate, secondTemplateSameSpecimen]))

    // Reject duplicate template slugs.
    let otherSpecimen = try XCTUnwrap(GalleryCatalog.specimen(id: "desktop.values.progress.default"))
    let sameSlugTemplate = GalleryPageTemplate(
      slug: "desktop-values-check",
      title: "Duplicate Slug",
      platform: .desktop,
      category: .values,
      specimens: [otherSpecimen]
    )
    XCTAssertThrowsError(try GalleryCatalog.validate(templates: [validTemplate, sameSlugTemplate]))

    // Reject > 16 specimens in one page.
    let tooManySpecimens: [GallerySpecimen] = (0...GalleryLayout.capacity).map { idx in
      GallerySpecimen(
        id: "desktop.values.overflow.\(idx)",
        platform: .desktop,
        category: .values,
        variant: "overflow",
        state: "s\(idx)",
        title: "Overflow",
        summary: "Overflow test",
        control: validSpecimen.control
      )
    }
    let overflowPage = GalleryPageTemplate(
      slug: "desktop-overflow",
      title: "Overflow",
      platform: .desktop,
      category: .values,
      specimens: tooManySpecimens
    )
    XCTAssertThrowsError(try GalleryCatalog.validate(templates: [overflowPage]))

    // Reject blank or duplicate planIDs.
    let blankPlanSpecimen = GallerySpecimen(
      id: "desktop.values.badplan.blank",
      platform: .desktop,
      category: .values,
      variant: "slider",
      state: "bad",
      title: "Bad",
      summary: "Blank planID",
      planIDs: [" "],
      control: validSpecimen.control
    )
    XCTAssertThrowsError(
      try GalleryCatalog.validate(templates: [
        GalleryPageTemplate(
          slug: "desktop-bad-plan",
          title: "Bad Plan",
          platform: .desktop,
          category: .values,
          specimens: [blankPlanSpecimen]
        ),
      ])
    )

    let dupPlanSpecimen = GallerySpecimen(
      id: "desktop.values.badplan.dup",
      platform: .desktop,
      category: .values,
      variant: "slider",
      state: "bad",
      title: "Bad",
      summary: "Duplicate planID",
      planIDs: ["desktop/sliders-steppers/all-controls/default", "desktop/sliders-steppers/all-controls/default"],
      control: validSpecimen.control
    )
    XCTAssertThrowsError(
      try GalleryCatalog.validate(templates: [
        GalleryPageTemplate(
          slug: "desktop-dup-plan",
          title: "Dup Plan",
          platform: .desktop,
          category: .values,
          specimens: [dupPlanSpecimen]
        ),
      ])
    )
  }

  func testProbeCLIArgumentParsingAndValidation() throws {
    let bordered = try XCTUnwrap(GalleryCatalog.specimen(id: "desktop.buttons.bordered.enabled"))
    let page = try XCTUnwrap(GalleryCatalog.page(id: "desktop-buttons-light"))

    XCTAssertEqual(try GalleryProbeCLI.parse(["paint"]), .shape("paint"))
    XCTAssertEqual(try GalleryProbeCLI.parse(["corners"]), .shape("corners"))
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["gallery", "desktop-buttons-light"]),
      .gallery(page, windowActivity: nil)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["--gallery", "desktop-buttons-light", "--window-activity", "active"]),
      .gallery(page, windowActivity: .active)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse(
        ["gallery"],
        environment: [
          "PARITY_GALLERY_PAGE": "desktop-buttons-light",
          "PARITY_WINDOW_ACTIVITY": "inactive",
        ]
      ),
      .gallery(page, windowActivity: .inactive)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["specimen", "desktop.buttons.bordered.enabled"]),
      .specimen(bordered, appearance: .light, windowActivity: nil)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["specimen", "desktop.buttons.bordered.enabled", "dark"]),
      .specimen(bordered, appearance: .dark, windowActivity: nil)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse([
        "--specimen", "desktop.buttons.bordered.enabled",
        "--appearance", "dark",
        "--window-activity", "active",
      ]),
      .specimen(bordered, appearance: .dark, windowActivity: .active)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse(
        ["specimen"],
        environment: [
          "PARITY_GALLERY_DEMO": "desktop.buttons.bordered.enabled",
          "PARITY_GALLERY_APPEARANCE": "dark",
          "PARITY_WINDOW_ACTIVITY": "inactive",
        ]
      ),
      .specimen(bordered, appearance: .dark, windowActivity: .inactive)
    )
    XCTAssertEqual(try GalleryProbeCLI.parse(["gallery-list"]), .galleryList)
    XCTAssertEqual(try GalleryProbeCLI.parse(["gallery-manifest"]), .galleryManifest(nil))
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["gallery-manifest", "desktop-buttons-light"]),
      .galleryManifest(page)
    )
    XCTAssertEqual(try GalleryProbeCLI.parse(["specimen-list"]), .specimenList)
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["specimen-manifest", "desktop.buttons.bordered.enabled", "dark"]),
      .specimenManifest(bordered, appearance: .dark)
    )
    let valuesPage = try XCTUnwrap(GalleryCatalog.page(id: "desktop-values-light"))
    let sliderSample = try XCTUnwrap(GalleryCatalog.specimen(id: "desktop.values.slider.continuous"))
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["gallery", "desktop-values-light"]),
      .gallery(valuesPage, windowActivity: nil)
    )
    XCTAssertEqual(
      try GalleryProbeCLI.parse(["specimen", "desktop.values.slider.continuous", "dark"]),
      .specimen(sliderSample, appearance: .dark, windowActivity: nil)
    )

    assertCLIError([], expected: .missingCommand)
    assertCLIError(["unknown-cmd"], expected: .unknownCommand("unknown-cmd"))
    assertCLIError(["--unknown-flag"], expected: .unknownCommand("--unknown-flag"))
    assertCLIError(["paint", "extra"], expected: .unexpectedArguments(["extra"]))
    assertCLIError(["gallery-list", "extra"], expected: .unexpectedArguments(["extra"]))
    assertCLIError(["specimen-list", "extra"], expected: .unexpectedArguments(["extra"]))
    assertCLIError(["gallery"], expected: .missingGalleryPage)
    assertCLIError(["gallery", "no-such-page"], expected: .unknownGalleryPage("no-such-page"))
    assertCLIError(
      ["gallery", "desktop-buttons-light", "--bogus"],
      expected: .unknownOption("--bogus")
    )
    assertCLIError(
      ["gallery", "desktop-buttons-light", "--window-activity"],
      expected: .missingOptionValue("--window-activity")
    )
    assertCLIError(
      ["gallery", "desktop-buttons-light", "--window-activity", "foreground"],
      expected: .invalidWindowActivity("foreground")
    )
    assertCLIError(["specimen"], expected: .missingSpecimenID)
    assertCLIError(["specimen", "no.such.specimen"], expected: .unknownSpecimen("no.such.specimen"))
    assertCLIError(
      ["specimen", "desktop.buttons.bordered.enabled", "sepia"],
      expected: .invalidAppearance("sepia")
    )
    assertCLIError(
      ["specimen", "desktop.buttons.bordered.enabled", "--appearance"],
      expected: .missingOptionValue("--appearance")
    )
    assertCLIError(
      ["specimen", "desktop.buttons.bordered.enabled", "light", "--appearance", "dark"],
      expected: .duplicateOption("--appearance")
    )
    assertCLIError(
      ["specimen", "desktop.buttons.bordered.enabled", "--bogus", "1"],
      expected: .unknownOption("--bogus")
    )
    assertCLIError(
      ["specimen", "desktop.buttons.bordered.enabled", "light", "extra"],
      expected: .unexpectedArguments(["extra"])
    )
    assertCLIError(
      ["specimen-manifest", "desktop.buttons.bordered.enabled", "--window-activity", "active"],
      expected: .unknownOption("--window-activity")
    )
    assertCLIError(
      ["gallery-manifest", "--bogus"],
      expected: .unknownOption("--bogus")
    )
    assertCLIError(
      ["gallery-manifest", "desktop-buttons-light", "extra"],
      expected: .unexpectedArguments(["extra"])
    )
  }

  func testDesktopFocusOptionsAndStrategyMapping() throws {
    // Default environment preserves legacy simulated active and legacy inactive modes.
    let defaultOptions = try GalleryDesktopFocusOptions.parse(environment: [:])
    XCTAssertEqual(defaultOptions, GalleryDesktopFocusOptions(realFocus: false, focusCycle: false))

    let legacyInactive = defaultOptions.strategy(for: nil)
    XCTAssertEqual(legacyInactive, .legacyInactive)
    XCTAssertFalse(legacyInactive.appliesSimulatedControlActiveOverride)
    XCTAssertFalse(legacyInactive.allowsWindowActivation)
    XCTAssertFalse(legacyInactive.requiresDirectSnapshot)
    XCTAssertNil(legacyInactive.requiredHostFocusDuringCapture)
    XCTAssertEqual(
      legacyInactive.windowActivityInfo(hostFocused: false),
      GalleryWindowActivityInfo(
        requested: .inactive,
        effective: .inactive,
        mode: .hostInactiveWindow,
        isSimulated: false
      )
    )
    XCTAssertEqual(
      legacyInactive.windowActivityInfo(hostFocused: true),
      GalleryWindowActivityInfo(
        requested: .inactive,
        effective: .active,
        mode: .hostForeground,
        isSimulated: false
      )
    )

    let simulatedActive = defaultOptions.strategy(for: .active)
    XCTAssertEqual(simulatedActive, .simulatedActive)
    XCTAssertTrue(simulatedActive.appliesSimulatedControlActiveOverride)
    XCTAssertFalse(simulatedActive.allowsWindowActivation)
    XCTAssertFalse(simulatedActive.requiresDirectSnapshot)
    XCTAssertNil(simulatedActive.requiredHostFocusDuringCapture)
    XCTAssertEqual(
      simulatedActive.windowActivityInfo(hostFocused: false),
      GalleryWindowActivityInfo(
        requested: .active,
        effective: .active,
        mode: .simulatedControlActiveState,
        isSimulated: true
      )
    )

    // Explicit opt-in: PARITY_REAL_FOCUS=1 + --window-activity active -> real hostForeground, no override.
    let realFocusOptions = try GalleryDesktopFocusOptions.parse(
      environment: ["PARITY_REAL_FOCUS": "1", "PARITY_FOCUS_CYCLE": "0"]
    )
    XCTAssertEqual(realFocusOptions, GalleryDesktopFocusOptions(realFocus: true, focusCycle: false))

    let realActive = realFocusOptions.strategy(for: .active)
    XCTAssertEqual(realActive, .realActive)
    XCTAssertFalse(realActive.appliesSimulatedControlActiveOverride)
    XCTAssertTrue(realActive.allowsWindowActivation)
    XCTAssertTrue(realActive.requiresDirectSnapshot)
    XCTAssertEqual(realActive.requiredHostFocusDuringCapture, true)
    XCTAssertEqual(
      realActive.windowActivityInfo(hostFocused: true),
      GalleryWindowActivityInfo(
        requested: .active,
        effective: .active,
        mode: .hostForeground,
        isSimulated: false
      )
    )

    // Explicit opt-in: PARITY_REAL_FOCUS=1 + --window-activity inactive (or omitted) -> real hostInactiveWindow.
    let realInactive = realFocusOptions.strategy(for: .inactive)
    XCTAssertEqual(realInactive, .realInactive)
    XCTAssertEqual(realFocusOptions.strategy(for: nil), .realInactive)
    XCTAssertFalse(realInactive.appliesSimulatedControlActiveOverride)
    XCTAssertFalse(realInactive.allowsWindowActivation)
    XCTAssertTrue(realInactive.requiresDirectSnapshot)
    XCTAssertEqual(realInactive.requiredHostFocusDuringCapture, false)
    XCTAssertEqual(
      realInactive.windowActivityInfo(hostFocused: false),
      GalleryWindowActivityInfo(
        requested: .inactive,
        effective: .inactive,
        mode: .hostInactiveWindow,
        isSimulated: false
      )
    )

    // Same-window focus cycle: PARITY_FOCUS_CYCLE=1 -> no override, real activation + directSnapshot.
    let cycleOptions = try GalleryDesktopFocusOptions.parse(
      environment: ["PARITY_FOCUS_CYCLE": " 1 "]
    )
    XCTAssertEqual(cycleOptions, GalleryDesktopFocusOptions(realFocus: false, focusCycle: true))
    let cycleStrategy = cycleOptions.strategy(for: nil)
    XCTAssertEqual(cycleStrategy, .focusCycle)
    XCTAssertEqual(cycleOptions.strategy(for: .active), .focusCycle)
    XCTAssertFalse(cycleStrategy.appliesSimulatedControlActiveOverride)
    XCTAssertTrue(cycleStrategy.allowsWindowActivation)
    XCTAssertTrue(cycleStrategy.requiresDirectSnapshot)

    // Invalid boolean flag values must fail loudly.
    XCTAssertThrowsError(
      try GalleryDesktopFocusOptions.parse(environment: ["PARITY_REAL_FOCUS": "true"])
    ) { error in
      XCTAssertEqual(error as? GalleryProbeArgumentError, .invalidRealFocus("true"))
    }
    XCTAssertThrowsError(
      try GalleryDesktopFocusOptions.parse(environment: ["PARITY_FOCUS_CYCLE": "2"])
    ) { error in
      XCTAssertEqual(error as? GalleryProbeArgumentError, .invalidFocusCycle("2"))
    }
  }

  func testGalleryPages() async throws {
    try GalleryCatalog.validate()
    let env = ProcessInfo.processInfo.environment
    let pages = try GalleryCatalog.resolvePages(
      singlePageID: env["PARITY_GALLERY_PAGE"],
      pageList: env["PARITY_GALLERY_PAGES"],
      defaultPlatform: ChartCapture.hostPlatform
    )
    let windowActivity = try GalleryWindowActivity.parse(env["PARITY_WINDOW_ACTIVITY"])
    XCTAssertFalse(pages.isEmpty)

    let catalogAttachment = XCTAttachment(
      data: try GalleryCatalog.manifestJSONData(),
      uniformTypeIdentifier: "public.json"
    )
    catalogAttachment.name = "gallery-catalog.json"
    catalogAttachment.lifetime = .keepAlways
    add(catalogAttachment)

    for page in pages {
      try await capture(page, windowActivity: windowActivity)
    }
  }

  private func capture(_ page: GalleryPage, windowActivity: GalleryWindowActivity?) async throws {
    let capture = try ChartCapture(galleryPage: page, windowActivity: windowActivity)
    defer { capture.close() }
    let scale = capture.scale
    let activity = capture.windowActivityInfo
    try await Task.sleep(for: .milliseconds(650))
    try await capture.prepare()

    let expectedWidth = Int((GalleryLayout.canvasSize.width * scale).rounded())
    let expectedHeight = Int((GalleryLayout.canvasSize.height * scale).rounded())
    var firstImage: CGImage?

    for index in 0..<3 {
      let png = try await capture.png()
      let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
      XCTAssertEqual(image.width, expectedWidth, "\(page.id) width mismatch on frame \(index)")
      XCTAssertEqual(image.height, expectedHeight, "\(page.id) height mismatch on frame \(index)")

      let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      attachment.name = "\(page.id)-screen-\(index).png"
      attachment.lifetime = .keepAlways
      add(attachment)

      if let firstImage {
        let diff = try PixelMeasurements.difference(reference: firstImage, actual: image)
        XCTAssertTrue(
          diff.isIdentical,
          "\(page.id) had \(diff.changedPixels) unstable pixels on frame \(index)"
        )
      } else {
        firstImage = image
      }

      if index < 2 {
        try await Task.sleep(for: .milliseconds(120))
      }
    }

    let manifestData = try page.manifestJSONData(displayScale: scale, windowActivity: activity)
    let manifestAttachment = XCTAttachment(data: manifestData, uniformTypeIdentifier: "public.json")
    manifestAttachment.name = "\(page.id)-manifest.json"
    manifestAttachment.lifetime = .keepAlways
    add(manifestAttachment)

    let frames = Dictionary(uniqueKeysWithValues: page.cells.map { ($0.id, $0.rect) })
    var report = try ParityReport(
      scene: "gallery/" + page.id,
      appearance: page.appearance.rawValue,
      imageSource: .screenshot,
      scale: scale,
      canvasSize: GalleryLayout.canvasSize,
      frames: frames
    )
    report.inputs = [
      "columns": Double(GalleryLayout.columns),
      "rows": Double(GalleryLayout.rows),
      "cellWidthPt": GalleryLayout.cellWidthPt,
      "cellHeightPt": GalleryLayout.cellHeightPt,
      "simulatedControlActiveState": activity.isSimulated ? 1 : 0,
      "effectiveWindowActive": activity.effective == .active ? 1 : 0,
    ]
    let reportAttachment = XCTAttachment(
      data: try report.jsonData(),
      uniformTypeIdentifier: "public.json"
    )
    reportAttachment.name = "\(page.id)-screen-0.json"
    reportAttachment.lifetime = .keepAlways
    add(reportAttachment)
  }

  private func assertCLIError(
    _ args: [String],
    environment: [String: String] = [:],
    expected: GalleryProbeArgumentError,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertThrowsError(
      try GalleryProbeCLI.parse(args, environment: environment),
      file: file,
      line: line
    ) { error in
      XCTAssertEqual(error as? GalleryProbeArgumentError, expected, file: file, line: line)
    }
  }
}
