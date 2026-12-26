import SwiftArkUI

/// Tab 1 (`Catalog`): Full 37-component HarmonyOS Design directory with collapsing
/// `ArkNavigation(titleMode: .free)`, `ArkSearch`, quick-jump `ArkChip`s, categorized
/// sections, and pushed Component Detail pages featuring Live Stage + Interactive
/// Inspector + Collapsible live SwiftArkUI API Usage code preview.
public enum CatalogPages {
  @ArkUIBuilder
  public static func tabContent(state: SwiftArkUIGalleryState, palette: ArkUIPalette) -> any ArkUIElement {
    let activeToast = state.toastTabIndex == 0 ? state.toastMessage : nil
    let activeToastRev = state.toastTabIndex == 0 ? state.toastRevision : 0

    if let detailId = state.pushedDetailId, let entry = state.entry(for: detailId) {
      ArkNavigation(
        title: entry.title,
        titleMode: .mini,
        showBack: true,
        onBack: {
          state.pushedDetailId = nil
        },
        toastMessage: activeToast,
        toastRevision: activeToastRev,
        menus: {
          ArkIconButton(
            buttonStyle: .normal,
            onClick: {
              state.isDarkMode.toggle()
              state.showToast(state.isDarkMode ? "Dark Mode Enabled" : "Light Mode Enabled")
            }
          ) {
            PhosphorIcons.icon(
              state.isDarkMode ? PhosphorIcons.sun : PhosphorIcons.moon,
              size: 18,
              color: palette.fontPrimary,
              description: "Toggle Appearance"
            )
          }
        }
      ) {
        detailPage(entry: entry, state: state, palette: palette)
      }
    } else {
      ArkNavigation(
        title: "Catalog",
        titleMode: .free,
        showBack: false,
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        catalogHome(state: state, palette: palette)
      }
    }
  }

  // MARK: - Catalog Home

  @ArkUIBuilder
  private static func catalogHome(state: SwiftArkUIGalleryState, palette: ArkUIPalette) -> any ArkUIElement {
    let visibleCount = state.totalFilteredEntryCount()
    let rowOneCategories: [CatalogCategory] = [.actions, .selection, .inputs]
    let rowTwoCategories: [CatalogCategory] = [.progress, .layout, .overlays]

    ArkList(space: 10) {
      // Hero overview banner
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkRow(space: 12, alignItems: .center) {
            ArkBadge(
              count: SwiftArkUIGalleryState.totalComponentCount,
              maxCount: 99,
              badgeColor: palette.brand,
              textColor: palette.fontOnPrimary,
              position: .rightTop
            ) {
              ArkStack(alignContent: .center) {
                PhosphorIcons.icon(
                  PhosphorIcons.grid,
                  size: 22,
                  color: palette.brand,
                  description: "Design Catalog"
                )
              }
              .padding(10)
              .backgroundColor(palette.brandSoft)
              .borderRadius(12)
            }

            ArkColumn(space: 2, alignItems: .start) {
              ArkText(
                "HarmonyOS Design Catalog",
                fontSize: 16,
                fontWeight: .bold,
                fontColor: palette.fontPrimary,
                maxLines: 1
              )
              ArkText(
                "\(SwiftArkUIGalleryState.totalComponentCount)/37 SwiftArkUI APIs • \(state.selectedPreset.displayName)",
                fontSize: 12,
                fontWeight: .medium,
                fontColor: palette.fontSecondary,
                maxLines: 1
              )
            }
            .weight(1)

            ArkText(
              state.isDarkMode ? "Dark" : "Light",
              fontSize: 11,
              fontWeight: .bold,
              fontColor: palette.fontEmphasize
            )
            .padding(horizontal: 10, vertical: 4)
            .backgroundColor(palette.brandSoft)
            .borderRadius(999)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("catalog-hero")

      // Search & quick-jump category chips
      ArkListItem {
        ArkColumn(space: 10, alignItems: .start) {
          ArkSearch(
            value: state.catalogSearchQuery,
            placeholder: "Search 37 ArkUI components...",
            onChange: { query in
              state.catalogSearchQuery = query
            },
            onSubmit: { submitted in
              state.catalogSearchQuery = submitted
            }
          )
          .widthPercent(100)

          // Row 1 of quick-jump chips
          ArkRow(space: 8, alignItems: .center) {
            ArkChip(
              label: "All",
              activated: state.selectedCategory == nil,
              onClick: {
                state.selectedCategory = nil
              }
            )
            .key("chip-cat-all")

            ArkUIGroup(
              rowOneCategories.map { cat in
                ArkChip(
                  label: cat.shortChipLabel,
                  activated: state.selectedCategory == cat,
                  onClick: {
                    state.selectedCategory = (state.selectedCategory == cat) ? nil : cat
                  }
                )
                .key("chip-cat-\(cat.rawValue)")
              }
            )
          }
          .widthPercent(100)

          // Row 2 of quick-jump chips
          ArkRow(space: 8, alignItems: .center) {
            ArkUIGroup(
              rowTwoCategories.map { cat in
                ArkChip(
                  label: cat.shortChipLabel,
                  activated: state.selectedCategory == cat,
                  onClick: {
                    state.selectedCategory = (state.selectedCategory == cat) ? nil : cat
                  }
                )
                .key("chip-cat-\(cat.rawValue)")
              }
            )
          }
          .widthPercent(100)
        }
        .widthPercent(100)
      }
      .key("catalog-search-chips")

      if visibleCount == 0 {
        ArkListItem {
          ArkCard(variant: .outlined, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .center) {
              PhosphorIcons.icon(
                PhosphorIcons.search,
                size: 28,
                color: palette.fontTertiary,
                description: "No results"
              )
              ArkText(
                "No Matching Components",
                fontSize: 15,
                fontWeight: .bold,
                fontColor: palette.fontPrimary
              )
              ArkText(
                "Clear your search query or category filter to browse all 37 SwiftArkUI APIs.",
                fontSize: 12,
                fontColor: palette.fontSecondary
              )
              ArkButton("Reset Filters", type: .capsule, buttonStyle: .normal) {
                state.catalogSearchQuery = ""
                state.selectedCategory = nil
              }
              .height(36)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(16)
        }
        .key("catalog-empty")
      } else {
        ArkUIGroup(
          CatalogCategory.allCases.compactMap { category -> (any ArkUIElement)? in
            let entries = state.filteredEntries(for: category)
            if entries.isEmpty { return nil }
            return ArkListItemGroup(header: category.title, space: 8) {
              ArkUIGroup(
                entries.map { entry in
                  catalogEntryRow(entry: entry, state: state, palette: palette)
                }
              )
            }
            .key("cat-group-\(category.rawValue)")
          }
        )
      }
    }
    .padding(horizontal: 16, vertical: 8)
  }

  private static func catalogEntryRow(
    entry: CatalogEntry,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkListItem(
      title: entry.title,
      subtitle: entry.subtitle,
      modifier: .empty
        .backgroundColor(palette.compBackgroundPrimary)
        .borderRadius(16)
        .onClick {
          state.pushedDetailId = entry.id
          state.stageLastEvent = "Opened \(entry.title)"
        },
      leading: {
        ArkStack(alignContent: .center) {
          PhosphorIcons.icon(
            entry.icon,
            size: 20,
            color: palette.brand,
            autoMirrorInRTL: entry.icon == PhosphorIcons.arrowUpRight,
            description: entry.title
          )
        }
        .padding(8)
        .backgroundColor(palette.brandSoft)
        .borderRadius(10)
      },
      trailing: {
        ArkRow(space: 6, alignItems: .center) {
          ArkText(
            entry.componentBadge,
            fontSize: 11,
            fontWeight: .bold,
            fontColor: palette.fontEmphasize
          )
          .padding(horizontal: 8, vertical: 3)
          .backgroundColor(palette.brandSoft)
          .borderRadius(999)

          PhosphorIcons.icon(
            PhosphorIcons.chevronRight,
            size: 16,
            color: palette.fontTertiary,
            description: "Open"
          )
        }
      }
    )
    .key("catalog-entry-\(entry.id)")
  }

  // MARK: - Pushed Component Detail Page

  @ArkUIBuilder
  private static func detailPage(
    entry: CatalogEntry,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkList(space: 8) {
      // Metadata & API summary pill bar
      ArkListItem {
        ArkRow(space: 8, alignItems: .center) {
          ArkText(
            entry.category.title,
            fontSize: 11,
            fontWeight: .bold,
            fontColor: palette.fontOnPrimary
          )
          .padding(horizontal: 9, vertical: 3)
          .backgroundColor(palette.brand)
          .borderRadius(999)

          ArkText(
            entry.components.joined(separator: " • "),
            fontSize: 12,
            fontWeight: .medium,
            fontColor: palette.fontSecondary,
            maxLines: 1
          )
          .weight(1)
        }
        .widthPercent(100)
        .padding(horizontal: 4, vertical: 1)
      }
      .key("detail-meta-\(entry.id)")

      // 1. Live Stage Card
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 8, alignItems: .start) {
            ArkRow(space: 8, alignItems: .center) {
              ArkText(
                "Live Stage",
                fontSize: 14,
                fontWeight: .bold,
                fontColor: palette.fontPrimary
              )
              .weight(1)

              if state.inspectorLoading {
                ArkRow(space: 6, alignItems: .center) {
                  ArkLoadingProgress(color: toneAccentColor(state: state, palette: palette), enableLoading: true)
                    .height(16)
                  ArkText(
                    "Loading",
                    fontSize: 11,
                    fontWeight: .bold,
                    fontColor: toneAccentColor(state: state, palette: palette)
                  )
                }
              } else {
                ArkText(
                  state.stageLastEvent,
                  fontSize: 12,
                  fontWeight: .medium,
                  fontColor: palette.fontEmphasize,
                  maxLines: 1
                )
              }
            }
            .widthPercent(100)

            ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

            liveStageBody(entry: entry, state: state, palette: palette)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(11)
      }
      .key("detail-stage-\(entry.id)")

      // 2. Interactive Inspector Card
      ArkListItem {
        inspectorCard(state: state, palette: palette)
      }
      .key("detail-inspector-\(entry.id)")

      // 3. Collapsible SwiftArkUI API Usage Card
      ArkListItem {
        apiUsageCard(entry: entry, state: state, palette: palette)
      }
      .key("detail-code-\(entry.id)")
    }
    .padding(horizontal: 16, vertical: 4)
  }

  private static func toneAccentColor(state: SwiftArkUIGalleryState, palette: ArkUIPalette) -> UInt32 {
    switch state.inspectorTone {
    case .brand: return palette.brand
    case .tonal: return palette.confirm
    case .alert: return palette.alert
    }
  }

  private static func toneButtonStyle(state: SwiftArkUIGalleryState) -> ArkButtonStyle {
    switch state.inspectorTone {
    case .brand: return .emphasized
    case .tonal: return .normal
    case .alert: return .emphasized
    }
  }

  // MARK: - Interactive Inspector Card

  @ArkUIBuilder
  private static func inspectorCard(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkCard(variant: .elevated, cornerRadius: 16) {
      ArkColumn(space: 7, alignItems: .start) {
        ArkRow(space: 8, alignItems: .center) {
          ArkText(
            "Interactive Inspector",
            fontSize: 14,
            fontWeight: .bold,
            fontColor: palette.fontPrimary
          )
          .weight(1)

          ArkButton("Reset", type: .capsule, buttonStyle: .textual) {
            state.resetInspector()
            state.stageLastEvent = "Inspector Reset"
          }
          .height(26)
        }
        .widthPercent(100)

        ArkSegmentButton(
          options: InspectorTone.allCases.map { $0.label },
          selectedIndex: state.inspectorTone.rawValue
        ) { index in
          if let tone = InspectorTone(rawValue: index) {
            state.inspectorTone = tone
            state.stageLastEvent = "Tone: \(tone.label)"
          }
        }
        .widthPercent(100)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        inspectorToggleRow(
          label: "Disabled",
          detail: state.inspectorDisabled ? "Locked" : "Interactive",
          isOn: state.inspectorDisabled,
          palette: palette
        ) { nextVal in
          state.inspectorDisabled = nextVal
          state.stageLastEvent = nextVal ? "Controls Disabled" : "Controls Enabled"
        }

        inspectorToggleRow(
          label: "Loading",
          detail: state.inspectorLoading ? "Active" : "Idle",
          isOn: state.inspectorLoading,
          palette: palette
        ) { nextVal in
          state.inspectorLoading = nextVal
          state.stageLastEvent = nextVal ? "Loading Active" : "Loading Cleared"
        }

        inspectorToggleRow(
          label: "Show Icons",
          detail: state.inspectorShowIcons ? "Visible" : "Hidden",
          isOn: state.inspectorShowIcons,
          palette: palette
        ) { nextVal in
          state.inspectorShowIcons = nextVal
          state.stageLastEvent = nextVal ? "Icons Visible" : "Icons Hidden"
        }
      }
      .widthPercent(100)
    }
    .widthPercent(100)
    .padding(11)
  }

  @ArkUIBuilder
  private static func inspectorToggleRow(
    label: String,
    detail: String,
    isOn: Bool,
    palette: ArkUIPalette,
    onChange: @escaping (Bool) -> Void
  ) -> any ArkUIElement {
    ArkRow(space: 8, alignItems: .center) {
      ArkText(
        label,
        fontSize: 13,
        fontWeight: .medium,
        fontColor: palette.fontPrimary
      )
      .weight(1)
      ArkText(
        detail,
        fontSize: 11,
        fontColor: palette.fontSecondary
      )
      ArkToggle(isOn: isOn, type: .switch, onChange: onChange)
    }
    .widthPercent(100)
  }

  // MARK: - Collapsible SwiftArkUI API Usage Card

  @ArkUIBuilder
  private static func apiUsageCard(
    entry: CatalogEntry,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let snippet = liveSwiftSnippet(entry: entry, state: state)
    ArkCard(variant: .elevated, cornerRadius: 16) {
      ArkColumn(space: 7, alignItems: .start) {
        ArkRow(space: 8, alignItems: .center) {
          ArkText(
            "SwiftArkUI API Usage",
            fontSize: 14,
            fontWeight: .bold,
            fontColor: palette.fontPrimary
          )
          .weight(1)

          ArkText(
            state.inspectorCodeExpanded ? "Hide Code" : "Show Code",
            fontSize: 11,
            fontWeight: .bold,
            fontColor: palette.fontEmphasize
          )
          .padding(horizontal: 9, vertical: 3)
          .backgroundColor(palette.brandSoft)
          .borderRadius(999)
        }
        .widthPercent(100)
        .onClick {
          state.inspectorCodeExpanded.toggle()
        }

        if state.inspectorCodeExpanded {
          ArkColumn(space: 2, alignItems: .start) {
            ArkText(
              snippet,
              fontSize: 11,
              fontWeight: .normal,
              fontColor: palette.fontPrimary
            )
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(10)
          .backgroundColor(palette.compBackgroundSecondary)
          .borderRadius(10)
          .border(width: 1, color: palette.compDivider)
        }
      }
      .widthPercent(100)
    }
    .widthPercent(100)
    .padding(11)
  }

  private static func liveSwiftSnippet(entry: CatalogEntry, state: SwiftArkUIGalleryState) -> String {
    let enabledStr = state.inspectorDisabled ? "false" : "true"
    let styleStr: String
    switch state.inspectorTone {
    case .brand: styleStr = ".emphasized"
    case .tonal: styleStr = ".normal"
    case .alert: styleStr = ".emphasized /* alert */"
    }
    let loadingLine = state.inspectorLoading ? "\nArkLoadingProgress(enableLoading: true)" : ""
    let iconLine = state.inspectorShowIcons ? "\nPhosphorIcons.icon(PhosphorIcons.star, size: 18)" : ""

    switch entry.id {
    case "buttons":
      return """
      ArkButton("Primary", type: .capsule,
        buttonStyle: \(styleStr), enabled: \(enabledStr)) { count += 1 }
      ArkIconButton(buttonStyle: .normal, enabled: \(enabledStr)) {\(iconLine.isEmpty ? " ArkText(\"+\") " : "\n  PhosphorIcons.icon(PhosphorIcons.star, size: 18)\n")}\(loadingLine)
      """
    case "chips-segments":
      return """
      ArkSegmentButton(
        options: ["Design", "Motion", "Tokens"],
        selectedIndex: \(state.stageSegmentIndex)
      ) { index in selected = index }
      ArkChip(
        label: "ArkUI",
        activated: \(state.stageActiveChips.contains("ArkUI")),
        enabled: \(enabledStr),
        allowClose: true
      ) { toggle("ArkUI") }\(loadingLine)
      """
    case "vector-icons":
      return """
      ArkVectorIcon(
        svgPath: PhosphorIcons.arrowUpRight,
        viewBox: 256,
        size: 24,
        autoMirrorInRTL: true
      )\(loadingLine)
      """
    case "toggles-checkboxes":
      return """
      ArkToggle(isOn: \(state.stageToggleA), type: .switch, enabled: \(enabledStr)) {
        enabled = $0
      }
      ArkCheckbox(selected: \(state.stageCheckbox), name: "opt", group: "g", enabled: \(enabledStr)) {
        checked = $0
      }\(loadingLine)
      """
    case "radio-slider":
      return """
      ArkRadio(checked: \(state.stageRadioIndex == 0), value: "fast", group: "tier", enabled: \(enabledStr)) { _ in
        tier = 0
      }
      ArkSlider(value: \(Int(state.stageSliderValue)), min: 0, max: 100, step: 5, enabled: \(enabledStr)) {
        level = $0
      }\(loadingLine)
      """
    case "select-datepicker":
      return """
      ArkSelect(
        options: ["HarmonyOS 5.1", "HarmonyOS 6.0", "API 26 Preview"],
        selectedIndex: \(state.stageSelectIndex),
        enabled: \(enabledStr)
      ) { selected = $0 }
      ArkDatePicker(epochSeconds: \(Int(state.stageDateEpoch))) { epoch in
        shipDate = epoch
      }\(loadingLine)
      """
    case "text-input":
      return """
      ArkTextInput(
        text: "\(state.stageTextInput)",
        placeholder: "Release label",
        errorText: \(state.stageTextInput.count < 4 ? "\"Enter at least 4 characters\"" : "nil"),
        supportingText: "Validated live on HarmonyOS",
        enabled: \(enabledStr),
        enterKeyType: .done
      ) { text = $0 }\(loadingLine)
      """
    case "search-typography":
      return """
      ArkSearch(
        value: "\(state.stageSearchText)",
        placeholder: "Filter symbols...",
        enabled: \(enabledStr)
      ) { query = $0 }
      ArkText("HarmonyOS Display", fontSize: 18, fontWeight: .bold)\(loadingLine)
      """
    case "progress-loading":
      return """
      ArkProgress(value: \(Int(state.stageProgressValue)), total: 100, type: .linear)
      ArkProgress(value: \(Int(state.stageProgressValue)), total: 100, type: .ring)
      ArkLoadingProgress(enableLoading: \(state.inspectorLoading || !state.inspectorDisabled))
      """
    case "badges":
      return """
      ArkBadge(count: \(state.stageBadgeCount), maxCount: 99, position: .rightTop) {\(iconLine.isEmpty ? "\n  ArkText(\"Inbox\")" : iconLine)
      }\(loadingLine)
      """
    case "navigation-tabs":
      return """
      ArkNavigation(
        title: "Catalog",
        titleMode: .free,
        showBack: true,
        toastMessage: "Saved",
        toastRevision: \(state.toastRevision)
      ) { ArkTabs(index: \(state.stageMiniTabIndex), barPosition: .end) { ... } }
      """
    case "lists-refresh-swipe":
      return """
      ArkRefresh(isRefreshing: false, onRefresh: { sync() }) {
        ArkList(space: 8) {
          ArkListItemGroup(header: "Tasks") {
            ArkSwipeRow(startLabel: "Pin", endLabel: "Archive") { ... }
          }
        }
      }
      """
    case "grids-cards":
      return """
      ArkGrid(columns: 2, columnsGap: 10, rowsGap: 10, minColumnWidth: 150) {
        ArkGridItem {
          ArkCard(variant: .elevated, cornerRadius: 14) { ... }
        }
      }\(loadingLine)
      """
    case "stacks-spacers":
      return """
      ArkRow(space: 8, alignItems: .center) {
        ArkStack(alignContent: .center) { ... }
        ArkBlank(min: 12)
        ArkDivider(vertical: false, strokeWidth: 1)
      }\(loadingLine)
      """
    case "native-sheet":
      return """
      ArkSheet(
        isPresented: \(state.sheetPresented),
        presentationToken: \(state.sheetToken),
        detent: .medium,
        title: "Inspector Sheet",
        onDismiss: { presented = false },
        sheetContent: { ... }
      ) { ... }
      """
    case "dialogs-actionsheet":
      return """
      ArkAlertDialog(
        isPresented: \(state.alertPresented),
        title: "Confirm Release",
        isDestructive: \(state.inspectorTone == .alert),
        onConfirm: { confirm() },
        onDismiss: { dismiss() }
      )
      """
    default:
      return """
      ArkTheme(
        darkMode: \(state.isDarkMode),
        brand: \(ArkUIPalette.hexString(state.currentPalette.brand)),
        ...
      ) { content() }
      """
    }
  }

  // MARK: - Live Stage Renderers (All 37 Components)

  @ArkUIBuilder
  private static func liveStageBody(
    entry: CatalogEntry,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let enabled = !state.inspectorDisabled
    let accent = toneAccentColor(state: state, palette: palette)
    let primaryStyle = toneButtonStyle(state: state)

    switch entry.id {
    case "buttons":
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 8, alignItems: .center) {
          ArkButton(
            state.inspectorLoading ? "Working..." : "Primary (\(state.stageTapCount))",
            type: .capsule,
            buttonStyle: primaryStyle,
            enabled: enabled
          ) {
            state.stageTapCount += 1
            state.stageLastEvent = "Primary tapped (\(state.stageTapCount))"
          }
          .weight(1)
          .height(38)
          .backgroundColor(state.inspectorTone == .alert ? palette.alert : (state.inspectorTone == .tonal ? palette.brandSoft : palette.brand))

          ArkButton(
            "Normal",
            type: .normal,
            buttonStyle: .normal,
            enabled: enabled
          ) {
            state.stageTapCount += 1
            state.stageLastEvent = "Normal button tapped"
          }
          .weight(1)
          .height(38)
        }
        .widthPercent(100)

        ArkRow(space: 8, alignItems: .center) {
          ArkButton(
            "Textual Action",
            type: .capsule,
            buttonStyle: .textual,
            enabled: enabled
          ) {
            state.stageLastEvent = "Textual tapped"
            state.showToast("ArkButton textual invoked")
          }
          .weight(1)
          .height(36)

          if state.inspectorShowIcons {
            ArkIconButton(
              buttonStyle: primaryStyle,
              enabled: enabled,
              onClick: {
                state.stageTapCount += 1
                state.stageLastEvent = "IconButton +1"
              }
            ) {
              PhosphorIcons.icon(
                PhosphorIcons.plus,
                size: 18,
                color: primaryStyle == .emphasized ? palette.fontOnPrimary : accent,
                description: "Add"
              )
            }

            ArkIconButton(
              buttonStyle: .normal,
              enabled: enabled,
              onClick: {
                state.stageLastEvent = "Starred"
                state.showToast("Pinned via ArkIconButton")
              }
            ) {
              PhosphorIcons.icon(
                PhosphorIcons.star,
                size: 18,
                color: accent,
                description: "Star"
              )
            }
          }
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "chips-segments":
      ArkColumn(space: 10, alignItems: .start) {
        ArkSegmentButton(
          options: ["Design", "Motion", "Tokens"],
          selectedIndex: state.stageSegmentIndex
        ) { idx in
          state.stageSegmentIndex = idx
          state.stageLastEvent = "Segment #\(idx + 1) selected"
        }
        .widthPercent(100)

        ArkRow(space: 8, alignItems: .center) {
          ArkUIGroup(
            ["ArkUI", "Native", "Swift"].map { tag in
              ArkChip(
                label: tag,
                activated: state.stageActiveChips.contains(tag),
                enabled: enabled,
                allowClose: tag == "Swift",
                onClick: {
                  if state.stageActiveChips.contains(tag) {
                    state.stageActiveChips.remove(tag)
                  } else {
                    state.stageActiveChips.insert(tag)
                  }
                  state.stageLastEvent = "Toggled \(tag)"
                },
                onClose: {
                  state.stageActiveChips.remove(tag)
                  state.stageLastEvent = "Closed \(tag)"
                }
              )
              .key("stage-chip-\(tag)")
            }
          )
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "vector-icons":
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 12, alignItems: .center) {
          iconPreviewTile(PhosphorIcons.sliders, label: "Sliders", color: accent, palette: palette)
          iconPreviewTile(PhosphorIcons.palette, label: "Palette", color: palette.confirm, palette: palette)
          iconPreviewTile(PhosphorIcons.bell, label: "Bell", color: palette.warning, palette: palette)
          iconPreviewTile(PhosphorIcons.arrowUpRight, label: "RTL", color: palette.alert, palette: palette, mirror: true)
        }
        .widthPercent(100)

        ArkText(
          "Rendered natively via ArkUI Path with vp2px(1) scaling and zero bitmap assets.",
          fontSize: 12,
          fontColor: palette.fontSecondary
        )
      }
      .widthPercent(100)

    case "toggles-checkboxes":
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 10, alignItems: .center) {
          if state.inspectorShowIcons {
            PhosphorIcons.icon(PhosphorIcons.bell, size: 18, color: accent, description: "Switch")
          }
          ArkText("Switch Toggle", fontSize: 14, fontWeight: .medium, fontColor: palette.fontPrimary)
            .weight(1)
          ArkToggle(isOn: state.stageToggleA, type: .switch, enabled: enabled) { val in
            state.stageToggleA = val
            state.stageLastEvent = val ? "Switch ON" : "Switch OFF"
          }
        }
        .widthPercent(100)

        ArkRow(space: 10, alignItems: .center) {
          if state.inspectorShowIcons {
            PhosphorIcons.icon(PhosphorIcons.check, size: 18, color: accent, description: "Toggle Check")
          }
          ArkText("Checkbox Toggle", fontSize: 14, fontWeight: .medium, fontColor: palette.fontPrimary)
            .weight(1)
          ArkToggle(isOn: state.stageToggleB, type: .checkbox, enabled: enabled) { val in
            state.stageToggleB = val
            state.stageLastEvent = val ? "ToggleBox ON" : "ToggleBox OFF"
          }
        }
        .widthPercent(100)

        ArkRow(space: 10, alignItems: .center) {
          ArkCheckbox(selected: state.stageCheckbox, name: "ark-check", group: "stage", enabled: enabled) { val in
            state.stageCheckbox = val
            state.stageLastEvent = val ? "Checkbox Selected" : "Checkbox Cleared"
          }
          ArkText("ArkCheckbox (Named Group)", fontSize: 14, fontWeight: .medium, fontColor: palette.fontPrimary)
            .weight(1)
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "radio-slider":
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 14, alignItems: .center) {
          ArkUIGroup(
            [(0, "Standard"), (1, "Turbo"), (2, "Eco")].map { pair in
              ArkRow(space: 6, alignItems: .center) {
                ArkRadio(
                  checked: state.stageRadioIndex == pair.0,
                  value: pair.1,
                  group: "stage-radio-group",
                  enabled: enabled
                ) { checked in
                  if checked {
                    state.stageRadioIndex = pair.0
                    state.stageLastEvent = "Mode: \(pair.1)"
                  }
                }
                ArkText(pair.1, fontSize: 13, fontColor: palette.fontPrimary)
              }
              .key("stage-radio-\(pair.0)")
            }
          )
        }
        .widthPercent(100)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        ArkRow(space: 8, alignItems: .center) {
          ArkText("Intensity", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkText("\(Int(state.stageSliderValue))%", fontSize: 13, fontWeight: .bold, fontColor: accent)
        }
        .widthPercent(100)

        ArkSlider(value: state.stageSliderValue, min: 0, max: 100, step: 5, enabled: enabled) { val in
          state.stageSliderValue = val
          state.stageLastEvent = "Slider \(Int(val))%"
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "select-datepicker":
      let sdkOptions = ["HarmonyOS 5.1", "HarmonyOS 6.0", "API 26 Preview"]
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 10, alignItems: .center) {
          ArkText("Target SDK", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkSelect(
            options: sdkOptions,
            selectedIndex: state.stageSelectIndex,
            placeholder: "Choose SDK",
            enabled: enabled
          ) { idx in
            state.stageSelectIndex = idx
            state.stageLastEvent = "SDK: \(sdkOptions[idx])"
          }
        }
        .widthPercent(100)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        ArkRow(space: 8, alignItems: .center) {
          ArkText("Ship Date", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkText(
            SwiftArkUIGalleryState.formatISODate(epochSeconds: state.stageDateEpoch),
            fontSize: 13,
            fontWeight: .bold,
            fontColor: accent
          )
        }
        .widthPercent(100)

        ArkDatePicker(epochSeconds: state.stageDateEpoch) { epoch in
          state.stageDateEpoch = epoch
          state.stageLastEvent = "Date: \(SwiftArkUIGalleryState.formatISODate(epochSeconds: epoch))"
        }
        .widthPercent(100)
        .height(150)
      }
      .widthPercent(100)

    case "text-input":
      let tooShort = SwiftArkUIGalleryState.trimSpaces(state.stageTextInput).count < 4
      ArkColumn(space: 10, alignItems: .start) {
        ArkTextInput(
          text: state.stageTextInput,
          placeholder: "Enter release label...",
          errorText: (tooShort || state.inspectorTone == .alert) ? "Requires at least 4 characters (or alert tone preview)" : nil,
          supportingText: "Supports enterKeyType, errorText & supportingText",
          isSecure: false,
          enabled: enabled,
          enterKeyType: .next,
          onChange: { val in
            state.stageTextInput = val
          },
          onSubmit: { submitted in
            state.stageLastEvent = "Submitted: \(submitted)"
            state.showToast("Submitted: \(submitted)")
          }
        )
        .widthPercent(100)

        ArkTextInput(
          text: state.stageSecureInput,
          placeholder: "Signing secret...",
          supportingText: "Secure password input mode",
          isSecure: true,
          enabled: enabled,
          enterKeyType: .done,
          onChange: { val in
            state.stageSecureInput = val
          },
          onSubmit: { _ in
            state.stageLastEvent = "Secret verified"
          }
        )
        .widthPercent(100)
      }
      .widthPercent(100)

    case "search-typography":
      ArkColumn(space: 10, alignItems: .start) {
        ArkSearch(
          value: state.stageSearchText,
          placeholder: "Search HarmonyOS symbols...",
          enabled: enabled,
          onChange: { query in
            state.stageSearchText = query
            state.stageLastEvent = query.isEmpty ? "Search cleared" : "Query: \(query)"
          },
          onSubmit: { submitted in
            state.showToast("Searched: \(submitted)")
          }
        )
        .widthPercent(100)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        ArkText("Display Title • 20fp Bold", fontSize: 20, fontWeight: .bold, fontColor: palette.fontPrimary)
        ArkText("Body Medium • 15fp Primary", fontSize: 15, fontWeight: .medium, fontColor: palette.fontPrimary)
        ArkText("Supporting Caption • 12fp Secondary", fontSize: 12, fontWeight: .normal, fontColor: palette.fontSecondary)
        ArkText("Accent Callout • Tone Color", fontSize: 13, fontWeight: .bold, fontColor: accent)
      }
      .widthPercent(100)

    case "progress-loading":
      ArkColumn(space: 12, alignItems: .start) {
        ArkRow(space: 8, alignItems: .center) {
          ArkText("Linear & Capsule", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkText("\(Int(state.stageProgressValue))%", fontSize: 13, fontWeight: .bold, fontColor: accent)
        }
        .widthPercent(100)

        ArkProgress(value: state.stageProgressValue, total: 100, type: .linear, color: accent)
          .widthPercent(100)

        ArkProgress(value: state.stageProgressValue, total: 100, type: .capsule, color: accent)
          .widthPercent(100)
          .height(14)

        ArkRow(space: 16, alignItems: .center) {
          ArkProgress(value: state.stageProgressValue, total: 100, type: .ring, color: accent)
            .height(44)
          ArkProgress(value: state.stageProgressValue, total: 100, type: .scaleRing, color: palette.confirm)
            .height(44)
          ArkProgress(value: state.stageProgressValue, total: 100, type: .eclipse, color: palette.warning)
            .height(44)
          ArkLoadingProgress(color: accent, enableLoading: enabled)
            .height(38)
        }
        .widthPercent(100)

        ArkSlider(value: state.stageProgressValue, min: 0, max: 100, step: 4, enabled: enabled) { val in
          state.stageProgressValue = val
          state.stageLastEvent = "Progress \(Int(val))%"
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "badges":
      ArkColumn(space: 12, alignItems: .start) {
        ArkRow(space: 20, alignItems: .center) {
          ArkBadge(
            count: state.stageBadgeCount,
            maxCount: 99,
            badgeColor: accent,
            textColor: palette.fontOnPrimary,
            position: .rightTop
          ) {
            ArkStack(alignContent: .center) {
              PhosphorIcons.icon(PhosphorIcons.bell, size: 24, color: palette.fontPrimary, description: "Alerts")
            }
            .padding(10)
            .backgroundColor(palette.compBackgroundSecondary)
            .borderRadius(12)
          }

          ArkBadge(
            value: "NEW",
            badgeColor: palette.confirm,
            textColor: palette.onConfirm,
            position: .rightTop
          ) {
            ArkText("Releases", fontSize: 14, fontWeight: .bold, fontColor: palette.fontPrimary)
              .padding(horizontal: 14, vertical: 8)
              .backgroundColor(palette.compBackgroundSecondary)
              .borderRadius(10)
          }
        }
        .widthPercent(100)

        ArkRow(space: 8, alignItems: .center) {
          ArkButton("+1 Badge", type: .capsule, buttonStyle: primaryStyle, enabled: enabled) {
            state.stageBadgeCount += 1
            state.stageLastEvent = "Badge count: \(state.stageBadgeCount)"
          }
          .weight(1)
          .height(36)

          ArkButton("Reset", type: .capsule, buttonStyle: .normal, enabled: enabled) {
            state.stageBadgeCount = 1
            state.stageLastEvent = "Badge reset"
          }
          .weight(1)
          .height(36)
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "navigation-tabs":
      ArkColumn(space: 10, alignItems: .start) {
        ArkText(
          "This page is hosted inside ArkNavigation(showBack: true) with native back button, header menus, and promptAction toast support.",
          fontSize: 12,
          fontColor: palette.fontSecondary
        )
        ArkButton("Trigger Native Toast", type: .capsule, buttonStyle: primaryStyle, enabled: enabled) {
          state.showToast("Native HarmonyOS Toast via ArkNavigation!")
          state.stageLastEvent = "Toast triggered (#\(state.toastRevision))"
        }
        .widthPercent(100)
        .height(38)

        ArkTabs(
          index: state.stageMiniTabIndex,
          barPosition: .start,
          onChange: { idx in
            state.stageMiniTabIndex = idx
            state.stageLastEvent = "Inline tab #\(idx + 1)"
          }
        ) {
          ArkTabContent(tabLabel: "Overview") {
            ArkText("Overview tab content inside ArkTabs", fontSize: 13, fontColor: palette.fontPrimary)
              .padding(10)
          }
          ArkTabContent(tabLabel: "Specs") {
            ArkText("Specs tab content inside ArkTabs", fontSize: 13, fontColor: palette.fontPrimary)
              .padding(10)
          }
        }
        .widthPercent(100)
        .height(92)
        .backgroundColor(palette.compBackgroundSecondary)
        .borderRadius(12)
      }
      .widthPercent(100)

    case "lists-refresh-swipe":
      ArkColumn(space: 10, alignItems: .start) {
        ArkText(
          "Swipe the row below left or right for native ListItem.swipeAction, or pull down in Flows -> Interactive Queue for full ArkRefresh.",
          fontSize: 12,
          fontColor: palette.fontSecondary
        )
        ArkSwipeRow(
          startLabel: "Pin",
          endLabel: "Delete",
          startColor: palette.brand,
          endColor: palette.alert,
          onStartAction: {
            state.stageSwipeNote = "Pinned via startAction"
            state.showToast("Pinned via ArkSwipeRow")
          },
          onEndAction: {
            state.stageSwipeNote = "Archived via endAction"
            state.showToast("Archived via ArkSwipeRow")
          }
        ) {
          ArkListItem(
            title: "Swipeable HarmonyOS Row",
            subtitle: state.stageSwipeNote,
            modifier: .empty
              .backgroundColor(palette.compBackgroundSecondary)
              .borderRadius(12)
          )
        }
        .height(64)

        ArkButton("Open Full Queue Flow", type: .capsule, buttonStyle: .normal, enabled: enabled) {
          state.flowsRoute = .queue
          state.selectedTab = 1
        }
        .widthPercent(100)
        .height(36)
      }
      .widthPercent(100)

    case "grids-cards":
      ArkColumn(space: 10, alignItems: .start) {
        ArkGrid(columns: 2, columnsGap: 8, rowsGap: 8, minColumnWidth: 140) {
          ArkGridItem(columnStart: 0, columnEnd: 0, rowStart: 0, rowEnd: 0) {
            ArkCard(variant: .elevated, cornerRadius: 12) {
              ArkColumn(space: 2, alignItems: .start) {
                ArkText("Elevated", fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary)
                ArkText("Shadow + Surface", fontSize: 11, fontColor: palette.fontSecondary)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(10)
          }
          ArkGridItem(columnStart: 1, columnEnd: 1, rowStart: 0, rowEnd: 0) {
            ArkCard(variant: .outlined, cornerRadius: 12) {
              ArkColumn(space: 2, alignItems: .start) {
                ArkText("Outlined", fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary)
                ArkText("1vp Divider Border", fontSize: 11, fontColor: palette.fontSecondary)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(10)
          }
          ArkGridItem(columnStart: 0, columnEnd: 0, rowStart: 1, rowEnd: 1) {
            ArkCard(variant: .filled, cornerRadius: 12) {
              ArkColumn(space: 2, alignItems: .start) {
                ArkText("Filled", fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary)
                ArkText("Flat Surface", fontSize: 11, fontColor: palette.fontSecondary)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(10)
          }
          ArkGridItem(columnStart: 1, columnEnd: 1, rowStart: 1, rowEnd: 1) {
            ArkCard(variant: .elevated, cornerRadius: 12) {
              ArkColumn(space: 2, alignItems: .start) {
                ArkText("Adaptive", fontSize: 13, fontWeight: .bold, fontColor: accent)
                ArkText("minColumnWidth", fontSize: 11, fontColor: palette.fontSecondary)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(10)
          }
        }
        .widthPercent(100)
        .height(148)
      }
      .widthPercent(100)

    case "stacks-spacers":
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 8, alignItems: .center) {
          ArkStack(alignContent: .center) {
            ArkText("Z", fontSize: 14, fontWeight: .bold, fontColor: palette.fontOnPrimary)
          }
          .padding(horizontal: 14, vertical: 8)
          .backgroundColor(accent)
          .borderRadius(10)

          ArkText("Leading", fontSize: 13, fontWeight: .medium, fontColor: palette.fontPrimary)
          ArkBlank(min: 12)
          ArkText("Trailing (ArkBlank)", fontSize: 12, fontColor: palette.fontSecondary)
        }
        .widthPercent(100)
        .padding(10)
        .backgroundColor(palette.compBackgroundSecondary)
        .borderRadius(12)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        ArkRow(space: 10, alignItems: .center) {
          ArkText("Left Column", fontSize: 12, fontColor: palette.fontSecondary)
          ArkDivider(vertical: true, strokeWidth: 1, color: palette.compDivider)
            .height(18)
          ArkText("Right Column", fontSize: 12, fontColor: palette.fontSecondary)
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "native-sheet":
      ArkColumn(space: 10, alignItems: .start) {
        ArkText(
          "Native HarmonyOS .bindSheet with live WithTheme colorMode propagation.",
          fontSize: 12,
          fontColor: palette.fontSecondary
        )
        ArkRow(space: 8, alignItems: .center) {
          ArkButton("Medium Sheet", type: .capsule, buttonStyle: primaryStyle, enabled: enabled) {
            state.presentSheet(
              title: "HarmonyOS Sheet (.medium)",
              subtitle: "Live WithTheme • \(state.selectedPreset.displayName)",
              detent: .medium
            )
          }
          .weight(1)
          .height(38)

          ArkButton("Large Sheet", type: .capsule, buttonStyle: .normal, enabled: enabled) {
            state.presentSheet(
              title: "HarmonyOS Sheet (.large)",
              subtitle: "Full detent inspector",
              detent: .large
            )
          }
          .weight(1)
          .height(38)
        }
        .widthPercent(100)
      }
      .widthPercent(100)

    case "dialogs-actionsheet":
      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 8, alignItems: .center) {
          ArkButton("AlertDialog", type: .capsule, buttonStyle: primaryStyle, enabled: enabled) {
            state.presentAlert(
              title: state.inspectorTone == .alert ? "Delete Build Artifact?" : "Confirm Deployment",
              message: "Presented via native HarmonyOS showAlertDialog with live theme contrast.",
              confirmLabel: state.inspectorTone == .alert ? "Delete" : "Confirm",
              destructive: state.inspectorTone == .alert
            )
          }
          .weight(1)
          .height(38)

          ArkButton("ActionSheet", type: .capsule, buttonStyle: .normal, enabled: enabled) {
            state.presentActionSheet()
          }
          .weight(1)
          .height(38)
        }
        .widthPercent(100)

        ArkText(
          "Status: \(state.overlayStatus)",
          fontSize: 12,
          fontColor: palette.fontSecondary
        )
      }
      .widthPercent(100)

    default:
      // "with-theme"
      let previewPalette = ArkUIThemePreset.jadeTeal.palette(darkMode: !state.isDarkMode)
      ArkColumn(space: 10, alignItems: .start) {
        ArkText(
          "Nested ArkTheme scope below renders an inverted preview independently of the root theme:",
          fontSize: 12,
          fontColor: palette.fontSecondary
        )
        previewPalette.makeTheme {
          ArkRow(space: 10, alignItems: .center) {
            ArkText(
              "Scoped \(previewPalette.darkMode ? "Dark" : "Light") Jade Teal",
              fontSize: 13,
              fontWeight: .bold,
              fontColor: previewPalette.fontPrimary
            )
            .weight(1)
            ArkButton("Apply", type: .capsule, buttonStyle: .emphasized, enabled: enabled) {
              state.selectedPreset = .jadeTeal
              state.isDarkMode = previewPalette.darkMode
              state.showToast("Applied \(previewPalette.darkMode ? "Dark" : "Light") Jade Teal")
            }
            .height(34)
          }
          .widthPercent(100)
          .padding(12)
        }
        .widthPercent(100)
        .height(62)
        .borderRadius(12)
      }
      .widthPercent(100)
    }
  }

  @ArkUIBuilder
  private static func iconPreviewTile(
    _ svgPath: String,
    label: String,
    color: UInt32,
    palette: ArkUIPalette,
    mirror: Bool = false
  ) -> any ArkUIElement {
    ArkColumn(space: 4, alignItems: .center) {
      ArkStack(alignContent: .center) {
        PhosphorIcons.icon(svgPath, size: 22, color: color, autoMirrorInRTL: mirror, description: label)
      }
      .padding(10)
      .backgroundColor(palette.compBackgroundSecondary)
      .borderRadius(12)
      ArkText(label, fontSize: 11, fontColor: palette.fontSecondary)
    }
    .weight(1)
  }
}
