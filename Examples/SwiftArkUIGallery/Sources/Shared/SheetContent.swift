import SwiftArkUI

enum SheetContent {
  // MARK: - Shared Native `.bindSheet` Body

  @ArkUIBuilder
  public static func activeSheetBody(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    Column(space: 14, alignItems: .start) {
      Text(
        state.sheetSubtitle,
        fontSize: 13,
        fontColor: palette.fontSecondary
      )

      Column(space: 10, alignItems: .start) {
        Row(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            state.isDarkMode ? PhosphorIcons.moon : PhosphorIcons.sun,
            size: 20,
            color: palette.brand,
            description: "Appearance"
          )
          Text("Active Theme", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          Text(
            "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
            fontSize: 13,
            fontWeight: .bold,
            fontColor: palette.fontPrimary
          )
        }
        .widthPercent(100)

        Divider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        Row(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            PhosphorIcons.grid,
            size: 20,
            color: palette.brand,
            description: "Catalog Coverage"
          )
          Text("Catalog Coverage", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          Text(
            "\(SwiftArkUIGalleryState.totalComponentCount)/37 APIs",
            fontSize: 13,
            fontWeight: .bold,
            fontColor: palette.fontEmphasize
          )
        }
        .widthPercent(100)

        Divider(vertical: false, strokeWidth: 1, color: palette.compDivider)

        Row(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            PhosphorIcons.checkCircle,
            size: 20,
            color: palette.confirm,
            description: "Brand Token"
          )
          Text("Brand Token", fontSize: 13, fontWeight: .medium, fontColor: palette.fontSecondary)
            .weight(1)
          Text(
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

      SegmentButton(
        options: ["Light", "Dark"],
        selectedIndex: state.isDarkMode ? 1 : 0
      ) { index in
        state.isDarkMode = (index == 1)
      }
      .widthPercent(100)

      Row(space: 10, alignItems: .center) {
        Button(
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

        Button(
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
