import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 3: Adaptive Layout & Motion (Responsive M3LazyVerticalGrid)

  @ComposeBuilder
  func adaptiveTabPage(palette: MaterialColorPalette) -> any ComposeElement {
    let minWidth = state.adaptiveDensity.minColumnWidth
    M3Column(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 8)
    ) {
      // Adaptive Column Density Controller Card
      M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
          M3Row(
            horizontalSpacing: 10,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
              M3Text("GridCells.Adaptive(\(Int(minWidth))dp)", fontSize: 15, fontWeight: .semiBold)
              M3Text(
                "Reflows 2-col portrait → 3–4 col wide · Tap cards to animate size",
                fontSize: 12,
                color: palette.onSurfaceVariant
              )
            }
            M3Badge(
              text: "\(state.adaptiveCards.count) Tiles",
              containerColor: palette.primaryContainer,
              contentColor: palette.onPrimaryContainer
            )
          }

          M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
            for density in AdaptiveDensity.allCases {
              M3SegmentedButton(
                selected: state.adaptiveDensity == density,
                label: density.label
              ) {
                state.adaptiveDensity = density
              }
            }
          }

          // Quick Native Overlays & Progress Strip
          M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
            M3Button("Sheet", variant: .filled, modifier: .empty.weight(1.0)) {
              state.openModalSheet(
                title: "Adaptive Sheet Inspector",
                subtitle: "Native ModalBottomSheet in \(state.preset.title) \(state.isDark ? "Dark" : "Light")"
              )
            }
            M3Button("Dialog", variant: .tonal, modifier: .empty.weight(1.0)) {
              state.openAlertDialog()
            }
            M3Button("Actions", variant: .outlined, modifier: .empty.weight(1.0)) {
              state.openActionSheet()
            }
          }

          // Live Tonal Roles Strip (Primary / Container / Secondary / Tertiary)
          M3Row(horizontalSpacing: 6, modifier: .empty.fillMaxWidth()) {
            miniRoleChip("Primary", bg: palette.primary, fg: palette.onPrimary)
            miniRoleChip("Container", bg: palette.primaryContainer, fg: palette.onPrimaryContainer)
            miniRoleChip("Secondary", bg: palette.secondaryContainer, fg: palette.onSecondaryContainer)
            miniRoleChip("Tertiary", bg: palette.tertiaryContainer, fg: palette.onTertiaryContainer)
          }
        }
      }

      // Responsive M3LazyVerticalGrid (bounded height via .weight(1.0), never nested inside LazyColumn)
      M3LazyVerticalGrid(
        columns: 2,
        horizontalSpacing: 12,
        verticalSpacing: 12,
        minColumnWidth: minWidth,
        modifier: .empty.fillMaxWidth().weight(1.0)
      ) {
        for card in state.adaptiveCards {
          let isExpanded = state.expandedAdaptiveIDs.contains(card.id)
          M3Card(
            variant: isExpanded ? .elevated : .outlined,
            onClick: { state.toggleAdaptiveCard(card.id) },
            modifier: .empty.fillMaxWidth()
          ) {
            M3Column(
              verticalSpacing: 8,
              modifier: .empty
                .fillMaxWidth()
                .background(isExpanded ? palette.surfaceContainerHigh : palette.surfaceContainerLow)
                .padding(14)
            ) {
              M3Row(
                horizontalSpacing: 8,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                M3Box(
                  contentAlignment: .center,
                  modifier: .empty
                    .clipRounded(10)
                    .background(palette.primaryContainer)
                    .padding(8)
                ) {
                  M3VectorIcon(
                    svgPath: card.iconPath,
                    size: 18,
                    fillColor: palette.onPrimaryContainer,
                    fillCurrentContent: false,
                    contentDescription: card.title
                  )
                }
                M3Spacer(modifier: .empty.weight(1.0))
                M3Badge(
                  text: card.tag,
                  containerColor: palette.secondaryContainer,
                  contentColor: palette.onSecondaryContainer
                )
              }

              M3Text(card.title, fontSize: 15, fontWeight: .semiBold, maxLines: 1)
              M3Text(card.metric, fontSize: 12, fontWeight: .medium, color: palette.primary)
              M3Text(card.summary, fontSize: 12, color: palette.onSurfaceVariant, maxLines: 3)

              M3LinearProgressIndicator(
                progress: card.progress,
                modifier: .empty.fillMaxWidth()
              )

              if isExpanded {
                M3HorizontalDivider(color: palette.outlineVariant)
                M3Text(
                  card.expandedNote,
                  fontSize: 12,
                  color: palette.onSurface
                )
              }
            }
          }
          .key("adaptive-\(card.id)")
        }
      }
    }
  }

  // MARK: - Tab 4: Material 3 Theme Studio

  @ComposeBuilder
  func themeTabPage(palette: MaterialColorPalette) -> any ComposeElement {
    M3LazyColumn(
      verticalSpacing: 16,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 10)
    ) {
      // Appearance Switcher (Light / Dark + Synced System Bar Luminance)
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
                  "Syncs surfaces, status bar & nav bar luminance",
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

      // 4 Curated Material 3 Color Scheme Presets
      M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Color Scheme Presets", palette: palette)
        for presetOption in MaterialThemePreset.allCases {
          let preview = presetOption.palette(dark: state.isDark)
          let isSelected = state.preset == presetOption
          M3Card(
            variant: isSelected ? .filled : .outlined,
            onClick: {
              state.preset = presetOption
              state.showSnackbar("Applied \(presetOption.title) (\(state.isDark ? "Dark" : "Light"))")
            },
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

      // Live Tonal Roles Preview Matrix
      M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Tonal Roles (\(state.preset.title))", palette: palette)
        M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(14)) {
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Primary", bg: palette.primary, fg: palette.onPrimary)
              roleChip(title: "Primary Ctr", bg: palette.primaryContainer, fg: palette.onPrimaryContainer)
            }
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Secondary", bg: palette.secondaryContainer, fg: palette.onSecondaryContainer)
              roleChip(title: "Tertiary", bg: palette.tertiaryContainer, fg: palette.onTertiaryContainer)
            }
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Surface Low", bg: palette.surfaceContainerLow, fg: palette.onSurface)
              roleChip(title: "Surface High", bg: palette.surfaceContainerHigh, fg: palette.onSurface)
            }
            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Inverse", bg: palette.inverseSurface, fg: palette.inverseOnSurface)
              roleChip(title: "Error Ctr", bg: palette.errorContainer, fg: palette.onErrorContainer)
            }
          }
        }
      }
      .key("theme-swatches")

      // Launch Native Sheet over Active Theme
      M3Button("Preview Native Bottom Sheet", variant: .tonal, modifier: .empty.fillMaxWidth()) {
        state.openModalSheet(
          title: "\(state.preset.title) Theme Sheet",
          subtitle: "Native ModalBottomSheet adopting live 29-role M3Theme"
        )
      }
      .key("theme-sheet-cta")

      M3Spacer(height: 20).key("theme-bottom-spacer")
    }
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

  private func miniRoleChip(_ title: String, bg: UInt32, fg: UInt32) -> M3Box {
    M3Box(
      contentAlignment: .center,
      modifier: .empty
        .weight(1.0)
        .clipRounded(8)
        .background(bg)
        .padding(horizontal: 4, vertical: 6)
    ) {
      M3Text(title, fontSize: 11, fontWeight: .medium, color: fg, maxLines: 1)
    }
  }
}
