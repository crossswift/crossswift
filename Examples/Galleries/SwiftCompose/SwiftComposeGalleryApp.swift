import SwiftCompose

public enum GalleryTab: Int, CaseIterable, Sendable {
  case controls = 0
  case explore = 1
  case theme = 2

  public var title: String {
    switch self {
    case .controls: return "Controls"
    case .explore: return "Explore"
    case .theme: return "Theme"
    }
  }

  public var topBarTitle: String {
    switch self {
    case .controls: return "Material 3 Gallery"
    case .explore: return "Explore"
    case .theme: return "Theme Studio"
    }
  }
}

public enum DeliveryCadence: Int, CaseIterable, Sendable {
  case instant = 0
  case hourly = 1
  case daily = 2

  public var label: String {
    switch self {
    case .instant: return "Instant"
    case .hourly: return "Hourly"
    case .daily: return "Daily"
    }
  }

  public var caption: String {
    switch self {
    case .instant: return "Real-time updates as state changes"
    case .hourly: return "Batched summary once per hour"
    case .daily: return "Quiet digest delivered each morning"
    }
  }
}

public enum ExploreSegment: Int, CaseIterable, Sendable {
  case all = 0
  case active = 1
  case saved = 2

  public var label: String {
    switch self {
    case .all: return "All"
    case .active: return "Active"
    case .saved: return "Saved"
    }
  }
}

public enum ExploreCategory: String, CaseIterable, Sendable {
  case layout = "Layout"
  case inputs = "Inputs"
  case overlays = "Overlays"
}

public struct CatalogEntry: Equatable, Sendable {
  public let id: String
  public let title: String
  public let subtitle: String
  public let category: ExploreCategory
  public let badge: String
  public let iconPath: String
  public let isActive: Bool
  public let isSaved: Bool
}

/// Reactive state owned exclusively in Swift and diffed onto native Jetpack Compose Material 3.
public final class SwiftComposeGalleryState {
  // Navigation & Theme
  public var selectedTab: GalleryTab = .controls
  public var isDark: Bool = false
  public var preset: MaterialThemePreset = .indigo

  // Controls Tab
  public var actionCount: Int = 3
  public var lastActionLabel: String = "Ready"
  public var notificationsEnabled: Bool = true
  public var autoSyncEnabled: Bool = false
  public var metricsEnabled: Bool = true
  public var deliveryCadence: DeliveryCadence = .instant
  public var intensity: Double = 0.65
  public var workspaceName: String = "Pixel Studio"

  // Explore Tab
  public var searchQuery: String = ""
  public var exploreSegment: ExploreSegment = .all
  public var selectedCategories: Set<ExploreCategory> = []
  public var selectedEntry: CatalogEntry? = nil

  // Native Overlays
  public var isSheetPresented: Bool = false
  public var sheetToken: Int = 0
  public var isDialogPresented: Bool = false
  public var dialogToken: Int = 0
  public var isActionSheetPresented: Bool = false
  public var actionSheetToken: Int = 0
  public var snackbarMessage: String? = nil

  public let catalog: [CatalogEntry] = [
    CatalogEntry(
      id: "navigation-scaffold",
      title: "Navigation Scaffold",
      subtitle: "TopAppBar, NavigationBar & safe insets",
      category: .layout,
      badge: "Active",
      iconPath: PhosphorIcons.grid,
      isActive: true,
      isSaved: true
    ),
    CatalogEntry(
      id: "tonal-cards",
      title: "Tonal Surface Cards",
      subtitle: "Elevated, filled, and outlined M3 containers",
      category: .layout,
      badge: "M3",
      iconPath: PhosphorIcons.folder,
      isActive: true,
      isSaved: false
    ),
    CatalogEntry(
      id: "selection-controls",
      title: "Selection & Range",
      subtitle: "Switch, Checkbox, RadioButton, and Slider",
      category: .inputs,
      badge: "Saved",
      iconPath: PhosphorIcons.slidersHorizontal,
      isActive: true,
      isSaved: true
    ),
    CatalogEntry(
      id: "outlined-fields",
      title: "Outlined Text Fields",
      subtitle: "IME-safe controlled text editing with validation",
      category: .inputs,
      badge: "Live",
      iconPath: PhosphorIcons.tag,
      isActive: false,
      isSaved: true
    ),
    CatalogEntry(
      id: "modal-sheets",
      title: "Modal Bottom Sheets",
      subtitle: "Native drag handle, scrim, and sheet gestures",
      category: .overlays,
      badge: "Sheet",
      iconPath: PhosphorIcons.sparkle,
      isActive: true,
      isSaved: true
    ),
    CatalogEntry(
      id: "dialogs-actions",
      title: "Dialogs & Action Sheets",
      subtitle: "Destructive confirmations and quick menus",
      category: .overlays,
      badge: "Native",
      iconPath: PhosphorIcons.info,
      isActive: false,
      isSaved: false
    ),
  ]

  public init() {}

  public var activePalette: MaterialColorPalette {
    preset.palette(dark: isDark)
  }

  public var filteredCatalog: [CatalogEntry] {
    let trimmed = Self.trimWhitespace(searchQuery).lowercased()
    return catalog.filter { entry in
      switch exploreSegment {
      case .all:
        break
      case .active:
        if !entry.isActive { return false }
      case .saved:
        if !entry.isSaved { return false }
      }
      if !selectedCategories.isEmpty && !selectedCategories.contains(entry.category) {
        return false
      }
      if !trimmed.isEmpty {
        let hay = "\(entry.title) \(entry.subtitle) \(entry.category.rawValue)".lowercased()
        if !Self.containsSubstring(hay, trimmed) { return false }
      }
      return true
    }
  }

  private static func trimWhitespace(_ s: String) -> String {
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

  private static func containsSubstring(_ haystack: String, _ needle: String) -> Bool {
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

  public func recordAction(delta: Int, label: String) {
    actionCount = max(0, actionCount + delta)
    lastActionLabel = label
  }

  public func resetControls() {
    actionCount = 0
    lastActionLabel = "Controls reset"
    notificationsEnabled = true
    autoSyncEnabled = false
    metricsEnabled = true
    deliveryCadence = .instant
    intensity = 0.50
    workspaceName = "Pixel Studio"
  }

  public func toggleCategory(_ category: ExploreCategory) {
    if selectedCategories.contains(category) {
      selectedCategories.remove(category)
    } else {
      selectedCategories.insert(category)
    }
  }

  public func openSheet(for entry: CatalogEntry? = nil) {
    selectedEntry = entry
    sheetToken += 1
    isSheetPresented = true
  }

  public func openDialog() {
    dialogToken += 1
    isDialogPresented = true
  }

  public func openActionSheet() {
    actionSheetToken += 1
    isActionSheetPresented = true
  }

  public func showSnackbar(_ message: String) {
    snackbarMessage = message
  }

  public func resetExploreFilters() {
    searchQuery = ""
    exploreSegment = .all
    selectedCategories = []
    snackbarMessage = "Explore filters cleared"
  }
}

/// Pure-Swift Material 3 Gallery authored exclusively with `SwiftCompose`.
public struct SwiftComposeGalleryRoot: ComposeElement {
  public let state: SwiftComposeGalleryState

  public init(state: SwiftComposeGalleryState) {
    self.state = state
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    body.emit(into: builder)
  }

  @ComposeBuilder
  private var body: any ComposeElement {
    let palette = state.activePalette
    palette.wrap(modifier: .empty.fillMaxSize()) {
      M3Scaffold(
        modifier: .empty.fillMaxSize(),
        topBar: {
          if state.selectedTab == .explore {
            M3Box(
              modifier: .empty
                .fillMaxWidth()
                .padding(horizontal: 16, vertical: 4)
            ) {
              M3SearchBar(
                query: state.searchQuery,
                placeholder: "Search Material 3 catalog...",
                onQueryChange: { state.searchQuery = $0 },
                modifier: .empty.fillMaxWidth(),
                onSearch: { submitted in
                  state.showSnackbar("Searched for \"\(submitted)\"")
                }
              )
            }
          } else {
            M3TopAppBar(
              title: {
                M3Text(
                  state.selectedTab.topBarTitle,
                  fontSize: 20,
                  fontWeight: .semiBold
                )
              },
              actions: {
                M3IconButton(
                  variant: .standard,
                  onClick: { state.isDark.toggle() }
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
          }
        },
        bottomBar: {
          M3NavigationBar {
            M3NavigationBarItem(
              selected: state.selectedTab == .controls,
              onClick: { state.selectedTab = .controls },
              icon: {
                M3VectorIcon(
                  svgPath: PhosphorIcons.slidersHorizontal,
                  size: 24,
                  fillCurrentContent: true,
                  contentDescription: "Controls"
                )
              },
              label: { M3Text("Controls", fontSize: 12) }
            )
            M3NavigationBarItem(
              selected: state.selectedTab == .explore,
              onClick: { state.selectedTab = .explore },
              icon: {
                M3VectorIcon(
                  svgPath: PhosphorIcons.grid,
                  size: 24,
                  fillCurrentContent: true,
                  contentDescription: "Explore"
                )
              },
              label: { M3Text("Explore", fontSize: 12) }
            )
            M3NavigationBarItem(
              selected: state.selectedTab == .theme,
              onClick: { state.selectedTab = .theme },
              icon: {
                M3VectorIcon(
                  svgPath: PhosphorIcons.palette,
                  size: 24,
                  fillCurrentContent: true,
                  contentDescription: "Theme"
                )
              },
              label: { M3Text("Theme", fontSize: 12) }
            )
          }
        },
        content: {
          switch state.selectedTab {
          case .controls:
            controlsTab(palette: palette)
          case .explore:
            exploreTab(palette: palette)
          case .theme:
            themeTab(palette: palette)
          }
        }
      )
    }
  }

  // MARK: - Tab 1: Controls

  @ComposeBuilder
  private func controlsTab(palette: MaterialColorPalette) -> any ComposeElement {
    let pct = Int((state.intensity * 100.0).rounded())
    M3Box(modifier: .empty.fillMaxSize()) {
      M3LazyColumn(
        verticalSpacing: 16,
        modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 12)
      ) {
        // Elevated/Tonal Hero Status Card with Phosphor vector icon + M3Badge counter
        M3Card(
          variant: .elevated,
          modifier: .empty.fillMaxWidth()
        ) {
          M3Column(
            verticalSpacing: 14,
            modifier: .empty
              .fillMaxWidth()
              .background(palette.primaryContainer)
              .padding(18)
          ) {
            M3Row(
              horizontalSpacing: 14,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              M3Badge(
                text: "\(state.actionCount)",
                containerColor: palette.primary,
                contentColor: palette.onPrimary
              ) {
                M3Box(
                  contentAlignment: .center,
                  modifier: .empty
                    .clipRounded(14)
                    .background(palette.surfaceContainerLowest)
                    .padding(10)
                ) {
                  M3VectorIcon(
                    svgPath: PhosphorIcons.sparkle,
                    size: 24,
                    fillColor: palette.primary,
                    fillCurrentContent: false,
                    contentDescription: "Status"
                  )
                }
              }

              M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                M3Text(
                  state.workspaceName.isEmpty ? "Material 3 Surface" : state.workspaceName,
                  fontSize: 18,
                  fontWeight: .semiBold,
                  color: palette.onPrimaryContainer
                )
                M3Text(
                  "\(state.preset.title) · \(state.isDark ? "Dark" : "Light") · \(state.lastActionLabel)",
                  fontSize: 13,
                  color: palette.onPrimaryContainer
                )
              }
            }

            M3Row(
              horizontalSpacing: 8,
              verticalAlignment: .centerVertically,
              modifier: .empty
                .fillMaxWidth()
                .clipRounded(12)
                .background(palette.surfaceContainerLow)
                .padding(horizontal: 12, vertical: 8)
            ) {
              M3VectorIcon(
                svgPath: PhosphorIcons.checkCircle,
                size: 16,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Live Status"
              )
              M3Text(
                "Alerts \(state.notificationsEnabled ? "On" : "Off")  ·  Sync \(state.autoSyncEnabled ? "On" : "Off")  ·  \(state.deliveryCadence.label)  ·  \(pct)%",
                fontSize: 12,
                fontWeight: .medium,
                color: palette.onSurfaceVariant
              )
            }
          }
        }
        .key("controls-hero")

        // Curated Material 3 Buttons
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sectionHeader("Buttons", palette: palette)
          M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(16)) {
              M3Row(
                horizontalSpacing: 10,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                M3Button("Filled +1", variant: .filled, modifier: .empty.weight(1.0)) {
                  state.recordAction(delta: 1, label: "Filled +1")
                }
                M3Button("Tonal +2", variant: .tonal, modifier: .empty.weight(1.0)) {
                  state.recordAction(delta: 2, label: "Tonal +2")
                }
              }

              M3Row(
                horizontalSpacing: 10,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                M3Button("Outlined +5", variant: .outlined, modifier: .empty.weight(1.0)) {
                  state.recordAction(delta: 5, label: "Outlined +5")
                }
                M3Button("Text -1", variant: .text, modifier: .empty.weight(1.0)) {
                  state.recordAction(delta: -1, label: "Text -1")
                }
              }

              M3Button(
                variant: .outlined,
                onClick: { state.resetControls() },
                modifier: .empty.fillMaxWidth()
              ) {
                M3Row(
                  horizontalSpacing: 8,
                  verticalAlignment: .centerVertically
                ) {
                  M3VectorIcon(
                    svgPath: PhosphorIcons.trash,
                    size: 18,
                    fillColor: palette.error,
                    fillCurrentContent: false,
                    contentDescription: "Reset"
                  )
                  M3Text(
                    "Destructive Reset",
                    fontWeight: .medium,
                    color: palette.error
                  )
                }
              }
            }
          }
        }
        .key("controls-buttons")

        // Selection Controls: M3Switch, M3Checkbox, M3RadioButton
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sectionHeader("Selection Controls", palette: palette)
          M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 0, modifier: .empty.fillMaxWidth().padding(vertical: 6)) {
              M3Row(
                horizontalSpacing: 12,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth().padding(horizontal: 16, vertical: 10)
              ) {
                M3VectorIcon(
                  svgPath: PhosphorIcons.bell,
                  size: 22,
                  fillColor: palette.primary,
                  fillCurrentContent: false,
                  contentDescription: "Notifications"
                )
                M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                  M3Text("Notifications", fontSize: 15, fontWeight: .medium)
                  M3Text(
                    state.notificationsEnabled ? "Push alerts active" : "Alerts muted",
                    fontSize: 12,
                    color: palette.onSurfaceVariant
                  )
                }
                M3Switch(checked: state.notificationsEnabled) { checked in
                  state.notificationsEnabled = checked
                  state.lastActionLabel = checked ? "Alerts enabled" : "Alerts muted"
                }
              }

              M3HorizontalDivider(color: palette.outlineVariant)

              M3Row(
                horizontalSpacing: 12,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth().padding(horizontal: 16, vertical: 10)
              ) {
                M3VectorIcon(
                  svgPath: PhosphorIcons.sync,
                  size: 22,
                  fillColor: palette.primary,
                  fillCurrentContent: false,
                  contentDescription: "Auto-Sync"
                )
                M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                  M3Text("Auto-Sync", fontSize: 15, fontWeight: .medium)
                  M3Text(
                    state.autoSyncEnabled ? "Background sync enabled" : "Manual sync only",
                    fontSize: 12,
                    color: palette.onSurfaceVariant
                  )
                }
                M3Switch(checked: state.autoSyncEnabled) { checked in
                  state.autoSyncEnabled = checked
                  state.lastActionLabel = checked ? "Auto-Sync on" : "Auto-Sync off"
                }
              }

              M3HorizontalDivider(color: palette.outlineVariant)

              M3Row(
                horizontalSpacing: 8,
                verticalAlignment: .centerVertically,
                modifier: .empty
                  .fillMaxWidth()
                  .clickable {
                    state.metricsEnabled.toggle()
                    state.lastActionLabel = state.metricsEnabled ? "Metrics checked" : "Metrics unchecked"
                  }
                  .padding(horizontal: 10, vertical: 6)
              ) {
                M3Checkbox(checked: state.metricsEnabled) { checked in
                  state.metricsEnabled = checked
                  state.lastActionLabel = checked ? "Metrics checked" : "Metrics unchecked"
                }
                M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                  M3Text("Share Telemetry", fontSize: 15, fontWeight: .medium)
                  M3Text(
                    "Anonymous timing samples",
                    fontSize: 12,
                    color: palette.onSurfaceVariant
                  )
                }
              }
            }
          }
        }
        .key("controls-switches")

        // Radio Button Group
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sectionHeader("Delivery Cadence", palette: palette)
          M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 0, modifier: .empty.fillMaxWidth().padding(vertical: 4)) {
              for (idx, cadence) in DeliveryCadence.allCases.enumerated() {
                if idx > 0 {
                  M3HorizontalDivider(color: palette.outlineVariant)
                }
                M3Row(
                  horizontalSpacing: 8,
                  verticalAlignment: .centerVertically,
                  modifier: .empty
                    .fillMaxWidth()
                    .clickable {
                      state.deliveryCadence = cadence
                      state.lastActionLabel = "Cadence: \(cadence.label)"
                    }
                    .padding(horizontal: 10, vertical: 6)
                ) {
                  M3RadioButton(selected: state.deliveryCadence == cadence) {
                    state.deliveryCadence = cadence
                    state.lastActionLabel = "Cadence: \(cadence.label)"
                  }
                  M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                    M3Text(cadence.label, fontSize: 15, fontWeight: .medium)
                    M3Text(cadence.caption, fontSize: 12, color: palette.onSurfaceVariant)
                  }
                }
              }
            }
          }
        }
        .key("controls-radio")

        // Slider & Progress Indicators
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sectionHeader("Range & Progress", palette: palette)
          M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth().padding(16)) {
              M3Row(
                horizontalSpacing: 12,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                  M3Text("Render Quality", fontSize: 15, fontWeight: .medium)
                  M3Text(
                    "Progress synced live to slider value (\(pct)%)",
                    fontSize: 12,
                    color: palette.onSurfaceVariant
                  )
                }
                M3CircularProgressIndicator(
                  progress: state.intensity,
                  strokeWidth: 3.5
                )
              }

              M3Slider(
                value: state.intensity,
                min: 0.0,
                max: 1.0,
                modifier: .empty.fillMaxWidth()
              ) { newValue in
                state.intensity = newValue
                state.lastActionLabel = "Quality \(Int((newValue * 100.0).rounded()))%"
              }

              M3LinearProgressIndicator(
                progress: state.intensity,
                modifier: .empty.fillMaxWidth()
              )
            }
          }
        }
        .key("controls-slider")

        // Outlined TextField
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sectionHeader("Text Input", palette: palette)
          M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(16)) {
              M3OutlinedTextField(
                value: state.workspaceName,
                label: "Workspace Label",
                placeholder: "Enter a workspace name",
                supportingText: state.workspaceName.isEmpty
                  ? "Workspace label is required"
                  : "Shown live in the hero card above",
                isError: state.workspaceName.isEmpty,
                singleLine: true,
                modifier: .empty.fillMaxWidth()
              ) { newValue in
                state.workspaceName = newValue
              }
            }
          }
        }
        .key("controls-textfield")

        // Clearance so FAB never obscures the bottom card when scrolled
        M3Spacer(height: 80).key("controls-fab-spacer")
      }

      // Material 3 Floating Action Button overlay
      M3Box(
        contentAlignment: .bottomEnd,
        modifier: .empty.fillMaxSize().padding(16)
      ) {
        M3Card(
          variant: .elevated,
          onClick: { state.recordAction(delta: 1, label: "FAB +1") }
        ) {
          M3Box(
            contentAlignment: .center,
            modifier: .empty
              .background(palette.primaryContainer)
              .padding(16)
          ) {
            M3VectorIcon(
              svgPath: PhosphorIcons.plus,
              size: 24,
              fillColor: palette.onPrimaryContainer,
              fillCurrentContent: false,
              contentDescription: "Boost +1"
            )
          }
        }
      }
    }
  }

  // MARK: - Tab 2: Explore

  @ComposeBuilder
  private func exploreTab(palette: MaterialColorPalette) -> any ComposeElement {
    let entries = state.filteredCatalog
    M3Box(modifier: .empty.fillMaxSize()) {
      M3LazyColumn(
        verticalSpacing: 14,
        modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 10)
      ) {
        // Single-choice Segmented Button Row (All / Active / Saved)
        M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
          for segment in ExploreSegment.allCases {
            M3SegmentedButton(
              selected: state.exploreSegment == segment,
              label: segment.label
            ) {
              state.exploreSegment = segment
            }
          }
        }
        .key("explore-segments")

        // Interactive Filter Chip strip
        M3Row(
          horizontalSpacing: 8,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth()
        ) {
          for category in ExploreCategory.allCases {
            let isSelected = state.selectedCategories.contains(category)
            M3FilterChip(
              selected: isSelected,
              label: category.rawValue,
              onClick: { state.toggleCategory(category) },
              leadingIcon: {
                if isSelected {
                  M3VectorIcon(
                    svgPath: PhosphorIcons.check,
                    size: 16,
                    fillCurrentContent: true,
                    contentDescription: "Selected"
                  )
                }
              }
            )
          }
        }
        .key("explore-chips")

        // Native Overlays Showcase Card
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sectionHeader("Native Overlays", palette: palette)
          M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(16)) {
              M3Text(
                "Launch platform-native Material 3 modals and notifications directly from Swift state.",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
              M3Row(
                horizontalSpacing: 10,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                M3Button("Bottom Sheet", variant: .filled, modifier: .empty.weight(1.0)) {
                  state.openSheet(for: entries.first)
                }
                M3Button("Alert Dialog", variant: .tonal, modifier: .empty.weight(1.0)) {
                  state.openDialog()
                }
              }
              M3Row(
                horizontalSpacing: 10,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                M3Button("Action Sheet", variant: .outlined, modifier: .empty.weight(1.0)) {
                  state.openActionSheet()
                }
                M3Button("Show Snackbar", variant: .text, modifier: .empty.weight(1.0)) {
                  state.showSnackbar("Showing \(entries.count) of \(state.catalog.count) catalog items")
                }
              }
            }
          }
        }
        .key("explore-overlays-card")

        // Filtered Catalog List
        sectionHeader("Components (\(entries.count))", palette: palette)
          .key("explore-list-header")

        if entries.isEmpty {
          M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            M3Column(
              verticalSpacing: 8,
              horizontalAlignment: .centerHorizontally,
              modifier: .empty.fillMaxWidth().padding(24)
            ) {
              M3Text("No matching components", fontSize: 16, fontWeight: .medium)
              M3Text(
                "Try clearing your search or filter chips.",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
              M3Button("Reset Filters", variant: .tonal) {
                state.resetExploreFilters()
              }
            }
          }
          .key("explore-empty")
        } else {
          for entry in entries {
            M3Card(
              variant: .outlined,
              onClick: { state.openSheet(for: entry) },
              modifier: .empty.fillMaxWidth()
            ) {
              M3ListItem(
                headlineContent: {
                  M3Text(entry.title, fontSize: 15, fontWeight: .medium)
                },
                supportingContent: {
                  M3Text(entry.subtitle, fontSize: 13, color: palette.onSurfaceVariant)
                },
                leadingContent: {
                  M3VectorIcon(
                    svgPath: entry.iconPath,
                    size: 22,
                    fillColor: palette.primary,
                    fillCurrentContent: false,
                    contentDescription: entry.title
                  )
                },
                trailingContent: {
                  M3Badge(
                    text: entry.badge,
                    containerColor: entry.isSaved ? palette.primaryContainer : palette.secondaryContainer,
                    contentColor: entry.isSaved ? palette.onPrimaryContainer : palette.onSecondaryContainer
                  )
                }
              )
            }
            .key("catalog-\(entry.id)")
          }
        }

        M3Spacer(height: state.snackbarMessage == nil ? 20 : 80).key("explore-bottom-spacer")
      }

      // Material 3 Snackbar Banner
      if let message = state.snackbarMessage {
        M3Box(
          contentAlignment: .bottomCenter,
          modifier: .empty.fillMaxSize().padding(16)
        ) {
          M3Row(
            horizontalSpacing: 12,
            verticalAlignment: .centerVertically,
            modifier: .empty
              .fillMaxWidth()
              .clipRounded(12)
              .background(palette.inverseSurface)
              .padding(horizontal: 16, vertical: 10)
          ) {
            M3Text(
              message,
              fontSize: 14,
              color: palette.inverseOnSurface,
              modifier: .empty.weight(1.0)
            )
            M3Text(
              "Dismiss",
              fontSize: 14,
              fontWeight: .semiBold,
              color: palette.inversePrimary,
              modifier: .empty
                .clipRounded(8)
                .clickable { state.snackbarMessage = nil }
                .padding(horizontal: 8, vertical: 6)
            )
          }
        }
      }

      // Native ModalBottomSheet (mounted outside LazyColumn for stable presentation)
      M3ModalBottomSheet(
        isPresented: state.isSheetPresented,
        presentationToken: state.sheetToken,
        onDismiss: { state.isSheetPresented = false }
      ) {
        let entry = state.selectedEntry
        M3Column(
          verticalSpacing: 14,
          modifier: .empty.fillMaxWidth().padding(horizontal: 20, vertical: 8)
        ) {
          M3Row(
            horizontalSpacing: 12,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            M3Box(
              contentAlignment: .center,
              modifier: .empty
                .clipRounded(12)
                .background(palette.primaryContainer)
                .padding(10)
            ) {
              M3VectorIcon(
                svgPath: entry?.iconPath ?? PhosphorIcons.sparkle,
                size: 22,
                fillColor: palette.onPrimaryContainer,
                fillCurrentContent: false,
                contentDescription: "Sheet Icon"
              )
            }
            M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
              M3Text(
                entry?.title ?? "Material 3 Bottom Sheet",
                fontSize: 19,
                fontWeight: .semiBold
              )
              M3Text(
                entry?.subtitle ?? "Native Jetpack Compose ModalBottomSheet",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
            }
            M3Badge(
              text: entry?.badge ?? state.preset.title,
              containerColor: palette.secondaryContainer,
              contentColor: palette.onSecondaryContainer
            )
          }

          M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 0, modifier: .empty.fillMaxWidth()) {
              M3ListItem(
                headlineContent: { M3Text("Active Theme", fontWeight: .medium) },
                supportingContent: {
                  M3Text("\(state.preset.title) · \(state.isDark ? "Dark" : "Light") Mode")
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
              M3HorizontalDivider(color: palette.outlineVariant)
              M3ListItem(
                headlineContent: { M3Text("Catalog Filter", fontWeight: .medium) },
                supportingContent: {
                  M3Text("\(state.exploreSegment.label) · \(entries.count) visible items")
                },
                leadingContent: {
                  M3VectorIcon(
                    svgPath: PhosphorIcons.star,
                    size: 20,
                    fillColor: palette.primary,
                    fillCurrentContent: false,
                    contentDescription: "Filter"
                  )
                }
              )
            }
          }

          M3Row(
            horizontalSpacing: 12,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            M3Button("Notify", variant: .tonal, modifier: .empty.weight(1.0)) {
              let title = entry?.title ?? "Bottom Sheet"
              state.isSheetPresented = false
              state.showSnackbar("Selected \(title)")
            }
            M3Button("Dismiss", variant: .filled, modifier: .empty.weight(1.0)) {
              state.isSheetPresented = false
            }
          }

          M3Spacer(height: 24)
        }
      }

      // Native AlertDialog
      M3AlertDialog(
        isPresented: state.isDialogPresented,
        presentationToken: state.dialogToken,
        title: "Reset Explore Filters?",
        message: "Clear your search query, segment filter, and active category chips to show the full Material 3 catalog.",
        confirmLabel: "Reset",
        dismissLabel: "Cancel",
        isDestructive: true,
        onConfirm: {
          state.isDialogPresented = false
          state.resetExploreFilters()
        },
        onDismiss: {
          state.isDialogPresented = false
        }
      )

      // Native ActionSheet
      M3ActionSheet(
        isPresented: state.isActionSheetPresented,
        presentationToken: state.actionSheetToken,
        title: "Catalog Quick Actions",
        items: ["Show All Components", "Filter Saved Only", "Reset All Filters"],
        destructiveIndex: 2,
        cancelLabel: "Cancel",
        onSelect: { index in
          state.isActionSheetPresented = false
          switch index {
          case 0:
            state.exploreSegment = .all
            state.showSnackbar("Showing all components")
          case 1:
            state.exploreSegment = .saved
            state.showSnackbar("Filtered to Saved items")
          default:
            state.resetExploreFilters()
          }
        },
        onDismiss: {
          state.isActionSheetPresented = false
        }
      )
    }
  }

  // MARK: - Tab 3: Theme

  @ComposeBuilder
  private func themeTab(palette: MaterialColorPalette) -> any ComposeElement {
    M3LazyColumn(
      verticalSpacing: 16,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 12)
    ) {
      // Appearance Switcher (Light / Dark)
      M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Appearance", palette: palette)
        M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
          M3Column(verticalSpacing: 14, modifier: .empty.fillMaxWidth().padding(16)) {
            M3Row(
              horizontalSpacing: 12,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              M3VectorIcon(
                svgPath: state.isDark ? PhosphorIcons.moon : PhosphorIcons.sun,
                size: 22,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Appearance"
              )
              M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                M3Text("Color Mode", fontSize: 16, fontWeight: .semiBold)
                M3Text(
                  "Syncs surfaces & system bar contrast",
                  fontSize: 12,
                  color: palette.onSurfaceVariant
                )
              }
              M3Badge(
                text: state.isDark ? "Dark" : "Light",
                containerColor: palette.primaryContainer,
                contentColor: palette.onPrimaryContainer
              )
            }

            M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
              M3SegmentedButton(selected: !state.isDark, label: "Light") {
                state.isDark = false
              }
              M3SegmentedButton(selected: state.isDark, label: "Dark") {
                state.isDark = true
              }
            }
          }
        }
      }
      .key("theme-appearance")

      // 4 Curated Color Scheme Presets
      M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Color Scheme Presets", palette: palette)
        for presetOption in MaterialThemePreset.allCases {
          let preview = presetOption.palette(dark: state.isDark)
          let isSelected = state.preset == presetOption
          M3Card(
            variant: isSelected ? .filled : .outlined,
            onClick: { state.preset = presetOption },
            modifier: .empty.fillMaxWidth()
          ) {
            M3Row(
              horizontalSpacing: 14,
              verticalAlignment: .centerVertically,
              modifier: .empty
                .fillMaxWidth()
                .background(isSelected ? palette.primaryContainer : palette.surfaceContainerLow)
                .padding(horizontal: 16, vertical: 14)
            ) {
              // Tonal 3-dot swatch preview
              M3Row(horizontalSpacing: 6, verticalAlignment: .centerVertically) {
                swatchDot(color: preview.primary, borderColor: preview.outlineVariant)
                swatchDot(color: preview.secondary, borderColor: preview.outlineVariant)
                swatchDot(color: preview.tertiary, borderColor: preview.outlineVariant)
              }

              M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                M3Text(
                  presetOption.title,
                  fontSize: 16,
                  fontWeight: .semiBold,
                  color: isSelected ? palette.onPrimaryContainer : palette.onSurface
                )
                M3Text(
                  presetOption.subtitle,
                  fontSize: 12,
                  color: isSelected ? palette.onPrimaryContainer : palette.onSurfaceVariant
                )
              }

              if isSelected {
                M3VectorIcon(
                  svgPath: PhosphorIcons.checkCircle,
                  size: 22,
                  fillColor: palette.onPrimaryContainer,
                  fillCurrentContent: false,
                  contentDescription: "Selected"
                )
              } else {
                M3VectorIcon(
                  svgPath: PhosphorIcons.chevronRight,
                  size: 18,
                  fillColor: palette.onSurfaceVariant,
                  fillCurrentContent: false,
                  contentDescription: "Select"
                )
              }
            }
          }
        }
      }
      .key("theme-presets")

      // Live M3 Tonal Palette Swatch Matrix
      M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Tonal Roles (\(state.preset.title))", palette: palette)
        M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Primary", bg: palette.primary, fg: palette.onPrimary)
              roleChip(title: "Container", bg: palette.primaryContainer, fg: palette.onPrimaryContainer)
            }
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Secondary", bg: palette.secondaryContainer, fg: palette.onSecondaryContainer)
              roleChip(title: "Tertiary", bg: palette.tertiaryContainer, fg: palette.onTertiaryContainer)
            }
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Surface High", bg: palette.surfaceContainerHigh, fg: palette.onSurface)
              roleChip(title: "Error", bg: palette.errorContainer, fg: palette.onErrorContainer)
            }
          }
        }
      }
      .key("theme-swatches")

      M3Spacer(height: 20).key("theme-bottom-spacer")
    }
  }

  // MARK: - Helpers

  private func sectionHeader(_ title: String, palette: MaterialColorPalette) -> M3Text {
    M3Text(
      title,
      fontSize: 13,
      fontWeight: .semiBold,
      color: palette.primary,
      modifier: .empty.padding(horizontal: 4, vertical: 2)
    )
  }

  private func swatchDot(color: UInt32, borderColor: UInt32) -> M3Box {
    M3Box(
      modifier: .empty
        .clipRounded(10)
        .background(color)
        .border(width: 1, color: borderColor, cornerRadius: 10)
    ) {
      M3Spacer(width: 18, height: 18)
    }
  }

  private func roleChip(title: String, bg: UInt32, fg: UInt32) -> M3Box {
    M3Box(
      contentAlignment: .center,
      modifier: .empty
        .weight(1.0)
        .clipRounded(10)
        .background(bg)
        .padding(horizontal: 10, vertical: 10)
    ) {
      M3Text(title, fontSize: 13, fontWeight: .medium, color: fg)
    }
  }
}

public func makeSwiftComposeGallerySession() -> ComposeSession {
  let state = SwiftComposeGalleryState()
  return ComposeSession {
    SwiftComposeGalleryRoot(state: state)
  }
}
