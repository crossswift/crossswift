import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 3: Adaptive Layout & Motion (Responsive LazyVerticalGrid)

  @ComposeBuilder
  func adaptiveTabPage(palette: MaterialColorPalette) -> any ComposeElement {
    let minWidth = state.adaptiveDensity.minColumnWidth
    Column(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 8)
    ) {
      // Adaptive Column Density Controller Card
      Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
          Row(
            horizontalSpacing: 10,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
              Text("GridCells.Adaptive(\(Int(minWidth))dp)", fontSize: 15, fontWeight: .semiBold)
              Text(
                "Reflows 2-col portrait → 3–4 col wide · Tap cards to animate size",
                fontSize: 12,
                color: palette.onSurfaceVariant
              )
            }
            Badge(
              text: "\(state.adaptiveCards.count) Tiles",
              containerColor: palette.primaryContainer,
              contentColor: palette.onPrimaryContainer
            )
          }

          SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
            for density in AdaptiveDensity.allCases {
              SegmentedButton(
                selected: state.adaptiveDensity == density,
                label: density.label
              ) {
                state.adaptiveDensity = density
              }
            }
          }

          // Quick Native Overlays & Progress Strip
          Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
            Button("Sheet", variant: .filled, modifier: .empty.weight(1.0)) {
              state.openModalSheet(
                title: "Adaptive Sheet Inspector",
                subtitle: "Native ModalBottomSheet in \(state.preset.title) \(state.isDark ? "Dark" : "Light")"
              )
            }
            Button("Dialog", variant: .tonal, modifier: .empty.weight(1.0)) {
              state.openAlertDialog()
            }
            Button("Actions", variant: .outlined, modifier: .empty.weight(1.0)) {
              state.openActionSheet()
            }
          }

          // Live Tonal Roles Strip (Primary / Container / Secondary / Tertiary)
          Row(horizontalSpacing: 6, modifier: .empty.fillMaxWidth()) {
            miniRoleChip("Primary", bg: palette.primary, fg: palette.onPrimary)
            miniRoleChip("Container", bg: palette.primaryContainer, fg: palette.onPrimaryContainer)
            miniRoleChip("Secondary", bg: palette.secondaryContainer, fg: palette.onSecondaryContainer)
            miniRoleChip("Tertiary", bg: palette.tertiaryContainer, fg: palette.onTertiaryContainer)
          }
        }
      }

      // Responsive LazyVerticalGrid (bounded height via .weight(1.0), never nested inside LazyColumn)
      LazyVerticalGrid(
        columns: 2,
        horizontalSpacing: 12,
        verticalSpacing: 12,
        minColumnWidth: minWidth,
        modifier: .empty.fillMaxWidth().weight(1.0)
      ) {
        for card in state.adaptiveCards {
          let isExpanded = state.expandedAdaptiveIDs.contains(card.id)
          Card(
            variant: isExpanded ? .elevated : .outlined,
            onClick: { state.toggleAdaptiveCard(card.id) },
            modifier: .empty.fillMaxWidth()
          ) {
            Column(
              verticalSpacing: 8,
              modifier: .empty
                .fillMaxWidth()
                .background(isExpanded ? palette.surfaceContainerHigh : palette.surfaceContainerLow)
                .padding(14)
            ) {
              Row(
                horizontalSpacing: 8,
                verticalAlignment: .centerVertically,
                modifier: .empty.fillMaxWidth()
              ) {
                Box(
                  contentAlignment: .center,
                  modifier: .empty
                    .clipRounded(10)
                    .background(palette.primaryContainer)
                    .padding(8)
                ) {
                  VectorIcon(
                    svgPath: card.iconPath,
                    size: 18,
                    fillColor: palette.onPrimaryContainer,
                    fillCurrentContent: false,
                    contentDescription: card.title
                  )
                }
                Spacer(modifier: .empty.weight(1.0))
                Badge(
                  text: card.tag,
                  containerColor: palette.secondaryContainer,
                  contentColor: palette.onSecondaryContainer
                )
              }

              Text(card.title, fontSize: 15, fontWeight: .semiBold, maxLines: 1)
              Text(card.metric, fontSize: 12, fontWeight: .medium, color: palette.primary)
              Text(card.summary, fontSize: 12, color: palette.onSurfaceVariant, maxLines: 3)

              LinearProgressIndicator(
                progress: card.progress,
                modifier: .empty.fillMaxWidth()
              )

              if isExpanded {
                HorizontalDivider(color: palette.outlineVariant)
                Text(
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
}
