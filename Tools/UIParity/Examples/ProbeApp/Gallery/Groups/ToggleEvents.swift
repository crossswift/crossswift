import SwiftUI

/// Interactive toggle event specimens for Desktop and Mobile, grounded in
/// DesktopUIGallery (`TogglesGalleryView`) and MobileUIGallery (`ComponentDetailView`).
enum GalleryToggleEventsGroup: GalleryGroup {
  static let groupID = "toggles"

  static let templates: [GalleryPageTemplate] = [
    desktopTogglesEventsTemplate,
    mobileTogglesEventsTemplate,
  ]

  // MARK: - Desktop Toggle Events

  private static let desktopTogglesEventsTemplate = GalleryPageTemplate(
    slug: "desktop-toggles-events",
    title: "Desktop Toggle Events",
    platform: .desktop,
    category: .toggles,
    specimens: [
      nativeToggle(
        "desktop.toggles.checkbox.lineNumbers",
        platform: .desktop,
        variant: "checkbox.lineNumbers",
        state: "off",
        title: "Show line numbers",
        summary: "Desktop Show line numbers checkbox toggle starting off",
        style: .checkbox,
        initialIsOn: false,
        controlSize: .small,
        planIDs: ["desktop/toggles/checkbox/toggle-on"]
      ),
      nativeToggle(
        "desktop.toggles.switch.darkSidebar",
        platform: .desktop,
        variant: "switch.darkSidebar",
        state: "off",
        title: "Dark Sidebar",
        summary: "Desktop Dark Sidebar switch toggle starting off",
        style: .switch,
        initialIsOn: false,
        controlSize: .small,
        planIDs: ["desktop/toggles/switch/toggle-on"]
      ),
      nativeToggle(
        "desktop.toggles.switch.orangeTint",
        platform: .desktop,
        variant: "switch.tinted",
        state: "orange.on",
        title: "Orange Tint",
        summary: "Orange-tinted desktop switch toggle starting on",
        style: .switch,
        initialIsOn: true,
        controlSize: .small,
        tint: .orange,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      customToggle(
        "desktop.toggles.button.muteAudio",
        platform: .desktop,
        controlKind: "toggle",
        styleName: "button.symbol",
        variant: "button.symbol",
        state: "mute.off",
        title: "Mute Audio",
        summary: "Desktop .toggleStyle(.button) Mute Audio toggle with SF Symbol starting off",
        initialValueDescription: "Mute Audio: Off",
        planIDs: ["desktop/toggles/button-toggle/toggle-on"]
      ) { status in
        AnyView(
          DesktopSymbolButtonToggleView(
            title: "Mute Audio",
            systemImage: "speaker.slash",
            initialIsOn: false,
            status: status
          )
        )
      },
      customToggle(
        "desktop.toggles.button.pinWindow",
        platform: .desktop,
        controlKind: "toggle",
        styleName: "button.symbol",
        variant: "button.symbol",
        state: "pin.on",
        title: "Pin Window",
        summary: "Desktop .toggleStyle(.button) Pin Window toggle with SF Symbol starting on",
        initialValueDescription: "Pin Window: On",
        planIDs: ["desktop/toggles/all-styles/default"]
      ) { status in
        AnyView(
          DesktopSymbolButtonToggleView(
            title: "Pin Window",
            systemImage: "pin.fill",
            initialIsOn: true,
            status: status
          )
        )
      },
      nativeToggle(
        "desktop.toggles.checkbox.disabledOff",
        platform: .desktop,
        variant: "checkbox.disabled",
        state: "off",
        title: "Disabled Off",
        summary: "Disabled desktop checkbox toggle, off",
        style: .checkbox,
        initialIsOn: false,
        controlSize: .small,
        isEnabled: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      nativeToggle(
        "desktop.toggles.checkbox.disabledOn",
        platform: .desktop,
        variant: "checkbox.disabled",
        state: "on",
        title: "Disabled On",
        summary: "Disabled desktop checkbox toggle, on",
        style: .checkbox,
        initialIsOn: true,
        controlSize: .small,
        isEnabled: false,
        planIDs: ["desktop/toggles/all-styles/default"]
      ),
      customToggle(
        "desktop.toggles.styleSwitcher.interactive",
        platform: .desktop,
        controlKind: "toggle",
        styleName: "styleSwitcher",
        variant: "styleSwitcher",
        state: "interactive",
        title: "Toggle Style",
        summary: "Interactive desktop toggle switching live between Checkbox, Switch, and Button styles",
        initialValueDescription: "Style: Checkbox · Value: Off"
      ) { status in
        AnyView(DesktopToggleStyleSwitcherView(status: status))
      },
    ]
  )

  // MARK: - Mobile Toggle Events

  private static let mobileTogglesEventsTemplate = GalleryPageTemplate(
    slug: "mobile-toggles-events",
    title: "Mobile Toggle Events",
    platform: .mobile,
    category: .toggles,
    specimens: [
      customToggle(
        "mobile.toggles.stage.controls",
        platform: .mobile,
        controlKind: "toggleStage",
        styleName: "notificationsAndButtons",
        variant: "stage.controls",
        state: "interactive",
        title: "Notifications & Pin",
        summary: "Mobile Release Notifications switch (on) paired with bordered Pin Banner and prominent Active button toggles",
        initialValueDescription: "Notifications: On · Pin: Off",
        planIDs: ["mobile/catalog/toggles/controls/toggle-states"]
      ) { status in
        AnyView(MobileToggleStageView(status: status))
      },
      nativeToggle(
        "mobile.toggles.switch.notifications",
        platform: .mobile,
        variant: "switch.notifications",
        state: "on",
        title: "Alerts",
        summary: "Mobile Alerts switch toggle (representing MobileUIGallery Release Notifications) starting on",
        style: .switch,
        initialIsOn: true,
        controlSize: .small,
        planIDs: ["mobile/catalog/toggles/stage/default"]
      ),
      customToggle(
        "mobile.toggles.button.pinBanner",
        platform: .mobile,
        controlKind: "toggle",
        styleName: "buttonBordered.symbol",
        variant: "button.pinBanner",
        state: "off",
        title: "Pin Banner",
        summary: "Mobile bordered .toggleStyle(.button) Pin Banner toggle switching pin symbol on activation",
        initialValueDescription: "Pin Banner: Off",
        planIDs: ["mobile/catalog/toggles/stage/default"]
      ) { status in
        AnyView(
          MobileSymbolButtonToggleView(
            title: "Pin Banner",
            offImage: "pin",
            onImage: "pin.fill",
            prominent: false,
            initialIsOn: false,
            status: status
          )
        )
      },
      customToggle(
        "mobile.toggles.button.activeProminent",
        platform: .mobile,
        controlKind: "toggle",
        styleName: "buttonBorderedProminent.symbol",
        variant: "button.activeProminent",
        state: "on",
        title: "Active",
        summary: "Mobile prominent .toggleStyle(.button) Active toggle with checkmark symbol starting on",
        initialValueDescription: "Active: On",
        planIDs: ["mobile/catalog/toggles/stage/default"]
      ) { status in
        AnyView(
          MobileSymbolButtonToggleView(
            title: "Active",
            offImage: "checkmark.circle",
            onImage: "checkmark.circle.fill",
            prominent: true,
            initialIsOn: true,
            status: status
          )
        )
      },
      customToggle(
        "mobile.toggles.styleSwitcher.interactive",
        platform: .mobile,
        controlKind: "toggle",
        styleName: "styleSwitcher",
        variant: "styleSwitcher",
        state: "interactive",
        title: "Toggle Style",
        summary: "Interactive mobile toggle switching live between Switch, Bordered Button, and Prominent Button styles",
        initialValueDescription: "Style: Switch · Value: On"
      ) { status in
        AnyView(MobileToggleStyleSwitcherView(status: status))
      },
      customToggle(
        "mobile.toggles.inspector.disabledDanger",
        platform: .mobile,
        controlKind: "toggleInspector",
        styleName: "disabledDanger",
        variant: "inspector.disabledDanger",
        state: "interactive",
        title: "Toggle Inspector",
        summary: "Mobile toggle stage with live Danger tint and Disabled (0.55 opacity) inspector switches",
        initialValueDescription: "Tone: Accent · Enabled · Switch: On"
      ) { status in
        AnyView(MobileToggleInspectorView(status: status))
      },
    ]
  )

  // MARK: - Builders

  private static func nativeToggle(
    _ id: String,
    platform: GalleryPlatform,
    variant: String,
    state: String,
    title: String,
    summary: String,
    style: GalleryToggleStyleKind,
    initialIsOn: Bool,
    labelsHidden: Bool = false,
    controlSize: GalleryControlSize = .regular,
    isEnabled: Bool = true,
    tint: GalleryTint? = nil,
    planIDs: [String] = []
  ) -> GallerySpecimen {
    GallerySpecimen(
      id: id,
      platform: platform,
      category: .toggles,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      controlSize: controlSize,
      isEnabled: isEnabled,
      tint: tint,
      planIDs: planIDs,
      control: .toggle(
        GalleryToggleSpec(style: style, initialIsOn: initialIsOn, labelsHidden: labelsHidden)
      )
    )
  }

  private static func customToggle(
    _ id: String,
    platform: GalleryPlatform,
    controlKind: String,
    styleName: String,
    variant: String,
    state: String,
    title: String,
    summary: String,
    isEnabled: Bool = true,
    initialValueDescription: String? = nil,
    planIDs: [String] = [],
    makeView: @escaping @Sendable (Binding<String>?) -> AnyView
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: controlKind,
      styleName: styleName,
      initialValueDescription: initialValueDescription,
      makeView: makeView
    )
    return GallerySpecimen(
      id: id,
      platform: platform,
      category: .toggles,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      isEnabled: isEnabled,
      planIDs: planIDs,
      control: .custom(spec)
    )
  }
}

// MARK: - Desktop Toggle Views

private struct DesktopSymbolButtonToggleView: View {
  let title: String
  let systemImage: String
  let status: Binding<String>?
  @State private var isOn: Bool

  nonisolated init(title: String, systemImage: String, initialIsOn: Bool, status: Binding<String>?) {
    self.title = title
    self.systemImage = systemImage
    self.status = status
    self._isOn = State(initialValue: initialIsOn)
  }

  var body: some View {
    let toggleState = $isOn
    let statusBinding = status
    let labelTitle = title
    let binding = Binding(
      get: { toggleState.wrappedValue },
      set: { nextValue in
        toggleState.wrappedValue = nextValue
        statusBinding?.wrappedValue = "\(labelTitle): \(nextValue ? "On" : "Off")"
      }
    )

    Toggle(isOn: binding) {
      Label(title, systemImage: systemImage)
        .lineLimit(1)
    }
    .toggleStyle(.button)
    .controlSize(.small)
    .fixedSize()
  }
}

private struct DesktopToggleStyleSwitcherView: View {
  private static let styleNames = ["Checkbox", "Switch", "Button"]
  private static let chipTitles = ["Check", "Switch", "Button"]

  let status: Binding<String>?
  @State private var styleIndex = 0
  @State private var isOn = false

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let toggleState = $isOn
    let styleState = $styleIndex
    let statusBinding = status
    let toggleBinding = Binding(
      get: { toggleState.wrappedValue },
      set: { nextValue in
        toggleState.wrappedValue = nextValue
        let styleName = Self.styleNames[styleState.wrappedValue % Self.styleNames.count]
        statusBinding?.wrappedValue = "Style: \(styleName) · Value: \(nextValue ? "On" : "Off")"
      }
    )

    VStack(spacing: 6) {
      HStack(spacing: 4) {
        ForEach(0..<Self.styleNames.count, id: \.self) { idx in
          ToggleChipButton(Self.chipTitles[idx], active: styleIndex == idx, tint: .blue) {
            styleIndex = idx
            status?.wrappedValue =
              "Style: \(Self.styleNames[idx]) · Value: \(isOn ? "On" : "Off")"
          }
        }
      }
      styledToggle(isOn: toggleBinding)
        .controlSize(.small)
        .fixedSize()
    }
    .frame(width: 138)
  }

  @ViewBuilder
  private func styledToggle(isOn: Binding<Bool>) -> some View {
    switch styleIndex % 3 {
    case 0:
      Toggle("Active", isOn: isOn)
        .galleryCheckboxToggleStyle()
    case 1:
      Toggle("Active", isOn: isOn)
        .toggleStyle(.switch)
    default:
      Toggle("Active", isOn: isOn)
        .toggleStyle(.button)
    }
  }
}

// MARK: - Mobile Toggle Views

private struct MobileToggleStageView: View {
  let status: Binding<String>?
  @State private var notificationsOn = true
  @State private var pinBannerOn = false

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let primaryState = $notificationsOn
    let secondaryState = $pinBannerOn
    let statusBinding = status
    let primaryBinding = Binding(
      get: { primaryState.wrappedValue },
      set: { nextPrimary in
        primaryState.wrappedValue = nextPrimary
        statusBinding?.wrappedValue =
          "Notifications: \(nextPrimary ? "On" : "Off") · Pin: \(secondaryState.wrappedValue ? "On" : "Off")"
      }
    )
    let secondaryBinding = Binding(
      get: { secondaryState.wrappedValue },
      set: { nextSecondary in
        secondaryState.wrappedValue = nextSecondary
        statusBinding?.wrappedValue =
          "Notifications: \(primaryState.wrappedValue ? "On" : "Off") · Pin: \(nextSecondary ? "On" : "Off")"
      }
    )

    VStack(spacing: 6) {
      HStack(spacing: 5) {
        Image(systemName: "bell.badge.fill")
          .font(.caption2)
          .foregroundStyle(Color.blue)
        Text("Alerts")
          .font(.system(size: 10.5, weight: .medium))
          .lineLimit(1)
        Spacer(minLength: 2)
        Toggle("Release Notifications", isOn: primaryBinding)
          .toggleStyle(.switch)
          .labelsHidden()
          .controlSize(.mini)
          .fixedSize()
      }

      HStack(spacing: 5) {
        Toggle(isOn: secondaryBinding) {
          Label("Pin Banner", systemImage: pinBannerOn ? "pin.fill" : "pin")
            .font(.system(size: 9.5, weight: .medium))
            .lineLimit(1)
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.mini)
        .fixedSize()

        Toggle(isOn: primaryBinding) {
          Text("Active")
            .font(.system(size: 9.5, weight: .medium))
            .lineLimit(1)
        }
        .toggleStyle(.button)
        .buttonStyle(.borderedProminent)
        .controlSize(.mini)
        .fixedSize()
      }
    }
    .frame(width: 138)
  }
}

private struct MobileSymbolButtonToggleView: View {
  let title: String
  let offImage: String
  let onImage: String
  let prominent: Bool
  let status: Binding<String>?
  @State private var isOn: Bool

  nonisolated init(
    title: String,
    offImage: String,
    onImage: String,
    prominent: Bool,
    initialIsOn: Bool,
    status: Binding<String>?
  ) {
    self.title = title
    self.offImage = offImage
    self.onImage = onImage
    self.prominent = prominent
    self.status = status
    self._isOn = State(initialValue: initialIsOn)
  }

  var body: some View {
    let toggleState = $isOn
    let statusBinding = status
    let labelTitle = title
    let binding = Binding(
      get: { toggleState.wrappedValue },
      set: { nextValue in
        toggleState.wrappedValue = nextValue
        statusBinding?.wrappedValue = "\(labelTitle): \(nextValue ? "On" : "Off")"
      }
    )

    let toggle = Toggle(isOn: binding) {
      Label(title, systemImage: isOn ? onImage : offImage)
        .lineLimit(1)
    }
    .toggleStyle(.button)
    .controlSize(.small)

    Group {
      if prominent {
        toggle.buttonStyle(.borderedProminent)
      } else {
        toggle.buttonStyle(.bordered)
      }
    }
    .fixedSize()
  }
}

private struct MobileToggleStyleSwitcherView: View {
  private static let styleNames = ["Switch", "Bordered", "Prominent"]
  private static let chipTitles = ["Switch", "Border", "Fill"]

  let status: Binding<String>?
  @State private var styleIndex = 0
  @State private var isOn = true

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let toggleState = $isOn
    let styleState = $styleIndex
    let statusBinding = status
    let toggleBinding = Binding(
      get: { toggleState.wrappedValue },
      set: { nextValue in
        toggleState.wrappedValue = nextValue
        let styleName = Self.styleNames[styleState.wrappedValue % Self.styleNames.count]
        statusBinding?.wrappedValue = "Style: \(styleName) · Value: \(nextValue ? "On" : "Off")"
      }
    )

    VStack(spacing: 6) {
      HStack(spacing: 4) {
        ForEach(0..<Self.styleNames.count, id: \.self) { idx in
          ToggleChipButton(Self.chipTitles[idx], active: styleIndex == idx, tint: .blue) {
            styleIndex = idx
            status?.wrappedValue =
              "Style: \(Self.styleNames[idx]) · Value: \(isOn ? "On" : "Off")"
          }
        }
      }
      styledToggle(isOn: toggleBinding)
        .controlSize(.small)
        .fixedSize()
    }
    .frame(width: 138)
  }

  @ViewBuilder
  private func styledToggle(isOn: Binding<Bool>) -> some View {
    switch styleIndex % 3 {
    case 0:
      Toggle("Active", isOn: isOn)
        .toggleStyle(.switch)
    case 1:
      Toggle("Active", isOn: isOn)
        .toggleStyle(.button)
        .buttonStyle(.bordered)
    default:
      Toggle("Active", isOn: isOn)
        .toggleStyle(.button)
        .buttonStyle(.borderedProminent)
    }
  }
}

private struct MobileToggleInspectorView: View {
  let status: Binding<String>?
  @State private var isDanger = false
  @State private var isDisabled = false
  @State private var isOn = true

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let dangerState = $isDanger
    let disabledState = $isDisabled
    let switchState = $isOn
    let statusBinding = status
    let switchBinding = Binding(
      get: { switchState.wrappedValue },
      set: { nextValue in
        guard !disabledState.wrappedValue else { return }
        switchState.wrappedValue = nextValue
        let tone = dangerState.wrappedValue ? "Danger" : "Accent"
        statusBinding?.wrappedValue =
          "Tone: \(tone) · Enabled · Switch: \(nextValue ? "On" : "Off")"
      }
    )

    VStack(spacing: 6) {
      HStack(spacing: 5) {
        ToggleChipButton("Danger", active: isDanger, tint: .red) {
          let nextDanger = !isDanger
          isDanger = nextDanger
          reportState(danger: nextDanger, disabled: isDisabled, isOn: isOn)
        }
        ToggleChipButton("Disabled", active: isDisabled, tint: .gray) {
          let nextDisabled = !isDisabled
          isDisabled = nextDisabled
          reportState(danger: isDanger, disabled: nextDisabled, isOn: isOn)
        }
      }

      Toggle("Alerts", isOn: switchBinding)
        .toggleStyle(.switch)
        .tint(isDanger ? .red : .blue)
        .controlSize(.small)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1.0)
        .fixedSize()
    }
    .frame(width: 138)
  }

  private func reportState(danger: Bool, disabled: Bool, isOn: Bool) {
    let tone = danger ? "Danger" : "Accent"
    let availability = disabled ? "Disabled (0.55)" : "Enabled"
    status?.wrappedValue = "Tone: \(tone) · \(availability) · Switch: \(isOn ? "On" : "Off")"
  }
}

private struct ToggleChipButton: View {
  let title: String
  let active: Bool
  let tint: Color
  let action: () -> Void

  init(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) {
    self.title = title
    self.active = active
    self.tint = tint
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(verbatim: title)
        .font(.system(size: 8.5, weight: .semibold))
        .foregroundStyle(active ? Color.white : tint)
        .lineLimit(1)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(active ? tint : tint.opacity(0.14), in: Capsule())
    }
    .buttonStyle(.plain)
  }
}
