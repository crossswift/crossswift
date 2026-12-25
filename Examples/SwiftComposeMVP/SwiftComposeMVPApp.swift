import SwiftCompose

/// Mutable reactive state owned exclusively on the Swift side.
public final class SwiftComposeMVPState {
  public var selectedTab: Int = 0
  public var clickCount: Int = 0
  public var notificationsEnabled: Bool = true
  public var autoSyncEnabled: Bool = false

  public init() {}

  public func reset() {
    clickCount = 0
    notificationsEnabled = true
    autoSyncEnabled = false
  }
}

/// 5-component native Android Material 3 MVP written purely in `SwiftCompose`
/// (ZERO `import SwiftUI`): M3Scaffold, M3TopAppBar, M3NavigationBar +
/// M3NavigationBarItem, M3Button (4 variants), M3Switch, M3LazyColumn +
/// M3ListItem, and M3VectorIcon with Phosphor SVG paths.
public struct SwiftComposeMVPRoot: ComposeElement {
  public let state: SwiftComposeMVPState

  public init(state: SwiftComposeMVPState) {
    self.state = state
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    body.emit(into: builder)
  }

  @ComposeBuilder
  private var body: any ComposeElement {
    M3Scaffold(
      modifier: ComposeModifier.empty.fillMaxSize(),
      topBar: {
        M3TopAppBar(
          title: {
            M3Text("SwiftCompose MVP", fontSize: 20, fontWeight: .semiBold)
          },
          actions: {
            M3Button("Reset", variant: .text) {
              state.reset()
            }
          }
        )
      },
      bottomBar: {
        M3NavigationBar {
          M3NavigationBarItem(
            selected: state.selectedTab == 0,
            onClick: { state.selectedTab = 0 },
            icon: {
              M3VectorIcon(
                svgPath: PhosphorIcons.slidersHorizontal,
                size: 24,
                fillCurrentContent: true,
                contentDescription: "Controls"
              )
            },
            label: { M3Text("Controls") }
          )
          M3NavigationBarItem(
            selected: state.selectedTab == 1,
            onClick: { state.selectedTab = 1 },
            icon: {
              M3VectorIcon(
                svgPath: PhosphorIcons.listBullets,
                size: 24,
                fillCurrentContent: true,
                contentDescription: "List"
              )
            },
            label: { M3Text("List") }
          )
        }
      },
      content: {
        if state.selectedTab == 0 {
          controlsTab()
        } else {
          listTab()
        }
      }
    )
  }

  @ComposeBuilder
  private func controlsTab() -> any ComposeElement {
    M3Column(
      verticalSpacing: 16,
      modifier: ComposeModifier.empty.fillMaxSize().padding(16)
    ) {
      // Ordered modifier chain demonstrating duplicate padding + clip + background:
      // outer margin -> rounded clip -> surface container fill -> inner padding.
      M3Column(
        verticalSpacing: 8,
        modifier: ComposeModifier.empty
          .fillMaxWidth()
          .padding(2)
          .clipRounded(16)
          .background(0xFFE8DEF8)
          .padding(16)
      ) {
        M3Text(
          "Live State",
          fontSize: 13,
          fontWeight: .semiBold,
          color: 0xFF4F378B
        )
        M3Text(
          "Clicks: \(state.clickCount)",
          fontSize: 26,
          fontWeight: .bold,
          color: 0xFF1D192B
        )
        // Ordered `.padding().background().clipRounded().padding()` readout pill.
        M3Row(
          horizontalSpacing: 8,
          verticalAlignment: .centerVertically,
          modifier: ComposeModifier.empty
            .padding(2)
            .background(0xFFD0BCFF)
            .clipRounded(10)
            .padding(horizontal: 10, vertical: 6)
        ) {
          M3VectorIcon(
            svgPath: PhosphorIcons.sparkle,
            size: 16,
            fillCurrentContent: true,
            contentDescription: "Status"
          )
          M3Text(
            "Notifications: \(state.notificationsEnabled ? "ON" : "OFF")  •  Auto-Sync: \(state.autoSyncEnabled ? "ON" : "OFF")",
            fontSize: 13,
            fontWeight: .medium,
            color: 0xFF21005D
          )
        }
      }

      M3Text("Material 3 Buttons", fontSize: 15, fontWeight: .semiBold)

      M3Row(
        horizontalSpacing: 12,
        verticalAlignment: .centerVertically,
        modifier: ComposeModifier.empty.fillMaxWidth()
      ) {
        M3Button("Filled +1", variant: .filled) {
          state.clickCount += 1
        }
        M3Button("Tonal +2", variant: .tonal) {
          state.clickCount += 2
        }
      }

      M3Row(
        horizontalSpacing: 12,
        verticalAlignment: .centerVertically,
        modifier: ComposeModifier.empty.fillMaxWidth()
      ) {
        M3Button("Outlined +5", variant: .outlined) {
          state.clickCount += 5
        }
        M3Button("Text -1", variant: .text) {
          state.clickCount = max(0, state.clickCount - 1)
        }
      }

      M3Text("Material 3 Switches", fontSize: 15, fontWeight: .semiBold)

      M3Column(
        verticalSpacing: 8,
        modifier: ComposeModifier.empty
          .fillMaxWidth()
          .clipRounded(16)
          .background(0xFFF3EDF7)
          .padding(16)
      ) {
        M3Row(
          horizontalSpacing: 12,
          verticalAlignment: .centerVertically,
          modifier: ComposeModifier.empty.fillMaxWidth()
        ) {
          M3VectorIcon(
            svgPath: PhosphorIcons.bell,
            size: 22,
            fillCurrentContent: true,
            contentDescription: "Notifications"
          )
          M3Column(verticalSpacing: 2) {
            M3Text("Notifications", fontSize: 15, fontWeight: .medium)
            M3Text(
              state.notificationsEnabled ? "Enabled — alerts on" : "Disabled — alerts muted",
              fontSize: 12,
              color: 0xFF49454F
            )
          }
          M3Switch(checked: state.notificationsEnabled) { checked in
            state.notificationsEnabled = checked
          }
        }

        M3Row(
          horizontalSpacing: 12,
          verticalAlignment: .centerVertically,
          modifier: ComposeModifier.empty.fillMaxWidth()
        ) {
          M3VectorIcon(
            svgPath: PhosphorIcons.arrowCounterClockwise,
            size: 22,
            fillCurrentContent: true,
            contentDescription: "Auto-Sync"
          )
          M3Column(verticalSpacing: 2) {
            M3Text("Auto-Sync", fontSize: 15, fontWeight: .medium)
            M3Text(
              state.autoSyncEnabled ? "Enabled — syncing live" : "Disabled — manual only",
              fontSize: 12,
              color: 0xFF49454F
            )
          }
          M3Switch(checked: state.autoSyncEnabled) { checked in
            state.autoSyncEnabled = checked
          }
        }
      }
    }
  }

  @ComposeBuilder
  private func listTab() -> any ComposeElement {
    M3LazyColumn(
      verticalSpacing: 4,
      modifier: ComposeModifier.empty.fillMaxSize().padding(vertical: 8)
    ) {
      M3ListItem(
        modifier: ComposeModifier.empty.clickable { state.clickCount += 1 },
        headlineContent: { M3Text("Click Counter", fontWeight: .medium) },
        supportingContent: { M3Text("Tap row to increment counter live") },
        leadingContent: {
          M3VectorIcon(
            svgPath: PhosphorIcons.sparkle,
            size: 24,
            fillCurrentContent: true,
            contentDescription: "Click Counter"
          )
        },
        trailingContent: {
          M3Text(
            "\(state.clickCount)",
            fontSize: 18,
            fontWeight: .bold,
            color: 0xFF6750A4
          )
        }
      ).key("item-counter")

      M3ListItem(
        headlineContent: { M3Text("Notifications", fontWeight: .medium) },
        supportingContent: {
          M3Text(state.notificationsEnabled ? "Push alerts active" : "Push alerts muted")
        },
        leadingContent: {
          M3VectorIcon(
            svgPath: PhosphorIcons.bell,
            size: 24,
            fillCurrentContent: true,
            contentDescription: "Notifications"
          )
        },
        trailingContent: {
          M3Switch(checked: state.notificationsEnabled) { checked in
            state.notificationsEnabled = checked
          }
        }
      ).key("item-notifications")

      M3ListItem(
        headlineContent: { M3Text("Auto-Sync", fontWeight: .medium) },
        supportingContent: {
          M3Text(state.autoSyncEnabled ? "Background sync enabled" : "Manual sync only")
        },
        leadingContent: {
          M3VectorIcon(
            svgPath: PhosphorIcons.arrowCounterClockwise,
            size: 24,
            fillCurrentContent: true,
            contentDescription: "Auto-Sync"
          )
        },
        trailingContent: {
          M3Switch(checked: state.autoSyncEnabled) { checked in
            state.autoSyncEnabled = checked
          }
        }
      ).key("item-autosync")

      M3ListItem(
        headlineContent: { M3Text("Native Material 3", fontWeight: .medium) },
        supportingContent: { M3Text("Channel-B SwiftCompose -> Jetpack Compose") },
        leadingContent: {
          M3VectorIcon(
            svgPath: PhosphorIcons.slidersHorizontal,
            size: 24,
            fillCurrentContent: true,
            contentDescription: "Native Material 3"
          )
        },
        trailingContent: {
          M3VectorIcon(
            svgPath: PhosphorIcons.checkCircle,
            size: 20,
            fillCurrentContent: true,
            contentDescription: "Verified"
          )
        }
      ).key("item-architecture")

      M3ListItem(
        headlineContent: { M3Text("Phosphor Vector Icons", fontWeight: .medium) },
        supportingContent: { M3Text("SVG Canvas escape hatch with LocalContentColor") },
        leadingContent: {
          M3VectorIcon(
            svgPath: PhosphorIcons.listBullets,
            size: 24,
            fillCurrentContent: true,
            contentDescription: "Vector Icons"
          )
        },
        trailingContent: {
          M3Text("256vb", fontSize: 12, fontWeight: .medium, color: 0xFF49454F)
        }
      ).key("item-vectors")
    }
  }
}

public func makeSwiftComposeMVPSession() -> ComposeSession {
  let state = SwiftComposeMVPState()
  return ComposeSession {
    SwiftComposeMVPRoot(state: state)
  }
}
