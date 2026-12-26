import SwiftArkUI

/// Tab 3 (`Adaptive`) & Tab 4 (`Theme` Studio) plus the shared Native `.bindSheet` content.
public enum AdaptiveThemePages {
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

    ArkNavigation(
      title: "Adaptive",
      titleMode: .free,
      showBack: false,
      toastMessage: activeToast,
      toastRevision: activeToastRev
    ) {
      ArkList(space: 10) {
        // Adaptive Grid Header + Density Switcher
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 8, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  "Responsive ArkGrid",
                  fontSize: 15,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)

                ArkText(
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

              ArkText(
                densityHint,
                fontSize: 12,
                fontColor: palette.fontSecondary
              )

              ArkSegmentButton(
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

        // Responsive `ArkGrid(minColumnWidth:)` cards rendered directly for true multi-column reflow
        ArkListItem {
          ArkGrid(
            columns: 2,
            columnsGap: 10,
            rowsGap: 10,
            minColumnWidth: minColWidth
          ) {
            adaptiveTile(
              icon: PhosphorIcons.grid,
              title: "37 APIs",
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
              detail: "ArkBadge",
              accent: palette.warning,
              soft: palette.warningSoft,
              palette: palette
            )
            adaptiveTile(
              icon: PhosphorIcons.sliders,
              title: "\(Int(state.adaptiveProgress))% Load",
              detail: "ArkProgress",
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
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 8, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  "Live WithTheme Tokens",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                ArkText(
                  "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
                  fontSize: 11,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
              }
              .widthPercent(100)

              ArkRow(space: 8, alignItems: .center) {
                tokenSwatch("Brand", color: palette.brand, onColor: palette.fontOnPrimary)
                tokenSwatch("Confirm", color: palette.confirm, onColor: palette.onConfirm)
              }
              .widthPercent(100)

              ArkRow(space: 8, alignItems: .center) {
                tokenSwatch("Warning", color: palette.warning, onColor: palette.onWarning)
                tokenSwatch("Alert", color: palette.alert, onColor: palette.onAlert)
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
        ArkListItemGroup(header: "Expandable Layout Cards", space: 8) {
          expandableCard(
            id: "card-grid-metrics",
            title: "Adaptive Breakpoint Rules",
            summary: "How ArkGrid recalculates columnsTemplate via .onAreaChange",
            expandedBody: "ArkGrid reads measured container width in vp via .onAreaChange and computes max(1, floor(widthVp / minColumnWidth)). At 160vp minimum column width, phones show 2 columns while foldables and tablets automatically expand to 4+ columns.",
            state: state,
            palette: palette
          )
          expandableCard(
            id: "card-with-theme",
            title: "WithTheme Token Propagation",
            summary: "Instant Light/Dark CustomColors across controls & overlays",
            expandedBody: "ArkTheme binds CustomColors and ThemeColorMode into HarmonyOS WithTheme while Index.ets synchronizes window background, status bar, and navigation bar content colors.",
            state: state,
            palette: palette
          )
        }

        // Progress, Loading & Overlay Showcase
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  "Progress, Loading & Overlays",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                ArkText(
                  "\(Int(state.adaptiveProgress))%",
                  fontSize: 13,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
              }
              .widthPercent(100)

              ArkProgress(value: state.adaptiveProgress, total: 100, type: .capsule, color: palette.brand)
                .widthPercent(100)
                .height(12)

              ArkSlider(value: state.adaptiveProgress, min: 0, max: 100, step: 4) { val in
                state.adaptiveProgress = val
              }
              .widthPercent(100)

              ArkRow(space: 12, alignItems: .center) {
                ArkProgress(value: state.adaptiveProgress, total: 100, type: .ring, color: palette.brand)
                  .height(38)
                ArkLoadingProgress(color: palette.brand, enableLoading: state.adaptiveLoadingEnabled)
                  .height(36)
                ArkBlank(min: 8)
                ArkText("Spinner", fontSize: 12, fontColor: palette.fontSecondary)
                ArkToggle(isOn: state.adaptiveLoadingEnabled, type: .switch) { isOn in
                  state.adaptiveLoadingEnabled = isOn
                }
              }
              .widthPercent(100)

              ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

              ArkRow(space: 8, alignItems: .center) {
                ArkButton("Native Sheet", type: .capsule, buttonStyle: .emphasized) {
                  state.presentSheet(
                    title: "Adaptive Sheet Preview",
                    subtitle: "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
                    detent: .medium
                  )
                }
                .weight(1)
                .height(36)

                ArkButton("Alert", type: .capsule, buttonStyle: .normal) {
                  state.presentAlert(
                    title: "Adaptive Telemetry",
                    message: "Current grid minColumnWidth is \(Int(minColWidth))vp with \(Int(state.adaptiveProgress))% load.",
                    confirmLabel: "OK",
                    destructive: false
                  )
                }
                .height(36)

                ArkButton("Actions", type: .capsule, buttonStyle: .normal) {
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
    ArkCard(variant: .outlined, cornerRadius: 14) {
      ArkColumn(space: 4, alignItems: .start) {
        ArkStack(alignContent: .center) {
          PhosphorIcons.icon(icon, size: 17, color: accent, description: title)
        }
        .padding(6)
        .backgroundColor(soft)
        .borderRadius(9)

        ArkText(title, fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary, maxLines: 1)
        ArkText(detail, fontSize: 11, fontColor: palette.fontSecondary, maxLines: 1)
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
    return ArkListItem {
      ArkCard(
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
        ArkColumn(space: 8, alignItems: .start) {
          ArkRow(space: 8, alignItems: .center) {
            ArkColumn(space: 2, alignItems: .start) {
              ArkText(title, fontSize: 14, fontWeight: .bold, fontColor: palette.fontPrimary)
              ArkText(summary, fontSize: 12, fontColor: palette.fontSecondary, maxLines: 1)
            }
            .weight(1)

            ArkText(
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
            ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)
            ArkText(expandedBody, fontSize: 12, fontColor: palette.fontPrimary)
          }
        }
        .widthPercent(100)
      }
      .widthPercent(100)
      .padding(14)
    }
    .key(id)
  }

  // MARK: - Tab 4: Theme Studio

  @ArkUIBuilder
  public static func themeTab(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let activeToast = state.toastTabIndex == 3 ? state.toastMessage : nil
    let activeToastRev = state.toastTabIndex == 3 ? state.toastRevision : 0

    ArkNavigation(
      title: "Theme",
      titleMode: .free,
      showBack: false,
      toastMessage: activeToast,
      toastRevision: activeToastRev
    ) {
      ArkList(space: 10) {
        // Appearance Mode card
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .start) {
              ArkRow(space: 10, alignItems: .center) {
                ArkStack(alignContent: .center) {
                  PhosphorIcons.icon(
                    state.isDarkMode ? PhosphorIcons.moon : PhosphorIcons.sun,
                    size: 20,
                    color: palette.brand,
                    description: "Appearance"
                  )
                }
                .padding(8)
                .backgroundColor(palette.brandSoft)
                .borderRadius(10)

                ArkColumn(space: 2, alignItems: .start) {
                  ArkText(
                    "HarmonyOS Theme Studio",
                    fontSize: 15,
                    fontWeight: .bold,
                    fontColor: palette.fontPrimary
                  )
                  ArkText(
                    "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark Mode" : "Light Mode")",
                    fontSize: 12,
                    fontColor: palette.fontSecondary
                  )
                }
                .weight(1)
              }
              .widthPercent(100)

              ArkSegmentButton(
                options: ["Light", "Dark"],
                selectedIndex: state.isDarkMode ? 1 : 0
              ) { index in
                state.isDarkMode = (index == 1)
              }
              .widthPercent(100)

              ArkButton("Preview Native .bindSheet", type: .capsule, buttonStyle: .emphasized) {
                state.presentSheet(
                  title: "\(state.selectedPreset.displayName) Sheet",
                  subtitle: "Native ArkUI .bindSheet in \(state.isDarkMode ? "Dark" : "Light") WithTheme",
                  detent: .medium
                )
              }
              .widthPercent(100)
              .height(38)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(14)
        }
        .key("theme-appearance")

        // 4 Curated HarmonyOS Presets
        ArkListItemGroup(header: "HarmonyOS Color Presets", space: 8) {
          ArkUIGroup(
            ArkUIThemePreset.allCases.map { preset in
              let presetPalette = preset.palette(darkMode: state.isDarkMode)
              let isSelected = preset == state.selectedPreset
              return ArkListItem {
                ArkCard(
                  variant: .elevated,
                  cornerRadius: 16,
                  onClick: {
                    state.selectedPreset = preset
                  }
                ) {
                  ArkRow(space: 12, alignItems: .center) {
                    ArkStack(alignContent: .center) {
                      PhosphorIcons.icon(
                        isSelected ? PhosphorIcons.checkCircle : PhosphorIcons.palette,
                        size: 20,
                        color: presetPalette.fontOnPrimary,
                        description: preset.displayName
                      )
                    }
                    .padding(8)
                    .backgroundColor(presetPalette.brand)
                    .borderRadius(12)

                    ArkColumn(space: 2, alignItems: .start) {
                      ArkText(
                        preset.displayName,
                        fontSize: 15,
                        fontWeight: .bold,
                        fontColor: palette.fontPrimary
                      )
                      ArkText(
                        preset.subtitle,
                        fontSize: 12,
                        fontColor: palette.fontSecondary,
                        maxLines: 1
                      )
                    }
                    .weight(1)

                    if isSelected {
                      ArkText(
                        "Active",
                        fontSize: 11,
                        fontWeight: .bold,
                        fontColor: palette.fontOnPrimary
                      )
                      .padding(horizontal: 10, vertical: 4)
                      .backgroundColor(palette.brand)
                      .borderRadius(999)
                    }
                  }
                  .widthPercent(100)
                }
                .widthPercent(100)
                .padding(11)
                .borderRadius(16)
                .border(
                  width: isSelected ? 2 : 0,
                  color: isSelected ? palette.brand : 0x00000000
                )
              }
              .key("preset-\(preset.rawValue)")
            }
          )
        }

        // Live WithTheme Token Matrix
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  "Live WithTheme Token Matrix",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                ArkText(
                  "CustomColors",
                  fontSize: 11,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
              }
              .widthPercent(100)

              ArkRow(space: 8, alignItems: .center) {
                tokenSwatch("Brand", color: palette.brand, onColor: palette.fontOnPrimary)
                tokenSwatch("Confirm", color: palette.confirm, onColor: palette.onConfirm)
              }
              .widthPercent(100)

              ArkRow(space: 8, alignItems: .center) {
                tokenSwatch("Warning", color: palette.warning, onColor: palette.onWarning)
                tokenSwatch("Alert", color: palette.alert, onColor: palette.onAlert)
              }
              .widthPercent(100)

              ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

              tokenDetailRow("backgroundPrimary", color: palette.backgroundPrimary, palette: palette)
              tokenDetailRow("compBackgroundPrimary", color: palette.compBackgroundPrimary, palette: palette)
              tokenDetailRow("compBackgroundSecondary", color: palette.compBackgroundSecondary, palette: palette)
              tokenDetailRow("fontPrimary", color: palette.fontPrimary, palette: palette)
              tokenDetailRow("fontEmphasize", color: palette.fontEmphasize, palette: palette)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(14)
        }
        .key("theme-token-matrix")
      }
      .padding(horizontal: 16, vertical: 8)
    }
  }

  @ArkUIBuilder
  private static func tokenSwatch(_ name: String, color: UInt32, onColor: UInt32) -> any ArkUIElement {
    ArkColumn(space: 2, alignItems: .start) {
      ArkText(name, fontSize: 12, fontWeight: .bold, fontColor: onColor)
      ArkText(ArkUIPalette.hexString(color), fontSize: 11, fontWeight: .medium, fontColor: onColor)
    }
    .weight(1)
    .padding(horizontal: 12, vertical: 10)
    .backgroundColor(color)
    .borderRadius(12)
  }

  @ArkUIBuilder
  private static func tokenDetailRow(
    _ tokenName: String,
    color: UInt32,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkRow(space: 10, alignItems: .center) {
      ArkStack(alignContent: .center) {
        ArkBlank(min: 18)
      }
      .height(18)
      .backgroundColor(color)
      .borderRadius(6)
      .border(width: 1, color: palette.compDivider)

      ArkText(tokenName, fontSize: 12, fontWeight: .medium, fontColor: palette.fontPrimary)
        .weight(1)

      ArkText(
        ArkUIPalette.hexString(color),
        fontSize: 12,
        fontWeight: .bold,
        fontColor: palette.fontSecondary
      )
    }
    .widthPercent(100)
  }

  // MARK: - Shared Native `.bindSheet` Body

  @ArkUIBuilder
  public static func activeSheetBody(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkColumn(space: 14, alignItems: .start) {
      ArkText(
        state.sheetSubtitle,
        fontSize: 13,
        fontColor: palette.fontSecondary
      )

      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            state.isDarkMode ? PhosphorIcons.moon : PhosphorIcons.sun,
            size: 20,
            color: palette.brand,
            description: "Appearance"
          )
          ArkText("Active Theme", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkText(
            "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
            fontSize: 13,
            fontWeight: .bold,
            fontColor: palette.fontPrimary
          )
        }
        .widthPercent(100)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        ArkRow(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            PhosphorIcons.grid,
            size: 20,
            color: palette.brand,
            description: "Catalog Coverage"
          )
          ArkText("Catalog Coverage", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkText(
            "\(SwiftArkUIGalleryState.totalComponentCount)/37 APIs",
            fontSize: 13,
            fontWeight: .bold,
            fontColor: palette.fontEmphasize
          )
        }
        .widthPercent(100)

        ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        ArkRow(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            PhosphorIcons.checkCircle,
            size: 20,
            color: palette.confirm,
            description: "Brand Token"
          )
          ArkText("Brand Token", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          ArkText(
            ArkUIPalette.hexString(palette.brand),
            fontSize: 13,
            fontWeight: .bold,
            fontColor: palette.brand
          )
        }
        .widthPercent(100)
      }
      .widthPercent(100)
      .padding(14)
      .backgroundColor(palette.compBackgroundPrimary)
      .borderRadius(14)
      .border(width: 1, color: palette.compDivider)

      ArkSegmentButton(
        options: ["Light", "Dark"],
        selectedIndex: state.isDarkMode ? 1 : 0
      ) { index in
        state.isDarkMode = (index == 1)
      }
      .widthPercent(100)

      ArkRow(space: 10, alignItems: .center) {
        ArkButton(
          "Switch Preset",
          type: .capsule,
          buttonStyle: .emphasized
        ) {
          let nextRaw = (state.selectedPreset.rawValue + 1) % ArkUIThemePreset.allCases.count
          if let next = ArkUIThemePreset(rawValue: nextRaw) {
            state.selectedPreset = next
          }
        }
        .weight(1)
        .height(42)
        .backgroundColor(palette.compBackgroundTertiary)

        ArkButton(
          "Done",
          type: .capsule,
          buttonStyle: .emphasized
        ) {
          state.sheetPresented = false
          state.overlayStatus = "Sheet Dismissed"
        }
        .weight(1)
        .height(42)
      }
      .widthPercent(100)
    }
    .widthPercent(100)
  }
}
