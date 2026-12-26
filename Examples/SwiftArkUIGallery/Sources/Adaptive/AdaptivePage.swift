import SwiftArkUI

enum AdaptivePage {
  // MARK: - Tab 3: Adaptive (Responsive Layout & Motion)

  private static func adaptiveGridMetrics(_ densityIndex: Int) -> (Double, Double, String) {
    switch densityIndex {
    case 0:
      return (110, 214, "Compact (110vp min -> 3 cols on phone)")
    case 2:
      return (240, 580, "Spacious (240vp min -> 1 col on phone)")
    default:
      return (160, 278, "Balanced (160vp min -> 2 cols on phone)")
    }
  }

  @ArkUIBuilder
  public static func adaptiveTab(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let activeToast = state.toastTabIndex == 2 ? state.toastMessage : nil
    let activeToastRev = state.toastTabIndex == 2 ? state.toastRevision : 0
    let (minColWidth, gridHeight, densityHint) = adaptiveGridMetrics(state.adaptiveDensityIndex)

    Navigation(
      title: "Adaptive",
      titleMode: .free,
      showBack: false,
      toastMessage: activeToast,
      toastRevision: activeToastRev
    ) {
      List(space: 10) {
        // Adaptive Grid Header + Density Switcher
        ListItem {
          Card(variant: .elevated, cornerRadius: 16) {
            Column(space: 8, alignItems: .start) {
              Row(space: 8, alignItems: .center) {
                Text(
                  "Responsive Grid",
                  fontSize: 15,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)

                Text(
                  "onAreaChange",
                  fontSize: 11,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
                .padding(horizontal: 8, vertical: 3)
                .backgroundColor(palette.brandSoft)
                .borderRadius(999)
              }
              .widthPercent(100)

              Text(
                densityHint,
                fontSize: 12,
                fontColor: palette.fontSecondary
              )

              SegmentButton(
                options: ["110vp", "160vp", "240vp"],
                selectedIndex: state.adaptiveDensityIndex
              ) { idx in
                state.adaptiveDensityIndex = idx
              }
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(12)
        }
        .key("adaptive-grid-header")

        // Responsive `Grid(minColumnWidth:)` cards rendered directly for true multi-column reflow
        ListItem {
          Grid(
            columns: 2,
            columnsGap: 10,
            rowsGap: 10,
            minColumnWidth: minColWidth
          ) {
            adaptiveTile(
              icon: PhosphorIcons.grid,
              title: "\(SwiftArkUIGalleryState.totalComponentCount) APIs",
              detail: "Full Parity",
              accent: palette.brand,
              soft: palette.brandSoft,
              palette: palette
            )
            adaptiveTile(
              icon: PhosphorIcons.palette,
              title: state.selectedPreset.displayName,
              detail: state.isDarkMode ? "Dark Mode" : "Light Mode",
              accent: palette.confirm,
              soft: palette.confirmSoft,
              palette: palette
            )
            adaptiveTile(
              icon: PhosphorIcons.sync,
              title: "Zero Drift",
              detail: "Schema Hash",
              accent: palette.brand,
              soft: palette.brandSoft,
              palette: palette
            )
            adaptiveTile(
              icon: PhosphorIcons.bell,
              title: "\(state.adaptiveBadgeCount) Alerts",
              detail: "Badge",
              accent: palette.warning,
              soft: palette.warningSoft,
              palette: palette
            )
            adaptiveTile(
              icon: PhosphorIcons.sliders,
              title: "\(Int(state.adaptiveProgress))% Load",
              detail: "Progress",
              accent: palette.brand,
              soft: palette.brandSoft,
              palette: palette
            )
            adaptiveTile(
              icon: PhosphorIcons.arrowUpRight,
              title: "RTL Ready",
              detail: "vp2px Path",
              accent: palette.alert,
              soft: palette.alertSoft,
              palette: palette
            )
          }
          .widthPercent(100)
          .height(gridHeight)
        }
        .key("adaptive-grid-card")

        // Live WithTheme Token Strip
        ListItem {
          Card(variant: .elevated, cornerRadius: 16) {
            Column(space: 8, alignItems: .start) {
              Row(space: 8, alignItems: .center) {
                Text(
                  "Live WithTheme Tokens",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                Text(
                  "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
                  fontSize: 11,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
              }
              .widthPercent(100)

              Row(space: 8, alignItems: .center) {
                ThemePage.tokenSwatch("Brand", color: palette.brand, onColor: palette.fontOnPrimary)
                ThemePage.tokenSwatch("Confirm", color: palette.confirm, onColor: palette.onConfirm)
              }
              .widthPercent(100)

              Row(space: 8, alignItems: .center) {
                ThemePage.tokenSwatch("Warning", color: palette.warning, onColor: palette.onWarning)
                ThemePage.tokenSwatch("Alert", color: palette.alert, onColor: palette.onAlert)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(12)
        }
        .key("adaptive-theme-strip")

        // Expandable Disclosure Cards
        ListItemGroup(header: "Expandable Layout Cards", space: 8) {
          expandableCard(
            id: "card-grid-metrics",
            title: "Adaptive Breakpoint Rules",
            summary: "How Grid recalculates columnsTemplate via .onAreaChange",
            expandedBody: "Grid reads measured container width in vp via .onAreaChange and computes max(1, floor(widthVp / minColumnWidth)). At 160vp minimum column width, phones show 2 columns while foldables and tablets automatically expand to 4+ columns.",
            state: state,
            palette: palette
          )
          expandableCard(
            id: "card-with-theme",
            title: "WithTheme Token Propagation",
            summary: "Instant Light/Dark CustomColors across controls & overlays",
            expandedBody: "Theme binds CustomColors and ThemeColorMode into HarmonyOS WithTheme while Index.ets synchronizes window background, status bar, and navigation bar content colors.",
            state: state,
            palette: palette
          )
        }

        // Progress, Loading & Overlay Showcase
        ListItem {
          Card(variant: .elevated, cornerRadius: 16) {
            Column(space: 10, alignItems: .start) {
              Row(space: 8, alignItems: .center) {
                Text(
                  "Progress, Loading & Overlays",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                Text(
                  "\(Int(state.adaptiveProgress))%",
                  fontSize: 13,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
              }
              .widthPercent(100)

              Progress(value: state.adaptiveProgress, total: 100, type: .capsule, color: palette.brand)
                .widthPercent(100)
                .height(12)

              Slider(value: state.adaptiveProgress, min: 0, max: 100, step: 4) { val in
                state.adaptiveProgress = val
              }
              .widthPercent(100)

              Row(space: 12, alignItems: .center) {
                Progress(value: state.adaptiveProgress, total: 100, type: .ring, color: palette.brand)
                  .height(38)
                LoadingProgress(color: palette.brand, enableLoading: state.adaptiveLoadingEnabled)
                  .height(36)
                Blank(min: 8)
                Text("Spinner", fontSize: 12, fontColor: palette.fontSecondary)
                Toggle(isOn: state.adaptiveLoadingEnabled, type: .switch) { isOn in
                  state.adaptiveLoadingEnabled = isOn
                }
              }
              .widthPercent(100)

              Divider(vertical: false, strokeWidth: 1, color: palette.compDivider)

              Row(space: 8, alignItems: .center) {
                Button("Native Sheet", type: .capsule, buttonStyle: .emphasized) {
                  state.presentSheet(
                    title: "Adaptive Sheet Preview",
                    subtitle: "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
                    detent: .medium
                  )
                }
                .weight(1)
                .height(36)

                Button("Alert", type: .capsule, buttonStyle: .normal) {
                  state.presentAlert(
                    title: "Adaptive Telemetry",
                    message: "Current grid minColumnWidth is \(Int(minColWidth))vp with \(Int(state.adaptiveProgress))% load.",
                    confirmLabel: "OK",
                    destructive: false
                  )
                }
                .height(36)

                Button("Actions", type: .capsule, buttonStyle: .normal) {
                  state.presentActionSheet()
                }
                .height(36)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(14)
        }
        .key("adaptive-overlays-card")
      }
      .padding(horizontal: 16, vertical: 8)
    }
  }

  private static func adaptiveTile(
    icon: String,
    title: String,
    detail: String,
    accent: UInt32,
    soft: UInt32,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    Card(variant: .outlined, cornerRadius: 14) {
      Column(space: 4, alignItems: .start) {
        Stack(alignContent: .center) {
          PhosphorIcons.icon(icon, size: 17, color: accent, description: title)
        }
        .padding(6)
        .backgroundColor(soft)
        .borderRadius(9)

        Text(title, fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary, maxLines: 1)
        Text(detail, fontSize: 11, fontColor: palette.fontSecondary, maxLines: 1)
      }
      .widthPercent(100)
    }
    .widthPercent(100)
    .padding(10)
  }

  private static func expandableCard(
    id: String,
    title: String,
    summary: String,
    expandedBody: String,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let isExpanded = state.expandedAdaptiveIds.contains(id)
    return ListItem {
      Card(
        variant: .elevated,
        cornerRadius: 16,
        onClick: {
          if isExpanded {
            state.expandedAdaptiveIds.remove(id)
          } else {
            state.expandedAdaptiveIds.insert(id)
          }
        }
      ) {
        Column(space: 8, alignItems: .start) {
          Row(space: 8, alignItems: .center) {
            Column(space: 2, alignItems: .start) {
              Text(title, fontSize: 14, fontWeight: .bold, fontColor: palette.fontPrimary)
              Text(summary, fontSize: 12, fontColor: palette.fontSecondary, maxLines: 1)
            }
            .weight(1)

            Text(
              isExpanded ? "Collapse" : "Expand",
              fontSize: 11,
              fontWeight: .bold,
              fontColor: palette.fontEmphasize
            )
            .padding(horizontal: 8, vertical: 3)
            .backgroundColor(palette.brandSoft)
            .borderRadius(999)
          }
          .widthPercent(100)

          if isExpanded {
            Divider(vertical: false, strokeWidth: 1, color: palette.compDivider)
            Text(expandedBody, fontSize: 12, fontColor: palette.fontPrimary)
          }
        }
        .widthPercent(100)
      }
      .widthPercent(100)
      .padding(14)
    }
    .key(id)
  }
}
