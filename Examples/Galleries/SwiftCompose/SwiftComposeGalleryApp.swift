import SwiftCompose

// MARK: - Top-Level Navigation & Models

public enum GalleryTab: Int, CaseIterable, Sendable {
  case catalog = 0
  case flows = 1
  case adaptive = 2
  case theme = 3

  public var title: String {
    switch self {
    case .catalog: return "Catalog"
    case .flows: return "Flows"
    case .adaptive: return "Adaptive"
    case .theme: return "Theme"
    }
  }

  public var topBarTitle: String {
    switch self {
    case .catalog: return "Material 3 Catalog"
    case .flows: return "Flows"
    case .adaptive: return "Adaptive & Motion"
    case .theme: return "Theme Studio"
    }
  }

  public var iconPath: String {
    switch self {
    case .catalog: return PhosphorIcons.grid
    case .flows: return PhosphorIcons.folder
    case .adaptive: return PhosphorIcons.sparkle
    case .theme: return PhosphorIcons.palette
    }
  }
}

public enum CatalogCategory: Int, CaseIterable, Hashable, Sendable {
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
    case .overlays: return "Overlays & Feedback"
    }
  }

  public var chipLabel: String {
    switch self {
    case .actions: return "Actions"
    case .selection: return "Selection"
    case .inputs: return "Inputs"
    case .progress: return "Progress"
    case .layout: return "Layout"
    case .overlays: return "Overlays"
    }
  }

  public var iconPath: String {
    switch self {
    case .actions: return PhosphorIcons.sparkle
    case .selection: return PhosphorIcons.slidersHorizontal
    case .inputs: return PhosphorIcons.tag
    case .progress: return PhosphorIcons.sync
    case .layout: return PhosphorIcons.grid
    case .overlays: return PhosphorIcons.info
    }
  }

  public var componentCount: Int {
    switch self {
    case .actions: return 5
    case .selection: return 6
    case .inputs: return 2
    case .progress: return 5
    case .layout: return 15
    case .overlays: return 4
    }
  }
}

public struct CatalogEntry: Equatable, Sendable {
  public let id: String
  public let title: String
  public let subtitle: String
  public let category: CatalogCategory
  public let components: [String]
  public let badge: String
  public let iconPath: String
}

public enum InspectorTone: Int, CaseIterable, Sendable {
  case filled = 0
  case tonal = 1
  case outlined = 2
  case text = 3

  public var label: String {
    switch self {
    case .filled: return "Filled"
    case .tonal: return "Tonal"
    case .outlined: return "Outlined"
    case .text: return "Text"
    }
  }

  public var buttonVariant: M3ButtonVariant {
    switch self {
    case .filled: return .filled
    case .tonal: return .tonal
    case .outlined: return .outlined
    case .text: return .text
    }
  }

  public var iconButtonVariant: M3IconButtonVariant {
    switch self {
    case .filled: return .filled
    case .tonal: return .tonal
    case .outlined: return .outlined
    case .text: return .standard
    }
  }

  public var cardVariant: M3CardVariant {
    switch self {
    case .filled: return .filled
    case .tonal: return .elevated
    case .outlined: return .outlined
    case .text: return .outlined
    }
  }

  public var swiftLiteral: String {
    switch self {
    case .filled: return ".filled"
    case .tonal: return ".tonal"
    case .outlined: return ".outlined"
    case .text: return ".text"
    }
  }
}

public enum FlowsSubpage: Int, CaseIterable, Sendable {
  case projects = 0
  case form = 1
  case queue = 2

  public var label: String {
    switch self {
    case .projects: return "Projects"
    case .form: return "Form"
    case .queue: return "Queue"
    }
  }
}

public enum QueueViewState: Int, CaseIterable, Sendable {
  case loaded = 0
  case loading = 1
  case empty = 2
  case error = 3

  public var label: String {
    switch self {
    case .loaded: return "Loaded"
    case .loading: return "Loading"
    case .empty: return "Empty"
    case .error: return "Error"
    }
  }
}

public struct ReleaseSubtask: Equatable, Sendable {
  public let id: String
  public let title: String
  public let owner: String
  public var done: Bool
}

public struct ProjectRelease: Equatable, Sendable {
  public let id: String
  public let version: String
  public let channel: String
  public let summary: String
  public var subtasks: [ReleaseSubtask]

  public var completionFraction: Double {
    guard !subtasks.isEmpty else { return 0.0 }
    let completed = subtasks.filter { $0.done }.count
    return Double(completed) / Double(subtasks.count)
  }
}

public struct GalleryProject: Equatable, Sendable {
  public let id: String
  public let name: String
  public let lead: String
  public let badge: String
  public var releases: [ProjectRelease]
}

public struct QueueItem: Equatable, Sendable {
  public let id: String
  public let title: String
  public let detail: String
  public let tag: String
  public var completed: Bool
  public var archived: Bool
}

public struct AdaptiveCardItem: Equatable, Sendable {
  public let id: String
  public let title: String
  public let metric: String
  public let tag: String
  public let iconPath: String
  public let summary: String
  public let expandedNote: String
  public let progress: Double
}

public enum AdaptiveDensity: Int, CaseIterable, Sendable {
  case compact = 0
  case standard = 1
  case spacious = 2

  public var label: String {
    switch self {
    case .compact: return "120dp"
    case .standard: return "160dp"
    case .spacious: return "220dp"
    }
  }

  public var minColumnWidth: Double {
    switch self {
    case .compact: return 120.0
    case .standard: return 160.0
    case .spacious: return 220.0
    }
  }
}

// MARK: - Reactive Application State (Pure Swift)

/// Reactive state owned exclusively in Swift and diffed onto native Jetpack Compose Material 3.
public final class SwiftComposeGalleryState {
  // Navigation & Theme
  public var selectedTab: GalleryTab = .catalog
  public var isDark: Bool = false
  public var preset: MaterialThemePreset = .indigo

  // Native M3Scaffold SnackbarHost state
  public var snackbarMessage: String? = nil
  public var snackbarActionLabel: String? = nil
  public var snackbarRevision: Int = 0
  public var lastSnackbarUndo: (() -> Void)? = nil

  // Root-mounted Native Overlays
  public var isSheetPresented: Bool = false
  public var sheetToken: Int = 0
  public var sheetTitle: String = "Material 3 Inspector Sheet"
  public var sheetSubtitle: String = "Native Compose ModalBottomSheet with drag handle & scrim"
  public var sheetBadge: String = "M3 1.4.0"
  public var isDialogPresented: Bool = false
  public var dialogToken: Int = 0
  public var isActionSheetPresented: Bool = false
  public var actionSheetToken: Int = 0

  // Tab 1: Catalog & Component Detail + Interactive Inspector
  public var searchQuery: String = ""
  public var selectedCategoryFilter: CatalogCategory? = nil
  public var activeDetailEntryID: String? = nil
  public var inspectorDisabled: Bool = false
  public var inspectorLoading: Bool = false
  public var inspectorShowIcons: Bool = true
  public var inspectorTone: InspectorTone = .filled
  public var inspectorShowCode: Bool = true

  // Interactive Stage live state (mutated inside Detail pages)
  public var stageClickCount: Int = 4
  public var stageSegmentIndex: Int = 0
  public var stageFilterChipSelected: Bool = true
  public var stageSwitchOn: Bool = true
  public var stageCheckboxOn: Bool = true
  public var stageRadioIndex: Int = 0
  public var stageSliderValue: Double = 0.68
  public var stageDropdownExpanded: Bool = false
  public var stageDropdownIndex: Int = 1
  public var stageDatePickerExpanded: Bool = false
  public var stageDateEpochSeconds: Double = 1798329600.0 // 2026-12-27 UTC
  public var stageTextValue: String = "Material 3 Expressive"
  public var stagePasswordValue: String = "swift-compose"
  public var stageSearchValue: String = ""
  public var stageLayoutExpanded: Bool = false
  public var stageSwipeStatus: String = "Swipe right or left on the demo row"

  // Tab 2: Flows (Multi-level drill-down, Validated Form, Interactive Queue)
  public var flowsSubpage: FlowsSubpage = .projects
  public var selectedProjectID: String? = nil
  public var selectedReleaseID: String? = nil
  public var projects: [GalleryProject] = SwiftComposeGalleryState.initialProjects()

  // Validated Release Form state
  public var formProjectName: String = "CrossSwift 2.4"
  public var formOwnerEmail: String = "release-eng"
  public var formReleaseNotes: String = "Collapsing TopAppBar & swipe gestures"
  public var formPriorityIndex: Int = 2
  public var formPriorityMenuOpen: Bool = false
  public var formDateEpochSeconds: Double = 1798416000.0 // 2026-12-28 UTC
  public var formDatePickerOpen: Bool = false
  public var formComplianceSigned: Bool = false
  public var formShowValidation: Bool = true
  public var formScheduleCount: Int = 0

  // Interactive Queue + State Machine
  public var queueViewState: QueueViewState = .loaded
  public var queueIsRefreshing: Bool = false
  public var queueRefreshCount: Int = 1
  public var queueItems: [QueueItem] = SwiftComposeGalleryState.initialQueueItems()

  // Tab 3: Adaptive & Motion
  public var adaptiveDensity: AdaptiveDensity = .standard
  public var expandedAdaptiveIDs: Set<String> = ["adaptive-grid"]
  public var adaptiveProgress: Double = 0.72
  public let adaptiveCards: [AdaptiveCardItem] = SwiftComposeGalleryState.initialAdaptiveCards()

  // Full 37-Component Catalog Directory (grouped across 6 categories)
  public let catalogEntries: [CatalogEntry] = [
    // Category 1: Actions (5 components)
    CatalogEntry(
      id: "buttons-styles",
      title: "Buttons & Icon Buttons",
      subtitle: "M3Button (4 variants) · M3IconButton (4 variants)",
      category: .actions,
      components: ["M3Button", "M3IconButton"],
      badge: "8 Variants",
      iconPath: PhosphorIcons.sparkle
    ),
    CatalogEntry(
      id: "segmented-chips",
      title: "Segmented Buttons & Chips",
      subtitle: "M3SingleChoiceSegmentedButtonRow · M3SegmentedButton · M3FilterChip",
      category: .actions,
      components: ["M3SingleChoiceSegmentedButtonRow", "M3SegmentedButton", "M3FilterChip"],
      badge: "3 Controls",
      iconPath: PhosphorIcons.tag
    ),

    // Category 2: Selection & Pickers (6 components)
    CatalogEntry(
      id: "toggles-radios",
      title: "Switch, Checkbox & Radio",
      subtitle: "M3Switch · M3Checkbox · M3RadioButton · M3Slider",
      category: .selection,
      components: ["M3Switch", "M3Checkbox", "M3RadioButton", "M3Slider"],
      badge: "4 Controls",
      iconPath: PhosphorIcons.slidersHorizontal
    ),
    CatalogEntry(
      id: "pickers-menus",
      title: "Date Picker & Dropdown Menu",
      subtitle: "M3DatePicker · M3DropdownMenu",
      category: .selection,
      components: ["M3DatePicker", "M3DropdownMenu"],
      badge: "Pickers",
      iconPath: PhosphorIcons.folder
    ),

    // Category 3: Inputs & Forms (2 components)
    CatalogEntry(
      id: "text-inputs",
      title: "Outlined Fields & Search Bar",
      subtitle: "M3OutlinedTextField (errorText, IME) · M3SearchBar",
      category: .inputs,
      components: ["M3OutlinedTextField", "M3SearchBar"],
      badge: "IME Safe",
      iconPath: PhosphorIcons.search
    ),

    // Category 4: Progress & Badges (5 components)
    CatalogEntry(
      id: "progress-badges",
      title: "Progress, Badges & Typography",
      subtitle: "M3CircularProgressIndicator · M3LinearProgressIndicator · M3Badge · M3VectorIcon · M3Text",
      category: .progress,
      components: [
        "M3CircularProgressIndicator",
        "M3LinearProgressIndicator",
        "M3Badge",
        "M3VectorIcon",
        "M3Text",
      ],
      badge: "5 Parts",
      iconPath: PhosphorIcons.sync
    ),

    // Category 5: Layout & Grids (15 components)
    CatalogEntry(
      id: "cards-lists-surfaces",
      title: "Cards, Lists & Primitives",
      subtitle: "M3Card · M3ListItem · M3Column · M3Row · M3Box · M3Spacer · M3HorizontalDivider",
      category: .layout,
      components: [
        "M3Card",
        "M3ListItem",
        "M3Column",
        "M3Row",
        "M3Box",
        "M3Spacer",
        "M3HorizontalDivider",
      ],
      badge: "7 Layout",
      iconPath: PhosphorIcons.grid
    ),
    CatalogEntry(
      id: "scroll-gestures-chrome",
      title: "Scaffold, Bars & Gestures",
      subtitle: "M3Scaffold · M3TopAppBar · M3NavigationBar · M3LazyColumn · M3LazyVerticalGrid · M3PullToRefreshBox · M3SwipeToDismissBox",
      category: .layout,
      components: [
        "M3Scaffold",
        "M3TopAppBar",
        "M3NavigationBar",
        "M3NavigationBarItem",
        "M3LazyColumn",
        "M3LazyVerticalGrid",
        "M3PullToRefreshBox",
        "M3SwipeToDismissBox",
      ],
      badge: "8 Chrome",
      iconPath: PhosphorIcons.arrowUpRight
    ),

    // Category 6: Overlays & Feedback (4 components)
    CatalogEntry(
      id: "sheets-dialogs-theme",
      title: "Sheets, Dialogs & Theme",
      subtitle: "M3ModalBottomSheet · M3AlertDialog · M3ActionSheet · M3Theme",
      category: .overlays,
      components: ["M3ModalBottomSheet", "M3AlertDialog", "M3ActionSheet", "M3Theme"],
      badge: "4 Modals",
      iconPath: PhosphorIcons.info
    ),
  ]

  public init() {}

  public var activePalette: MaterialColorPalette {
    preset.palette(dark: isDark)
  }

  public var activeDetailEntry: CatalogEntry? {
    guard let id = activeDetailEntryID else { return nil }
    return catalogEntries.first { $0.id == id }
  }

  public var totalCatalogComponents: Int {
    catalogEntries.reduce(0) { $0 + $1.components.count }
  }

  public var filteredCatalogEntries: [CatalogEntry] {
    let trimmed = Self.trimWhitespace(searchQuery).lowercased()
    return catalogEntries.filter { entry in
      if let cat = selectedCategoryFilter, entry.category != cat {
        return false
      }
      if !trimmed.isEmpty {
        let joinedComponents = entry.components.joined(separator: " ")
        let haystack = "\(entry.title) \(entry.subtitle) \(entry.category.title) \(joinedComponents)".lowercased()
        return Self.containsSubstring(haystack, trimmed)
      }
      return true
    }
  }

  // MARK: - Snackbar & Modal Helpers

  public func showSnackbar(
    _ message: String,
    actionLabel: String? = nil,
    onAction: (() -> Void)? = nil
  ) {
    snackbarMessage = message
    snackbarActionLabel = actionLabel
    lastSnackbarUndo = onAction
    snackbarRevision += 1
  }

  public func triggerSnackbarAction() {
    let callback = lastSnackbarUndo
    lastSnackbarUndo = nil
    callback?()
  }

  public func openModalSheet(
    title: String = "Material 3 Inspector Sheet",
    subtitle: String = "Native Jetpack Compose ModalBottomSheet",
    badge: String? = nil
  ) {
    sheetTitle = title
    sheetSubtitle = subtitle
    sheetBadge = badge ?? "\(preset.title) · \(isDark ? "Dark" : "Light")"
    sheetToken += 1
    isSheetPresented = true
  }

  public func openAlertDialog() {
    dialogToken += 1
    isDialogPresented = true
  }

  public func openActionSheet() {
    actionSheetToken += 1
    isActionSheetPresented = true
  }

  // MARK: - Flows Helpers

  public var activeProject: GalleryProject? {
    guard let id = selectedProjectID else { return nil }
    return projects.first { $0.id == id }
  }

  public var activeRelease: ProjectRelease? {
    guard let project = activeProject, let releaseID = selectedReleaseID else { return nil }
    return project.releases.first { $0.id == releaseID }
  }

  public func toggleSubtask(projectID: String, releaseID: String, subtaskID: String) {
    guard let pIdx = projects.firstIndex(where: { $0.id == projectID }),
      let rIdx = projects[pIdx].releases.firstIndex(where: { $0.id == releaseID }),
      let sIdx = projects[pIdx].releases[rIdx].subtasks.firstIndex(where: { $0.id == subtaskID })
    else { return }
    projects[pIdx].releases[rIdx].subtasks[sIdx].done.toggle()
    let task = projects[pIdx].releases[rIdx].subtasks[sIdx]
    showSnackbar(task.done ? "Completed \"\(task.title)\"" : "Reopened \"\(task.title)\"")
  }

  public var formProjectNameError: String? {
    guard formShowValidation else { return nil }
    let trimmed = Self.trimWhitespace(formProjectName)
    if trimmed.count < 3 {
      return "Project name must be at least 3 characters"
    }
    return nil
  }

  public var formOwnerEmailError: String? {
    guard formShowValidation else { return nil }
    let trimmed = Self.trimWhitespace(formOwnerEmail)
    if trimmed.isEmpty {
      return "Owner email is required"
    }
    if !Self.containsSubstring(trimmed, "@") || !Self.containsSubstring(trimmed, ".") {
      return "Enter a valid team email (name@domain.com)"
    }
    return nil
  }

  public var formReleaseNotesError: String? {
    guard formShowValidation else { return nil }
    let trimmed = Self.trimWhitespace(formReleaseNotes)
    if trimmed.count < 10 {
      return "Add at least 10 characters of release notes"
    }
    return nil
  }

  public var formErrorCount: Int {
    var count = 0
    if formProjectNameError != nil { count += 1 }
    if formOwnerEmailError != nil { count += 1 }
    if formReleaseNotesError != nil { count += 1 }
    if formShowValidation && !formComplianceSigned { count += 1 }
    return count
  }

  public static let priorityOptions: [String] = ["Low", "Standard", "High", "Critical"]

  public func validateAndScheduleRelease() {
    formShowValidation = true
    if formErrorCount > 0 {
      showSnackbar("Fix \(formErrorCount) validation issue\(formErrorCount == 1 ? "" : "s") before scheduling")
      return
    }
    formScheduleCount += 1
    let priority = Self.priorityOptions[formPriorityIndex]
    let dateLabel = Self.formatEpochDate(formDateEpochSeconds)
    showSnackbar(
      "Scheduled \(formProjectName) (\(priority)) for \(dateLabel)",
      actionLabel: "Undo"
    ) { [weak self] in
      guard let self else { return }
      self.formScheduleCount = max(0, self.formScheduleCount - 1)
    }
  }

  public func fillValidFormDemo() {
    formProjectName = "CrossSwift 2.4 GA"
    formOwnerEmail = "release@crossswift.dev"
    formReleaseNotes = "Verified 37 Material 3 components with collapsing TopAppBar and swipe actions"
    formPriorityIndex = 2
    formComplianceSigned = true
    formShowValidation = true
    showSnackbar("Filled valid release fields — ready to schedule")
  }

  public func triggerFormErrorsDemo() {
    formProjectName = "M3"
    formOwnerEmail = "release-eng"
    formReleaseNotes = "WIP"
    formComplianceSigned = false
    formShowValidation = true
    showSnackbar("Showing inline Material 3 validation errors")
  }

  // Queue Actions
  public var visibleQueueItems: [QueueItem] {
    queueItems.filter { !$0.archived }
  }

  public func refreshQueue() {
    queueRefreshCount += 1
    queueIsRefreshing = false
    queueViewState = .loaded
    if visibleQueueItems.isEmpty {
      queueItems = Self.initialQueueItems()
    }
    showSnackbar("Queue synced (#\(queueRefreshCount)) · \(visibleQueueItems.count) active")
  }

  public func completeQueueItem(id: String) {
    guard let idx = queueItems.firstIndex(where: { $0.id == id }) else { return }
    let previous = queueItems[idx].completed
    queueItems[idx].completed.toggle()
    let itemTitle = queueItems[idx].title
    let nowDone = queueItems[idx].completed
    showSnackbar(
      nowDone ? "Completed \"\(itemTitle)\"" : "Reopened \"\(itemTitle)\"",
      actionLabel: "Undo"
    ) { [weak self] in
      guard let self, let i = self.queueItems.firstIndex(where: { $0.id == id }) else { return }
      self.queueItems[i].completed = previous
    }
  }

  public func archiveQueueItem(id: String) {
    guard let idx = queueItems.firstIndex(where: { $0.id == id }) else { return }
    queueItems[idx].archived = true
    let itemTitle = queueItems[idx].title
    if visibleQueueItems.isEmpty {
      queueViewState = .empty
    }
    showSnackbar("Archived \"\(itemTitle)\"", actionLabel: "Undo") { [weak self] in
      guard let self, let i = self.queueItems.firstIndex(where: { $0.id == id }) else { return }
      self.queueItems[i].archived = false
      self.queueViewState = .loaded
    }
  }

  public func restoreQueueItems() {
    queueItems = Self.initialQueueItems()
    queueViewState = .loaded
    showSnackbar("Restored \(queueItems.count) queue items")
  }

  public func toggleAdaptiveCard(_ id: String) {
    if expandedAdaptiveIDs.contains(id) {
      expandedAdaptiveIDs.remove(id)
    } else {
      expandedAdaptiveIDs.insert(id)
    }
  }

  // MARK: - Pure Swift Utilities (Zero Foundation)

  public static func trimWhitespace(_ s: String) -> String {
    var start = s.startIndex
    var end = s.endIndex
    while start < end && s[start].isWhitespace {
      start = s.index(after: start)
    }
    while end > start {
      let prev = s.index(before: end)
      if s[prev].isWhitespace {
        end = prev
      } else {
        break
      }
    }
    return String(s[start..<end])
  }

  public static func containsSubstring(_ haystack: String, _ needle: String) -> Bool {
    if needle.isEmpty { return true }
    let hayChars = Array(haystack)
    let needleChars = Array(needle)
    guard hayChars.count >= needleChars.count else { return false }
    let limit = hayChars.count - needleChars.count
    for i in 0...limit {
      var matched = true
      for j in 0..<needleChars.count {
        if hayChars[i + j] != needleChars[j] {
          matched = false
          break
        }
      }
      if matched { return true }
    }
    return false
  }

  /// Pure-Swift UTC civil calendar formatter (`YYYY-MM-DD`) using Howard Hinnant's algorithm.
  public static func formatEpochDate(_ epochSeconds: Double) -> String {
    let daysSinceEpoch = Int64(epochSeconds / 86400.0)
    let z = daysSinceEpoch + 719468
    let era = (z >= 0 ? z : z - 146096) / 146097
    let doe = z - era * 146097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let y = yoe + era * 400
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1
    let m = mp + (mp < 10 ? 3 : -9)
    let year = y + (m <= 2 ? 1 : 0)
    let monthStr = m < 10 ? "0\(m)" : "\(m)"
    let dayStr = d < 10 ? "0\(d)" : "\(d)"
    return "\(year)-\(monthStr)-\(dayStr)"
  }

  // MARK: - Seed Data

  private static func initialProjects() -> [GalleryProject] {
    [
      GalleryProject(
        id: "proj-compose",
        name: "SwiftCompose Runtime",
        lead: "Android UI Team",
        badge: "v1.4.0",
        releases: [
          ProjectRelease(
            id: "rel-24",
            version: "2.4 Beta",
            channel: "Canary",
            summary: "Collapsing LargeTopAppBar, PullToRefreshBox & SwipeToDismissBox",
            subtasks: [
              ReleaseSubtask(id: "st-1", title: "Verify schemaHash handshake on Pixel 10", owner: "Maya", done: true),
              ReleaseSubtask(id: "st-2", title: "Audit Dark & Light 29-role tonal contrast", owner: "Devon", done: true),
              ReleaseSubtask(id: "st-3", title: "Sign release APK with zero warnings", owner: "Kenji", done: false),
            ]
          ),
          ProjectRelease(
            id: "rel-25",
            version: "2.5 GA",
            channel: "Stable",
            summary: "Adaptive GridCells layout & IME-safe form validation",
            subtasks: [
              ReleaseSubtask(id: "st-4", title: "Benchmark LazyVerticalGrid reflow", owner: "Priya", done: true),
              ReleaseSubtask(id: "st-5", title: "Publish SwiftCompose API reference", owner: "Alex", done: false),
            ]
          ),
        ]
      ),
      GalleryProject(
        id: "proj-tokens",
        name: "Material 3 Tonal Presets",
        lead: "Design Systems",
        badge: "4 Themes",
        releases: [
          ProjectRelease(
            id: "rel-t1",
            version: "3.1 Palette",
            channel: "Release",
            summary: "Indigo, Sage, Terracotta & Slate 29-role color tokens",
            subtasks: [
              ReleaseSubtask(id: "st-6", title: "Sync status & nav bar luminance", owner: "Lin", done: true),
              ReleaseSubtask(id: "st-7", title: "Validate surfaceContainer elevation steps", owner: "Sam", done: true),
            ]
          ),
        ]
      ),
      GalleryProject(
        id: "proj-jni",
        name: "Android JNI Delta Bridge",
        lead: "Platform Core",
        badge: "arm64",
        releases: [
          ProjectRelease(
            id: "rel-j1",
            version: "1.9 Delta",
            channel: "Stable",
            summary: "Zero-copy batch diffing and controlled IME text sync",
            subtasks: [
              ReleaseSubtask(id: "st-8", title: "Static Swift stdlib link & strip", owner: "Omar", done: true),
              ReleaseSubtask(id: "st-9", title: "Stress-test rapid event dispatch", owner: "Tessa", done: false),
            ]
          ),
        ]
      ),
    ]
  }

  private static func initialQueueItems() -> [QueueItem] {
    [
      QueueItem(
        id: "q-1",
        title: "Verify Material 3 LargeTopAppBar scroll",
        detail: "Nested scroll connection collapses title smoothly",
        tag: "Chrome",
        completed: false,
        archived: false
      ),
      QueueItem(
        id: "q-2",
        title: "Inspect SwipeToDismissBox gestures",
        detail: "Swipe right to Complete, swipe left to Archive",
        tag: "Gesture",
        completed: false,
        archived: false
      ),
      QueueItem(
        id: "q-3",
        title: "Validate OutlinedTextField IME submit",
        detail: "Inline errorText & supportingText with KeyboardActions",
        tag: "Forms",
        completed: true,
        archived: false
      ),
      QueueItem(
        id: "q-4",
        title: "Check Dark Sage ModalBottomSheet scrim",
        detail: "Surface container high contrast & drag handle spacing",
        tag: "Overlay",
        completed: false,
        archived: false
      ),
    ]
  }

  private static func initialAdaptiveCards() -> [AdaptiveCardItem] {
    [
      AdaptiveCardItem(
        id: "adaptive-grid",
        title: "Adaptive Grid",
        metric: "160dp min",
        tag: "GridCells",
        iconPath: PhosphorIcons.grid,
        summary: "Auto-reflows portrait 2-col to wide 3–4 columns.",
        expandedNote: "Uses adaptive column sizing with instant density switching across widths.",
        progress: 0.92
      ),
      AdaptiveCardItem(
        id: "spring-motion",
        title: "Card Motion",
        metric: "Spring",
        tag: "Animate",
        iconPath: PhosphorIcons.sparkle,
        summary: "Tap any card to expand with animateContentSize.",
        expandedNote: "Uses Compose spring(stiffness = StiffnessMediumLow) directly on M3Card without manual height math.",
        progress: 0.84
      ),
      AdaptiveCardItem(
        id: "progress-tween",
        title: "Progress Lerp",
        metric: "Smooth",
        tag: "State",
        iconPath: PhosphorIcons.sync,
        summary: "Determinate bars animate via animateFloatAsState.",
        expandedNote: "Both M3LinearProgressIndicator and M3CircularProgressIndicator smoothly interpolate target values.",
        progress: 0.76
      ),
      AdaptiveCardItem(
        id: "tonal-elevation",
        title: "Tonal Surfaces",
        metric: "29 Roles",
        tag: "M3 Color",
        iconPath: PhosphorIcons.palette,
        summary: "Surface containers step cleanly in Light & Dark.",
        expandedNote: "Switch presets in Theme Studio to watch every adaptive tile re-tint instantaneously.",
        progress: 1.0
      ),
      AdaptiveCardItem(
        id: "gesture-ready",
        title: "Native Gestures",
        metric: "Swipe + Pull",
        tag: "1.4.0",
        iconPath: PhosphorIcons.arrowUpRight,
        summary: "PullToRefreshBox & SwipeToDismissBox built-in.",
        expandedNote: "Zero hand-rolled gesture math — delegates straight to Material 3 1.4.0 composables.",
        progress: 0.88
      ),
      AdaptiveCardItem(
        id: "ime-forms",
        title: "IME & Validation",
        metric: "Controlled",
        tag: "Inputs",
        iconPath: PhosphorIcons.checkCircle,
        summary: "Preserves selection & composing spans across diffs.",
        expandedNote: "errorText, supportingText, and KeyboardActions wire straight to Swift handlers.",
        progress: 0.95
      ),
    ]
  }
}

// MARK: - Root Scaffold & Shared Chrome

public struct SwiftComposeGalleryRoot: ComposeElement {
  public let state: SwiftComposeGalleryState

  public init(state: SwiftComposeGalleryState) {
    self.state = state
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    body.emit(into: builder)
  }

  private var isPushedSubscreen: Bool {
    if state.selectedTab == .catalog && state.activeDetailEntry != nil {
      return true
    }
    if state.selectedTab == .flows && state.flowsSubpage == .projects && state.selectedProjectID != nil {
      return true
    }
    return false
  }

  private var currentTopBarTitle: String {
    if state.selectedTab == .catalog, let entry = state.activeDetailEntry {
      return entry.title
    }
    if state.selectedTab == .flows && state.flowsSubpage == .projects {
      if let release = state.activeRelease {
        return "\(release.version) Subtasks"
      }
      if let project = state.activeProject {
        return project.name
      }
    }
    return state.selectedTab.topBarTitle
  }

  private func handleBackNavigation() {
    if state.selectedTab == .catalog && state.activeDetailEntryID != nil {
      state.activeDetailEntryID = nil
      return
    }
    if state.selectedTab == .flows && state.flowsSubpage == .projects {
      if state.selectedReleaseID != nil {
        state.selectedReleaseID = nil
        return
      }
      if state.selectedProjectID != nil {
        state.selectedProjectID = nil
        return
      }
    }
  }

  @ComposeBuilder
  private var body: any ComposeElement {
    let palette = state.activePalette
    let pushed = isPushedSubscreen
    let barStyle: M3TopAppBarStyle =
      (!pushed && state.selectedTab == .catalog) ? .large : .small

    palette.wrap(modifier: .empty.fillMaxSize()) {
      M3Box(modifier: .empty.fillMaxSize()) {
        M3Scaffold(
          snackbarMessage: state.snackbarMessage,
          snackbarActionLabel: state.snackbarActionLabel,
          snackbarRevision: state.snackbarRevision,
          onSnackbarAction: {
            state.triggerSnackbarAction()
          },
          onSnackbarDismiss: {
            state.lastSnackbarUndo = nil
          },
          modifier: .empty.fillMaxSize(),
          topBar: {
            M3TopAppBar(
              style: barStyle,
              showBack: pushed,
              onBack: pushed ? { handleBackNavigation() } : nil,
              title: {
                M3Text(
                  currentTopBarTitle,
                  fontSize: barStyle == .large ? 26 : 20,
                  fontWeight: .semiBold,
                  maxLines: 1
                )
              },
              actions: {
                M3IconButton(
                  variant: .standard,
                  onClick: {
                    state.openModalSheet(
                      title: "Material 3 Quick Sheet",
                      subtitle: "Native ModalBottomSheet over \(state.selectedTab.title)",
                      badge: "\(state.preset.title) · \(state.isDark ? "Dark" : "Light")"
                    )
                  }
                ) {
                  M3VectorIcon(
                    svgPath: PhosphorIcons.info,
                    size: 22,
                    fillCurrentContent: true,
                    contentDescription: "Open Sheet"
                  )
                }
                M3IconButton(
                  variant: .standard,
                  onClick: {
                    state.isDark.toggle()
                    state.showSnackbar(
                      "\(state.preset.title) · \(state.isDark ? "Dark" : "Light") Mode"
                    )
                  }
                ) {
                  M3VectorIcon(
                    svgPath: state.isDark ? PhosphorIcons.sun : PhosphorIcons.moon,
                    size: 22,
                    fillCurrentContent: true,
                    contentDescription: state.isDark ? "Switch to Light Mode" : "Switch to Dark Mode"
                  )
                }
              }
            )
          },
          bottomBar: {
            M3NavigationBar {
              for tab in GalleryTab.allCases {
                M3NavigationBarItem(
                  selected: state.selectedTab == tab,
                  onClick: {
                    if state.selectedTab == tab {
                      // Re-tapping active tab pops to its root
                      if tab == .catalog {
                        state.activeDetailEntryID = nil
                      } else if tab == .flows {
                        state.selectedReleaseID = nil
                        state.selectedProjectID = nil
                      }
                    } else {
                      state.selectedTab = tab
                    }
                  },
                  icon: {
                    M3VectorIcon(
                      svgPath: tab.iconPath,
                      size: 24,
                      fillCurrentContent: true,
                      contentDescription: tab.title
                    )
                  },
                  label: { M3Text(tab.title, fontSize: 12) }
                )
              }
            }
          },
          content: {
            switch state.selectedTab {
            case .catalog:
              if let entry = state.activeDetailEntry {
                catalogDetailPage(entry: entry, palette: palette)
              } else {
                catalogHomePage(palette: palette)
              }
            case .flows:
              flowsTabPage(palette: palette)
            case .adaptive:
              adaptiveTabPage(palette: palette)
            case .theme:
              themeTabPage(palette: palette)
            }
          }
        )

        // Root-mounted Native ModalBottomSheet (works from any tab or detail page)
        M3ModalBottomSheet(
          isPresented: state.isSheetPresented,
          presentationToken: state.sheetToken,
          onDismiss: { state.isSheetPresented = false }
        ) {
          rootModalSheetContent(palette: palette)
        }

        // Root-mounted Native AlertDialog
        M3AlertDialog(
          isPresented: state.isDialogPresented,
          presentationToken: state.dialogToken,
          title: "Reset Gallery Inspector?",
          message: "Restore default Inspector switches (Enabled, Idle, Show Icons, Filled tone) and clear catalog filters.",
          confirmLabel: "Reset",
          dismissLabel: "Cancel",
          isDestructive: true,
          onConfirm: {
            state.isDialogPresented = false
            state.inspectorDisabled = false
            state.inspectorLoading = false
            state.inspectorShowIcons = true
            state.inspectorTone = .filled
            state.searchQuery = ""
            state.selectedCategoryFilter = nil
            state.showSnackbar("Inspector & catalog filters reset")
          },
          onDismiss: {
            state.isDialogPresented = false
          }
        )

        // Root-mounted Native ActionSheet
        M3ActionSheet(
          isPresented: state.isActionSheetPresented,
          presentationToken: state.actionSheetToken,
          title: "Quick Material 3 Actions",
          items: [
            "Switch to Sage Dark Theme",
            "Jump to Validated Form",
            "Jump to Interactive Queue",
            "Reset Inspector Defaults",
          ],
          destructiveIndex: 3,
          cancelLabel: "Cancel",
          onSelect: { index in
            state.isActionSheetPresented = false
            switch index {
            case 0:
              state.preset = .sage
              state.isDark = true
              state.showSnackbar("Applied Sage Dark theme")
            case 1:
              state.selectedTab = .flows
              state.flowsSubpage = .form
              state.showSnackbar("Opened Validated Release Form")
            case 2:
              state.selectedTab = .flows
              state.flowsSubpage = .queue
              state.showSnackbar("Opened Interactive Queue")
            default:
              state.inspectorDisabled = false
              state.inspectorLoading = false
              state.inspectorShowIcons = true
              state.inspectorTone = .filled
              state.showSnackbar("Inspector defaults restored")
            }
          },
          onDismiss: {
            state.isActionSheetPresented = false
          }
        )
      }
    }
  }

  // MARK: - Root Modal Bottom Sheet Content

  @ComposeBuilder
  private func rootModalSheetContent(palette: MaterialColorPalette) -> any ComposeElement {
    M3Column(
      verticalSpacing: 12,
      modifier: .empty.fillMaxWidth().padding(horizontal: 20, vertical: 4)
    ) {
      M3Row(
        horizontalSpacing: 12,
        verticalAlignment: .centerVertically,
        modifier: .empty.fillMaxWidth()
      ) {
        tonalIconBadge(
          svgPath: PhosphorIcons.sparkle,
          bg: palette.primaryContainer,
          fg: palette.onPrimaryContainer
        )
        M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
          M3Text(state.sheetTitle, fontSize: 18, fontWeight: .semiBold, maxLines: 1)
          M3Text(state.sheetSubtitle, fontSize: 12, color: palette.onSurfaceVariant, maxLines: 2)
        }
        M3Badge(
          text: state.sheetBadge,
          containerColor: palette.secondaryContainer,
          contentColor: palette.onSecondaryContainer
        )
      }

      M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        M3ListItem(
          headlineContent: { M3Text("\(state.preset.title) · \(state.isDark ? "Dark" : "Light") Mode", fontWeight: .medium) },
          supportingContent: {
            M3Text("29 Material 3 tonal roles · \(state.totalCatalogComponents)/37 components live")
          },
          leadingContent: {
            M3VectorIcon(
              svgPath: PhosphorIcons.palette,
              size: 20,
              fillColor: palette.primary,
              fillCurrentContent: false,
              contentDescription: "Theme"
            )
          }
        )
      }

      // Live Appearance Toggle inside Sheet
      M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
        M3SegmentedButton(selected: !state.isDark, label: "Light") {
          state.isDark = false
          state.sheetBadge = "\(state.preset.title) · Light"
        }
        M3SegmentedButton(selected: state.isDark, label: "Dark") {
          state.isDark = true
          state.sheetBadge = "\(state.preset.title) · Dark"
        }
      }

      // 2x2 Curated Preset Grid inside Sheet (zero label wrapping)
      M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sheetPresetChip(.indigo)
          sheetPresetChip(.sage)
        }
        M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sheetPresetChip(.terracotta)
          sheetPresetChip(.slate)
        }
      }

      M3Row(
        horizontalSpacing: 10,
        verticalAlignment: .centerVertically,
        modifier: .empty.fillMaxWidth()
      ) {
        M3Button("Show Snackbar", variant: .tonal, modifier: .empty.weight(1.0)) {
          state.isSheetPresented = false
          state.showSnackbar("Applied \(state.preset.title) (\(state.isDark ? "Dark" : "Light"))")
        }
        M3Button("Done", variant: .filled, modifier: .empty.weight(1.0)) {
          state.isSheetPresented = false
        }
      }

      M3Spacer(height: 28)
    }
  }

  @ComposeBuilder
  private func sheetPresetChip(_ presetOption: MaterialThemePreset) -> any ComposeElement {
    let active = state.preset == presetOption
    M3FilterChip(
      selected: active,
      label: presetOption.title,
      onClick: {
        state.preset = presetOption
        state.sheetBadge = "\(presetOption.title) · \(state.isDark ? "Dark" : "Light")"
      },
      modifier: .empty.weight(1.0),
      leadingIcon: {
        if active {
          M3VectorIcon(
            svgPath: PhosphorIcons.check,
            size: 15,
            fillCurrentContent: true,
            contentDescription: presetOption.title
          )
        }
      }
    )
  }

  // MARK: - Shared UI Helpers

  func sectionHeader(_ title: String, palette: MaterialColorPalette) -> M3Text {
    M3Text(
      title,
      fontSize: 13,
      fontWeight: .semiBold,
      color: palette.primary,
      modifier: .empty.padding(horizontal: 4, vertical: 2)
    )
  }

  func tonalIconBadge(svgPath: String, bg: UInt32, fg: UInt32, size: Double = 20) -> M3Box {
    M3Box(
      contentAlignment: .center,
      modifier: .empty
        .clipRounded(12)
        .background(bg)
        .padding(10)
    ) {
      M3VectorIcon(
        svgPath: svgPath,
        size: size,
        fillColor: fg,
        fillCurrentContent: false,
        contentDescription: "Icon"
      )
    }
  }

  func statusPill(_ text: String, bg: UInt32, fg: UInt32) -> M3Box {
    M3Box(
      contentAlignment: .center,
      modifier: .empty
        .clipRounded(10)
        .background(bg)
        .padding(horizontal: 10, vertical: 4)
    ) {
      M3Text(text, fontSize: 12, fontWeight: .medium, color: fg)
    }
  }
}

public func makeSwiftComposeGallerySession() -> ComposeSession {
  let state = SwiftComposeGalleryState()
  return ComposeSession {
    SwiftComposeGalleryRoot(state: state)
  }
}
