import SwiftUI

/// Interactive button event specimens for Desktop and Mobile, grounded in
/// DesktopUIGallery (`ButtonsGalleryView`) and MobileUIGallery (`ComponentDetailView`).
/// Mobile button inspector specimens live in `ButtonInspector.swift`.
enum GalleryButtonEventsGroup: GalleryGroup {
  static let groupID = "buttons"

  static let templates: [GalleryPageTemplate] = [
    desktopButtonsEventsTemplate,
    mobileButtonsInspectorTemplate,
  ]

  // MARK: - Desktop Button Events

  private static let desktopButtonsEventsTemplate = GalleryPageTemplate(
    slug: "desktop-buttons-events",
    title: "Desktop Button Events",
    platform: .desktop,
    category: .buttons,
    specimens: [
      specimen(
        "desktop.buttons.customPill.interactive",
        platform: .desktop,
        controlKind: "button",
        styleName: "customPill",
        variant: "customPill",
        state: "interactive",
        title: "Custom Style",
        summary: "Custom PillAccentButtonStyle indigo capsule button with live press scaling (0.96x) and opacity (0.72)",
        initialValueDescription: "State: resting · Taps: 0",
        planIDs: ["desktop/buttons/custom-pill/pressed"]
      ) { status in
        AnyView(DesktopCustomPillButtonView(status: status))
      },
      specimen(
        "desktop.buttons.customPill.disabled",
        platform: .desktop,
        controlKind: "button",
        styleName: "customPill",
        variant: "customPill",
        state: "disabled",
        title: "Custom Style",
        summary: "Disabled custom PillAccentButtonStyle indigo capsule button",
        isEnabled: false,
        initialValueDescription: "State: resting · Taps: 0"
      ) { status in
        AnyView(DesktopCustomPillButtonView(status: status))
      },
      specimen(
        "desktop.buttons.save.shortcutTooltip",
        platform: .desktop,
        controlKind: "button",
        styleName: "borderedProminent.shortcut",
        variant: "saveShortcut",
        state: "interactive",
        title: "Save (⌘S)",
        summary: "Prominent Save button with Cmd+S keyboardShortcut, .help tooltip, and live hover/action callbacks",
        initialValueDescription: "Save: idle · Hover: off",
        planIDs: [
          "desktop/buttons/save-button/hover-tooltip",
          "desktop/buttons/save-button/keyboard-shortcut",
        ]
      ) { status in
        AnyView(DesktopSaveShortcutButtonView(status: status))
      },
      specimen(
        "desktop.buttons.cancel.enabled",
        platform: .desktop,
        controlKind: "button",
        styleName: "bordered",
        roleName: "cancel",
        variant: "cancel.bordered",
        state: "enabled",
        title: "Cancel",
        summary: "Bordered desktop button with cancel role and live activation callback",
        initialValueDescription: "Cancel: idle",
        planIDs: ["desktop/buttons/standard-styles/default"]
      ) { status in
        AnyView(DesktopCancelRoleButtonView(status: status))
      },
      specimen(
        "desktop.buttons.controlGroup.format",
        platform: .desktop,
        controlKind: "controlGroup",
        styleName: "format",
        variant: "controlGroup.format",
        state: "interactive",
        title: "Format",
        summary: "Desktop ControlGroup with Bold, Italic, and Underline buttons reporting live segment callbacks",
        initialValueDescription: "ControlGroup: none",
        planIDs: ["desktop/buttons/control-group/tap-segment"]
      ) { status in
        AnyView(DesktopControlGroupFormatView(status: status))
      },
      specimen(
        "desktop.buttons.controlGroup.disabled",
        platform: .desktop,
        controlKind: "controlGroup",
        styleName: "format",
        variant: "controlGroup.format",
        state: "disabled",
        title: "Format",
        summary: "Disabled desktop ControlGroup with Bold, Italic, and Underline buttons",
        isEnabled: false,
        initialValueDescription: "ControlGroup: none"
      ) { status in
        AnyView(DesktopControlGroupFormatView(status: status))
      },
    ]
  )

  static func specimen(
    _ id: String,
    platform: GalleryPlatform,
    controlKind: String,
    styleName: String,
    roleName: String? = nil,
    variant: String,
    state: String,
    title: String,
    summary: String,
    controlSize: GalleryControlSize = .regular,
    isEnabled: Bool = true,
    tint: GalleryTint? = nil,
    initialValueDescription: String? = nil,
    planIDs: [String] = [],
    makeView: @escaping @Sendable (Binding<String>?) -> AnyView
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: controlKind,
      styleName: styleName,
      roleName: roleName,
      initialValueDescription: initialValueDescription,
      makeView: makeView
    )
    return GallerySpecimen(
      id: id,
      platform: platform,
      category: .buttons,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      controlSize: controlSize,
      isEnabled: isEnabled,
      tint: tint,
      planIDs: planIDs,
      control: .custom(spec)
    )
  }
}

// MARK: - Desktop Button Views

private struct PillAccentEventButtonStyle: ButtonStyle {
  let color: Color
  let onPressedChange: (Bool) -> Void

  private struct PillBodyView: View {
    let configuration: Configuration
    let color: Color
    let onPressedChange: (Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      let pressed = isEnabled && configuration.isPressed
      configuration.label
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
          color.opacity(!isEnabled ? 0.42 : (pressed ? 0.72 : 1.0)),
          in: Capsule()
        )
        .scaleEffect(pressed ? 0.96 : 1.0)
        .onChange(of: pressed) { nextPressed in
          onPressedChange(nextPressed)
        }
    }
  }

  func makeBody(configuration: Configuration) -> some View {
    PillBodyView(configuration: configuration, color: color, onPressedChange: onPressedChange)
  }
}

private struct DesktopCustomPillButtonView: View {
  let status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var isPressed = false
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    Button {
      guard isEnabled else { return }
      let nextCount = tapCount + 1
      tapCount = nextCount
      status?.wrappedValue = isPressed
        ? "State: pressed (0.96x · α 0.72) · Taps: \(nextCount)"
        : "State: resting · Taps: \(nextCount)"
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "sparkles")
          .font(.system(size: 12))
        Text("Custom Style")
          .lineLimit(1)
      }
    }
    .buttonStyle(
      PillAccentEventButtonStyle(color: .indigo) { nextPressed in
        guard isEnabled else { return }
        isPressed = nextPressed
        status?.wrappedValue = nextPressed
          ? "State: pressed (0.96x · α 0.72) · Taps: \(tapCount)"
          : "State: resting · Taps: \(tapCount)"
      }
    )
    .fixedSize()
  }
}

private struct DesktopSaveShortcutButtonView: View {
  let status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovered = false
  @State private var saveCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    Button {
      guard isEnabled else { return }
      let nextCount = saveCount + 1
      saveCount = nextCount
      status?.wrappedValue = "Save: triggered (\(nextCount)) · Hover: \(isHovered ? "on" : "off")"
    } label: {
      Text("Save (⌘S)")
        .lineLimit(1)
    }
    .buttonStyle(.borderedProminent)
    .keyboardShortcut(KeyEquivalent("s"), modifiers: .command)
    .help("Save the current document")
    .overlay {
      if isEnabled && isHovered {
        RoundedRectangle(cornerRadius: 7)
          .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 1.5)
          .allowsHitTesting(false)
      }
    }
    .onHover { nextHovered in
      guard isEnabled else { return }
      isHovered = nextHovered
      let savePart = saveCount == 0 ? "idle" : "triggered (\(saveCount))"
      status?.wrappedValue = "Save: \(savePart) · Hover: \(nextHovered ? "on" : "off")"
    }
    .fixedSize()
  }
}

private struct DesktopCancelRoleButtonView: View {
  let status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    Button("Cancel", role: .cancel) {
      guard isEnabled else { return }
      let nextCount = tapCount + 1
      tapCount = nextCount
      status?.wrappedValue = "Cancel: triggered (\(nextCount))"
    }
    .buttonStyle(.bordered)
    .fixedSize()
  }
}

private struct DesktopControlGroupFormatView: View {
  let status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    ControlGroup {
      Button("Bold") { select("Bold") }
      Button("Italic") { select("Italic") }
      Button("Underline") { select("Underline") }
    }
    .controlSize(.mini)
    .padding(.horizontal, 4)
  }

  private func select(_ segment: String) {
    guard isEnabled else { return }
    let nextCount = tapCount + 1
    tapCount = nextCount
    status?.wrappedValue = "ControlGroup: \(segment) (\(nextCount))"
  }
}
