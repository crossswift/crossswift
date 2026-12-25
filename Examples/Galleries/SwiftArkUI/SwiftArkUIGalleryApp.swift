import SwiftArkUI
import SwiftArkUIHarmony

/// Standalone HarmonyOS Design Catalog authored purely in Swift via `SwiftArkUI`.
/// Zero `import SwiftUI`, zero `import Foundation`.
public enum SwiftArkUIGalleryApp {
  private static let state = SwiftArkUIGalleryState()

  @ArkUIBuilder
  public static func root() -> any ArkUIElement {
    let palette = state.currentPalette
    palette.makeTheme {
      ArkSheet(
        isPresented: state.sheetPresented,
        presentationToken: state.sheetToken,
        detent: state.sheetDetent,
        title: state.sheetTitle,
        onDismiss: {
          state.sheetPresented = false
        },
        sheetContent: {
          AdaptiveThemePages.activeSheetBody(state: state, palette: palette)
        }
      ) {
        ArkTabs(
          index: state.selectedTab,
          barPosition: .end,
          onChange: { nextIndex in
            state.selectedTab = nextIndex
          }
        ) {
          ArkTabContent(
            tabLabel: "Catalog",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.grid, size: 22, description: "Catalog")
            }
          ) {
            CatalogPages.tabContent(state: state, palette: palette)
          }

          ArkTabContent(
            tabLabel: "Flows",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.sync, size: 22, description: "Flows")
            }
          ) {
            FlowsPages.tabContent(state: state, palette: palette)
          }

          ArkTabContent(
            tabLabel: "Adaptive",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.sliders, size: 22, description: "Adaptive")
            }
          ) {
            AdaptiveThemePages.adaptiveTab(state: state, palette: palette)
          }

          ArkTabContent(
            tabLabel: "Theme",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.palette, size: 22, description: "Theme")
            }
          ) {
            AdaptiveThemePages.themeTab(state: state, palette: palette)
          }
        }

        ArkAlertDialog(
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
            state.showToast("Confirmed via ArkAlertDialog")
          },
          onDismiss: {
            state.alertPresented = false
            state.overlayStatus = "Alert Dismissed"
          }
        )

        ArkActionSheet(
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

@_cdecl("swift_arkui_app_bootstrap")
public func swiftArkUIAppBootstrap() {
  SwiftArkUIHarmonyHost.registerRoot {
    SwiftArkUIGalleryApp.root()
  }
}
