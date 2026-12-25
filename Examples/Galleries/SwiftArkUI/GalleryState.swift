import SwiftArkUI

/// Six HarmonyOS Design Catalog categories covering all 37 generated `SwiftArkUI` components.
public enum CatalogCategory: Int, CaseIterable, Equatable {
  case actions = 0
  case selection = 1
  case inputs = 2
  case progress = 3
  case layout = 4
  case overlays = 5

  public var title: String {
    switch self {
    case .actions: return "Actions"
    case .selection: return "Selection & Pickers"
    case .inputs: return "Inputs & Forms"
    case .progress: return "Progress & Badges"
    case .layout: return "Layout & Grids"
    case .overlays: return "Overlays & Sheets"
    }
  }

  public var shortChipLabel: String {
    switch self {
    case .actions: return "Actions"
    case .selection: return "Pickers"
    case .inputs: return "Inputs"
    case .progress: return "Progress"
    case .layout: return "Layout"
    case .overlays: return "Overlays"
    }
  }
}

/// Interactive Inspector tone / emphasis preset shared across Component Detail pages.
public enum InspectorTone: Int, CaseIterable, Equatable {
  case brand = 0
  case tonal = 1
  case alert = 2

  public var label: String {
    switch self {
    case .brand: return "Brand"
    case .tonal: return "Tonal"
    case .alert: return "Alert"
    }
  }
}

/// Component Catalog entry mapping one or more of the 37 generated `SwiftArkUI` components
/// to a dedicated interactive Detail Page.
public struct CatalogEntry: Equatable {
  public let id: String
  public let title: String
  public let subtitle: String
  public let category: CatalogCategory
  public let components: [String]
  public let icon: String

  public var componentBadge: String {
    components.count == 1 ? "1 API" : "\(components.count) APIs"
  }
}

/// Multi-level navigation route inside Tab 2 (`Flows`).
public enum FlowsRoute: Equatable {
  case hub
  case projects
  case projectDetail(String)
  case subtask(projectId: String, taskId: String)
  case validatedForm
  case queue
}

/// Subtask owned by a Release Project in the multi-level navigation flow.
public struct ProjectSubtask: Equatable {
  public let id: String
  public let title: String
  public let owner: String
  public let notes: String
  public var completed: Bool
}

/// Release Project in the `Projects -> Release Detail -> Subtask` stack.
public struct ReleaseProject: Equatable {
  public let id: String
  public let name: String
  public let codename: String
  public let targetVersion: String
  public let summary: String
  public var subtasks: [ProjectSubtask]

  public var completionPercent: Int {
    guard !subtasks.isEmpty else { return 0 }
    var done = 0
    for task in subtasks where task.completed {
      done += 1
    }
    return (done * 100) / subtasks.count
  }
}

/// Task item inside the Interactive Queue (`ArkRefresh` + `ArkSwipeRow` + State Machine).
public struct QueueItem: Equatable {
  public let id: String
  public let title: String
  public let detail: String
  public let priority: String
  public var pinned: Bool
}

/// Pure-Swift reactive state owned exclusively on the Swift side of Channel B.
public final class SwiftArkUIGalleryState {
  public var selectedTab: Int = 0

  // Native HarmonyOS Toast via ArkNavigation (`showToast`)
  public var toastMessage: String? = nil
  public var toastRevision: Int = 0
  public var toastTabIndex: Int = 0

  // Shared native overlays (`ArkSheet`, `ArkAlertDialog`, `ArkActionSheet`)
  public var sheetPresented: Bool = false
  public var sheetToken: Int = 0
  public var sheetDetent: ArkSheetDetent = .medium
  public var sheetTitle: String = "HarmonyOS Inspector Sheet"
  public var sheetSubtitle: String = "Native .bindSheet with WithTheme tokens"

  public var alertPresented: Bool = false
  public var alertToken: Int = 0
  public var alertTitle: String = "Confirm HarmonyOS Action"
  public var alertMessage: String = "Dispatched natively through ArkAlertDialog."
  public var alertConfirmLabel: String = "Confirm"
  public var alertDestructive: Bool = false

  public var actionSheetPresented: Bool = false
  public var actionSheetToken: Int = 0
  public var overlayStatus: String = "Ready"

  // MARK: - Tab 1: Catalog & Component Inspector State
  public var catalogSearchQuery: String = ""
  public var selectedCategory: CatalogCategory? = nil
  public var pushedDetailId: String? = nil

  public var inspectorDisabled: Bool = false
  public var inspectorLoading: Bool = false
  public var inspectorShowIcons: Bool = true
  public var inspectorTone: InspectorTone = .brand
  public var inspectorCodeExpanded: Bool = true

  // Live Stage widget state inside Component Detail pages
  public var stageTapCount: Int = 3
  public var stageLastEvent: String = "Tap any live control"
  public var stageToggleA: Bool = true
  public var stageToggleB: Bool = false
  public var stageCheckbox: Bool = true
  public var stageRadioIndex: Int = 0
  public var stageSliderValue: Double = 65
  public var stageSelectIndex: Int = 1
  public var stageDateEpoch: Double = 1798416000  // 2026-12-28 UTC
  public var stageTextInput: String = "HarmonyOS 6.0"
  public var stageSecureInput: String = "arkui-token"
  public var stageSearchText: String = ""
  public var stageSegmentIndex: Int = 0
  public var stageActiveChips: Set<String> = ["ArkUI", "Native"]
  public var stageProgressValue: Double = 72
  public var stageBadgeCount: Int = 8
  public var stageMiniTabIndex: Int = 0
  public var stageRefreshCount: Int = 0
  public var stageSwipeNote: String = "Swipe row left or right"

  // MARK: - Tab 2: Flows State
  public var flowsRoute: FlowsRoute = .hub
  public var projects: [ReleaseProject] = [
    ReleaseProject(
      id: "proj-arkui",
      name: "HarmonyOS Design Core",
      codename: "Stage API 26",
      targetVersion: "v2.6.0",
      summary: "Strict nominal ArkTS dispatcher, WithTheme propagation, and 37-component parity.",
      subtasks: [
        ProjectSubtask(
          id: "sub-nav",
          title: "Verify collapsing Navigation & back stack",
          owner: "Lin Wei",
          notes: "Validate titleMode .free collapse and showBack circular back button across nested routes.",
          completed: true
        ),
        ProjectSubtask(
          id: "sub-swipe",
          title: "Audit ListItem swipeAction & Refresh",
          owner: "Chen Yu",
          notes: "Confirm ArkRefresh pull gesture and ArkSwipeRow start/end actions inside ArkListItemGroup.",
          completed: true
        ),
        ProjectSubtask(
          id: "sub-dark",
          title: "Inspect Dark Jade Teal contrast",
          owner: "Mei Ling",
          notes: "Check DatePicker, Select dropdown menu, .bindSheet, and system bar contrast in Dark Mode.",
          completed: false
        ),
      ]
    ),
    ReleaseProject(
      id: "proj-adaptive",
      name: "Adaptive Layout Engine",
      codename: "Foldable & Tablet",
      targetVersion: "v2.7.0",
      summary: "Area-driven responsive grids, multi-pane disclosure cards, and fluid motion metrics.",
      subtasks: [
        ProjectSubtask(
          id: "sub-grid",
          title: "Tune minColumnWidth breakpoints",
          owner: "Zhang Hao",
          notes: "Verify .onAreaChange recalculates columnsTemplate cleanly across portrait and tablet widths.",
          completed: true
        ),
        ProjectSubtask(
          id: "sub-tokens",
          title: "Export WithTheme token matrix",
          owner: "Li Na",
          notes: "Ensure brand, confirm, warning, alert, and surface tokens update synchronously.",
          completed: false
        ),
      ]
    ),
  ]

  // Validated Release Form state
  public var formReleaseTitle: String = "HarmonyOS 6.0 Design Kit"
  public var formVersionTag: String = "2.6"
  public var formOwnerEmail: String = "release@crossswift.dev"
  public var formPriorityIndex: Int = 1
  public var formShipDateEpoch: Double = 1798416000  // 2026-12-28 UTC
  public var formComplianceApproved: Bool = true
  public var formShowValidation: Bool = true
  public var formSubmissionCount: Int = 0
  public var formLastStatus: String = "Fix highlighted field before submitting"

  // Interactive Queue + State Machine state
  public var queueStateIndex: Int = 0  // 0: Loaded, 1: Loading, 2: Empty, 3: Error
  public var queueIsRefreshing: Bool = false
  public var queueRefreshCount: Int = 0
  public var queueStatusBanner: String = "Synced • Pull down or swipe any row"
  public var queueItems: [QueueItem] = SwiftArkUIGalleryState.defaultQueueItems()

  // MARK: - Tab 3: Adaptive State
  public var adaptiveDensityIndex: Int = 1  // 0: 110vp, 1: 160vp, 2: 240vp
  public var expandedAdaptiveIds: Set<String> = ["card-grid-metrics"]
  public var adaptiveProgress: Double = 68
  public var adaptiveLoadingEnabled: Bool = true
  public var adaptiveBadgeCount: Int = 12

  // MARK: - Tab 4: Theme Studio State
  public var isDarkMode: Bool = false
  public var selectedPreset: ArkUIThemePreset = .harmonyBlue

  public var currentPalette: ArkUIPalette {
    selectedPreset.palette(darkMode: isDarkMode)
  }

  public func showToast(_ message: String) {
    toastMessage = message
    toastTabIndex = selectedTab
    toastRevision += 1
  }

  public func presentSheet(
    title: String = "HarmonyOS Inspector Sheet",
    subtitle: String = "Native .bindSheet with live WithTheme tokens",
    detent: ArkSheetDetent = .medium
  ) {
    sheetTitle = title
    sheetSubtitle = subtitle
    sheetDetent = detent
    sheetToken += 1
    sheetPresented = true
    overlayStatus = "Sheet Presented"
  }

  public func presentAlert(
    title: String,
    message: String,
    confirmLabel: String = "Confirm",
    destructive: Bool = false
  ) {
    alertTitle = title
    alertMessage = message
    alertConfirmLabel = confirmLabel
    alertDestructive = destructive
    alertToken += 1
    alertPresented = true
  }

  public func presentActionSheet() {
    actionSheetToken += 1
    actionSheetPresented = true
  }

  public func resetInspector() {
    inspectorDisabled = false
    inspectorLoading = false
    inspectorShowIcons = true
    inspectorTone = .brand
  }

  public static func defaultQueueItems() -> [QueueItem] {
    [
      QueueItem(
        id: "q-stage-hap",
        title: "Verify Stage HAP Signature",
        detail: "API 26 emulator • arm64-v8a static runtime",
        priority: "P0",
        pinned: true
      ),
      QueueItem(
        id: "q-theme-bar",
        title: "Audit Dark System Bar Sync",
        detail: "WithTheme Dark Jade Teal • status bar contrast",
        priority: "P1",
        pinned: true
      ),
      QueueItem(
        id: "q-grid-area",
        title: "Benchmark Adaptive ArkGrid",
        detail: "minColumnWidth 160vp • .onAreaChange reflow",
        priority: "P1",
        pinned: false
      ),
      QueueItem(
        id: "q-form-ime",
        title: "Validate EnterKeyType Chains",
        detail: ".next -> .done keyboard submission & toast",
        priority: "P2",
        pinned: false
      ),
      QueueItem(
        id: "q-vector-rtl",
        title: "Check Phosphor RTL Mirroring",
        detail: "Channel-B ArkVectorIcon vp2px(1) scaling",
        priority: "P2",
        pinned: false
      ),
    ]
  }

  /// Complete catalog of 17 interactive entries showcasing all 37 generated `SwiftArkUI` components.
  public static let catalogEntries: [CatalogEntry] = [
    // 1. Actions (5 components)
    CatalogEntry(
      id: "buttons",
      title: "Buttons & IconButton",
      subtitle: "ArkButton (Capsule, Normal, Circle) & ArkIconButton",
      category: .actions,
      components: ["ArkButton", "ArkIconButton"],
      icon: PhosphorIcons.sliders
    ),
    CatalogEntry(
      id: "chips-segments",
      title: "Chips & SegmentButton",
      subtitle: "ArkChip filter/closeable pills & ArkSegmentButton tabs",
      category: .actions,
      components: ["ArkChip", "ArkSegmentButton"],
      icon: PhosphorIcons.tag
    ),
    CatalogEntry(
      id: "vector-icons",
      title: "Phosphor Vector Icons",
      subtitle: "ArkVectorIcon Channel-B SVG Path with vp2px & RTL",
      category: .actions,
      components: ["ArkVectorIcon"],
      icon: PhosphorIcons.arrowUpRight
    ),

    // 2. Selection & Pickers (6 components)
    CatalogEntry(
      id: "toggles-checkboxes",
      title: "Toggles & Checkboxes",
      subtitle: "ArkToggle switch/checkbox & grouped ArkCheckbox",
      category: .selection,
      components: ["ArkToggle", "ArkCheckbox"],
      icon: PhosphorIcons.checkCircle
    ),
    CatalogEntry(
      id: "radio-slider",
      title: "Radio & Stepped Slider",
      subtitle: "ArkRadio exclusive groups & ArkSlider live readout",
      category: .selection,
      components: ["ArkRadio", "ArkSlider"],
      icon: PhosphorIcons.sliders
    ),
    CatalogEntry(
      id: "select-datepicker",
      title: "Select & DatePicker",
      subtitle: "ArkSelect native dropdown & ArkDatePicker wheel",
      category: .selection,
      components: ["ArkSelect", "ArkDatePicker"],
      icon: PhosphorIcons.star
    ),

    // 3. Inputs & Forms (3 components)
    CatalogEntry(
      id: "text-input",
      title: "TextInput & Validation",
      subtitle: "ArkTextInput errorText, supportingText, secure & EnterKeyType",
      category: .inputs,
      components: ["ArkTextInput"],
      icon: PhosphorIcons.search
    ),
    CatalogEntry(
      id: "search-typography",
      title: "Search & Typography",
      subtitle: "ArkSearch query bar & ArkText scale, weights, colors",
      category: .inputs,
      components: ["ArkSearch", "ArkText"],
      icon: PhosphorIcons.info
    ),

    // 4. Progress & Badges (3 components)
    CatalogEntry(
      id: "progress-loading",
      title: "Progress & Loading",
      subtitle: "ArkProgress (Linear/Ring/Capsule/ScaleRing/Eclipse) & ArkLoadingProgress",
      category: .progress,
      components: ["ArkProgress", "ArkLoadingProgress"],
      icon: PhosphorIcons.sync
    ),
    CatalogEntry(
      id: "badges",
      title: "Badges & Counters",
      subtitle: "ArkBadge numeric counts, maxCount & text pills",
      category: .progress,
      components: ["ArkBadge"],
      icon: PhosphorIcons.bell
    ),

    // 5. Layout & Grids (16 components)
    CatalogEntry(
      id: "navigation-tabs",
      title: "Navigation & Tabs",
      subtitle: "ArkNavigation (.free/showBack/toast), ArkTabs & ArkTabContent",
      category: .layout,
      components: ["ArkNavigation", "ArkTabs", "ArkTabContent"],
      icon: PhosphorIcons.grid
    ),
    CatalogEntry(
      id: "lists-refresh-swipe",
      title: "Lists, Refresh & SwipeRow",
      subtitle: "ArkList, ArkListItem, ArkListItemGroup, ArkRefresh & ArkSwipeRow",
      category: .layout,
      components: ["ArkList", "ArkListItem", "ArkListItemGroup", "ArkRefresh", "ArkSwipeRow"],
      icon: PhosphorIcons.sync
    ),
    CatalogEntry(
      id: "grids-cards",
      title: "Adaptive Grids & Cards",
      subtitle: "ArkGrid (minColumnWidth), ArkGridItem & ArkCard variants",
      category: .layout,
      components: ["ArkGrid", "ArkGridItem", "ArkCard"],
      icon: PhosphorIcons.grid
    ),
    CatalogEntry(
      id: "stacks-spacers",
      title: "Stacks, Blank & Dividers",
      subtitle: "ArkColumn, ArkRow, ArkStack, ArkBlank & ArkDivider",
      category: .layout,
      components: ["ArkColumn", "ArkRow", "ArkStack", "ArkBlank", "ArkDivider"],
      icon: PhosphorIcons.folder
    ),

    // 6. Overlays & Sheets (4 components)
    CatalogEntry(
      id: "native-sheet",
      title: "Native Sheet (.bindSheet)",
      subtitle: "ArkSheet with medium, large & fitContent detents",
      category: .overlays,
      components: ["ArkSheet"],
      icon: PhosphorIcons.folder
    ),
    CatalogEntry(
      id: "dialogs-actionsheet",
      title: "AlertDialog & ActionSheet",
      subtitle: "ArkAlertDialog & ArkActionSheet native HarmonyOS modals",
      category: .overlays,
      components: ["ArkAlertDialog", "ArkActionSheet"],
      icon: PhosphorIcons.info
    ),
    CatalogEntry(
      id: "with-theme",
      title: "WithTheme Scopes",
      subtitle: "ArkTheme Light/Dark CustomColors propagation",
      category: .overlays,
      components: ["ArkTheme"],
      icon: PhosphorIcons.palette
    ),
  ]

  public static var totalComponentCount: Int {
    var total = 0
    for entry in catalogEntries {
      total += entry.components.count
    }
    return total
  }

  public func entry(for id: String) -> CatalogEntry? {
    for entry in Self.catalogEntries where entry.id == id {
      return entry
    }
    return nil
  }

  public func filteredEntries(for category: CatalogCategory) -> [CatalogEntry] {
    if let selected = selectedCategory, selected != category {
      return []
    }
    let query = catalogSearchQuery.lowercased()
    return Self.catalogEntries.filter { entry in
      guard entry.category == category else { return false }
      if query.isEmpty { return true }
      let joined = entry.components.joined(separator: " ")
      let haystack = (entry.title + " " + entry.subtitle + " " + joined + " " + category.title).lowercased()
      return Self.containsSubstring(haystack, query)
    }
  }

  public func totalFilteredEntryCount() -> Int {
    var count = 0
    for category in CatalogCategory.allCases {
      count += filteredEntries(for: category).count
    }
    return count
  }

  // MARK: - Form Validation Helpers (Pure Swift, Zero Foundation)

  public var formTitleError: String? {
    guard formShowValidation else { return nil }
    let trimmed = Self.trimSpaces(formReleaseTitle)
    if trimmed.isEmpty {
      return "Release title is required"
    }
    if trimmed.count < 4 {
      return "Enter at least 4 characters"
    }
    return nil
  }

  public var formVersionError: String? {
    guard formShowValidation else { return nil }
    let trimmed = Self.trimSpaces(formVersionTag)
    if trimmed.isEmpty {
      return "Semantic version tag is required (e.g. v2.6.0)"
    }
    if !Self.isValidSemVerTag(trimmed) {
      return "Use SemVer tag format starting with 'v' (e.g. v2.6.0)"
    }
    return nil
  }

  public var formEmailError: String? {
    guard formShowValidation else { return nil }
    let trimmed = Self.trimSpaces(formOwnerEmail)
    if trimmed.isEmpty {
      return "Owner email is required"
    }
    if !Self.isValidEmail(trimmed) {
      return "Enter a valid release owner email (name@domain.com)"
    }
    return nil
  }

  public var formErrorCount: Int {
    var count = 0
    if formTitleError != nil { count += 1 }
    if formVersionError != nil { count += 1 }
    if formEmailError != nil { count += 1 }
    if !formComplianceApproved { count += 1 }
    return count
  }

  public var isFormValid: Bool {
    let trimmedTitle = Self.trimSpaces(formReleaseTitle)
    let trimmedTag = Self.trimSpaces(formVersionTag)
    let trimmedEmail = Self.trimSpaces(formOwnerEmail)
    return trimmedTitle.count >= 4
      && Self.isValidSemVerTag(trimmedTag)
      && Self.isValidEmail(trimmedEmail)
      && formComplianceApproved
  }

  public static func trimSpaces(_ text: String) -> String {
    let chars = Array(text)
    var start = 0
    var end = chars.count
    while start < end && (chars[start] == " " || chars[start] == "\t" || chars[start] == "\n") {
      start += 1
    }
    while end > start && (chars[end - 1] == " " || chars[end - 1] == "\t" || chars[end - 1] == "\n") {
      end -= 1
    }
    return start < end ? String(chars[start..<end]) : ""
  }

  public static func isValidSemVerTag(_ text: String) -> Bool {
    let chars = Array(text)
    guard chars.count >= 6, chars[0] == "v" else { return false }
    var dotCount = 0
    var digitsInPart = 0
    for idx in 1..<chars.count {
      let c = chars[idx]
      if c == "." {
        if digitsInPart == 0 { return false }
        dotCount += 1
        digitsInPart = 0
      } else if c >= "0" && c <= "9" {
        digitsInPart += 1
      } else {
        return false
      }
    }
    return dotCount == 2 && digitsInPart > 0
  }

  public static func isValidEmail(_ text: String) -> Bool {
    let chars = Array(text)
    guard chars.count >= 5 else { return false }
    var atIndex = -1
    var lastDot = -1
    for idx in 0..<chars.count {
      if chars[idx] == " " { return false }
      if chars[idx] == "@" {
        if atIndex >= 0 { return false }
        atIndex = idx
      } else if chars[idx] == "." {
        lastDot = idx
      }
    }
    return atIndex >= 1 && lastDot > atIndex + 1 && lastDot < chars.count - 1
  }

  public static func containsSubstring(_ text: String, _ pattern: String) -> Bool {
    if pattern.isEmpty { return true }
    let t = Array(text)
    let p = Array(pattern)
    if p.count > t.count { return false }
    for start in 0...(t.count - p.count) {
      var matched = true
      for offset in 0..<p.count {
        if t[start + offset] != p[offset] {
          matched = false
          break
        }
      }
      if matched { return true }
    }
    return false
  }

  /// Pure-Swift UTC `YYYY-MM-DD` formatter from Unix epoch seconds (Howard Hinnant algorithm).
  public static func formatISODate(epochSeconds: Double) -> String {
    let totalDays = Int64(epochSeconds / 86400.0)
    let z = totalDays + 719468
    let era = (z >= 0 ? z : z - 146096) / 146097
    let doe = UInt64(z - era * 146097)
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let y = Int64(yoe) + era * 400
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1
    let m = mp < 10 ? mp + 3 : mp - 9
    let year = y + (m <= 2 ? 1 : 0)
    let mStr = m < 10 ? "0\(m)" : "\(m)"
    let dStr = d < 10 ? "0\(d)" : "\(d)"
    return "\(year)-\(mStr)-\(dStr)"
  }
}
