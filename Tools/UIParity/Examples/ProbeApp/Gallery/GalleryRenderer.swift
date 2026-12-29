import SwiftUI

private struct GalleryInteractiveStageSizeKey: EnvironmentKey {
  static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {
  /// Non-nil only inside `GallerySingleDemoView` when an interactive control category
  /// requires a roomier stage than the 152 × 84 pt chart cell.
  var galleryInteractiveStageSize: CGSize? {
    get { self[GalleryInteractiveStageSizeKey.self] }
    set { self[GalleryInteractiveStageSizeKey.self] = newValue }
  }
}

/// Renders a single genuine SwiftUI control for a gallery specimen without any fake chrome.
struct GallerySpecimenControl: View {
  let specimen: GallerySpecimen
  var toggleBinding: Binding<Bool>?
  var statusBinding: Binding<String>?
  var onActivate: (() -> Void)?

  @State private var toggleValue: Bool

  init(
    specimen: GallerySpecimen,
    toggleBinding: Binding<Bool>? = nil,
    statusBinding: Binding<String>? = nil,
    onActivate: (() -> Void)? = nil
  ) {
    self.specimen = specimen
    self.toggleBinding = toggleBinding
    self.statusBinding = statusBinding
    self.onActivate = onActivate
    self._toggleValue = State(initialValue: specimen.control.initialIsOn ?? false)
  }

  var body: some View {
    applySharedModifiers(to: rawControl)
  }

  @ViewBuilder
  private var rawControl: some View {
    switch specimen.control {
    case .button(let spec):
      applyButtonStyle(spec.style, to: buttonControl(role: spec.role))
    case .toggle(let spec):
      applyToggleStyle(spec.style, to: toggleControl(labelsHidden: spec.labelsHidden))
        .fixedSize()
    case .custom(let spec):
      spec.makeView(status: statusBinding)
    }
  }

  @ViewBuilder
  private func buttonControl(role: GalleryButtonRoleKind?) -> some View {
    if role == .destructive {
      Button(role: .destructive) {
        onActivate?()
      } label: {
        Text(specimen.title)
      }
    } else {
      Button {
        onActivate?()
      } label: {
        Text(specimen.title)
      }
    }
  }

  @ViewBuilder
  private func applyButtonStyle<V: View>(
    _ style: GalleryButtonStyleKind,
    to view: V
  ) -> some View {
    switch style {
    case .automatic:
      view.buttonStyle(.automatic)
    case .bordered:
      view.buttonStyle(.bordered)
    case .borderedProminent:
      view.buttonStyle(.borderedProminent)
    case .borderless:
      view.buttonStyle(.borderless)
    case .plain:
      view.buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private func toggleControl(labelsHidden: Bool) -> some View {
    let toggle = Toggle(isOn: toggleBinding ?? $toggleValue) {
      Text(specimen.title)
    }
    if labelsHidden {
      toggle.labelsHidden()
    } else {
      toggle
    }
  }

  @ViewBuilder
  private func applyToggleStyle<V: View>(
    _ style: GalleryToggleStyleKind,
    to view: V
  ) -> some View {
    switch style {
    case .automatic:
      view.toggleStyle(.automatic)
    case .switch:
      view.toggleStyle(.switch)
    case .checkbox:
      view.galleryCheckboxToggleStyle()
    case .button:
      view.toggleStyle(.button)
    case .buttonBordered:
      view.toggleStyle(.button).buttonStyle(.bordered)
    case .buttonBorderedProminent:
      view.toggleStyle(.button).buttonStyle(.borderedProminent)
    }
  }

  @ViewBuilder
  private func applySharedModifiers<V: View>(to view: V) -> some View {
    let sized = view.controlSize(specimen.controlSize.swiftUIValue)
    let tinted = applyTint(to: sized)
    tinted.disabled(!specimen.isEnabled)
  }

  @ViewBuilder
  private func applyTint<V: View>(to view: V) -> some View {
    if let tint = specimen.tint {
      view.tint(tint.color)
    } else {
      view
    }
  }
}

/// Fixed 304 × 672 pt (2 × 8 grid, 152 × 84 pt cells) pure canvas with zero label overlays.
struct GalleryChart: View {
  let page: GalleryPage
  var collapseAccessibility = true

  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<GalleryLayout.rows, id: \.self) { row in
        HStack(spacing: 0) {
          ForEach(0..<GalleryLayout.columns, id: \.self) { column in
            cellView(row: row, column: column)
              .frame(
                width: GalleryLayout.cellSize.width,
                height: GalleryLayout.cellSize.height,
                alignment: .center
              )
          }
        }
      }
    }
    .fixedSize()
    .background(page.appearance.canvasBackground)
    .environment(\.colorScheme, page.appearance.colorScheme)
    .galleryAccessibilityLocator(
      label: "UI Parity gallery chart \(page.id)",
      identifier: page.accessibilityIdentifier
    )
  }

  @ViewBuilder
  private func cellView(row: Int, column: Int) -> some View {
    if let placed = page.cell(row: row, column: column) {
      GallerySpecimenControl(specimen: placed.specimen)
    } else {
      Color.clear
    }
  }
}

/// Fixed 152 × 84 pt single-specimen capture canvas with centered genuine control and zero overlays.
struct GallerySingleSpecimenCanvas: View {
  let specimen: GallerySpecimen
  let appearance: GalleryAppearance
  var collapseAccessibility = true

  var body: some View {
    ZStack {
      appearance.canvasBackground
      GallerySpecimenControl(specimen: specimen)
    }
    .frame(
      width: GalleryLayout.cellSize.width,
      height: GalleryLayout.cellSize.height,
      alignment: .center
    )
    .fixedSize()
    .environment(\.colorScheme, appearance.colorScheme)
    .galleryAccessibilityLocator(
      label: "UI Parity gallery specimen \(specimen.id)",
      identifier: "gallery-specimen-\(specimen.id)-\(appearance.rawValue)"
    )
  }
}

private extension View {
  /// Transparent, non-hit-testing independent accessibility bounds locator.
  /// Keeps child controls independently operable while exposing exact chart bounds
  /// even when cells host UIKit-backed text inputs (`UITextField` / `UITextView`).
  func galleryAccessibilityLocator(label: String, identifier: String) -> some View {
    overlay {
      Color.clear
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
  }
}

/// Standalone interactive single-state demo opened by stable ID.
/// Keeps the 152 × 84 pt control stage clean while displaying metadata and live state outside it.
struct GallerySingleDemoView: View {
  enum InteractionEventKind: String, Equatable, Sendable {
    case initial
    case change
    case reset
  }

  struct InteractionSnapshot: Equatable, Sendable {
    let specimenID: String
    let appearance: GalleryAppearance
    let controlKind: String
    let isEnabled: Bool
    let event: InteractionEventKind
    let visibleStatus: String
    let activationCount: Int
    let callbackCount: Int
    let toggleValue: Bool?
    let resetCount: Int
  }

  private struct ObservedDemoValues: Equatable {
    let toggleValue: Bool
    let liveStatus: String
    let resetToken: Int
  }

  let specimenID: String
  let specimen: GallerySpecimen?
  let appearance: GalleryAppearance
  let onInteractionChange: ((InteractionSnapshot) -> Void)?

  @State private var activationCount = 0
  @State private var currentToggleValue: Bool
  @State private var liveStatus: String
  @State private var resetToken = 0
  @State private var callbackCount = 0
  @State private var lastObservedResetToken = 0
  @State private var didEmitInitial = false

  init(
    specimen: GallerySpecimen,
    appearance: GalleryAppearance = .light,
    onInteractionChange: ((InteractionSnapshot) -> Void)? = nil
  ) {
    self.specimenID = specimen.id
    self.specimen = specimen
    self.appearance = appearance
    self.onInteractionChange = onInteractionChange
    self._currentToggleValue = State(initialValue: specimen.control.initialIsOn ?? false)
    self._liveStatus = State(initialValue: specimen.control.initialValueDescription ?? "")
  }

  init(
    specimenID: String,
    appearance: GalleryAppearance = .light,
    onInteractionChange: ((InteractionSnapshot) -> Void)? = nil
  ) {
    let resolved = GalleryCatalog.specimen(id: specimenID)
    self.specimenID = specimenID
    self.specimen = resolved
    self.appearance = appearance
    self.onInteractionChange = onInteractionChange
    self._currentToggleValue = State(initialValue: resolved?.control.initialIsOn ?? false)
    self._liveStatus = State(initialValue: resolved?.control.initialValueDescription ?? "")
  }

  static func initialInteractionSnapshot(
    for specimen: GallerySpecimen,
    appearance: GalleryAppearance
  ) -> InteractionSnapshot {
    let initialToggle = specimen.control.initialIsOn ?? false
    let initialStatus = specimen.control.initialValueDescription ?? ""
    return makeInteractionSnapshot(
      event: .initial,
      for: specimen,
      appearance: appearance,
      activationCount: 0,
      callbackCount: 0,
      toggleValue: initialToggle,
      liveStatus: initialStatus,
      resetCount: 0
    )
  }

  private static let tabViewInteractiveStageSize = CGSize(width: 320, height: 180)

  private static func interactiveStageSize(for specimen: GallerySpecimen) -> CGSize? {
    specimen.control.controlKind == "tabView" ? tabViewInteractiveStageSize : nil
  }

  var body: some View {
    if let specimen {
      let observedValues = ObservedDemoValues(
        toggleValue: currentToggleValue,
        liveStatus: liveStatus,
        resetToken: resetToken
      )
      let interactiveStageSize = Self.interactiveStageSize(for: specimen)
      let stageSize = interactiveStageSize ?? GalleryLayout.cellSize
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          Text(specimen.id)
            .font(.system(size: 14, design: .monospaced))
          Text(specimen.summary)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }

        // Measured stage: exact 152 × 84 pt pure canvas by default; expanded only for
        // interactive controls (such as TabView) that need roomier standalone bounds.
        ZStack {
          appearance.canvasBackground
          GallerySpecimenControl(
            specimen: specimen,
            toggleBinding: $currentToggleValue,
            statusBinding: $liveStatus,
            onActivate: {
              let nextActivationCount = activationCount + 1
              activationCount = nextActivationCount
              if onInteractionChange != nil {
                let nextCallbackCount = callbackCount + 1
                callbackCount = nextCallbackCount
                emit(
                  .change,
                  for: specimen,
                  activationCount: nextActivationCount,
                  callbackCount: nextCallbackCount,
                  toggleValue: currentToggleValue,
                  liveStatus: liveStatus,
                  resetCount: resetToken
                )
              }
            }
          )
          .id("\(specimen.id)-\(resetToken)")
        }
        .frame(
          width: stageSize.width,
          height: stageSize.height,
          alignment: .center
        )
        .environment(\.colorScheme, appearance.colorScheme)
        .environment(\.galleryInteractiveStageSize, interactiveStageSize)
        .accessibilityIdentifier("gallery-demo-\(specimen.id)")
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.gray.opacity(0.12))

        HStack {
          Text(interactionStatus(for: specimen))
            .font(.body)
            .monospacedDigit()
          Spacer()
          Button("Reset") {
            activationCount = 0
            currentToggleValue = specimen.control.initialIsOn ?? false
            liveStatus = specimen.control.initialValueDescription ?? ""
            resetToken += 1
          }
          .buttonStyle(.bordered)
        }

        Divider()

        VStack(alignment: .leading, spacing: 6) {
          metadataRow("Platform", specimen.platform.rawValue)
          metadataRow("Category", specimen.category.rawValue)
          metadataRow("Appearance", "\(appearance.rawValue) (\(appearance.backgroundHex))")
          metadataRow("Control", "\(specimen.control.controlKind) · \(specimen.control.styleName)")
          metadataRow("Variant / State", "\(specimen.variant) · \(specimen.state)")
          metadataRow("Control Size", specimen.controlSize.rawValue)
          metadataRow("Enabled", specimen.isEnabled ? "true" : "false")
          if let role = specimen.control.roleName {
            metadataRow("Role", role)
          }
          if let tint = specimen.tint {
            metadataRow("Tint", tint.rawValue)
          }
          if let initialIsOn = specimen.control.initialIsOn {
            metadataRow("Initial Toggle", initialIsOn ? "on" : "off")
          }
          if let labelsHidden = specimen.control.labelsHidden {
            metadataRow("Labels Hidden", labelsHidden ? "true" : "false")
          }
          if !specimen.planIDs.isEmpty {
            metadataRow("Plan IDs", specimen.planIDs.joined(separator: ", "))
          }
        }
        .font(.caption)
      }
      .padding()
      .onAppear {
        guard onInteractionChange != nil, !didEmitInitial else { return }
        didEmitInitial = true
        emit(
          .initial,
          for: specimen,
          activationCount: activationCount,
          callbackCount: callbackCount,
          toggleValue: currentToggleValue,
          liveStatus: liveStatus,
          resetCount: resetToken
        )
      }
      .onChange(of: observedValues) { next in
        guard onInteractionChange != nil else { return }
        if next.resetToken != lastObservedResetToken {
          lastObservedResetToken = next.resetToken
          emit(
            .reset,
            for: specimen,
            activationCount: activationCount,
            callbackCount: callbackCount,
            toggleValue: next.toggleValue,
            liveStatus: next.liveStatus,
            resetCount: next.resetToken
          )
        } else {
          let nextCallbackCount = callbackCount + 1
          callbackCount = nextCallbackCount
          emit(
            .change,
            for: specimen,
            activationCount: activationCount,
            callbackCount: nextCallbackCount,
            toggleValue: next.toggleValue,
            liveStatus: next.liveStatus,
            resetCount: next.resetToken
          )
        }
      }
    } else {
      VStack(spacing: 8) {
        Text("Unknown gallery specimen")
          .font(.headline)
        Text(specimenID)
          .font(.system(size: 13, design: .monospaced))
          .foregroundStyle(.secondary)
      }
      .padding()
    }
  }

  private func emit(
    _ event: InteractionEventKind,
    for specimen: GallerySpecimen,
    activationCount: Int,
    callbackCount: Int,
    toggleValue: Bool,
    liveStatus: String,
    resetCount: Int
  ) {
    guard let onInteractionChange else { return }
    onInteractionChange(
      Self.makeInteractionSnapshot(
        event: event,
        for: specimen,
        appearance: appearance,
        activationCount: activationCount,
        callbackCount: callbackCount,
        toggleValue: toggleValue,
        liveStatus: liveStatus,
        resetCount: resetCount
      )
    )
  }

  private static func makeInteractionSnapshot(
    event: InteractionEventKind,
    for specimen: GallerySpecimen,
    appearance: GalleryAppearance,
    activationCount: Int,
    callbackCount: Int,
    toggleValue: Bool,
    liveStatus: String,
    resetCount: Int
  ) -> InteractionSnapshot {
    let visibleStatus = sanitizedVisibleStatus(
      for: specimen,
      activationCount: activationCount,
      toggleValue: toggleValue,
      liveStatus: liveStatus
    )
    let reportedToggle: Bool? = specimen.control.initialIsOn == nil ? nil : toggleValue
    return InteractionSnapshot(
      specimenID: specimen.id,
      appearance: appearance,
      controlKind: specimen.control.controlKind,
      isEnabled: specimen.isEnabled,
      event: event,
      visibleStatus: visibleStatus,
      activationCount: activationCount,
      callbackCount: callbackCount,
      toggleValue: reportedToggle,
      resetCount: resetCount
    )
  }

  private func interactionStatus(for specimen: GallerySpecimen) -> String {
    if !specimen.isEnabled {
      if let initial = specimen.control.initialIsOn {
        return "Disabled · \(initial ? "On" : "Off")"
      }
      if !liveStatus.isEmpty {
        return "Disabled · \(liveStatus)"
      }
      return "Disabled"
    }
    switch specimen.control {
    case .button:
      return "Activations: \(activationCount)"
    case .toggle:
      return "Value: \(currentToggleValue ? "On" : "Off")"
    case .custom:
      return liveStatus.isEmpty ? "Interactive" : liveStatus
    }
  }

  private static func sanitizedVisibleStatus(
    for specimen: GallerySpecimen,
    activationCount: Int,
    toggleValue: Bool,
    liveStatus: String
  ) -> String {
    if !specimen.isEnabled {
      if let initial = specimen.control.initialIsOn {
        return "Disabled · \(initial ? "On" : "Off")"
      }
      if !liveStatus.isEmpty {
        return "Disabled · \(sanitizedCustomStatus(for: specimen, rawStatus: liveStatus))"
      }
      return "Disabled"
    }
    switch specimen.control {
    case .button:
      return "Activations: \(activationCount)"
    case .toggle:
      return "Value: \(toggleValue ? "On" : "Off")"
    case .custom:
      let sanitized = sanitizedCustomStatus(for: specimen, rawStatus: liveStatus)
      return sanitized.isEmpty ? "Interactive" : sanitized
    }
  }

  private static func sanitizedCustomStatus(
    for specimen: GallerySpecimen,
    rawStatus: String
  ) -> String {
    let cleaned = sanitizePlainLine(rawStatus)
    switch specimen.control.controlKind {
    case "secureField":
      if cleaned == "Masked: empty" {
        return cleaned
      }
      if cleaned.hasPrefix("Masked: "), cleaned.hasSuffix(" chars") {
        let countSlice = cleaned.dropFirst("Masked: ".count).dropLast(" chars".count)
        if !countSlice.isEmpty && countSlice.allSatisfy({ $0.isASCII && $0.isNumber }) {
          return cleaned
        }
      }
      return "Masked: [redacted]"

    case "textField":
      if cleaned.isEmpty || cleaned == "Empty" {
        return "Empty"
      }
      if cleaned.hasSuffix(")"),
        let openParen = cleaned.lastIndex(of: "(")
      {
        let start = cleaned.index(after: openParen)
        let end = cleaned.index(before: cleaned.endIndex)
        if start < end {
          let digits = cleaned[start..<end]
          if digits.allSatisfy({ $0.isASCII && $0.isNumber }) {
            return "Text: [redacted] (\(digits) chars)"
          }
        }
      }
      return "Text: [redacted]"

    case "textEditor":
      if cleaned.isEmpty || cleaned == "Empty" {
        return "Empty"
      }
      if isSafeTextEditorSummary(cleaned) {
        return cleaned
      }
      return "TextEditor: [redacted]"

    default:
      if specimen.category == .textInputs && specimen.control.controlKind != "readOnlyText" {
        return "[redacted]"
      }
      return cleaned
    }
  }

  private static func isSafeTextEditorSummary(_ value: String) -> Bool {
    guard value.hasSuffix(" chars") else { return false }
    let body = value.dropLast(" chars".count)
    guard let lineEnd = body.firstIndex(of: "L") else { return false }
    let lineDigits = body[..<lineEnd]
    let rest = body[body.index(after: lineEnd)...]
    guard !lineDigits.isEmpty,
      lineDigits.allSatisfy({ $0.isASCII && $0.isNumber }),
      rest.hasPrefix(" · ")
    else { return false }
    let charDigits = rest.dropFirst(" · ".count)
    return !charDigits.isEmpty && charDigits.allSatisfy({ $0.isASCII && $0.isNumber })
  }

  private static func sanitizePlainLine(_ text: String) -> String {
    var result = ""
    var scalarCount = 0
    for scalar in text.unicodeScalars {
      if scalarCount >= 160 { break }
      if scalar.value < 0x20 || scalar.value == 0x7F {
        result.append(" ")
      } else {
        result.unicodeScalars.append(scalar)
      }
      scalarCount += 1
    }
    return result
  }

  private func metadataRow(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label)
        .foregroundStyle(.secondary)
      Spacer()
      Text(value)
        .font(.system(size: 11, design: .monospaced))
    }
  }
}
