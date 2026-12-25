import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 1: Catalog Home (37-Component Directory)

  @ComposeBuilder
  func catalogHomePage(palette: MaterialColorPalette) -> any ComposeElement {
    let entries = state.filteredCatalogEntries
    M3LazyColumn(
      verticalSpacing: 10,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 4)
    ) {
      // Sleek Compact Hero Status Summary
      M3Card(variant: .elevated, modifier: .empty.fillMaxWidth()) {
        M3Row(
          horizontalSpacing: 12,
          verticalAlignment: .centerVertically,
          modifier: .empty
            .fillMaxWidth()
            .background(palette.primaryContainer)
            .padding(horizontal: 14, vertical: 12)
        ) {
          M3Badge(
            text: "\(state.totalCatalogComponents)",
            containerColor: palette.primary,
            contentColor: palette.onPrimary
          ) {
            M3Box(
              contentAlignment: .center,
              modifier: .empty
                .clipRounded(12)
                .background(palette.surfaceContainerLowest)
                .padding(8)
            ) {
              M3VectorIcon(
                svgPath: PhosphorIcons.sparkle,
                size: 20,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Material 3"
              )
            }
          }
          M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            M3Text(
              "37 Material 3 Components",
              fontSize: 16,
              fontWeight: .semiBold,
              color: palette.onPrimaryContainer
            )
            M3Text(
              "\(state.preset.title) · \(state.isDark ? "Dark" : "Light") · 6 categories · Live Inspector",
              fontSize: 12,
              color: palette.onPrimaryContainer
            )
          }
        }
      }
      .key("catalog-hero")

      // Titled SearchBar section (overlays top inset cleanly so zero wasted gap)
      M3Box(
        contentAlignment: .topStart,
        modifier: .empty.fillMaxWidth()
      ) {
        M3SearchBar(
          query: state.searchQuery,
          placeholder: "Search 37 M3 components...",
          onQueryChange: { state.searchQuery = $0 },
          modifier: .empty.fillMaxWidth(),
          onSearch: { submitted in
            state.showSnackbar("Filtered catalog for \"\(submitted)\"")
          }
        )
        M3Row(
          horizontalSpacing: 8,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth().padding(horizontal: 4, vertical: 10)
        ) {
          M3Text("Quick Search", fontSize: 13, fontWeight: .semiBold, color: palette.primary)
          M3Spacer(modifier: .empty.weight(1.0))
          M3Text("Filter by M3 API name", fontSize: 12, color: palette.onSurfaceVariant)
        }
      }
      .key("catalog-searchbar")

      // Quick-Jump Category Filter Chips (2 balanced rows, zero horizontal clipping)
      M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3FilterChip(
            selected: state.selectedCategoryFilter == nil,
            label: "All",
            onClick: { state.selectedCategoryFilter = nil },
            leadingIcon: {
              if state.selectedCategoryFilter == nil {
                M3VectorIcon(
                  svgPath: PhosphorIcons.check,
                  size: 15,
                  fillCurrentContent: true,
                  contentDescription: "All"
                )
              }
            }
          )
          categoryChip(.actions)
          categoryChip(.selection)
          categoryChip(.inputs)
        }
        M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          categoryChip(.progress)
          categoryChip(.layout)
          categoryChip(.overlays)
        }
      }
      .key("catalog-quick-chips")

      // Categorized Component Directory
      if entries.isEmpty {
        M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          M3Column(
            verticalSpacing: 10,
            horizontalAlignment: .centerHorizontally,
            modifier: .empty.fillMaxWidth().padding(24)
          ) {
            M3VectorIcon(
              svgPath: PhosphorIcons.search,
              size: 28,
              fillColor: palette.onSurfaceVariant,
              fillCurrentContent: false,
              contentDescription: "Empty"
            )
            M3Text("No matching components", fontSize: 16, fontWeight: .semiBold)
            M3Text(
              "Clear your search or select All to browse all 37 components.",
              fontSize: 13,
              color: palette.onSurfaceVariant
            )
            M3Button("Show All 37 Components", variant: .tonal) {
              state.searchQuery = ""
              state.selectedCategoryFilter = nil
            }
          }
        }
        .key("catalog-empty")
      } else {
        for category in CatalogCategory.allCases {
          let groupEntries = entries.filter { $0.category == category }
          if !groupEntries.isEmpty {
            M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              M3Row(
                horizontalSpacing: 8,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                sectionHeader(category.title, palette: palette)
                M3Spacer(modifier: .empty.weight(1.0))
                statusPill(
                  "\(category.componentCount) APIs",
                  bg: palette.surfaceContainerHigh,
                  fg: palette.onSurfaceVariant
                )
              }

              for entry in groupEntries {
                M3Card(
                  variant: .outlined,
                  onClick: {
                    state.activeDetailEntryID = entry.id
                  },
                  modifier: .empty.fillMaxWidth()
                ) {
                  M3ListItem(
                    headlineContent: {
                      M3Text(entry.title, fontSize: 15, fontWeight: .semiBold)
                    },
                    supportingContent: {
                      M3Text(entry.subtitle, fontSize: 12, color: palette.onSurfaceVariant, maxLines: 2)
                    },
                    leadingContent: {
                      tonalIconBadge(
                        svgPath: entry.iconPath,
                        bg: palette.secondaryContainer,
                        fg: palette.onSecondaryContainer,
                        size: 20
                      )
                    },
                    trailingContent: {
                      M3Row(horizontalSpacing: 6, verticalAlignment: .centerVertically) {
                        M3Badge(
                          text: entry.badge,
                          containerColor: palette.primaryContainer,
                          contentColor: palette.onPrimaryContainer
                        )
                        M3VectorIcon(
                          svgPath: PhosphorIcons.chevronRight,
                          size: 16,
                          fillColor: palette.onSurfaceVariant,
                          fillCurrentContent: false,
                          contentDescription: "Inspect"
                        )
                      }
                    }
                  )
                }
              }
            }
            .key("cat-group-\(category.rawValue)")
          }
        }
      }

      M3Spacer(height: 20).key("catalog-bottom-spacer")
    }
  }

  @ComposeBuilder
  private func categoryChip(_ category: CatalogCategory) -> any ComposeElement {
    let selected = state.selectedCategoryFilter == category
    M3FilterChip(
      selected: selected,
      label: category.chipLabel,
      onClick: {
        state.selectedCategoryFilter = selected ? nil : category
      },
      leadingIcon: {
        if selected {
          M3VectorIcon(
            svgPath: PhosphorIcons.check,
            size: 15,
            fillCurrentContent: true,
            contentDescription: category.chipLabel
          )
        }
      }
    )
  }

  // MARK: - Pushed Component Detail Page (Live Stage + Inspector + Live Code)

  @ComposeBuilder
  func catalogDetailPage(entry: CatalogEntry, palette: MaterialColorPalette) -> any ComposeElement {
    M3LazyColumn(
      verticalSpacing: 10,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 6)
    ) {
      // Breadcrumb & Covered Component Pills
      M3Row(
        horizontalSpacing: 8,
        verticalAlignment: .centerVertically,
        modifier: .empty.fillMaxWidth()
      ) {
        statusPill(
          "Catalog › \(entry.category.title)",
          bg: palette.secondaryContainer,
          fg: palette.onSecondaryContainer
        )
        M3Spacer(modifier: .empty.weight(1.0))
        M3Badge(
          text: "\(entry.components.count) APIs",
          containerColor: palette.primaryContainer,
          contentColor: palette.onPrimaryContainer
        )
      }
      .key("detail-breadcrumb")

      // 1. Live Interactive Stage Card
      M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Live Stage", palette: palette)
        M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
          M3Column(
            verticalSpacing: 10,
            modifier: .empty
              .fillMaxWidth()
              .background(palette.surfaceContainerLow)
              .padding(12)
          ) {
            if state.inspectorLoading {
              M3Row(
                horizontalSpacing: 10,
                verticalAlignment: .centerVertically,
                modifier: .empty
                  .fillMaxWidth()
                  .clipRounded(10)
                  .background(palette.primaryContainer)
                  .padding(horizontal: 10, vertical: 6)
              ) {
                M3CircularProgressIndicator(strokeWidth: 2.5)
                M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                  M3Text(
                    "Loading state active",
                    fontSize: 12,
                    fontWeight: .semiBold,
                    color: palette.onPrimaryContainer
                  )
                  M3LinearProgressIndicator(modifier: .empty.fillMaxWidth())
                }
              }
            }

            liveStageBody(for: entry, palette: palette)
          }
        }
      }
      .key("detail-live-stage")

      // 2. Interactive Inspector Card (compact so Stage + Inspector + Code fit cleanly)
      M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Interactive Inspector", palette: palette)
        M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(horizontal: 12, vertical: 10)) {
            M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
              for tone in InspectorTone.allCases {
                M3SegmentedButton(
                  selected: state.inspectorTone == tone,
                  label: tone.label
                ) {
                  state.inspectorTone = tone
                }
              }
            }

            inspectorToggleRow(
              title: "Disabled",
              subtitle: "enabled: false",
              checked: state.inspectorDisabled,
              palette: palette
            ) { state.inspectorDisabled = $0 }

            inspectorToggleRow(
              title: "Loading",
              subtitle: "M3 progress overlay",
              checked: state.inspectorLoading,
              palette: palette
            ) { state.inspectorLoading = $0 }

            inspectorToggleRow(
              title: "Show Icons",
              subtitle: "Phosphor vector glyphs",
              checked: state.inspectorShowIcons,
              palette: palette
            ) { state.inspectorShowIcons = $0 }
          }
        }
      }
      .key("detail-inspector")

      // 3. Collapsible Live SwiftCompose API Usage Card
      M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        sectionHeader("SwiftCompose API Usage", palette: palette)
        M3Card(
          variant: .outlined,
          onClick: { state.inspectorShowCode.toggle() },
          modifier: .empty.fillMaxWidth()
        ) {
          M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(12)) {
            M3Row(
              horizontalSpacing: 8,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              M3VectorIcon(
                svgPath: PhosphorIcons.tag,
                size: 16,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Code"
              )
              M3Text(
                "Live Swift DSL Snippet",
                fontSize: 13,
                fontWeight: .semiBold,
                modifier: .empty.weight(1.0)
              )
              statusPill(
                state.inspectorShowCode ? "Expanded" : "Collapsed",
                bg: palette.primaryContainer,
                fg: palette.onPrimaryContainer
              )
            }

            if state.inspectorShowCode {
              M3Box(
                modifier: .empty
                  .fillMaxWidth()
                  .clipRounded(8)
                  .background(palette.surfaceContainerHighest)
                  .border(width: 1, color: palette.outlineVariant, cornerRadius: 8)
                  .padding(10)
              ) {
                M3Text(
                  liveCodeSnippet(for: entry),
                  fontSize: 12,
                  fontWeight: .medium,
                  color: palette.onSurface
                )
              }
            }
          }
        }
      }
      .key("detail-code-card")

      M3Spacer(height: 16).key("detail-bottom-spacer")
    }
  }

  @ComposeBuilder
  private func inspectorToggleRow(
    title: String,
    subtitle: String,
    checked: Bool,
    palette: MaterialColorPalette,
    onChange: @escaping (Bool) -> Void
  ) -> any ComposeElement {
    M3Row(
      horizontalSpacing: 8,
      verticalAlignment: .centerVertically,
      modifier: .empty.fillMaxWidth()
    ) {
      M3Text(title, fontSize: 13, fontWeight: .semiBold)
      M3Text("· \(subtitle)", fontSize: 12, color: palette.onSurfaceVariant, modifier: .empty.weight(1.0))
      M3Switch(checked: checked, onCheckedChange: onChange)
    }
  }

  // MARK: - Live Stage Per Catalog Entry

  @ComposeBuilder
  private func liveStageBody(
    for entry: CatalogEntry,
    palette: MaterialColorPalette
  ) -> any ComposeElement {
    let enabled = !state.inspectorDisabled
    let showIcons = state.inspectorShowIcons
    let tone = state.inspectorTone

    switch entry.id {
    case "buttons-styles":
      M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        // Primary Button reflecting active Inspector Tone + Disabled + Icons
        M3Button(
          variant: tone.buttonVariant,
          enabled: enabled,
          onClick: {
            state.stageClickCount += 1
            state.showSnackbar("Tapped \(tone.label) Button (#\(state.stageClickCount))")
          },
          modifier: .empty.fillMaxWidth()
        ) {
          M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically) {
            if showIcons {
              M3VectorIcon(
                svgPath: PhosphorIcons.sparkle,
                size: 18,
                fillCurrentContent: true,
                contentDescription: "Action"
              )
            }
            M3Text(
              state.inspectorLoading
                ? "Submitting (\(tone.label))..."
                : "\(tone.label) Action · \(state.stageClickCount)",
              fontWeight: .semiBold
            )
          }
        }

        // Companion Material 3 Button Variants
        M3Row(horizontalSpacing: 6, modifier: .empty.fillMaxWidth()) {
          M3Button("Tonal", variant: .tonal, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.stageClickCount += 1
          }
          M3Button("Outlined", variant: .outlined, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.stageClickCount += 1
          }
          M3Button("Text", variant: .text, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.stageClickCount += 1
          }
        }

        // All 4 M3IconButton Variants
        M3Row(
          horizontalSpacing: 8,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth()
        ) {
          M3Text("Icon Buttons", fontSize: 12, fontWeight: .medium, color: palette.onSurfaceVariant, modifier: .empty.weight(1.0))
          M3IconButton(variant: .standard, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            M3VectorIcon(svgPath: PhosphorIcons.star, size: 19, fillCurrentContent: true, contentDescription: "Standard")
          }
          M3IconButton(variant: .filled, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            M3VectorIcon(svgPath: PhosphorIcons.plus, size: 19, fillCurrentContent: true, contentDescription: "Filled")
          }
          M3IconButton(variant: .tonal, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            M3VectorIcon(svgPath: PhosphorIcons.bell, size: 19, fillCurrentContent: true, contentDescription: "Tonal")
          }
          M3IconButton(variant: .outlined, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            M3VectorIcon(svgPath: PhosphorIcons.sync, size: 19, fillCurrentContent: true, contentDescription: "Outlined")
          }
        }
      }

    case "segmented-chips":
      M3Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
          for (idx, label) in ["Day", "Week", "Month"].enumerated() {
            M3SegmentedButton(
              selected: state.stageSegmentIndex == idx,
              label: label,
              enabled: enabled
            ) {
              state.stageSegmentIndex = idx
            }
          }
        }

        M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3FilterChip(
            selected: state.stageFilterChipSelected,
            label: "Selected Chip",
            enabled: enabled,
            onClick: { state.stageFilterChipSelected.toggle() },
            leadingIcon: {
              if showIcons && state.stageFilterChipSelected {
                M3VectorIcon(svgPath: PhosphorIcons.check, size: 16, fillCurrentContent: true, contentDescription: "Checked")
              }
            }
          )
          M3FilterChip(
            selected: !state.stageFilterChipSelected,
            label: "Alternate",
            enabled: enabled,
            onClick: { state.stageFilterChipSelected.toggle() },
            leadingIcon: {
              if showIcons && !state.stageFilterChipSelected {
                M3VectorIcon(svgPath: PhosphorIcons.star, size: 16, fillCurrentContent: true, contentDescription: "Star")
              }
            }
          )
        }
      }

    case "toggles-radios":
      let pct = Int((state.stageSliderValue * 100.0).rounded())
      M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        M3Row(horizontalSpacing: 12, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          if showIcons {
            M3VectorIcon(svgPath: PhosphorIcons.bell, size: 20, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Switch")
          }
          M3Text("M3Switch (\(state.stageSwitchOn ? "On" : "Off"))", fontSize: 14, fontWeight: .medium, modifier: .empty.weight(1.0))
          M3Switch(checked: state.stageSwitchOn, enabled: enabled) { state.stageSwitchOn = $0 }
        }
        M3HorizontalDivider(color: palette.outlineVariant)
        M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3Checkbox(checked: state.stageCheckboxOn, enabled: enabled) { state.stageCheckboxOn = $0 }
          M3Text("M3Checkbox (\(state.stageCheckboxOn ? "Checked" : "Unchecked"))", fontSize: 14, fontWeight: .medium)
        }
        M3HorizontalDivider(color: palette.outlineVariant)
        M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          for (idx, name) in ["Instant", "Hourly", "Daily"].enumerated() {
            M3RadioButton(selected: state.stageRadioIndex == idx, enabled: enabled) {
              state.stageRadioIndex = idx
            }
            M3Text(name, fontSize: 13)
          }
        }
        M3HorizontalDivider(color: palette.outlineVariant)
        M3Text("M3Slider: \(pct)%", fontSize: 13, fontWeight: .medium, color: palette.onSurfaceVariant)
        M3Slider(value: state.stageSliderValue, min: 0.0, max: 1.0, steps: 9, enabled: enabled, modifier: .empty.fillMaxWidth()) {
          state.stageSliderValue = $0
        }
      }

    case "pickers-menus":
      let menuOptions = ["Low Priority", "Standard", "High Priority", "Critical"]
      M3Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        M3Row(horizontalSpacing: 10, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            M3Text("M3DropdownMenu", fontSize: 14, fontWeight: .semiBold)
            M3Text("Selected: \(menuOptions[state.stageDropdownIndex])", fontSize: 12, color: palette.onSurfaceVariant)
          }
          M3DropdownMenu(
            expanded: state.stageDropdownExpanded,
            items: menuOptions,
            onSelect: { idx in
              state.stageDropdownIndex = idx
              state.stageDropdownExpanded = false
              state.showSnackbar("Selected \(menuOptions[idx])")
            },
            onDismiss: { state.stageDropdownExpanded = false }
          ) {
            M3Button("Choose ▾", variant: tone.buttonVariant, enabled: enabled) {
              state.stageDropdownExpanded = true
            }
          }
        }

        M3HorizontalDivider(color: palette.outlineVariant)

        M3Row(horizontalSpacing: 10, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            M3Text("M3DatePicker", fontSize: 14, fontWeight: .semiBold)
            M3Text(
              "Selected Date: \(SwiftComposeGalleryState.formatEpochDate(state.stageDateEpochSeconds))",
              fontSize: 12,
              color: palette.onSurfaceVariant
            )
          }
          M3Button(
            state.stageDatePickerExpanded ? "Hide Picker" : "Open Picker",
            variant: .tonal,
            enabled: enabled
          ) {
            state.stageDatePickerExpanded.toggle()
          }
        }

        if state.stageDatePickerExpanded {
          M3DatePicker(
            epochSeconds: state.stageDateEpochSeconds,
            modifier: .empty.fillMaxWidth()
          ) { newEpoch in
            state.stageDateEpochSeconds = newEpoch
            state.showSnackbar("Date set to \(SwiftComposeGalleryState.formatEpochDate(newEpoch))")
          }
        }
      }

    case "text-inputs":
      let fieldError: String? = state.stageTextValue.count < 3 ? "Enter at least 3 characters" : nil
      M3Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        M3OutlinedTextField(
          value: state.stageTextValue,
          label: "Display Title",
          placeholder: "Type a title...",
          supportingText: "Press IME Send to dispatch onSubmit",
          errorText: fieldError,
          isError: fieldError != nil,
          enabled: enabled,
          singleLine: true,
          imeAction: .send,
          onSubmit: { submitted in
            state.showSnackbar("Submitted \"\(submitted)\"")
          },
          modifier: .empty.fillMaxWidth()
        ) { state.stageTextValue = $0 }

        M3OutlinedTextField(
          value: state.stagePasswordValue,
          label: "API Secret (isSecure)",
          supportingText: "Masked via PasswordVisualTransformation",
          isSecure: true,
          enabled: enabled,
          singleLine: true,
          imeAction: .done,
          modifier: .empty.fillMaxWidth()
        ) { state.stagePasswordValue = $0 }

        M3SearchBar(
          query: state.stageSearchValue,
          placeholder: "Inline M3SearchBar preview...",
          enabled: enabled,
          onQueryChange: { state.stageSearchValue = $0 },
          modifier: .empty.fillMaxWidth(),
          onSearch: { q in state.showSnackbar("Search: \(q)") }
        )
      }

    case "progress-badges":
      let pct = Int((state.stageSliderValue * 100.0).rounded())
      M3Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        M3Row(horizontalSpacing: 16, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3CircularProgressIndicator(progress: state.stageSliderValue, strokeWidth: 4.0)
          M3CircularProgressIndicator(strokeWidth: 3.0)
          M3Column(verticalSpacing: 4, modifier: .empty.weight(1.0)) {
            M3Text("Determinate (\(pct)%) & Indeterminate", fontSize: 14, fontWeight: .semiBold)
            M3LinearProgressIndicator(progress: state.stageSliderValue, modifier: .empty.fillMaxWidth())
            M3LinearProgressIndicator(modifier: .empty.fillMaxWidth())
          }
        }
        M3Slider(value: state.stageSliderValue, min: 0.0, max: 1.0, enabled: enabled, modifier: .empty.fillMaxWidth()) {
          state.stageSliderValue = $0
        }
        M3Row(horizontalSpacing: 16, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          M3Badge(text: "9+", containerColor: palette.error, contentColor: palette.onError) {
            M3VectorIcon(svgPath: PhosphorIcons.bell, size: 24, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Alerts")
          }
          M3Badge(containerColor: palette.primary) {
            M3VectorIcon(svgPath: PhosphorIcons.folder, size: 24, fillColor: palette.onSurface, fillCurrentContent: false, contentDescription: "Dot")
          }
          M3Badge(text: "M3 1.4.0", containerColor: palette.primaryContainer, contentColor: palette.onPrimaryContainer)
        }
      }

    case "cards-lists-surfaces":
      M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        M3Card(
          variant: tone.cardVariant,
          enabled: enabled,
          onClick: { state.stageLayoutExpanded.toggle() },
          modifier: .empty.fillMaxWidth()
        ) {
          M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(14)) {
            M3Text("Expandable M3Card (\(tone.label))", fontSize: 15, fontWeight: .semiBold)
            M3Text("Tap to animate height via Compose animateContentSize.", fontSize: 12, color: palette.onSurfaceVariant)
            if state.stageLayoutExpanded {
              M3HorizontalDivider(color: palette.outlineVariant)
              M3Text(
                "Expanded detail panel inside M3Card with M3Column, M3Row, M3Box, M3Spacer & M3HorizontalDivider.",
                fontSize: 13
              )
            }
          }
        }

        M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          M3ListItem(
            headlineContent: { M3Text("Material 3 ListItem", fontWeight: .medium) },
            supportingContent: { M3Text("Leading icon, headline, supporting text & trailing badge") },
            leadingContent: {
              if showIcons {
                M3VectorIcon(svgPath: PhosphorIcons.grid, size: 20, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Grid")
              }
            },
            trailingContent: {
              M3Badge(text: "Active", containerColor: palette.secondaryContainer, contentColor: palette.onSecondaryContainer)
            }
          )
        }
      }

    case "scroll-gestures-chrome":
      M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        M3Text(
          "This page runs inside M3Scaffold + M3TopAppBar(showBack: true) + M3NavigationBar + M3LazyColumn.",
          fontSize: 13,
          color: palette.onSurfaceVariant
        )
        M3SwipeToDismissBox(
          enableStart: enabled,
          enableEnd: enabled,
          startLabel: "Complete",
          endLabel: "Archive",
          startColor: palette.primaryContainer,
          endColor: palette.errorContainer,
          onDismissStart: {
            state.stageSwipeStatus = "Swiped Start → Complete"
            state.showSnackbar("SwipeToDismissBox: Complete triggered")
          },
          onDismissEnd: {
            state.stageSwipeStatus = "Swiped End → Archive"
            state.showSnackbar("SwipeToDismissBox: Archive triggered")
          },
          modifier: .empty.fillMaxWidth().clipRounded(12)
        ) {
          M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            M3ListItem(
              headlineContent: { M3Text("Interactive M3SwipeToDismissBox", fontWeight: .semiBold) },
              supportingContent: { M3Text(state.stageSwipeStatus, fontSize: 12, color: palette.onSurfaceVariant) },
              leadingContent: {
                if showIcons {
                  M3VectorIcon(svgPath: PhosphorIcons.arrowUpRight, size: 20, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Swipe")
                }
              }
            )
          }
        }
        M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          M3Button("Open Queue (PullToRefresh)", variant: .tonal, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.selectedTab = .flows
            state.flowsSubpage = .queue
          }
          M3Button("Open Adaptive Grid", variant: .outlined, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.selectedTab = .adaptive
          }
        }
      }

    default: // "sheets-dialogs-theme"
      M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          M3Button("Modal Sheet", variant: .filled, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.openModalSheet(
              title: "Overlays Detail Sheet",
              subtitle: "Presented natively from Catalog Detail stage"
            )
          }
          M3Button("Alert Dialog", variant: .tonal, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.openAlertDialog()
          }
        }
        M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          M3Button("Action Sheet", variant: .outlined, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.openActionSheet()
          }
          M3Button("SnackbarHost", variant: .text, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.showSnackbar("Native M3Scaffold SnackbarHost", actionLabel: "OK")
          }
        }
      }
    }
  }

  // MARK: - Live SwiftCompose API Usage Snippet Generator

  private func liveCodeSnippet(for entry: CatalogEntry) -> String {
    let enabledStr = state.inspectorDisabled ? "false" : "true"
    let toneLiteral = state.inspectorTone.swiftLiteral
    let iconLine = state.inspectorShowIcons
      ? "  M3VectorIcon(svgPath: PhosphorIcons.sparkle, size: 18)\n"
      : ""
    let loadingLine = state.inspectorLoading
      ? "M3CircularProgressIndicator(strokeWidth: 2.5)\n"
      : ""

    switch entry.id {
    case "buttons-styles":
      return """
      \(loadingLine)M3Button(
        variant: \(toneLiteral),
        enabled: \(enabledStr),
        onClick: { count += 1 }
      ) {
      \(iconLine)  M3Text("\(state.inspectorTone.label) Action")
      }
      """
    case "segmented-chips":
      return """
      \(loadingLine)M3SingleChoiceSegmentedButtonRow {
        M3SegmentedButton(
          selected: index == 0,
          label: "Day",
          enabled: \(enabledStr)
        ) { index = 0 }
      }
      M3FilterChip(
        selected: isSelected,
        label: "Selected Chip",
        enabled: \(enabledStr)
      ) { isSelected.toggle() }
      """
    case "toggles-radios":
      return """
      \(loadingLine)M3Switch(checked: isOn, enabled: \(enabledStr)) { isOn = $0 }
      M3Checkbox(checked: checked, enabled: \(enabledStr)) { checked = $0 }
      M3Slider(value: level, steps: 9, enabled: \(enabledStr)) { level = $0 }
      """
    case "pickers-menus":
      return """
      \(loadingLine)M3DropdownMenu(
        expanded: open,
        items: ["Low", "Standard", "High"],
        onSelect: { idx in selected = idx },
        onDismiss: { open = false }
      ) {
        M3Button("Choose", variant: \(toneLiteral), enabled: \(enabledStr)) { open = true }
      }
      M3DatePicker(epochSeconds: targetEpoch) { targetEpoch = $0 }
      """
    case "text-inputs":
      return """
      \(loadingLine)M3OutlinedTextField(
        value: title,
        label: "Display Title",
        supportingText: "Press IME Send",
        errorText: title.count < 3 ? "Too short" : nil,
        enabled: \(enabledStr),
        imeAction: .send,
        onSubmit: { submit($0) }
      ) { title = $0 }
      """
    case "progress-badges":
      return """
      \(loadingLine)M3CircularProgressIndicator(progress: value, strokeWidth: 4)
      M3LinearProgressIndicator(progress: value)
      M3Badge(text: "9+") {
      \(iconLine)  M3Text("Alerts")
      }
      """
    case "cards-lists-surfaces":
      return """
      \(loadingLine)M3Card(variant: \(state.inspectorTone == .outlined ? ".outlined" : state.inspectorTone == .filled ? ".filled" : ".elevated"), enabled: \(enabledStr)) {
        M3ListItem(
          headlineContent: { M3Text("Material 3 ListItem") },
          supportingContent: { M3Text("Animated container") }
        )
      }
      """
    case "scroll-gestures-chrome":
      return """
      \(loadingLine)M3PullToRefreshBox(isRefreshing: refreshing, onRefresh: sync) {
        M3SwipeToDismissBox(
          enableStart: \(enabledStr),
          enableEnd: \(enabledStr),
          startLabel: "Complete",
          endLabel: "Archive",
          onDismissStart: complete,
          onDismissEnd: archive
        ) { rowCard() }
      }
      """
    default:
      return """
      \(loadingLine)M3ModalBottomSheet(
        isPresented: showSheet,
        presentationToken: sheetToken,
        onDismiss: { showSheet = false }
      ) { sheetBody() }
      """
    }
  }
}
