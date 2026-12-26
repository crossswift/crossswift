import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 4: Material 3 Theme Studio

  @ComposeBuilder
  func themeTabPage(palette: MaterialColorPalette) -> any ComposeElement {
    LazyColumn(
      verticalSpacing: 16,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 10)
    ) {
      // Appearance Switcher (Light / Dark + Synced System Bar Luminance)
      Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Appearance", palette: palette)
        Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
          Column(verticalSpacing: 14, modifier: .empty.fillMaxWidth().padding(16)) {
            Row(
              horizontalSpacing: 12,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              VectorIcon(
                svgPath: state.isDark ? PhosphorIcons.moon : PhosphorIcons.sun,
                size: 22,
                fillColor: palette.primary,
                fillCurrentContent: false,
                contentDescription: "Appearance"
              )
              Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                Text("Color Mode", fontSize: 16, fontWeight: .semiBold)
                Text(
                  "Syncs surfaces, status bar & nav bar luminance",
                  fontSize: 12,
                  color: palette.onSurfaceVariant
                )
              }
              Badge(
                text: state.isDark ? "Dark" : "Light",
                containerColor: palette.primaryContainer,
                contentColor: palette.onPrimaryContainer
              )
            }

            SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
              SegmentedButton(selected: !state.isDark, label: "Light") {
                state.isDark = false
              }
              SegmentedButton(selected: state.isDark, label: "Dark") {
                state.isDark = true
              }
            }
          }
        }
      }
      .key("theme-appearance")

      // 4 Curated Material 3 Color Scheme Presets
      Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Color Scheme Presets", palette: palette)
        for presetOption in MaterialThemePreset.allCases {
          let preview = presetOption.palette(dark: state.isDark)
          let isSelected = state.preset == presetOption
          Card(
            variant: isSelected ? .filled : .outlined,
            onClick: {
              state.preset = presetOption
              state.showSnackbar("Applied \(presetOption.title) (\(state.isDark ? "Dark" : "Light"))")
            },
            modifier: .empty.fillMaxWidth()
          ) {
            Row(
              horizontalSpacing: 14,
              verticalAlignment: .centerVertically,
              modifier: .empty
                .fillMaxWidth()
                .background(isSelected ? palette.primaryContainer : palette.surfaceContainerLow)
                .padding(horizontal: 16, vertical: 14)
            ) {
              Row(horizontalSpacing: 6, verticalAlignment: .centerVertically) {
                swatchDot(color: preview.primary, borderColor: preview.outlineVariant)
                swatchDot(color: preview.secondary, borderColor: preview.outlineVariant)
                swatchDot(color: preview.tertiary, borderColor: preview.outlineVariant)
              }

              Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                Text(
                  presetOption.title,
                  fontSize: 16,
                  fontWeight: .semiBold,
                  color: isSelected ? palette.onPrimaryContainer : palette.onSurface
                )
                Text(
                  presetOption.subtitle,
                  fontSize: 12,
                  color: isSelected ? palette.onPrimaryContainer : palette.onSurfaceVariant
                )
              }

              if isSelected {
                VectorIcon(
                  svgPath: PhosphorIcons.checkCircle,
                  size: 22,
                  fillColor: palette.onPrimaryContainer,
                  fillCurrentContent: false,
                  contentDescription: "Selected"
                )
              } else {
                VectorIcon(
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
      Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth()) {
        sectionHeader("Tonal Roles (\(state.preset.title))", palette: palette)
        Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
          Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(14)) {
            Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Primary", bg: palette.primary, fg: palette.onPrimary)
              roleChip(title: "Primary Ctr", bg: palette.primaryContainer, fg: palette.onPrimaryContainer)
            }
            Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Secondary", bg: palette.secondaryContainer, fg: palette.onSecondaryContainer)
              roleChip(title: "Tertiary", bg: palette.tertiaryContainer, fg: palette.onTertiaryContainer)
            }
            Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Surface Low", bg: palette.surfaceContainerLow, fg: palette.onSurface)
              roleChip(title: "Surface High", bg: palette.surfaceContainerHigh, fg: palette.onSurface)
            }
            Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
              roleChip(title: "Inverse", bg: palette.inverseSurface, fg: palette.inverseOnSurface)
              roleChip(title: "Error Ctr", bg: palette.errorContainer, fg: palette.onErrorContainer)
            }
          }
        }
      }
      .key("theme-swatches")

      // Launch Native Sheet over Active Theme
      Button("Preview Native Bottom Sheet", variant: .tonal, modifier: .empty.fillMaxWidth()) {
        state.openModalSheet(
          title: "\(state.preset.title) Theme Sheet",
          subtitle: "Native ModalBottomSheet adopting live 29-role Theme"
        )
      }
      .key("theme-sheet-cta")

      Spacer(height: 20).key("theme-bottom-spacer")
    }
  }

  private func swatchDot(color: UInt32, borderColor: UInt32) -> Box {
    Box(
      modifier: .empty
        .clipRounded(10)
        .background(color)
        .border(width: 1, color: borderColor, cornerRadius: 10)
    ) {
      Spacer(width: 18, height: 18)
    }
  }

  private func roleChip(title: String, bg: UInt32, fg: UInt32) -> Box {
    Box(
      contentAlignment: .center,
      modifier: .empty
        .weight(1.0)
        .clipRounded(10)
        .background(bg)
        .padding(horizontal: 10, vertical: 10)
    ) {
      Text(title, fontSize: 13, fontWeight: .medium, color: fg)
    }
  }

  func miniRoleChip(_ title: String, bg: UInt32, fg: UInt32) -> Box {
    Box(
      contentAlignment: .center,
      modifier: .empty
        .weight(1.0)
        .clipRounded(8)
        .background(bg)
        .padding(horizontal: 4, vertical: 6)
    ) {
      Text(title, fontSize: 11, fontWeight: .medium, color: fg, maxLines: 1)
    }
  }
}
