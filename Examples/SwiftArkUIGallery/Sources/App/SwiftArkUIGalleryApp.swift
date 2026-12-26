import SwiftArkUI

/// Standalone HarmonyOS Design Catalog authored purely in Swift via `SwiftArkUI`.
/// Zero `import SwiftUI`, zero `import Foundation`.
struct SwiftArkUIGalleryApp {
  private let state = SwiftArkUIGalleryState()

  @ArkUIBuilder
  func root() -> any ArkUIElement {
    let palette = state.currentPalette
    palette.makeTheme {
      Sheet(
        isPresented: state.sheetPresented,
        presentationToken: state.sheetToken,
        detent: state.sheetDetent,
        title: state.sheetTitle,
        onDismiss: {
          state.sheetPresented = false
        },
        sheetContent: {
          SheetContent.activeSheetBody(state: state, palette: palette)
        }
      ) {
        Tabs(
          index: state.selectedTab,
          barPosition: .end,
          onChange: { nextIndex in
            state.selectedTab = nextIndex
          }
        ) {
          TabContent(
            tabLabel: "Catalog",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.grid, size: 22, description: "Catalog")
            }
          ) {
            CatalogPages.tabContent(state: state, palette: palette)
          }

          TabContent(
            tabLabel: "Flows",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.sync, size: 22, description: "Flows")
            }
          ) {
            FlowsPages.tabContent(state: state, palette: palette)
          }

          TabContent(
            tabLabel: "Adaptive",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.sliders, size: 22, description: "Adaptive")
            }
          ) {
            AdaptivePage.adaptiveTab(state: state, palette: palette)
          }

          TabContent(
            tabLabel: "Theme",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.palette, size: 22, description: "Theme")
            }
          ) {
            ThemePage.themeTab(state: state, palette: palette)
          }
        }

        AlertDialog(
          isPresented: state.alertPresented,
          presentationToken: state.alertToken,
          title: state.alertTitle,
          message: state.alertMessage,
          confirmLabel: state.alertConfirmLabel,
          dismissLabel: "Cancel",
          isDestructive: state.alertDestructive,
          onConfirm: {
            state.alertPresented = false
            state.overlayStatus = "Alert Confirmed"
            state.showToast("Confirmed via AlertDialog")
          },
          onDismiss: {
            state.alertPresented = false
            state.overlayStatus = "Alert Dismissed"
          }
        )

        ActionSheet(
          isPresented: state.actionSheetPresented,
          presentationToken: state.actionSheetToken,
          title: "HarmonyOS Quick Actions",
          message: "Apply a live gallery action",
          items: [
            "Toggle Light / Dark Mode",
            "Switch to Jade Teal",
            "Open Native Sheet",
          ],
          cancelLabel: "Cancel",
          onSelect: { index in
            state.actionSheetPresented = false
            switch index {
            case 0:
              state.isDarkMode.toggle()
              state.overlayStatus = state.isDarkMode ? "Dark Mode" : "Light Mode"
            case 1:
              state.selectedPreset = .jadeTeal
              state.overlayStatus = "Applied Jade Teal"
            default:
              state.presentSheet(
                title: "ActionSheet -> Sheet",
                subtitle: "Chained native HarmonyOS overlay",
                detent: .medium
              )
            }
          },
          onDismiss: {
            state.actionSheetPresented = false
            state.overlayStatus = "ActionSheet Cancelled"
          }
        )
      }
    }
  }
}

func makeArkUISession() -> ArkUISession {
  let app = SwiftArkUIGalleryApp()
  return ArkUISession { app.root() }
}
