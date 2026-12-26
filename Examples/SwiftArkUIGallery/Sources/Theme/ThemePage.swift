import SwiftArkUI

enum ThemePage {
  // MARK: - Tab 4: Theme Studio

  @ArkUIBuilder
  public static func themeTab(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let activeToast = state.toastTabIndex == 3 ? state.toastMessage : nil
    let activeToastRev = state.toastTabIndex == 3 ? state.toastRevision : 0

    Navigation(
      title: "Theme",
      titleMode: .free,
      showBack: false,
      toastMessage: activeToast,
      toastRevision: activeToastRev
    ) {
      List(space: 10) {
        // Appearance Mode card
        ListItem {
          Card(variant: .elevated, cornerRadius: 16) {
            Column(space: 10, alignItems: .start) {
              Row(space: 10, alignItems: .center) {
                Stack(alignContent: .center) {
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

                Column(space: 2, alignItems: .start) {
                  Text(
                    "HarmonyOS Theme Studio",
                    fontSize: 15,
                    fontWeight: .bold,
                    fontColor: palette.fontPrimary
                  )
                  Text(
                    "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark Mode" : "Light Mode")",
                    fontSize: 12,
                    fontColor: palette.fontSecondary
                  )
                }
                .weight(1)
              }
              .widthPercent(100)

              SegmentButton(
                options: ["Light", "Dark"],
                selectedIndex: state.isDarkMode ? 1 : 0
              ) { index in
                state.isDarkMode = (index == 1)
              }
              .widthPercent(100)

              Button("Preview Native .bindSheet", type: .capsule, buttonStyle: .emphasized) {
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
        ListItemGroup(header: "HarmonyOS Color Presets", space: 8) {
          ArkUIGroup(
            ArkUIThemePreset.allCases.map { preset in
              let presetPalette = preset.palette(darkMode: state.isDarkMode)
              let isSelected = preset == state.selectedPreset
              return ListItem {
                Card(
                  variant: .elevated,
                  cornerRadius: 16,
                  onClick: {
                    state.selectedPreset = preset
                  }
                ) {
                  Row(space: 12, alignItems: .center) {
                    Stack(alignContent: .center) {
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

                    Column(space: 2, alignItems: .start) {
                      Text(
                        preset.displayName,
                        fontSize: 15,
                        fontWeight: .bold,
                        fontColor: palette.fontPrimary
                      )
                      Text(
                        preset.subtitle,
                        fontSize: 12,
                        fontColor: palette.fontSecondary,
                        maxLines: 1
                      )
                    }
                    .weight(1)

                    if isSelected {
                      Text(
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
        ListItem {
          Card(variant: .elevated, cornerRadius: 16) {
            Column(space: 10, alignItems: .start) {
              Row(space: 8, alignItems: .center) {
                Text(
                  "Live WithTheme Token Matrix",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                Text(
                  "CustomColors",
                  fontSize: 11,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
              }
              .widthPercent(100)

              Row(space: 8, alignItems: .center) {
                tokenSwatch("Brand", color: palette.brand, onColor: palette.fontOnPrimary)
                tokenSwatch("Confirm", color: palette.confirm, onColor: palette.onConfirm)
              }
              .widthPercent(100)

              Row(space: 8, alignItems: .center) {
                tokenSwatch("Warning", color: palette.warning, onColor: palette.onWarning)
                tokenSwatch("Alert", color: palette.alert, onColor: palette.onAlert)
              }
              .widthPercent(100)

              Divider(vertical: false, strokeWidth: 1, color: palette.compDivider)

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
  static func tokenSwatch(_ name: String, color: UInt32, onColor: UInt32) -> any ArkUIElement {
    Column(space: 2, alignItems: .start) {
      Text(name, fontSize: 12, fontWeight: .bold, fontColor: onColor)
      Text(ArkUIPalette.hexString(color), fontSize: 11, fontWeight: .medium, fontColor: onColor)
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
    Row(space: 10, alignItems: .center) {
      Stack(alignContent: .center) {
        Blank(min: 18)
      }
      .height(18)
      .backgroundColor(color)
      .borderRadius(6)
      .border(width: 1, color: palette.compDivider)

      Text(tokenName, fontSize: 12, fontWeight: .medium, fontColor: palette.fontPrimary)
        .weight(1)

      Text(
        ArkUIPalette.hexString(color),
        fontSize: 12,
        fontWeight: .bold,
        fontColor: palette.fontSecondary
      )
    }
    .widthPercent(100)
  }
}
