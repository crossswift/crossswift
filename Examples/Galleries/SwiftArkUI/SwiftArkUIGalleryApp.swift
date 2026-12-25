import SwiftArkUI
import SwiftArkUIHarmony

/// Catalog entry rendered in the Explore tab with search, segment, and chip filtering.
struct GalleryCatalogItem {
  let id: String
  let title: String
  let subtitle: String
  let category: String
  let status: String
  let saved: Bool
  let icon: String
}

/// Pure-Swift reactive state owned exclusively on the Swift side of Channel B.
final class SwiftArkUIGalleryState {
  var selectedTab: Int = 0

  // Tab 1: Controls
  var actionCount: Int = 0
  var lastActionLabel: String = "Ready"
  var notificationsEnabled: Bool = true
  var hapticsEnabled: Bool = false
  var guidelinesAccepted: Bool = true
  var sliderValue: Double = 65
  var noteText: String = ""

  // Tab 2: Explore
  var searchQuery: String = ""
  var segmentIndex: Int = 0
  var selectedChipTags: Set<String> = []
  var sheetPresented: Bool = false
  var sheetToken: Int = 0
  var alertPresented: Bool = false
  var alertToken: Int = 0
  var actionSheetPresented: Bool = false
  var actionSheetToken: Int = 0
  var overlayStatus: String = "Tap an overlay trigger below"

  // Tab 3: Theme
  var isDarkMode: Bool = false
  var selectedPreset: ArkUIThemePreset = .harmonyBlue

  static let filterTags: [String] = ["Controls", "Overlays", "Themes"]

  static let catalogItems: [GalleryCatalogItem] = [
    GalleryCatalogItem(
      id: "item-capsule-buttons",
      title: "Capsule Buttons",
      subtitle: "Emphasized, normal, outlined, text & alert styles",
      category: "Controls",
      status: "Active",
      saved: true,
      icon: PhosphorIcons.sliders
    ),
    GalleryCatalogItem(
      id: "item-bind-sheet",
      title: "Native .bindSheet",
      subtitle: "Half-height draggable modal sheet with WithTheme",
      category: "Overlays",
      status: "Active",
      saved: true,
      icon: PhosphorIcons.folder
    ),
    GalleryCatalogItem(
      id: "item-alert-dialog",
      title: "AlertDialog & ActionSheet",
      subtitle: "System confirmation dialogs and action lists",
      category: "Overlays",
      status: "Active",
      saved: false,
      icon: PhosphorIcons.info
    ),
    GalleryCatalogItem(
      id: "item-with-theme",
      title: "WithTheme Palettes",
      subtitle: "Live Light & Dark CustomColors propagation",
      category: "Themes",
      status: "Active",
      saved: true,
      icon: PhosphorIcons.palette
    ),
    GalleryCatalogItem(
      id: "item-vector-icons",
      title: "Phosphor Vector Escape Hatch",
      subtitle: "Native ArkUI Path with vp2px scaling & RTL mirror",
      category: "Controls",
      status: "Saved",
      saved: true,
      icon: PhosphorIcons.arrowUpRight
    ),
    GalleryCatalogItem(
      id: "item-segment-chips",
      title: "SegmentButton & Chips",
      subtitle: "High-contrast pill filters and tab selectors",
      category: "Controls",
      status: "Active",
      saved: false,
      icon: PhosphorIcons.tag
    ),
  ]

  func filteredCatalog() -> [GalleryCatalogItem] {
    let query = searchQuery.lowercased()
    return Self.catalogItems.filter { item in
      // Segment filter: 0 = All, 1 = Active, 2 = Saved
      if segmentIndex == 1 && item.status != "Active" {
        return false
      }
      if segmentIndex == 2 && !item.saved {
        return false
      }
      // Interactive chip filter
      if !selectedChipTags.isEmpty && !selectedChipTags.contains(item.category) {
        return false
      }
      // Search query filter
      if !query.isEmpty {
        let haystack = (item.title + " " + item.subtitle + " " + item.category).lowercased()
        if !containsSubstring(haystack, query) {
          return false
        }
      }
      return true
    }
  }

  /// Pure-Swift substring check (zero Foundation dependency).
  private func containsSubstring(_ text: String, _ pattern: String) -> Bool {
    if pattern.isEmpty { return true }
    let t = Array(text)
    let p = Array(pattern)
    if p.count > t.count { return false }
    for start in 0...(t.count - p.count) {
      var matched = true
      for offset in 0..<p.count {
        if t[start + offset] != p[offset] {
          matched = false
          break
        }
      }
      if matched { return true }
    }
    return false
  }
}

/// Standalone HarmonyOS ArkUI Gallery authored purely in Swift via `SwiftArkUI`.
/// Zero `import SwiftUI`, zero `import Foundation`.
public enum SwiftArkUIGalleryApp {
  private static let state = SwiftArkUIGalleryState()

  private static var currentPalette: ArkUIPalette {
    state.selectedPreset.palette(darkMode: state.isDarkMode)
  }

  private static var currentNavTitle: String {
    switch state.selectedTab {
    case 1: return "Explore"
    case 2: return "Theme"
    default: return "SwiftArkUI"
    }
  }

  @ArkUIBuilder
  public static func root() -> any ArkUIElement {
    let palette = currentPalette
    palette.makeTheme {
      ArkNavigation(title: currentNavTitle, titleMode: .mini) {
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
              PhosphorIcons.icon(PhosphorIcons.sliders, size: 22, description: "Controls")
            }
          ) {
            controlsTab(palette: palette)
          }

          ArkTabContent(
            tabLabel: "Explore",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.search, size: 22, description: "Explore")
            }
          ) {
            exploreTab(palette: palette)
          }

          ArkTabContent(
            tabLabel: "Theme",
            tabIcon: {
              PhosphorIcons.icon(PhosphorIcons.palette, size: 22, description: "Theme")
            }
          ) {
            themeTab(palette: palette)
          }
        }
      }
    }
  }

  // MARK: - Tab 1: Controls

  @ArkUIBuilder
  private static func controlsTab(palette: ArkUIPalette) -> any ArkUIElement {
    ArkList(space: 10) {
      // Hero status card with Phosphor vector icon + single clean pill badge counter
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkRow(space: 12, alignItems: .center) {
            ArkStack(alignContent: .center) {
              PhosphorIcons.icon(
                PhosphorIcons.checkCircle,
                size: 22,
                color: palette.brand,
                description: "Gallery Status"
              )
            }
            .padding(8)
            .backgroundColor(palette.brandSoft)
            .borderRadius(12)

            ArkColumn(space: 2, alignItems: .start) {
              ArkText(
                "HarmonyOS Controls",
                fontSize: 16,
                fontWeight: .bold,
                fontColor: palette.fontPrimary
              )
              ArkText(
                "\(state.lastActionLabel) • Level \(Int(state.sliderValue))%",
                fontSize: 12,
                fontWeight: .medium,
                fontColor: palette.fontSecondary,
                maxLines: 1
              )
            }
            .weight(1)

            ArkText(
              "\(state.actionCount)",
              fontSize: 14,
              fontWeight: .bold,
              fontColor: palette.fontOnPrimary
            )
            .padding(horizontal: 12, vertical: 5)
            .backgroundColor(palette.brand)
            .borderRadius(999)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("controls-hero")

      // Capsule Buttons card
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 8, alignItems: .start) {
            ArkRow(space: 8, alignItems: .center) {
              ArkText(
                "Buttons",
                fontSize: 13,
                fontWeight: .bold,
                fontColor: palette.fontPrimary
              )
              .weight(1)
              ArkText(
                "ArkButton Capsule",
                fontSize: 12,
                fontColor: palette.fontTertiary
              )
            }
            .widthPercent(100)

            ArkRow(space: 8, alignItems: .center) {
              ArkButton(
                "Emphasized",
                type: .capsule,
                buttonStyle: .emphasized
              ) {
                state.actionCount += 1
                state.lastActionLabel = "Emphasized (+1)"
              }
              .weight(1)
              .height(36)

              ArkButton(
                "Normal",
                type: .capsule,
                buttonStyle: .normal
              ) {
                state.actionCount += 5
                state.lastActionLabel = "Normal (+5)"
              }
              .weight(1)
              .height(36)
            }
            .widthPercent(100)

            ArkRow(space: 8, alignItems: .center) {
              ArkButton(
                "Outlined",
                type: .capsule,
                buttonStyle: .normal
              ) {
                state.actionCount += 2
                state.lastActionLabel = "Outlined (+2)"
              }
              .weight(1)
              .height(36)
              .backgroundColor(0x00000000)
              .borderRadius(999)
              .border(width: 1.5, color: palette.brand)

              ArkButton(
                "Text",
                type: .capsule,
                buttonStyle: .textual
              ) {
                state.actionCount += 1
                state.lastActionLabel = "Text (+1)"
              }
              .weight(1)
              .height(36)
            }
            .widthPercent(100)

            ArkButton(
              "Destructive Reset",
              type: .capsule,
              buttonStyle: .emphasized
            ) {
              state.actionCount = 0
              state.lastActionLabel = "Counter Reset"
            }
            .widthPercent(100)
            .height(36)
            .backgroundColor(palette.alert)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("controls-buttons")

      // Selection Controls card: ArkToggle switches & ArkCheckbox
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 8, alignItems: .start) {
            ArkRow(space: 10, alignItems: .center) {
              PhosphorIcons.icon(
                PhosphorIcons.bell,
                size: 18,
                color: palette.brand,
                description: "Notifications"
              )
              ArkText(
                "Notifications",
                fontSize: 14,
                fontWeight: .medium,
                fontColor: palette.fontPrimary
              )
              .weight(1)
              ArkText(
                state.notificationsEnabled ? "Active" : "Muted",
                fontSize: 12,
                fontColor: palette.fontSecondary
              )
              ArkToggle(
                isOn: state.notificationsEnabled,
                type: .switch
              ) { isOn in
                state.notificationsEnabled = isOn
                state.lastActionLabel = isOn ? "Notifications ON" : "Notifications OFF"
              }
            }
            .widthPercent(100)

            ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

            ArkRow(space: 10, alignItems: .center) {
              PhosphorIcons.icon(
                PhosphorIcons.sync,
                size: 18,
                color: palette.brand,
                description: "Haptics"
              )
              ArkText(
                "Haptic Sync",
                fontSize: 14,
                fontWeight: .medium,
                fontColor: palette.fontPrimary
              )
              .weight(1)
              ArkText(
                state.hapticsEnabled ? "Enabled" : "Off",
                fontSize: 12,
                fontColor: palette.fontSecondary
              )
              ArkToggle(
                isOn: state.hapticsEnabled,
                type: .switch
              ) { isOn in
                state.hapticsEnabled = isOn
                state.lastActionLabel = isOn ? "Haptic Sync ON" : "Haptic Sync OFF"
              }
            }
            .widthPercent(100)

            ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

            ArkRow(space: 8, alignItems: .center) {
              ArkCheckbox(
                selected: state.guidelinesAccepted,
                name: "guidelines",
                group: "gallery"
              ) { selected in
                state.guidelinesAccepted = selected
                state.lastActionLabel = selected ? "Checkbox Checked" : "Checkbox Cleared"
              }
              ArkText(
                "HarmonyOS Adaptive Metrics",
                fontSize: 14,
                fontWeight: .medium,
                fontColor: palette.fontPrimary
              )
              .weight(1)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("controls-toggles")

      // Slider, Progress & TextInput card
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 8, alignItems: .start) {
            ArkRow(space: 8, alignItems: .center) {
              ArkText(
                "Slider & Progress",
                fontSize: 13,
                fontWeight: .bold,
                fontColor: palette.fontPrimary
              )
              .weight(1)
              ArkText(
                "\(Int(state.sliderValue))%",
                fontSize: 13,
                fontWeight: .bold,
                fontColor: palette.fontEmphasize
              )
            }
            .widthPercent(100)

            ArkSlider(
              value: state.sliderValue,
              min: 0,
              max: 100,
              step: 5
            ) { nextVal in
              state.sliderValue = nextVal
              state.lastActionLabel = "Slider \(Int(nextVal))%"
            }
            .widthPercent(100)

            ArkProgress(
              value: state.sliderValue,
              total: 100,
              type: .linear,
              color: palette.brand
            )
            .widthPercent(100)

            ArkTextInput(
              text: state.noteText,
              placeholder: "Type a HarmonyOS note...",
              onChange: { value in
                state.noteText = value
              },
              onSubmit: { submitted in
                state.noteText = submitted
                state.lastActionLabel = submitted.isEmpty ? "Note Cleared" : "Note Saved"
              }
            )
            .widthPercent(100)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("controls-slider-input")
    }
    .padding(horizontal: 16, vertical: 8)
  }

  // MARK: - Tab 2: Explore

  @ArkUIBuilder
  private static func exploreTab(palette: ArkUIPalette) -> any ArkUIElement {
    let filtered = state.filteredCatalog()
    let segmentLabels = ["All", "Active", "Saved"]

    ArkSheet(
      isPresented: state.sheetPresented,
      presentationToken: state.sheetToken,
      detent: .medium,
      title: "HarmonyOS Sheet",
      onDismiss: {
        state.sheetPresented = false
      },
      sheetContent: {
        exploreSheetBody(palette: palette, filteredCount: filtered.count)
      }
    ) {
      ArkList(space: 12) {
        // Search & SegmentButton & Chips filter card
        ArkListItem {
          ArkColumn(space: 12, alignItems: .start) {
            ArkSearch(
              value: state.searchQuery,
              placeholder: "Search ArkUI components...",
              onChange: { query in
                state.searchQuery = query
              },
              onSubmit: { submitted in
                state.searchQuery = submitted
              }
            )
            .widthPercent(100)

            ArkSegmentButton(
              options: segmentLabels,
              selectedIndex: state.segmentIndex
            ) { index in
              state.segmentIndex = index
            }
            .widthPercent(100)

            ArkRow(space: 8, alignItems: .center) {
              ForEachChips(palette: palette)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
        }
        .key("explore-filters")

        // Native HarmonyOS Overlay Triggers card
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  "Native Overlays",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)
                ArkText(
                  state.overlayStatus,
                  fontSize: 12,
                  fontColor: palette.fontEmphasize,
                  maxLines: 1
                )
              }
              .widthPercent(100)

              ArkButton(
                "Open Native Sheet",
                type: .capsule,
                buttonStyle: .emphasized
              ) {
                state.sheetToken += 1
                state.sheetPresented = true
                state.overlayStatus = "Sheet Presented"
              }
              .widthPercent(100)
              .height(40)

              ArkRow(space: 10, alignItems: .center) {
                ArkButton(
                  "Alert Dialog",
                  type: .capsule,
                  buttonStyle: .normal
                ) {
                  state.alertToken += 1
                  state.alertPresented = true
                }
                .weight(1)
                .height(38)

                ArkButton(
                  "Action Sheet",
                  type: .capsule,
                  buttonStyle: .normal
                ) {
                  state.actionSheetToken += 1
                  state.actionSheetPresented = true
                }
                .weight(1)
                .height(38)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(16)
        }
        .key("explore-overlays")

        // Reactive Catalog header
        ArkListItem {
          ArkRow(space: 8, alignItems: .center) {
            ArkText(
              "Catalog",
              fontSize: 14,
              fontWeight: .bold,
              fontColor: palette.fontSecondary
            )
            .weight(1)
            ArkText(
              "\(filtered.count) of \(SwiftArkUIGalleryState.catalogItems.count)",
              fontSize: 12,
              fontWeight: .medium,
              fontColor: palette.fontEmphasize
            )
            .padding(horizontal: 10, vertical: 3)
            .backgroundColor(palette.brandSoft)
            .borderRadius(999)
          }
          .widthPercent(100)
          .padding(horizontal: 4, vertical: 2)
        }
        .key("explore-catalog-header")

        // Filtered Catalog list group
        ArkListItemGroup(header: nil, space: 8) {
          if filtered.isEmpty {
            ArkListItem(
              title: "No Matching Items",
              subtitle: "Clear search or filter pills to view all entries"
            )
            .key("explore-empty")
            .backgroundColor(palette.compBackgroundPrimary)
            .borderRadius(16)
          } else {
            ArkUIGroup(
              filtered.map { item in
                ArkListItem(
                  title: item.title,
                  subtitle: item.subtitle,
                  modifier: .empty
                    .backgroundColor(palette.compBackgroundPrimary)
                    .borderRadius(16)
                    .onClick {
                      state.overlayStatus = "Selected: \(item.title)"
                    },
                  leading: {
                    ArkStack(alignContent: .center) {
                      PhosphorIcons.icon(
                        item.icon,
                        size: 20,
                        color: palette.brand,
                        autoMirrorInRTL: item.icon == PhosphorIcons.arrowUpRight,
                        description: item.title
                      )
                    }
                    .padding(8)
                    .backgroundColor(palette.brandSoft)
                    .borderRadius(10)
                  },
                  trailing: {
                    ArkText(
                      item.category,
                      fontSize: 12,
                      fontWeight: .medium,
                      fontColor: palette.fontEmphasize
                    )
                    .padding(horizontal: 10, vertical: 4)
                    .backgroundColor(palette.brandSoft)
                    .borderRadius(999)
                  }
                )
                .key(item.id)
              }
            )
          }
        }
      }
      .padding(horizontal: 16, vertical: 12)

      ArkAlertDialog(
        isPresented: state.alertPresented,
        presentationToken: state.alertToken,
        title: "Confirm Action",
        message: "This native HarmonyOS AlertDialog is declared in pure Swift and dispatched via SwiftArkUI.",
        confirmLabel: "Confirm",
        dismissLabel: "Cancel",
        isDestructive: false,
        onConfirm: {
          state.alertPresented = false
          state.actionCount += 1
          state.overlayStatus = "Alert Confirmed"
        },
        onDismiss: {
          state.alertPresented = false
          state.overlayStatus = "Alert Cancelled"
        }
      )

      ArkActionSheet(
        isPresented: state.actionSheetPresented,
        presentationToken: state.actionSheetToken,
        title: "Quick Actions",
        message: "Choose a gallery preset action",
        items: ["Increment Counter (+1)", "Toggle Appearance", "Reset Filters"],
        cancelLabel: "Cancel",
        onSelect: { index in
          state.actionSheetPresented = false
          switch index {
          case 0:
            state.actionCount += 1
            state.overlayStatus = "Counter Boosted"
          case 1:
            state.isDarkMode.toggle()
            state.overlayStatus = state.isDarkMode ? "Switched to Dark" : "Switched to Light"
          default:
            state.searchQuery = ""
            state.segmentIndex = 0
            state.selectedChipTags.removeAll()
            state.overlayStatus = "Filters Cleared"
          }
        },
        onDismiss: {
          state.actionSheetPresented = false
        }
      )
    }
  }

  @ArkUIBuilder
  private static func ForEachChips(palette: ArkUIPalette) -> any ArkUIElement {
    ArkUIGroup(
      SwiftArkUIGalleryState.filterTags.map { tag in
        let isActive = state.selectedChipTags.contains(tag)
        return ArkChip(
          label: tag,
          activated: isActive,
          onClick: {
            if state.selectedChipTags.contains(tag) {
              state.selectedChipTags.remove(tag)
            } else {
              state.selectedChipTags.insert(tag)
            }
          }
        )
        .key("chip-\(tag)")
      }
    )
  }

  @ArkUIBuilder
  private static func exploreSheetBody(palette: ArkUIPalette, filteredCount: Int) -> any ArkUIElement {
    ArkColumn(space: 14, alignItems: .start) {
      ArkText(
        "Native ArkUI .bindSheet rendered with live WithTheme tokens and pure Swift state.",
        fontSize: 14,
        fontColor: palette.fontSecondary
      )

      ArkColumn(space: 10, alignItems: .start) {
        ArkRow(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            state.isDarkMode ? PhosphorIcons.moon : PhosphorIcons.sun,
            size: 20,
            color: palette.brand,
            description: "Theme"
          )
          ArkText(
            "Active Theme",
            fontSize: 14,
            fontWeight: .medium,
            fontColor: palette.fontSecondary
          )
          .weight(1)
          ArkText(
            "\(state.selectedPreset.displayName) • \(state.isDarkMode ? "Dark" : "Light")",
            fontSize: 14,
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
            description: "Visible Items"
          )
          ArkText(
            "Filtered Catalog",
            fontSize: 14,
            fontWeight: .medium,
            fontColor: palette.fontSecondary
          )
          .weight(1)
          ArkText(
            "\(filteredCount) items",
            fontSize: 14,
            fontWeight: .bold,
            fontColor: palette.fontEmphasize
          )
        }
        .widthPercent(100)
      }
      .widthPercent(100)
      .padding(14)
      .backgroundColor(palette.compBackgroundPrimary)
      .borderRadius(14)
      .border(width: 1, color: palette.compDivider)

      ArkRow(space: 10, alignItems: .center) {
        ArkButton(
          "Boost (+1)",
          type: .capsule,
          buttonStyle: .emphasized
        ) {
          state.actionCount += 1
          state.overlayStatus = "Sheet Boosted (\(state.actionCount))"
        }
        .weight(1)
        .height(42)

        ArkButton(
          "Done",
          type: .capsule,
          buttonStyle: .normal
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

  // MARK: - Tab 3: Theme

  @ArkUIBuilder
  private static func themeTab(palette: ArkUIPalette) -> any ArkUIElement {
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
              .padding(7)
              .backgroundColor(palette.brandSoft)
              .borderRadius(10)

              ArkColumn(space: 2, alignItems: .start) {
                ArkText(
                  "Appearance",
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
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("theme-appearance")

      // 4 Curated HarmonyOS Presets
      ArkListItemGroup(header: "Color Schemes", space: 8) {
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
                      fontSize: 12,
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

      // Live Token Swatch Preview card
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 10, alignItems: .start) {
            ArkText(
              "Live WithTheme Tokens",
              fontSize: 13,
              fontWeight: .bold,
              fontColor: palette.fontPrimary
            )

            ArkRow(space: 8, alignItems: .center) {
              tokenPill("Brand", bg: palette.brand, fg: palette.fontOnPrimary)
              tokenPill("Confirm", bg: palette.confirm, fg: palette.darkMode ? 0xFF062010 : 0xFFFFFFFF)
              tokenPill("Warn", bg: palette.warning, fg: palette.darkMode ? 0xFF261204 : 0xFFFFFFFF)
              tokenPill("Alert", bg: palette.alert, fg: palette.darkMode ? 0xFF290805 : 0xFFFFFFFF)
            }
            .widthPercent(100)

            ArkProgress(
              value: 72,
              total: 100,
              type: .linear,
              color: palette.brand
            )
            .widthPercent(100)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(12)
      }
      .key("theme-preview")
    }
    .padding(horizontal: 16, vertical: 8)
  }

  @ArkUIBuilder
  private static func tokenPill(_ label: String, bg: UInt32, fg: UInt32) -> any ArkUIElement {
    ArkStack(alignContent: .center) {
      ArkText(label, fontSize: 12, fontWeight: .bold, fontColor: fg)
    }
    .weight(1)
    .padding(vertical: 8)
    .backgroundColor(bg)
    .borderRadius(999)
  }
}

@_cdecl("swift_arkui_app_bootstrap")
public func swiftArkUIAppBootstrap() {
  SwiftArkUIHarmonyHost.registerRoot {
    SwiftArkUIGalleryApp.root()
  }
}
