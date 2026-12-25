import SwiftArkUI
import SwiftArkUIHarmony

/// Real Phosphor Icons (regular weight, 256x256 viewBox, MIT License) SVG paths
/// rendered through the Channel-B `ArkVectorIcon` escape hatch (`vp2px(1)` +
/// inherited `currentContentColor`).
private enum PhosphorIcons {
  /// Phosphor `arrows-clockwise` (sync / interactive controls).
  static let controls =
    "M224 48 L224 96 C224 100.418 220.418 104 216 104 L168 104 C163.582 104 160 100.418 160 96 C160 91.582 163.582 88 168 88 L196.69 88 L182.06 73.37 C167.192 58.434 147.005 50.008 125.93 49.94 L125.48 49.94 C104.582 49.891 84.504 58.071 69.59 72.71 C66.412 75.676 61.448 75.562 58.409 72.454 C55.371 69.345 55.371 64.379 58.41 61.27 C96.027 24.504 156.226 24.857 193.41 62.06 L208 76.69 L208 48 C208 43.582 211.582 40 216 40 C220.418 40 224 43.582 224 48 Z M186.41 183.29 C155.065 213.908 104.923 213.613 73.94 182.63 L59.31 168 L88 168 C92.418 168 96 164.418 96 160 C96 155.582 92.418 152 88 152 L40 152 C35.582 152 32 155.582 32 160 L32 208 C32 212.418 35.582 216 40 216 C44.418 216 48 212.418 48 208 L48 179.31 L62.63 193.94 C80.472 211.872 104.704 221.986 130 222.06 L130.53 222.06 C155.611 222.125 179.707 212.306 197.6 194.73 C200.639 191.621 200.639 186.655 197.601 183.546 C194.562 180.438 189.598 180.324 186.42 183.29 Z"

  /// Phosphor `sidebar-simple` / `panel-left` (list & structured layout).
  static let list =
    "M216 40 L40 40 C31.163 40 24 47.163 24 56 L24 200 C24 208.837 31.163 216 40 216 L216 216 C224.837 216 232 208.837 232 200 L232 56 C232 47.163 224.837 40 216 40 Z M40 56 L80 56 L80 200 L40 200 Z M216 200 L96 200 L96 56 L216 56 L216 200 Z"

  /// Phosphor `check-circle` (verified status row).
  static let checkCircle =
    "M173.66 98.34 C175.162 99.841 176.006 101.877 176.006 104 C176.006 106.123 175.162 108.159 173.66 109.66 L117.66 165.66 C116.159 167.162 114.123 168.006 112 168.006 C109.877 168.006 107.841 167.162 106.34 165.66 L82.34 141.66 C79.214 138.534 79.214 133.466 82.34 130.34 C85.466 127.214 90.534 127.214 93.66 130.34 L112 148.69 L162.34 98.34 C163.841 96.838 165.877 95.994 168 95.994 C170.123 95.994 172.159 96.838 173.66 98.34 Z M232 128 C232 185.438 185.438 232 128 232 C70.562 232 24 185.438 24 128 C24 70.562 70.562 24 128 24 C185.412 24.061 231.939 70.588 232 128 Z M216 128 C216 79.399 176.601 40 128 40 C79.399 40 40 79.399 40 128 C40 176.601 79.399 216 128 216 C176.578 215.945 215.945 176.578 216 128 Z"

  /// Phosphor `arrow-up-right` (directional glyph with RTL mirroring).
  static let arrowUpRight =
    "M200 64 L200 168 C200 172.418 196.418 176 192 176 C187.582 176 184 172.418 184 168 L184 83.31 L69.66 197.66 C66.534 200.786 61.466 200.786 58.34 197.66 C55.214 194.534 55.214 189.466 58.34 186.34 L172.69 72 L88 72 C83.582 72 80 68.418 80 64 C80 59.582 83.582 56 88 56 L192 56 C196.418 56 200 59.582 200 64 Z"
}

/// Pure-Swift reactive state owned exclusively on the Swift side of Channel B.
final class SwiftArkUIMVPState {
  var selectedTab: Int = 0
  var clicks: Int = 0
  var notificationsEnabled: Bool = true
  var autoSyncEnabled: Bool = false
}

/// 5-component native HarmonyOS ArkUI MVP written in pure Swift using ONLY `SwiftArkUI`.
/// ZERO `import SwiftUI`, ZERO `import Foundation`.
public enum SwiftArkUIMVPApp {
  private static let state = SwiftArkUIMVPState()

  @ArkUIBuilder
  public static func root() -> any ArkUIElement {
    ArkNavigation(title: "SwiftArkUI MVP", titleMode: .mini) {
      ArkTabs(
        index: state.selectedTab,
        barPosition: .end,
        onChange: { nextIndex in
          state.selectedTab = nextIndex
        }
      ) {
        ArkTabContent(
          tabLabel: "Controls",
          tabIcon: {
            ArkVectorIcon(
              svgPath: PhosphorIcons.controls,
              viewBox: 256,
              size: 22,
              fillCurrentContent: true,
              contentDescription: "Controls"
            )
          }
        ) {
          controlsTab()
        }

        ArkTabContent(
          tabLabel: "List",
          tabIcon: {
            ArkVectorIcon(
              svgPath: PhosphorIcons.list,
              viewBox: 256,
              size: 22,
              fillCurrentContent: true,
              contentDescription: "List"
            )
          }
        ) {
          listTab()
        }
      }
    }
  }

  @ArkUIBuilder
  private static func controlsTab() -> any ArkUIElement {
    ArkColumn(space: 16, alignItems: .start) {
      // Live counter & switch readout card demonstrating ordered modifier chain:
      // .padding(16).backgroundColor(...).borderRadius(16)
      ArkColumn(space: 8, alignItems: .start) {
        ArkRow(space: 10, alignItems: .center) {
          ArkVectorIcon(
            svgPath: PhosphorIcons.checkCircle,
            viewBox: 256,
            size: 22,
            fillColor: 0xFF0A59F7,
            fillCurrentContent: false,
            contentDescription: "Status"
          )
          ArkText(
            "Live Counter: \(state.clicks)",
            fontSize: 20,
            fontWeight: .bold,
            fontColor: 0xFF182431
          )
        }
        ArkText(
          "Notifications: \(state.notificationsEnabled ? "ON" : "OFF")  •  Auto Sync: \(state.autoSyncEnabled ? "ON" : "OFF")",
          fontSize: 13,
          fontWeight: .medium,
          fontColor: 0xFF4E5969
        )
      }
      .widthPercent(100)
      .padding(16)
      .backgroundColor(0xFFEEF4FF)
      .borderRadius(16)

      // Native ArkUI Button styles: Emphasized, Normal, Textual
      ArkColumn(space: 10, alignItems: .start) {
        ArkText(
          "ArkButton Styles",
          fontSize: 14,
          fontWeight: .medium,
          fontColor: 0xFF4E5969
        )

        ArkButton(
          "Increment (+1)",
          type: .capsule,
          buttonStyle: .emphasized
        ) {
          state.clicks += 1
        }
        .widthPercent(100)
        .height(44)

        ArkButton(
          "Boost (+5)",
          type: .capsule,
          buttonStyle: .normal
        ) {
          state.clicks += 5
        }
        .widthPercent(100)
        .height(44)

        ArkButton(
          "Reset Counter",
          type: .normal,
          buttonStyle: .textual
        ) {
          state.clicks = 0
        }
        .widthPercent(100)
        .height(40)
      }
      .widthPercent(100)
      .padding(16)
      .backgroundColor(0xFFF7F8FA)
      .borderRadius(16)

      // Native ArkUI Toggle switches with live state readouts
      ArkColumn(space: 12, alignItems: .start) {
        ArkText(
          "ArkToggle Switches",
          fontSize: 14,
          fontWeight: .medium,
          fontColor: 0xFF4E5969
        )

        ArkRow(space: 12, alignItems: .center) {
          ArkColumn(space: 2, alignItems: .start) {
            ArkText(
              "Notifications",
              fontSize: 16,
              fontWeight: .medium,
              fontColor: 0xFF182431
            )
            ArkText(
              state.notificationsEnabled ? "Notifications Active" : "Notifications Paused",
              fontSize: 13,
              fontColor: 0xFF667085
            )
          }
          ArkToggle(
            isOn: state.notificationsEnabled,
            type: .switch
          ) { isOn in
            state.notificationsEnabled = isOn
          }
        }
        .widthPercent(100)

        ArkRow(space: 12, alignItems: .center) {
          ArkColumn(space: 2, alignItems: .start) {
            ArkText(
              "Auto Sync",
              fontSize: 16,
              fontWeight: .medium,
              fontColor: 0xFF182431
            )
            ArkText(
              state.autoSyncEnabled ? "Auto Sync Enabled" : "Auto Sync Off",
              fontSize: 13,
              fontColor: 0xFF667085
            )
          }
          ArkToggle(
            isOn: state.autoSyncEnabled,
            type: .switch
          ) { isOn in
            state.autoSyncEnabled = isOn
          }
        }
        .widthPercent(100)
      }
      .widthPercent(100)
      .padding(16)
      .backgroundColor(0xFFF7F8FA)
      .borderRadius(16)
    }
    .widthPercent(100)
    .padding(16)
  }

  @ArkUIBuilder
  private static func listTab() -> any ArkUIElement {
    ArkList(space: 8) {
      ArkListItemGroup(header: "Components", space: 2) {
        ArkListItem(
          title: "Click Counter",
          subtitle: "ArkButton taps recorded in Swift",
          leading: {
            ArkVectorIcon(
              svgPath: PhosphorIcons.controls,
              viewBox: 256,
              size: 24,
              fillColor: 0xFF0A59F7,
              fillCurrentContent: false,
              contentDescription: "Counter"
            )
          },
          trailing: {
            ArkText(
              "\(state.clicks)",
              fontSize: 16,
              fontWeight: .bold,
              fontColor: 0xFF0A59F7
            )
            .padding(horizontal: 10, vertical: 4)
            .backgroundColor(0xFFEEF4FF)
            .borderRadius(10)
          }
        )
        .key("row-counter")
        .backgroundColor(0xFFFFFFFF)
        .borderRadius(12)

        ArkListItem(
          title: "Notifications",
          subtitle: state.notificationsEnabled ? "Active — native ArkToggle ON" : "Paused — native ArkToggle OFF",
          leading: {
            ArkVectorIcon(
              svgPath: PhosphorIcons.checkCircle,
              viewBox: 256,
              size: 24,
              fillColor: 0xFF16A34A,
              fillCurrentContent: false,
              contentDescription: "Notifications"
            )
          },
          trailing: {
            ArkToggle(
              isOn: state.notificationsEnabled,
              type: .switch
            ) { isOn in
              state.notificationsEnabled = isOn
            }
          }
        )
        .key("row-notifications")
        .backgroundColor(0xFFFFFFFF)
        .borderRadius(12)

        ArkListItem(
          title: "Auto Sync",
          subtitle: state.autoSyncEnabled ? "Enabled — delta batches active" : "Disabled — tap switch to enable",
          leading: {
            ArkVectorIcon(
              svgPath: PhosphorIcons.list,
              viewBox: 256,
              size: 24,
              fillColor: 0xFF0A59F7,
              fillCurrentContent: false,
              contentDescription: "Auto Sync"
            )
          },
          trailing: {
            ArkToggle(
              isOn: state.autoSyncEnabled,
              type: .switch
            ) { isOn in
              state.autoSyncEnabled = isOn
            }
          }
        )
        .key("row-autosync")
        .backgroundColor(0xFFFFFFFF)
        .borderRadius(12)

        ArkListItem(
          title: "Phosphor Vector Escape Hatch",
          subtitle: "Native ArkUI Path with vp2px(1) & RTL mirror",
          leading: {
            ArkVectorIcon(
              svgPath: PhosphorIcons.arrowUpRight,
              viewBox: 256,
              size: 24,
              fillCurrentContent: true,
              autoMirrorInRTL: true,
              contentDescription: "Vector Icon"
            )
          },
          trailing: {
            ArkText(
              "ArkUI",
              fontSize: 13,
              fontWeight: .medium,
              fontColor: 0xFF4E5969
            )
          }
        )
        .key("row-vector")
        .backgroundColor(0xFFFFFFFF)
        .borderRadius(12)
      }
    }
    .widthPercent(100)
    .padding(horizontal: 12, vertical: 8)
    .backgroundColor(0xFFF1F3F5)
  }
}

@_cdecl("swift_arkui_app_bootstrap")
public func swiftArkUIAppBootstrap() {
  SwiftArkUIHarmonyHost.registerRoot {
    SwiftArkUIMVPApp.root()
  }
}
