import Foundation

enum GalleryCatalogError: Error, Equatable, CustomStringConvertible, Sendable {
  case unknownPage(String)
  case invalidCatalog(String)

  var description: String {
    switch self {
    case .unknownPage(let id):
      "Unknown gallery page '\(id)'. Available: \(GalleryCatalog.pages.map(\.id).joined(separator: ", "))"
    case .invalidCatalog(let reason):
      "Invalid gallery catalog: \(reason)"
    }
  }
}

/// Data-only registry of gallery templates, pages and stable specimen IDs.
/// New control groups live in `Gallery/Groups/*.swift` and register here automatically.
enum GalleryCatalog {
  static let templates: [GalleryPageTemplate] = {
    var all: [GalleryPageTemplate] = [
      desktopButtonsTemplate,
      desktopTogglesTemplate,
      mobileButtonsTemplate,
      mobileTogglesTemplate,
    ]
    all.append(contentsOf: GalleryValuesGroup.templates)
    all.append(contentsOf: GalleryChoicesGroup.templates)
    all.append(contentsOf: GalleryTextInputsGroup.templates)
    all.append(contentsOf: GalleryContentGroup.templates)
    all.append(contentsOf: GalleryLayoutGroup.templates)
    all.append(contentsOf: GalleryActionsGroup.templates)
    all.append(contentsOf: GalleryNavigationGroup.templates)
    all.append(contentsOf: GalleryVisualsGroup.templates)
    all.append(contentsOf: GalleryStateAndMotionGroup.templates)
    all.append(contentsOf: GalleryCompositionGroup.templates)
    all.append(contentsOf: GalleryButtonEventsGroup.templates)
    all.append(contentsOf: GalleryToggleEventsGroup.templates)
    all.append(contentsOf: GalleryLaunchCasesGroup.templates)
    all.append(contentsOf: GalleryButtonBackdropsGroup.templates)
    all.append(contentsOf: GalleryButtonTintsGroup.templates)
    all.append(contentsOf: GalleryTextMetricsGroup.templates)
    all.append(contentsOf: GalleryTextAlignmentGroup.templates)
    return all
  }()

  static let pages: [GalleryPage] = templates.flatMap { template in
    GalleryAppearance.allCases.map { appearance in
      GalleryPage(template: template, appearance: appearance)
    }
  }

  static let specimens: [GallerySpecimen] = templates.flatMap(\.specimens)

  static func templates(for platform: GalleryPlatform) -> [GalleryPageTemplate] {
    templates.filter { $0.platform == platform }
  }

  static func pages(for platform: GalleryPlatform) -> [GalleryPage] {
    pages.filter { $0.platform == platform }
  }

  static func specimens(for platform: GalleryPlatform) -> [GallerySpecimen] {
    specimens.filter { $0.platform == platform }
  }

  static func page(id: String) -> GalleryPage? {
    let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines)
    return pages.first { $0.id == normalized }
  }

  static func specimen(id: String) -> GallerySpecimen? {
    let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines)
    return specimens.first { $0.id == normalized }
  }

  static func resolvePages(
    singlePageID: String?,
    pageList: String?,
    defaultPlatform: GalleryPlatform
  ) throws -> [GalleryPage] {
    if let rawSingle = singlePageID?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawSingle.isEmpty
    {
      guard let page = page(id: rawSingle) else { throw GalleryCatalogError.unknownPage(rawSingle) }
      return [page]
    }
    if let rawList = pageList?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawList.isEmpty
    {
      switch rawList.lowercased() {
      case "all":
        return pages
      case "desktop":
        return pages(for: .desktop)
      case "mobile":
        return pages(for: .mobile)
      default:
        let tokens = rawList
          .split(separator: ",")
          .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return pages(for: defaultPlatform) }
        return try tokens.map { token in
          guard let page = page(id: token) else { throw GalleryCatalogError.unknownPage(token) }
          return page
        }
      }
    }
    return pages(for: defaultPlatform)
  }

  static func validate() throws {
    try validate(templates: templates)
  }

  static func validate(templates: [GalleryPageTemplate]) throws {
    var seenTemplateSlugs: Set<String> = []
    var seenPageIDs: Set<String> = []
    var seenSpecimenIDs: Set<String> = []
    for template in templates {
      let slug = template.slug.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !slug.isEmpty, slug == template.slug else {
        throw GalleryCatalogError.invalidCatalog("Empty or untrimmed template slug '\(template.slug)'")
      }
      guard !template.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw GalleryCatalogError.invalidCatalog("Empty template title in \(template.slug)")
      }
      guard seenTemplateSlugs.insert(template.slug).inserted else {
        throw GalleryCatalogError.invalidCatalog("Duplicate template slug \(template.slug)")
      }
      guard !template.specimens.isEmpty, template.specimens.count <= GalleryLayout.capacity else {
        throw GalleryCatalogError.invalidCatalog(
          "Template \(template.slug) has \(template.specimens.count) specimens (must be 1...\(GalleryLayout.capacity))"
        )
      }
      for specimen in template.specimens {
        let id = specimen.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id == specimen.id else {
          throw GalleryCatalogError.invalidCatalog("Empty or untrimmed specimen ID in \(template.slug)")
        }
        guard specimen.platform == template.platform else {
          throw GalleryCatalogError.invalidCatalog(
            "Specimen \(specimen.id) platform \(specimen.platform.rawValue) does not match \(template.slug)"
          )
        }
        guard specimen.category == template.category else {
          throw GalleryCatalogError.invalidCatalog(
            "Specimen \(specimen.id) category \(specimen.category.rawValue) does not match \(template.slug)"
          )
        }
        guard seenSpecimenIDs.insert(specimen.id).inserted else {
          throw GalleryCatalogError.invalidCatalog("Duplicate specimen ID \(specimen.id)")
        }
        var seenPlanIDs: Set<String> = []
        for planID in specimen.planIDs {
          let trimmedPlan = planID.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !trimmedPlan.isEmpty, trimmedPlan == planID else {
            throw GalleryCatalogError.invalidCatalog(
              "Invalid empty or untrimmed planID '\(planID)' in \(specimen.id)"
            )
          }
          guard seenPlanIDs.insert(planID).inserted else {
            throw GalleryCatalogError.invalidCatalog(
              "Duplicate planID '\(planID)' in \(specimen.id)"
            )
          }
        }
      }
      for appearance in GalleryAppearance.allCases {
        let page = GalleryPage(template: template, appearance: appearance)
        guard seenPageIDs.insert(page.id).inserted else {
          throw GalleryCatalogError.invalidCatalog("Duplicate page ID \(page.id)")
        }
      }
    }
  }

  // MARK: - Batch 1 Templates

  private static let desktopButtonsTemplate = GalleryPageTemplate(
    slug: "desktop-buttons",
    title: "Desktop Buttons",
    platform: .desktop,
    category: .buttons,
    specimens: [
      button(
        "desktop.buttons.default.enabled",
        platform: .desktop, variant: "default", state: "enabled",
        title: "Action", summary: "Automatic desktop button, enabled",
        style: .automatic,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.default.disabled",
        platform: .desktop, variant: "default", state: "disabled",
        title: "Action", summary: "Automatic desktop button, disabled",
        style: .automatic, isEnabled: false
      ),
      button(
        "desktop.buttons.bordered.enabled",
        platform: .desktop, variant: "bordered", state: "enabled",
        title: "Bordered", summary: "Bordered desktop button, enabled",
        style: .bordered,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.bordered.disabled",
        platform: .desktop, variant: "bordered", state: "disabled",
        title: "Bordered", summary: "Bordered desktop button, disabled",
        style: .bordered, isEnabled: false,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.borderedProminent.enabled",
        platform: .desktop, variant: "borderedProminent", state: "enabled",
        title: "Prominent", summary: "Bordered prominent desktop button, enabled",
        style: .borderedProminent,
        planIDs: [
          "desktop/buttons/standard-styles/default",
          "desktop/buttons/standard-styles/tap-action",
        ]
      ),
      button(
        "desktop.buttons.borderedProminent.disabled",
        platform: .desktop, variant: "borderedProminent", state: "disabled",
        title: "Prominent", summary: "Bordered prominent desktop button, disabled",
        style: .borderedProminent, isEnabled: false
      ),
      button(
        "desktop.buttons.borderless.enabled",
        platform: .desktop, variant: "borderless", state: "enabled",
        title: "Borderless", summary: "Borderless desktop button, enabled",
        style: .borderless,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.plain.enabled",
        platform: .desktop, variant: "plain", state: "enabled",
        title: "Plain", summary: "Plain desktop button, enabled",
        style: .plain
      ),
      button(
        "desktop.buttons.destructive.bordered.enabled",
        platform: .desktop, variant: "destructive.bordered", state: "enabled",
        title: "Delete", summary: "Destructive bordered desktop button, enabled",
        style: .bordered, role: .destructive,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.destructive.borderedProminent.enabled",
        platform: .desktop, variant: "destructive.borderedProminent", state: "enabled",
        title: "Delete", summary: "Destructive bordered prominent desktop button, enabled",
        style: .borderedProminent, role: .destructive
      ),
      button(
        "desktop.buttons.destructive.bordered.disabled",
        platform: .desktop, variant: "destructive.bordered", state: "disabled",
        title: "Delete", summary: "Destructive bordered desktop button, disabled",
        style: .bordered, role: .destructive, isEnabled: false
      ),
      button(
        "desktop.buttons.tinted.borderedProminent.enabled",
        platform: .desktop, variant: "tinted.borderedProminent", state: "enabled",
        title: "Accent", summary: "Green-tinted bordered prominent desktop button",
        style: .borderedProminent, tint: .green
      ),
      button(
        "desktop.buttons.bordered.mini",
        platform: .desktop, variant: "bordered", state: "mini",
        title: "Mini", summary: "Bordered desktop button at mini control size",
        style: .bordered, controlSize: .mini,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.bordered.small",
        platform: .desktop, variant: "bordered", state: "small",
        title: "Small", summary: "Bordered desktop button at small control size",
        style: .bordered, controlSize: .small,
        planIDs: ["desktop/buttons/standard-styles/default"]
      ),
      button(
        "desktop.buttons.borderedProminent.regular",
        platform: .desktop, variant: "borderedProminent", state: "regular",
        title: "Regular", summary: "Bordered prominent desktop button at regular control size",
        style: .borderedProminent, controlSize: .regular
      ),
      button(
        "desktop.buttons.borderedProminent.large",
        platform: .desktop, variant: "borderedProminent", state: "large",
        title: "Large", summary: "Bordered prominent desktop button at large control size",
        style: .borderedProminent, controlSize: .large
      ),
    ]
  )

  private static let desktopTogglesTemplate = GalleryPageTemplate(
    slug: "desktop-toggles",
    title: "Desktop Toggles",
    platform: .desktop,
    category: .toggles,
    specimens: [
      toggle(
        "desktop.toggles.default.off",
        platform: .desktop, variant: "default", state: "off",
        title: "Option", summary: "Automatic desktop toggle, off",
        style: .automatic, initialIsOn: false
      ),
      toggle(
        "desktop.toggles.default.on",
        platform: .desktop, variant: "default", state: "on",
        title: "Option", summary: "Automatic desktop toggle, on",
        style: .automatic, initialIsOn: true
      ),
      toggle(
        "desktop.toggles.default.off.disabled",
        platform: .desktop, variant: "default", state: "off.disabled",
        title: "Option", summary: "Automatic desktop toggle, off and disabled",
        style: .automatic, initialIsOn: false, isEnabled: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.default.on.disabled",
        platform: .desktop, variant: "default", state: "on.disabled",
        title: "Option", summary: "Automatic desktop toggle, on and disabled",
        style: .automatic, initialIsOn: true, isEnabled: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.checkbox.off",
        platform: .desktop, variant: "checkbox", state: "off",
        title: "Check", summary: "Desktop checkbox toggle, off",
        style: .checkbox, initialIsOn: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.checkbox.on",
        platform: .desktop, variant: "checkbox", state: "on",
        title: "Check", summary: "Desktop checkbox toggle, on",
        style: .checkbox, initialIsOn: true,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.switch.off",
        platform: .desktop, variant: "switch", state: "off",
        title: "Switch", summary: "Desktop labeled switch toggle, off",
        style: .switch, initialIsOn: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.switch.on",
        platform: .desktop, variant: "switch", state: "on",
        title: "Switch", summary: "Desktop labeled switch toggle, on",
        style: .switch, initialIsOn: true,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.switch.off.disabled",
        platform: .desktop, variant: "switch", state: "off.disabled",
        title: "Switch", summary: "Desktop switch toggle, off and disabled",
        style: .switch, initialIsOn: false, isEnabled: false
      ),
      toggle(
        "desktop.toggles.switch.on.disabled",
        platform: .desktop, variant: "switch", state: "on.disabled",
        title: "Switch", summary: "Desktop switch toggle, on and disabled",
        style: .switch, initialIsOn: true, isEnabled: false
      ),
      toggle(
        "desktop.toggles.switch.unlabeled.off",
        platform: .desktop, variant: "switch.unlabeled", state: "off",
        title: "Switch", summary: "Desktop switch toggle with hidden label, off",
        style: .switch, initialIsOn: false, labelsHidden: true
      ),
      toggle(
        "desktop.toggles.switch.unlabeled.on",
        platform: .desktop, variant: "switch.unlabeled", state: "on",
        title: "Switch", summary: "Desktop switch toggle with hidden label, on",
        style: .switch, initialIsOn: true, labelsHidden: true
      ),
      toggle(
        "desktop.toggles.button.bordered.off",
        platform: .desktop, variant: "button.bordered", state: "off",
        title: "Pin", summary: "Desktop bordered button-style toggle, off",
        style: .buttonBordered, initialIsOn: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.button.bordered.on",
        platform: .desktop, variant: "button.bordered", state: "on",
        title: "Pin", summary: "Desktop bordered button-style toggle, on",
        style: .buttonBordered, initialIsOn: true,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      toggle(
        "desktop.toggles.switch.mini.on",
        platform: .desktop, variant: "switch", state: "mini.on",
        title: "Mini", summary: "Desktop switch toggle at mini control size, on",
        style: .switch, initialIsOn: true, controlSize: .mini
      ),
      toggle(
        "desktop.toggles.switch.small.on",
        platform: .desktop, variant: "switch", state: "small.on",
        title: "Small", summary: "Desktop switch toggle at small control size, on",
        style: .switch, initialIsOn: true, controlSize: .small
      ),
    ]
  )

  private static let mobileButtonsTemplate = GalleryPageTemplate(
    slug: "mobile-buttons",
    title: "Mobile Buttons",
    platform: .mobile,
    category: .buttons,
    specimens: [
      button(
        "mobile.buttons.default.enabled",
        platform: .mobile, variant: "default", state: "enabled",
        title: "Action", summary: "Automatic mobile button, enabled",
        style: .automatic
      ),
      button(
        "mobile.buttons.default.disabled",
        platform: .mobile, variant: "default", state: "disabled",
        title: "Action", summary: "Automatic mobile button, disabled",
        style: .automatic, isEnabled: false
      ),
      button(
        "mobile.buttons.bordered.enabled",
        platform: .mobile, variant: "bordered", state: "enabled",
        title: "Bordered", summary: "Bordered mobile button, enabled",
        style: .bordered,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.bordered.disabled",
        platform: .mobile, variant: "bordered", state: "disabled",
        title: "Bordered", summary: "Bordered mobile button, disabled",
        style: .bordered, isEnabled: false
      ),
      button(
        "mobile.buttons.borderedProminent.enabled",
        platform: .mobile, variant: "borderedProminent", state: "enabled",
        title: "Prominent", summary: "Bordered prominent mobile button, enabled",
        style: .borderedProminent,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.borderedProminent.disabled",
        platform: .mobile, variant: "borderedProminent", state: "disabled",
        title: "Prominent", summary: "Bordered prominent mobile button, disabled",
        style: .borderedProminent, isEnabled: false
      ),
      button(
        "mobile.buttons.borderless.enabled",
        platform: .mobile, variant: "borderless", state: "enabled",
        title: "Borderless", summary: "Borderless mobile button, enabled",
        style: .borderless,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.plain.enabled",
        platform: .mobile, variant: "plain", state: "enabled",
        title: "Plain", summary: "Plain mobile button, enabled",
        style: .plain
      ),
      button(
        "mobile.buttons.destructive.bordered.enabled",
        platform: .mobile, variant: "destructive.bordered", state: "enabled",
        title: "Reset", summary: "Destructive bordered mobile button, enabled",
        style: .bordered, role: .destructive,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.destructive.borderedProminent.enabled",
        platform: .mobile, variant: "destructive.borderedProminent", state: "enabled",
        title: "Delete", summary: "Destructive bordered prominent mobile button, enabled",
        style: .borderedProminent, role: .destructive
      ),
      button(
        "mobile.buttons.destructive.default.enabled",
        platform: .mobile, variant: "destructive.default", state: "enabled",
        title: "Remove", summary: "Destructive automatic mobile button, enabled",
        style: .automatic, role: .destructive
      ),
      button(
        "mobile.buttons.tinted.borderedProminent.enabled",
        platform: .mobile, variant: "tinted.borderedProminent", state: "enabled",
        title: "Accent", summary: "Green-tinted bordered prominent mobile button",
        style: .borderedProminent, tint: .green
      ),
      button(
        "mobile.buttons.bordered.mini",
        platform: .mobile, variant: "bordered", state: "mini",
        title: "Mini", summary: "Bordered mobile button at mini control size",
        style: .bordered, controlSize: .mini,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.bordered.small",
        platform: .mobile, variant: "bordered", state: "small",
        title: "Small", summary: "Bordered mobile button at small control size",
        style: .bordered, controlSize: .small,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.borderedProminent.regular",
        platform: .mobile, variant: "borderedProminent", state: "regular",
        title: "Regular", summary: "Bordered prominent mobile button at regular control size",
        style: .borderedProminent, controlSize: .regular,
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      button(
        "mobile.buttons.borderedProminent.large",
        platform: .mobile, variant: "borderedProminent", state: "large",
        title: "Large", summary: "Bordered prominent mobile button at large control size",
        style: .borderedProminent, controlSize: .large
      ),
    ]
  )

  private static let mobileTogglesTemplate = GalleryPageTemplate(
    slug: "mobile-toggles",
    title: "Mobile Toggles",
    platform: .mobile,
    category: .toggles,
    specimens: [
      toggle(
        "mobile.toggles.default.off",
        platform: .mobile, variant: "default", state: "off",
        title: "Alerts", summary: "Automatic mobile switch toggle, off",
        style: .automatic, initialIsOn: false
      ),
      toggle(
        "mobile.toggles.default.on",
        platform: .mobile, variant: "default", state: "on",
        title: "Alerts", summary: "Automatic mobile switch toggle, on",
        style: .automatic, initialIsOn: true,
        planIDs: ["mobile/catalog/toggles/stage/default"]
      ),
      toggle(
        "mobile.toggles.default.off.disabled",
        platform: .mobile, variant: "default", state: "off.disabled",
        title: "Alerts", summary: "Automatic mobile switch toggle, off and disabled",
        style: .automatic, initialIsOn: false, isEnabled: false
      ),
      toggle(
        "mobile.toggles.default.on.disabled",
        platform: .mobile, variant: "default", state: "on.disabled",
        title: "Alerts", summary: "Automatic mobile switch toggle, on and disabled",
        style: .automatic, initialIsOn: true, isEnabled: false
      ),
      toggle(
        "mobile.toggles.switch.unlabeled.off",
        platform: .mobile, variant: "switch.unlabeled", state: "off",
        title: "Switch", summary: "Mobile switch toggle with hidden label, off",
        style: .switch, initialIsOn: false, labelsHidden: true
      ),
      toggle(
        "mobile.toggles.switch.unlabeled.on",
        platform: .mobile, variant: "switch.unlabeled", state: "on",
        title: "Switch", summary: "Mobile switch toggle with hidden label, on",
        style: .switch, initialIsOn: true, labelsHidden: true
      ),
      toggle(
        "mobile.toggles.switch.unlabeled.off.disabled",
        platform: .mobile, variant: "switch.unlabeled", state: "off.disabled",
        title: "Switch", summary: "Mobile switch toggle with hidden label, off and disabled",
        style: .switch, initialIsOn: false, labelsHidden: true, isEnabled: false
      ),
      toggle(
        "mobile.toggles.switch.unlabeled.on.disabled",
        platform: .mobile, variant: "switch.unlabeled", state: "on.disabled",
        title: "Switch", summary: "Mobile switch toggle with hidden label, on and disabled",
        style: .switch, initialIsOn: true, labelsHidden: true, isEnabled: false
      ),
      toggle(
        "mobile.toggles.switch.tinted.off",
        platform: .mobile, variant: "switch.tinted", state: "off",
        title: "Sync", summary: "Blue-tinted mobile switch toggle, off",
        style: .switch, initialIsOn: false, tint: .blue
      ),
      toggle(
        "mobile.toggles.switch.tinted.on",
        platform: .mobile, variant: "switch.tinted", state: "on",
        title: "Sync", summary: "Blue-tinted mobile switch toggle, on",
        style: .switch, initialIsOn: true, tint: .blue
      ),
      toggle(
        "mobile.toggles.button.bordered.off",
        platform: .mobile, variant: "button.bordered", state: "off",
        title: "Pin", summary: "Mobile bordered button-style toggle, off",
        style: .buttonBordered, initialIsOn: false,
        planIDs: ["mobile/catalog/toggles/stage/default"]
      ),
      toggle(
        "mobile.toggles.button.bordered.on",
        platform: .mobile, variant: "button.bordered", state: "on",
        title: "Pin", summary: "Mobile bordered button-style toggle, on",
        style: .buttonBordered, initialIsOn: true
      ),
      toggle(
        "mobile.toggles.button.borderedProminent.off",
        platform: .mobile, variant: "button.borderedProminent", state: "off",
        title: "Active", summary: "Mobile bordered prominent button-style toggle, off",
        style: .buttonBorderedProminent, initialIsOn: false
      ),
      toggle(
        "mobile.toggles.button.borderedProminent.on",
        platform: .mobile, variant: "button.borderedProminent", state: "on",
        title: "Active", summary: "Mobile bordered prominent button-style toggle, on",
        style: .buttonBorderedProminent, initialIsOn: true,
        planIDs: ["mobile/catalog/toggles/stage/default"]
      ),
      toggle(
        "mobile.toggles.switch.mini.on",
        platform: .mobile, variant: "switch.unlabeled", state: "mini.on",
        title: "Mini", summary: "Mobile switch toggle at mini control size, on",
        style: .switch, initialIsOn: true, labelsHidden: true, controlSize: .mini
      ),
      toggle(
        "mobile.toggles.switch.small.on",
        platform: .mobile, variant: "switch.unlabeled", state: "small.on",
        title: "Small", summary: "Mobile switch toggle at small control size, on",
        style: .switch, initialIsOn: true, labelsHidden: true, controlSize: .small
      ),
    ]
  )

  private static func button(
    _ id: String,
    platform: GalleryPlatform,
    variant: String,
    state: String,
    title: String,
    summary: String,
    style: GalleryButtonStyleKind,
    role: GalleryButtonRoleKind? = nil,
    controlSize: GalleryControlSize = .regular,
    isEnabled: Bool = true,
    tint: GalleryTint? = nil,
    planIDs: [String] = []
  ) -> GallerySpecimen {
    GallerySpecimen(
      id: id,
      platform: platform,
      category: .buttons,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      controlSize: controlSize,
      isEnabled: isEnabled,
      tint: tint,
      planIDs: planIDs,
      control: .button(GalleryButtonSpec(style: style, role: role))
    )
  }

  private static func toggle(
    _ id: String,
    platform: GalleryPlatform,
    variant: String,
    state: String,
    title: String,
    summary: String,
    style: GalleryToggleStyleKind,
    initialIsOn: Bool,
    labelsHidden: Bool = false,
    controlSize: GalleryControlSize = .regular,
    isEnabled: Bool = true,
    tint: GalleryTint? = nil,
    planIDs: [String] = []
  ) -> GallerySpecimen {
    GallerySpecimen(
      id: id,
      platform: platform,
      category: .toggles,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      controlSize: controlSize,
      isEnabled: isEnabled,
      tint: tint,
      planIDs: planIDs,
      control: .toggle(
        GalleryToggleSpec(style: style, initialIsOn: initialIsOn, labelsHidden: labelsHidden)
      )
    )
  }
}
