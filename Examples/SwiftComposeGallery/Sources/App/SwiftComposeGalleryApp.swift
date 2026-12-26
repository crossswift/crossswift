import SwiftCompose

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
    let barStyle: TopAppBarStyle =
      (!pushed && state.selectedTab == .catalog) ? .large : .small

    palette.wrap(modifier: .empty.fillMaxSize()) {
      Box(modifier: .empty.fillMaxSize()) {
        Scaffold(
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
            TopAppBar(
              style: barStyle,
              showBack: pushed,
              onBack: pushed ? { handleBackNavigation() } : nil,
              title: {
                Text(
                  currentTopBarTitle,
                  fontSize: barStyle == .large ? 26 : 20,
                  fontWeight: .semiBold,
                  maxLines: 1
                )
              },
              actions: {
                IconButton(
                  variant: .standard,
                  onClick: {
                    state.openModalSheet(
                      title: "Material 3 Quick Sheet",
                      subtitle: "Native ModalBottomSheet over \(state.selectedTab.title)",
                      badge: "\(state.preset.title) · \(state.isDark ? "Dark" : "Light")"
                    )
                  }
                ) {
                  VectorIcon(
                    svgPath: PhosphorIcons.info,
                    size: 22,
                    fillCurrentContent: true,
                    contentDescription: "Open Sheet"
                  )
                }
                IconButton(
                  variant: .standard,
                  onClick: {
                    state.isDark.toggle()
                    state.showSnackbar(
                      "\(state.preset.title) · \(state.isDark ? "Dark" : "Light") Mode"
                    )
                  }
                ) {
                  VectorIcon(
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
            NavigationBar {
              for tab in GalleryTab.allCases {
                NavigationBarItem(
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
                    VectorIcon(
                      svgPath: tab.iconPath,
                      size: 24,
                      fillCurrentContent: true,
                      contentDescription: tab.title
                    )
                  },
                  label: { Text(tab.title, fontSize: 12) }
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
        ModalBottomSheet(
          isPresented: state.isSheetPresented,
          presentationToken: state.sheetToken,
          onDismiss: { state.isSheetPresented = false }
        ) {
          rootModalSheetContent(palette: palette)
        }

        // Root-mounted Native AlertDialog
        AlertDialog(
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
        ActionSheet(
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
    Column(
      verticalSpacing: 12,
      modifier: .empty.fillMaxWidth().padding(horizontal: 20, vertical: 4)
    ) {
      Row(
        horizontalSpacing: 12,
        verticalAlignment: .centerVertically,
        modifier: .empty.fillMaxWidth()
      ) {
        tonalIconBadge(
          svgPath: PhosphorIcons.sparkle,
          bg: palette.primaryContainer,
          fg: palette.onPrimaryContainer
        )
        Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
          Text(state.sheetTitle, fontSize: 18, fontWeight: .semiBold, maxLines: 1)
          Text(state.sheetSubtitle, fontSize: 12, color: palette.onSurfaceVariant, maxLines: 2)
        }
        Badge(
          text: state.sheetBadge,
          containerColor: palette.secondaryContainer,
          contentColor: palette.onSecondaryContainer
        )
      }

      Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        ListItem(
          headlineContent: { Text("\(state.preset.title) · \(state.isDark ? "Dark" : "Light") Mode", fontWeight: .medium) },
          supportingContent: {
            Text("29 Material 3 tonal roles · \(state.totalCatalogComponents)/37 components live")
          },
          leadingContent: {
            VectorIcon(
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
      SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
        SegmentedButton(selected: !state.isDark, label: "Light") {
          state.isDark = false
          state.sheetBadge = "\(state.preset.title) · Light"
        }
        SegmentedButton(selected: state.isDark, label: "Dark") {
          state.isDark = true
          state.sheetBadge = "\(state.preset.title) · Dark"
        }
      }

      // 2x2 Curated Preset Grid inside Sheet (zero label wrapping)
      Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sheetPresetChip(.indigo)
          sheetPresetChip(.sage)
        }
        Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          sheetPresetChip(.terracotta)
          sheetPresetChip(.slate)
        }
      }

      Row(
        horizontalSpacing: 10,
        verticalAlignment: .centerVertically,
        modifier: .empty.fillMaxWidth()
      ) {
        Button("Show Snackbar", variant: .tonal, modifier: .empty.weight(1.0)) {
          state.isSheetPresented = false
          state.showSnackbar("Applied \(state.preset.title) (\(state.isDark ? "Dark" : "Light"))")
        }
        Button("Done", variant: .filled, modifier: .empty.weight(1.0)) {
          state.isSheetPresented = false
        }
      }

      Spacer(height: 28)
    }
  }

  @ComposeBuilder
  private func sheetPresetChip(_ presetOption: MaterialThemePreset) -> any ComposeElement {
    let active = state.preset == presetOption
    FilterChip(
      selected: active,
      label: presetOption.title,
      onClick: {
        state.preset = presetOption
        state.sheetBadge = "\(presetOption.title) · \(state.isDark ? "Dark" : "Light")"
      },
      modifier: .empty.weight(1.0),
      leadingIcon: {
        if active {
          VectorIcon(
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

  func sectionHeader(_ title: String, palette: MaterialColorPalette) -> Text {
    Text(
      title,
      fontSize: 13,
      fontWeight: .semiBold,
      color: palette.primary,
      modifier: .empty.padding(horizontal: 4, vertical: 2)
    )
  }

  func tonalIconBadge(svgPath: String, bg: UInt32, fg: UInt32, size: Double = 20) -> Box {
    Box(
      contentAlignment: .center,
      modifier: .empty
        .clipRounded(12)
        .background(bg)
        .padding(10)
    ) {
      VectorIcon(
        svgPath: svgPath,
        size: size,
        fillColor: fg,
        fillCurrentContent: false,
        contentDescription: "Icon"
      )
    }
  }

  func statusPill(_ text: String, bg: UInt32, fg: UInt32) -> Box {
    Box(
      contentAlignment: .center,
      modifier: .empty
        .clipRounded(10)
        .background(bg)
        .padding(horizontal: 10, vertical: 4)
    ) {
      Text(text, fontSize: 12, fontWeight: .medium, color: fg)
    }
  }
}

public func makeComposeSession() -> ComposeSession {
  let state = SwiftComposeGalleryState()
  return ComposeSession {
    SwiftComposeGalleryRoot(state: state)
  }
}
