import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 1: Catalog Home (Component Directory)

  @ComposeBuilder
  func catalogHomePage(palette: MaterialColorPalette) -> any ComposeElement {
    let entries = state.filteredCatalogEntries
    LazyColumn(
      verticalSpacing: 10,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 4)
    ) {
      // Sleek Compact Hero Status Summary
      Card(variant: .elevated, modifier: .empty.fillMaxWidth()) {
        Row(
          horizontalSpacing: 12,
          verticalAlignment: .centerVertically,
          modifier: .empty
            .fillMaxWidth()
            .background(palette.primaryContainer)
            .padding(horizontal: 14, vertical: 12)
        ) {
          Badge(
            text: "\(state.totalCatalogComponents)",
            containerColor: palette.primary,
            contentColor: palette.onPrimary
          ) {
            Box(
              contentAlignment: .center,
              modifier: .empty
                .clipRounded(12)
                .background(palette.surfaceContainerLowest)
                .padding(8)
            ) {
              VectorIcon(
                svgPath: PhosphorIcons.sparkle,
                size: 20,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Material 3"
              )
            }
          }
          Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            Text(
              "\(state.totalCatalogComponents) Material 3 Components",
              fontSize: 16,
              fontWeight: .semiBold,
              color: palette.onPrimaryContainer
            )
            Text(
              "\(state.preset.title) · \(state.isDark ? "Dark" : "Light") · 6 categories · Live Inspector",
              fontSize: 12,
              color: palette.onPrimaryContainer
            )
          }
        }
      }
      .key("catalog-hero")

      // Titled SearchBar section (overlays top inset cleanly so zero wasted gap)
      Box(
        contentAlignment: .topStart,
        modifier: .empty.fillMaxWidth()
      ) {
        SearchBar(
          query: state.searchQuery,
          placeholder: "Search \(state.totalCatalogComponents) components…",
          onQueryChange: { state.searchQuery = $0 },
          modifier: .empty.fillMaxWidth(),
          onSearch: { submitted in
            state.showSnackbar("Filtered catalog for \"\(submitted)\"")
          }
        )
        Row(
          horizontalSpacing: 8,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth().padding(horizontal: 4, vertical: 10)
        ) {
          Text("Quick Search", fontSize: 13, fontWeight: .semiBold, color: palette.primary)
          Spacer(modifier: .empty.weight(1.0))
          Text("Filter by API name", fontSize: 12, color: palette.onSurfaceVariant)
        }
      }
      .key("catalog-searchbar")

      // Quick-Jump Category Filter Chips (2 balanced rows, zero horizontal clipping)
      Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        FlowRow(horizontalSpacing: 8, verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          FilterChip(
            selected: state.selectedCategoryFilter == nil,
            label: "All",
            onClick: { state.selectedCategoryFilter = nil },
            leadingIcon: {
              if state.selectedCategoryFilter == nil {
                VectorIcon(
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
        Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          categoryChip(.progress)
          categoryChip(.layout)
          categoryChip(.overlays)
        }
      }
      .key("catalog-quick-chips")

      // Categorized Component Directory
      if entries.isEmpty {
        Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          Column(
            verticalSpacing: 10,
            horizontalAlignment: .centerHorizontally,
            modifier: .empty.fillMaxWidth().padding(24)
          ) {
            VectorIcon(
              svgPath: PhosphorIcons.search,
              size: 28,
              fillColor: palette.onSurfaceVariant,
              fillCurrentContent: false,
              contentDescription: "Empty"
            )
            Text("No matching components", fontSize: 16, fontWeight: .semiBold)
            Text(
              "Clear your search or select All to browse all components.",
              fontSize: 13,
              color: palette.onSurfaceVariant
            )
            Button("Show All Components", variant: .tonal) {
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
            Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              Row(
                horizontalSpacing: 8,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                sectionHeader(category.title, palette: palette)
                Spacer(modifier: .empty.weight(1.0))
                statusPill(
                  "\(category.componentCount) APIs",
                  bg: palette.surfaceContainerHigh,
                  fg: palette.onSurfaceVariant
                )
              }

              for entry in groupEntries {
                Card(
                  variant: .outlined,
                  onClick: {
                    state.activeDetailEntryID = entry.id
                  },
                  modifier: .empty.fillMaxWidth()
                ) {
                  ListItem(
                    headlineContent: {
                      Text(entry.title, fontSize: 15, fontWeight: .semiBold)
                    },
                    supportingContent: {
                      Text(entry.subtitle, fontSize: 12, color: palette.onSurfaceVariant, maxLines: 2)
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
                      Row(horizontalSpacing: 6, verticalAlignment: .centerVertically) {
                        Badge(
                          text: entry.badge,
                          containerColor: palette.primaryContainer,
                          contentColor: palette.onPrimaryContainer
                        )
                        VectorIcon(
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

      Spacer(height: 20).key("catalog-bottom-spacer")
    }
  }

  @ComposeBuilder
  private func categoryChip(_ category: CatalogCategory) -> any ComposeElement {
    let selected = state.selectedCategoryFilter == category
    FilterChip(
      selected: selected,
      label: category.chipLabel,
      onClick: {
        state.selectedCategoryFilter = selected ? nil : category
      },
      leadingIcon: {
        if selected {
          VectorIcon(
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
    LazyColumn(
      verticalSpacing: 10,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 6)
    ) {
      // Breadcrumb & Covered Component Pills
      Row(
        horizontalSpacing: 8,
        verticalAlignment: .centerVertically,
        modifier: .empty.fillMaxWidth()
      ) {
        statusPill(
          "Catalog › \(entry.category.title)",
          bg: palette.secondaryContainer,
          fg: palette.onSecondaryContainer
        )
        Spacer(modifier: .empty.weight(1.0))
        Badge(
          text: "\(entry.components.count) APIs",
          containerColor: palette.primaryContainer,
          contentColor: palette.onPrimaryContainer
        )
      }
      .key("detail-breadcrumb")

      // 1. Live Interactive Stage Card
      Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Live Stage", palette: palette)
        Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
          Column(
            verticalSpacing: 10,
            modifier: .empty
              .fillMaxWidth()
              .background(palette.surfaceContainerLow)
              .padding(12)
          ) {
            if state.inspectorLoading {
              Row(
                horizontalSpacing: 10,
                verticalAlignment: .centerVertically,
                modifier: .empty
                  .fillMaxWidth()
                  .clipRounded(10)
                  .background(palette.primaryContainer)
                  .padding(horizontal: 10, vertical: 6)
              ) {
                CircularProgressIndicator(strokeWidth: 2.5)
                Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                  Text(
                    "Loading state active",
                    fontSize: 12,
                    fontWeight: .semiBold,
                    color: palette.onPrimaryContainer
                  )
                  LinearProgressIndicator(modifier: .empty.fillMaxWidth())
                }
              }
            }

            liveStageBody(for: entry, palette: palette)
          }
        }
      }
      .key("detail-live-stage")

      // 2. Interactive Inspector Card (compact so Stage + Inspector + Code fit cleanly)
      Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Interactive Inspector", palette: palette)
        Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(horizontal: 12, vertical: 10)) {
            SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
              for tone in InspectorTone.allCases {
                SegmentedButton(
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
              subtitle: "Progress overlay",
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
      Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        sectionHeader("SwiftCompose API Usage", palette: palette)
        Card(
          variant: .outlined,
          onClick: { state.inspectorShowCode.toggle() },
          modifier: .empty.fillMaxWidth()
        ) {
          Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(12)) {
            Row(
              horizontalSpacing: 8,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              VectorIcon(
                svgPath: PhosphorIcons.tag,
                size: 16,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Code"
              )
              Text(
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
              Box(
                modifier: .empty
                  .fillMaxWidth()
                  .clipRounded(8)
                  .background(palette.surfaceContainerHighest)
                  .border(width: 1, color: palette.outlineVariant, cornerRadius: 8)
                  .padding(10)
              ) {
                Text(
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

      Spacer(height: 16).key("detail-bottom-spacer")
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
    Row(
      horizontalSpacing: 8,
      verticalAlignment: .centerVertically,
      modifier: .empty.fillMaxWidth()
    ) {
      Text(title, fontSize: 13, fontWeight: .semiBold)
      Text("· \(subtitle)", fontSize: 12, color: palette.onSurfaceVariant, modifier: .empty.weight(1.0))
      Switch(checked: checked, onCheckedChange: onChange)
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
      Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        // Primary Button reflecting active Inspector Tone + Disabled + Icons
        Button(
          variant: tone.buttonVariant,
          enabled: enabled,
          onClick: {
            state.stageClickCount += 1
            state.showSnackbar("Tapped \(tone.label) Button (#\(state.stageClickCount))")
          },
          modifier: .empty.fillMaxWidth()
        ) {
          Row(horizontalSpacing: 8, verticalAlignment: .centerVertically) {
            if showIcons {
              VectorIcon(
                svgPath: PhosphorIcons.sparkle,
                size: 18,
                fillCurrentContent: true,
                contentDescription: "Action"
              )
            }
            Text(
              state.inspectorLoading
                ? "Submitting (\(tone.label))..."
                : "\(tone.label) Action · \(state.stageClickCount)",
              fontWeight: .semiBold
            )
          }
        }

        // Companion Material 3 Button Variants
        Row(horizontalSpacing: 6, modifier: .empty.fillMaxWidth()) {
          Button("Tonal", variant: .tonal, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.stageClickCount += 1
          }
          Button("Outlined", variant: .outlined, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.stageClickCount += 1
          }
          Button("Text", variant: .text, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.stageClickCount += 1
          }
        }

        // All 4 IconButton Variants
        Row(
          horizontalSpacing: 8,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth()
        ) {
          Text("Icon Buttons", fontSize: 12, fontWeight: .medium, color: palette.onSurfaceVariant, modifier: .empty.weight(1.0))
          IconButton(variant: .standard, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            VectorIcon(svgPath: PhosphorIcons.star, size: 19, fillCurrentContent: true, contentDescription: "Standard")
          }
          IconButton(variant: .filled, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            VectorIcon(svgPath: PhosphorIcons.plus, size: 19, fillCurrentContent: true, contentDescription: "Filled")
          }
          IconButton(variant: .tonal, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            VectorIcon(svgPath: PhosphorIcons.bell, size: 19, fillCurrentContent: true, contentDescription: "Tonal")
          }
          IconButton(variant: .outlined, enabled: enabled, onClick: { state.stageClickCount += 1 }) {
            VectorIcon(svgPath: PhosphorIcons.sync, size: 19, fillCurrentContent: true, contentDescription: "Outlined")
          }
        }
      }

    case "segmented-chips":
      Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
          for (idx, label) in ["Day", "Week", "Month"].enumerated() {
            SegmentedButton(
              selected: state.stageSegmentIndex == idx,
              label: label,
              enabled: enabled
            ) {
              state.stageSegmentIndex = idx
            }
          }
        }

        FlowRow(horizontalSpacing: 8, verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          FilterChip(
            selected: state.stageFilterChipSelected,
            label: "Selected Chip",
            enabled: enabled,
            onClick: { state.stageFilterChipSelected.toggle() },
            leadingIcon: {
              if showIcons && state.stageFilterChipSelected {
                VectorIcon(svgPath: PhosphorIcons.check, size: 16, fillCurrentContent: true, contentDescription: "Checked")
              }
            }
          )
          FilterChip(
            selected: !state.stageFilterChipSelected,
            label: "Alternate",
            enabled: enabled,
            onClick: { state.stageFilterChipSelected.toggle() },
            leadingIcon: {
              if showIcons && !state.stageFilterChipSelected {
                VectorIcon(svgPath: PhosphorIcons.star, size: 16, fillCurrentContent: true, contentDescription: "Star")
              }
            }
          )
        }
      }

    case "toggles-radios":
      let pct = Int((state.stageSliderValue * 100.0).rounded())
      Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        Row(horizontalSpacing: 12, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          if showIcons {
            VectorIcon(svgPath: PhosphorIcons.bell, size: 20, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Switch")
          }
          Text("Switch (\(state.stageSwitchOn ? "On" : "Off"))", fontSize: 14, fontWeight: .medium, modifier: .empty.weight(1.0))
          Switch(checked: state.stageSwitchOn, enabled: enabled) { state.stageSwitchOn = $0 }
        }
        HorizontalDivider(color: palette.outlineVariant)
        Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          Checkbox(checked: state.stageCheckboxOn, enabled: enabled) { state.stageCheckboxOn = $0 }
          Text("Checkbox (\(state.stageCheckboxOn ? "Checked" : "Unchecked"))", fontSize: 14, fontWeight: .medium)
        }
        HorizontalDivider(color: palette.outlineVariant)
        Row(horizontalSpacing: 8, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          for (idx, name) in ["Instant", "Hourly", "Daily"].enumerated() {
            RadioButton(selected: state.stageRadioIndex == idx, enabled: enabled) {
              state.stageRadioIndex = idx
            }
            Text(name, fontSize: 13)
          }
        }
        HorizontalDivider(color: palette.outlineVariant)
        Text("Slider: \(pct)%", fontSize: 13, fontWeight: .medium, color: palette.onSurfaceVariant)
        Slider(value: state.stageSliderValue, min: 0.0, max: 1.0, steps: 9, enabled: enabled, modifier: .empty.fillMaxWidth()) {
          state.stageSliderValue = $0
        }
      }

    case "pickers-menus":
      let menuOptions = ["Low Priority", "Standard", "High Priority", "Critical"]
      Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        Row(horizontalSpacing: 10, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            Text("DropdownMenu", fontSize: 14, fontWeight: .semiBold)
            Text("Selected: \(menuOptions[state.stageDropdownIndex])", fontSize: 12, color: palette.onSurfaceVariant)
          }
          DropdownMenu(
            expanded: state.stageDropdownExpanded,
            items: menuOptions,
            onSelect: { idx in
              state.stageDropdownIndex = idx
              state.stageDropdownExpanded = false
              state.showSnackbar("Selected \(menuOptions[idx])")
            },
            onDismiss: { state.stageDropdownExpanded = false }
          ) {
            Button("Choose ▾", variant: tone.buttonVariant, enabled: enabled) {
              state.stageDropdownExpanded = true
            }
          }
        }

        HorizontalDivider(color: palette.outlineVariant)

        Row(horizontalSpacing: 10, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            Text("DatePicker", fontSize: 14, fontWeight: .semiBold)
            Text(
              "Selected Date: \(SwiftComposeGalleryState.formatEpochDate(state.stageDateEpochSeconds))",
              fontSize: 12,
              color: palette.onSurfaceVariant
            )
          }
          Button(
            state.stageDatePickerExpanded ? "Hide Picker" : "Open Picker",
            variant: .tonal,
            enabled: enabled
          ) {
            state.stageDatePickerExpanded.toggle()
          }
        }

        if state.stageDatePickerExpanded {
          DatePicker(
            epochSeconds: state.stageDateEpochSeconds,
            enabled: enabled,
            modifier: .empty.fillMaxWidth()
          ) { newEpoch in
            state.stageDateEpochSeconds = newEpoch
            state.showSnackbar("Date set to \(SwiftComposeGalleryState.formatEpochDate(newEpoch))")
          }
        }
      }

    case "text-inputs":
      let fieldError: String? = state.stageTextValue.count < 3 ? "Enter at least 3 characters" : nil
      Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        TextField(
          value: state.stageNotes,
          label: "Release notes",
          placeholder: "Add details on multiple lines",
          supportingText: "\(state.stageNotesFocused ? "Editing" : "Notes") · \(state.stageNotes.count) characters",
          enabled: enabled,
          minLines: 3, maxLines: 5,
          onFocusChange: { state.stageNotesFocused = $0 },
          modifier: .empty.fillMaxWidth()
        ) { state.stageNotes = $0 }

        OutlinedTextField(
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

        OutlinedTextField(
          value: state.stagePasswordValue,
          label: "API Secret (isSecure)",
          supportingText: "Masked via PasswordVisualTransformation",
          isSecure: true,
          enabled: enabled,
          singleLine: true,
          imeAction: .done,
          modifier: .empty.fillMaxWidth()
        ) { state.stagePasswordValue = $0 }

        SearchBar(
          query: state.stageSearchValue,
          placeholder: "Inline SearchBar preview...",
          enabled: enabled,
          onQueryChange: { state.stageSearchValue = $0 },
          modifier: .empty.fillMaxWidth(),
          onSearch: { q in state.showSnackbar("Search: \(q)") }
        )
      }

    case "progress-badges":
      let pct = Int((state.stageSliderValue * 100.0).rounded())
      Column(verticalSpacing: 12, modifier: .empty.fillMaxWidth()) {
        Row(horizontalSpacing: 16, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          CircularProgressIndicator(progress: state.stageSliderValue, strokeWidth: 4.0)
          CircularProgressIndicator(strokeWidth: 3.0)
          Column(verticalSpacing: 4, modifier: .empty.weight(1.0)) {
            Text("Determinate (\(pct)%) & Indeterminate", fontSize: 14, fontWeight: .semiBold)
            LinearProgressIndicator(progress: state.stageSliderValue, modifier: .empty.fillMaxWidth())
            LinearProgressIndicator(modifier: .empty.fillMaxWidth())
          }
        }
        Slider(value: state.stageSliderValue, min: 0.0, max: 1.0, enabled: enabled, modifier: .empty.fillMaxWidth()) {
          state.stageSliderValue = $0
        }
        Row(horizontalSpacing: 16, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
          Badge(text: "9+", containerColor: palette.error, contentColor: palette.onError) {
            VectorIcon(svgPath: PhosphorIcons.bell, size: 24, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Alerts")
          }
          Badge(containerColor: palette.primary) {
            VectorIcon(svgPath: PhosphorIcons.folder, size: 24, fillColor: palette.onSurface, fillCurrentContent: false, contentDescription: "Dot")
          }
          Badge(text: "Material 3 · 1.4.0", containerColor: palette.primaryContainer, contentColor: palette.onPrimaryContainer)
        }
      }

    case "cards-lists-surfaces":
      Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        Card(
          variant: tone.cardVariant,
          enabled: enabled,
          onClick: { state.stageLayoutExpanded.toggle() },
          modifier: .empty.fillMaxWidth()
        ) {
          Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(14)) {
            Text("Expandable Card (\(tone.label))", fontSize: 15, fontWeight: .semiBold)
            Text("Tap to animate height via Compose animateContentSize.", fontSize: 12, color: palette.onSurfaceVariant)
            if state.stageLayoutExpanded {
              HorizontalDivider(color: palette.outlineVariant)
              Text(
                "Expanded detail panel inside Card with Column, Row, Box, Spacer & HorizontalDivider.",
                fontSize: 13
              )
            }
          }
        }

        Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          ListItem(
            headlineContent: { Text("Material 3 ListItem", fontWeight: .medium) },
            supportingContent: { Text("Leading icon, headline, supporting text & trailing badge") },
            leadingContent: {
              if showIcons {
                VectorIcon(svgPath: PhosphorIcons.grid, size: 20, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Grid")
              }
            },
            trailingContent: {
              Badge(text: "Active", containerColor: palette.secondaryContainer, contentColor: palette.onSecondaryContainer)
            }
          )
        }
      }

    case "scroll-gestures-chrome":
      Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        Text(
          "This page runs inside Scaffold + TopAppBar(showBack: true) + NavigationBar + LazyColumn.",
          fontSize: 13,
          color: palette.onSurfaceVariant
        )
        SwipeToDismissBox(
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
          Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            ListItem(
              headlineContent: { Text("Interactive SwipeToDismissBox", fontWeight: .semiBold) },
              supportingContent: { Text(state.stageSwipeStatus, fontSize: 12, color: palette.onSurfaceVariant) },
              leadingContent: {
                if showIcons {
                  VectorIcon(svgPath: PhosphorIcons.arrowUpRight, size: 20, fillColor: palette.primary, fillCurrentContent: false, contentDescription: "Swipe")
                }
              }
            )
          }
        }
        Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          Button("Open Queue (PullToRefresh)", variant: .tonal, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.selectedTab = .flows
            state.flowsSubpage = .queue
          }
          Button("Open Adaptive Grid", variant: .outlined, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.selectedTab = .adaptive
          }
        }
      }

    default: // "sheets-dialogs-theme"
      Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          Button("Modal Sheet", variant: .filled, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.openModalSheet(
              title: "Overlays Detail Sheet",
              subtitle: "Presented natively from Catalog Detail stage"
            )
          }
          Button("Alert Dialog", variant: .tonal, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.openAlertDialog()
          }
        }
        Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          Button("Action Sheet", variant: .outlined, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.openActionSheet()
          }
          Button("SnackbarHost", variant: .text, enabled: enabled, modifier: .empty.weight(1.0)) {
            state.showSnackbar("Native Scaffold SnackbarHost", actionLabel: "OK")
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
      ? "  VectorIcon(svgPath: PhosphorIcons.sparkle, size: 18)\n"
      : ""
    let loadingLine = state.inspectorLoading
      ? "CircularProgressIndicator(strokeWidth: 2.5)\n"
      : ""

    switch entry.id {
    case "buttons-styles":
      return """
      \(loadingLine)Button(
        variant: \(toneLiteral),
        enabled: \(enabledStr),
        onClick: { count += 1 }
      ) {
      \(iconLine)  Text("\(state.inspectorTone.label) Action")
      }
      """
    case "segmented-chips":
      return """
      \(loadingLine)SingleChoiceSegmentedButtonRow {
        SegmentedButton(
          selected: index == 0,
          label: "Day",
          enabled: \(enabledStr)
        ) { index = 0 }
      }
      FlowRow(horizontalSpacing: 8, verticalSpacing: 8) {
        FilterChip(selected: isSelected, label: "Selected Chip",
          enabled: \(enabledStr)) { isSelected.toggle() }
      }
      """
    case "toggles-radios":
      return """
      \(loadingLine)Switch(checked: isOn, enabled: \(enabledStr)) { isOn = $0 }
      Checkbox(checked: checked, enabled: \(enabledStr)) { checked = $0 }
      Slider(value: level, steps: 9, enabled: \(enabledStr)) { level = $0 }
      """
    case "pickers-menus":
      return """
      \(loadingLine)DropdownMenu(
        expanded: open,
        items: ["Low", "Standard", "High"],
        onSelect: { idx in selected = idx },
        onDismiss: { open = false }
      ) {
        Button("Choose", variant: \(toneLiteral), enabled: \(enabledStr)) { open = true }
      }
      DatePicker(epochSeconds: targetEpoch) { targetEpoch = $0 }
      """
    case "text-inputs":
      return """
      \(loadingLine)OutlinedTextField(
        value: title,
        label: "Display Title",
        supportingText: "Press IME Send",
        errorText: title.count < 3 ? "Too short" : nil,
        enabled: \(enabledStr),
        imeAction: .send,
        onSubmit: { submit($0) }
      ) { title = $0 }
      TextField(value: notes, minLines: 3, maxLines: 5,
        onFocusChange: { editing = $0 }) { notes = $0 }
      """
    case "progress-badges":
      return """
      \(loadingLine)CircularProgressIndicator(progress: value, strokeWidth: 4)
      LinearProgressIndicator(progress: value)
      Badge(text: "9+") {
      \(iconLine)  Text("Alerts")
      }
      """
    case "cards-lists-surfaces":
      return """
      \(loadingLine)Card(variant: \(state.inspectorTone == .outlined ? ".outlined" : state.inspectorTone == .filled ? ".filled" : ".elevated"), enabled: \(enabledStr)) {
        ListItem(
          headlineContent: { Text("Material 3 ListItem") },
          supportingContent: { Text("Animated container") }
        )
      }
      """
    case "scroll-gestures-chrome":
      return """
      \(loadingLine)PullToRefreshBox(isRefreshing: refreshing, onRefresh: sync) {
        SwipeToDismissBox(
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
      \(loadingLine)ModalBottomSheet(
        isPresented: showSheet,
        presentationToken: sheetToken,
        onDismiss: { showSheet = false }
      ) { sheetBody() }
      """
    }
  }
}
