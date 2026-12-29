import Foundation
import SwiftUI

/// Choices group: genuine SwiftUI Picker (segmented, menu, inline, desktop radioGroup) and compact
/// DatePicker specimens for Desktop and Mobile using the shared API subset and host platform adapters.
enum GalleryChoicesGroup: GalleryGroup {
  static let groupID = "choices"

  static let templates: [GalleryPageTemplate] = [
    page("desktop-choices", "Desktop Choices", .desktop, makeDesktopSpecimens()),
    page("mobile-choices", "Mobile Choices", .mobile, makeMobileSpecimens()),
    page("desktop-choices-interactive", "Desktop Choices Interactive", .desktop, makeDesktopInteractiveSpecimens()),
    page("mobile-choices-interactive", "Mobile Choices Interactive", .mobile, makeMobileInteractiveSpecimens()),
  ]

  // MARK: - Composable Presets

  private static let desktopViewModes = ["Icon", "List", "Grid"]
  private static let desktopInteractiveViewModes = ["Icons", "List", "Columns"]
  private static let themeModes = ["Light", "Dark"]
  private static let desktopAppearances = ["System", "Light", "Dark"]
  private static let desktopFullAppearances = ["System", "Light", "Dark", "High Contrast"]
  private static let desktopDensities = ["Compact", "Medium", "Comfortable"]
  private static let desktopProfiles = ["Efficiency", "Balanced", "High Performance"]
  private static let mobileModes = ["Std", "Pro", "Max"]
  private static let mobileInteractiveModes = ["Std", "Pro", "Custom"]
  private static let mobileChannels = ["Alpha", "Beta", "Stable"]

  private static let midYearDate = fixedDate(2026, 6, 15, 9, 30)
  private static let yearEndDate = fixedDate(2026, 12, 29, 18, 45)
  private static let juneRange = fixedDate(2026, 6, 1, 0, 0)...fixedDate(2026, 6, 30, 23, 59)
  private static let yearRange = fixedDate(2026, 1, 1, 0, 0)...fixedDate(2026, 12, 31, 23, 59)

  // MARK: - Preserved Matrices (16 specimens each)

  private static func makeDesktopSpecimens() -> [GallerySpecimen] {
    let pickers = ["desktop/pickers/all-styles/default"]
    return pickerTriplet(.desktop, style: .segmented, title: "View", options: desktopViewModes, firstPlanIDs: pickers)
      + [
        picker(.desktop, "picker.segmented.disabled", style: .segmented, state: "disabled", title: "View", summary: "Disabled desktop segmented picker on List", options: desktopViewModes, initial: "List", isEnabled: false),
        picker(.desktop, "picker.segmented.small", style: .segmented, state: "small", title: "Theme", summary: "Small two-option desktop segmented picker on Dark", options: themeModes, initial: "Dark", controlSize: .small),
      ]
      + pickerTriplet(.desktop, style: .menu, title: "Appearance", options: desktopAppearances, lastTitle: "Mode", lastLabelsHidden: false, firstPlanIDs: pickers)
      + [
        picker(.desktop, "picker.menu.disabled", style: .menu, state: "disabled", title: "Appearance", summary: "Disabled desktop menu picker trigger on System", options: desktopAppearances, initial: "System", isEnabled: false),
      ]
      + pickerTriplet(.desktop, style: .inline, title: "Density", options: desktopDensities, midPlanIDs: pickers)
      + [
        picker(.desktop, "picker.inline.disabled", style: .inline, state: "disabled", title: "Density", summary: "Disabled desktop inline picker on Medium", options: desktopDensities, initial: "Medium", isEnabled: false),
        datePicker(.desktop, "datePicker.date.default", components: .date, state: "midYear", title: "Date", summary: "Compact desktop date picker at 2026-06-15 (closed trigger)", initial: midYearDate, range: juneRange),
        datePicker(.desktop, "datePicker.time.default", components: .hourAndMinute, state: "morning", title: "Time", summary: "Compact desktop time picker at 09:30", initial: midYearDate),
        datePicker(.desktop, "datePicker.date.disabled", components: .date, state: "disabled", title: "Date", summary: "Disabled compact desktop date picker at 2026-12-29", initial: yearEndDate, range: yearRange, isEnabled: false),
      ]
  }

  private static func makeMobileSpecimens() -> [GallerySpecimen] {
    let pickers = ["mobile/catalog/pickers/stage/default"]
    let datePlan = ["mobile/catalog/date-picker/stage/default"]
    return pickerTriplet(.mobile, style: .segmented, title: "Mode", options: mobileModes, firstPlanIDs: pickers)
      + [
        picker(.mobile, "picker.segmented.disabled", style: .segmented, state: "disabled", title: "Mode", summary: "Disabled mobile segmented picker on Pro", options: mobileModes, initial: "Pro", isEnabled: false),
        picker(.mobile, "picker.segmented.twoOption", style: .segmented, state: "twoOption", title: "Theme", summary: "Blue-tinted two-option mobile segmented picker on Dark", options: themeModes, initial: "Dark", tint: .blue),
      ]
      + pickerTriplet(.mobile, style: .menu, title: "Channel", options: mobileChannels, lastTint: .orange, midPlanIDs: pickers)
      + [
        picker(.mobile, "picker.menu.disabled", style: .menu, state: "disabled", title: "Channel", summary: "Disabled mobile menu picker trigger on Beta", options: mobileChannels, initial: "Beta", isEnabled: false),
      ]
      + pickerTriplet(.mobile, style: .inline, title: "Channel", options: mobileChannels)
      + [
        datePicker(.mobile, "datePicker.date.default", components: .date, state: "midYear", title: "Launch", summary: "Compact mobile date picker at 2026-06-15 (closed trigger)", initial: midYearDate, range: juneRange, planIDs: datePlan),
        datePicker(.mobile, "datePicker.time.default", components: .hourAndMinute, state: "morning", title: "Time", summary: "Compact mobile time picker at 09:30 (closed trigger)", initial: midYearDate, planIDs: datePlan),
        datePicker(.mobile, "datePicker.date.alt", components: .date, state: "yearEnd", title: "Launch", summary: "Green-tinted compact mobile date picker at 2026-12-29", initial: yearEndDate, range: yearRange, tint: .green),
        datePicker(.mobile, "datePicker.date.disabled", components: .date, state: "disabled", title: "Launch", summary: "Disabled compact mobile date picker at 2026-06-15", initial: midYearDate, isEnabled: false),
      ]
  }

  // MARK: - Interactive Choice Demos

  private static func makeDesktopInteractiveSpecimens() -> [GallerySpecimen] {
    [
      picker(.desktop, "picker.segmented.interactive", style: .segmented, state: "selectIndex", title: "View Mode", summary: "Desktop segmented picker (Icons/List/Columns) reporting live index readout and re-entry", options: desktopInteractiveViewModes, initial: "Icons", controlSize: .small, interactive: .init(readoutPrefix: "Index", indexed: true), planIDs: ["desktop/pickers/segmented/select"]),
      picker(.desktop, "picker.menu.interactive", style: .menu, state: "openSelect", title: "Appearance", summary: "Desktop Appearance menu picker (System/Light/Dark/High Contrast) with popup selection and re-entry", options: desktopFullAppearances, initial: "System", interactive: .init(readoutPrefix: "Active", indexed: false), planIDs: ["desktop/pickers/menu/open-and-select"]),
      picker(.desktop, "picker.inline.interactive", style: .inline, state: "selectOption", title: "Density", summary: "Desktop inline picker (Compact/Medium/Comfortable) reporting selection changes and re-entry", options: desktopDensities, initial: "Medium", interactive: .init(readoutPrefix: nil, indexed: false), planIDs: ["desktop/pickers/inline/select"]),
      datePicker(.desktop, "datePicker.date.interactive", components: .date, state: "selectBounds", title: "Date", summary: "Compact desktop DatePicker (June 2026 bounds) reporting live date changes and re-entry", initial: midYearDate, range: juneRange, interactive: true),
      picker(.desktop, "picker.radioGroup.interactive", style: .radioGroup, state: "selectProfile", title: "Profile", summary: "Desktop Profile radio group picker (Efficiency/Balanced/High Performance) reporting selection changes and re-entry", options: desktopProfiles, initial: "Balanced", interactive: .init(readoutPrefix: nil, indexed: false), planIDs: ["desktop/pickers/radio-group/select"]),
    ]
      + pickerTriplet(.desktop, style: .radioGroup, title: "Profile", options: desktopProfiles, midPlanIDs: ["desktop/pickers/all-styles/default"])
      + [
        picker(.desktop, "picker.radioGroup.disabled", style: .radioGroup, state: "disabled", title: "Profile", summary: "Disabled desktop radioGroup picker on Balanced", options: desktopProfiles, initial: "Balanced", isEnabled: false),
      ]
  }

  private static func makeMobileInteractiveSpecimens() -> [GallerySpecimen] {
    let selectPickers = ["mobile/catalog/pickers/controls/select-options"]
    return [
      picker(.mobile, "picker.segmented.interactive", style: .segmented, state: "selectMode", title: "Mode", summary: "Mobile segmented Mode picker (Std/Pro/Custom) reporting live selection and re-entry", options: mobileInteractiveModes, initial: "Std", interactive: .init(readoutPrefix: "Mode", indexed: false), planIDs: selectPickers),
      picker(.mobile, "picker.menu.interactive", style: .menu, state: "selectChannel", title: "Channel", summary: "Mobile Channel menu picker (Alpha/Beta/Stable) with popup selection and re-entry", options: mobileChannels, initial: "Beta", interactive: .init(readoutPrefix: "Channel", indexed: false), planIDs: selectPickers),
      picker(.mobile, "picker.inline.interactive", style: .inline, state: "selectChannel", title: "Channel", summary: "Mobile inline Channel picker (Alpha/Beta/Stable) reporting live selection and re-entry", options: mobileChannels, initial: "Beta", interactive: .init(readoutPrefix: nil, indexed: false), planIDs: selectPickers),
      datePicker(.mobile, "datePicker.date.interactive", components: .date, state: "openSelect", title: "Target Launch", summary: "Compact mobile Target Launch DatePicker (June 2026 bounds) with calendar popover and readout", initial: midYearDate, range: juneRange, interactive: true, planIDs: ["mobile/catalog/date-picker/calendar/open-and-select"]),
      datePicker(.mobile, "datePicker.time.interactive", components: .hourAndMinute, state: "selectTime", title: "Launch Time", summary: "Compact mobile time DatePicker (09:30) reporting live time changes and re-entry", initial: midYearDate, interactive: true),
    ]
  }

  // MARK: - Factories

  private static func page(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ specimens: [GallerySpecimen]) -> GalleryPageTemplate {
    GalleryPageTemplate(slug: slug, title: title, platform: platform, category: .choices, specimens: specimens)
  }

  private static func pickerTriplet(
    _ platform: GalleryPlatform, style: ChoicePickerStyle, title: String, options: [String],
    lastTitle: String? = nil, lastLabelsHidden: Bool = true, lastTint: GalleryTint? = nil,
    firstPlanIDs: [String] = [], midPlanIDs: [String] = []
  ) -> [GallerySpecimen] {
    let prefix = "picker.\(style.rawValue)", surface = style == .menu ? " trigger" : ""
    let slots: [(String, Int, String, Bool, GalleryTint?, [String])] = [
      ("first", 0, title, true, nil, firstPlanIDs),
      ("mid", 1, title, true, nil, midPlanIDs),
      ("last", 2, lastTitle ?? title, lastLabelsHidden, lastTint, []),
    ]
    return slots.map { state, idx, itemTitle, hideLabel, tint, plans in
      let chosen = options[idx], suffixNote = hideLabel ? "" : " (labeled)"
      return picker(
        platform, "\(prefix).\(state)", style: style, state: state, title: itemTitle,
        summary: "\(platform.title) \(style.rawValue) picker\(surface)\(suffixNote) selecting \(chosen)",
        options: options, initial: chosen, labelsHidden: hideLabel, tint: tint, planIDs: plans
      )
    }
  }

  private static func picker(
    _ platform: GalleryPlatform, _ suffix: String, style: ChoicePickerStyle, state: String,
    title: String, summary: String, options: [String], initial: String,
    labelsHidden: Bool = true, controlSize: GalleryControlSize = .regular,
    isEnabled: Bool = true, tint: GalleryTint? = nil,
    interactive: ChoicePickerInteractive? = nil, planIDs: [String] = []
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: "picker", styleName: interactive == nil ? style.rawValue : "\(style.rawValue).live",
      initialValueDescription: ChoicesPickerView.formatSelection(initial, options: options, interactive: interactive, count: nil)
    ) { AnyView(ChoicesPickerView(title: title, options: options, initial: initial, style: style, labelsHidden: labelsHidden, interactive: interactive, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).choices.\(suffix)", platform: platform, category: .choices, variant: "picker.\(style.rawValue)", state: state, title: title, summary: summary, controlSize: controlSize, isEnabled: isEnabled, tint: tint, planIDs: planIDs, control: .custom(spec))
  }

  private static func datePicker(
    _ platform: GalleryPlatform, _ suffix: String, components: ChoiceDateComponents, state: String,
    title: String, summary: String, initial: Date, range: ClosedRange<Date>? = nil,
    isEnabled: Bool = true, tint: GalleryTint? = nil, interactive: Bool = false, planIDs: [String] = []
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: "datePicker", styleName: interactive ? "compact.\(components.rawValue).live" : "compact.\(components.rawValue)",
      initialValueDescription: ChoicesDatePickerView.formatDate(initial, components: components, count: nil)
    ) { AnyView(ChoicesDatePickerView(title: title, initialDate: initial, range: range, components: components, interactive: interactive, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).choices.\(suffix)", platform: platform, category: .choices, variant: "datePicker.\(components.rawValue)", state: state, title: title, summary: summary, isEnabled: isEnabled, tint: tint, planIDs: planIDs, control: .custom(spec))
  }

  private static func fixedDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))
      ?? Date(timeIntervalSinceReferenceDate: 0)
  }
}

// MARK: - Stateful Choice Views

private enum ChoicePickerStyle: String, Sendable { case segmented, menu, inline, radioGroup }
private enum ChoiceDateComponents: String, Sendable { case date, hourAndMinute }
private struct ChoicePickerInteractive: Sendable { let readoutPrefix: String?; let indexed: Bool }

private struct ChoicesPickerView: View {
  let title: String, options: [String], style: ChoicePickerStyle, labelsHidden: Bool
  let interactive: ChoicePickerInteractive?, status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var selection: String
  @State private var changeCount = 0

  nonisolated init(
    title: String, options: [String], initial: String, style: ChoicePickerStyle,
    labelsHidden: Bool, interactive: ChoicePickerInteractive?, status: Binding<String>?
  ) {
    self.title = title; self.options = options; self.style = style
    self.labelsHidden = labelsHidden; self.interactive = interactive; self.status = status
    self._selection = State(initialValue: initial)
  }

  private var selectionBinding: Binding<String> {
    guard let status else { return $selection }
    let selB = $selection, cntB = $changeCount, opts = options, mode = interactive, enabled = isEnabled
    return Binding(
      get: { selB.wrappedValue },
      set: { next in
        guard enabled, next != selB.wrappedValue else { return }
        selB.wrappedValue = next
        var count: Int?
        if mode != nil { let c = cntB.wrappedValue + 1; cntB.wrappedValue = c; count = c }
        status.wrappedValue = Self.formatSelection(next, options: opts, interactive: mode, count: count)
      }
    )
  }

  var body: some View {
    let control = styledPicker(
      Picker(selection: selectionBinding) {
        ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
      } label: { Text(verbatim: title) }
    )
    if let prefix = interactive?.readoutPrefix {
      let idx = options.firstIndex(of: selection) ?? 0
      let readout = (interactive?.indexed == true) ? "\(prefix): \(idx) · \(selection)" : "\(prefix): \(selection)"
      VStack(spacing: 5) {
        control
        Text(verbatim: readout).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
      }
    } else {
      control
    }
  }

  @ViewBuilder
  private func styledPicker<V: View>(_ picker: V) -> some View {
    switch style {
    case .segmented:
      applyLabelVisibility(picker.pickerStyle(.segmented)).padding(.horizontal, interactive == nil ? 8 : 4)
    case .menu:
      applyLabelVisibility(picker.pickerStyle(.menu)).padding(.horizontal, 8)
    case .inline:
      applyLabelVisibility(picker.pickerStyle(.inline)).frame(maxWidth: 140, maxHeight: 80).clipped()
    case .radioGroup:
      applyLabelVisibility(picker.galleryRadioGroupPickerStyle()).frame(maxWidth: 146, maxHeight: 80).clipped()
    }
  }

  @ViewBuilder
  private func applyLabelVisibility<V: View>(_ view: V) -> some View {
    if labelsHidden { view.labelsHidden() } else { view }
  }

  nonisolated static func formatSelection(
    _ value: String, options: [String], interactive: ChoicePickerInteractive?, count: Int?
  ) -> String {
    let base: String
    if interactive?.indexed == true, let idx = options.firstIndex(of: value) {
      base = "Selected: \(value) [\(idx)]"
    } else {
      base = "Selected: \(value)"
    }
    return count.map { "\(base) (#\($0))" } ?? base
  }
}

private struct ChoicesDatePickerView: View {
  let title: String, range: ClosedRange<Date>?, components: ChoiceDateComponents
  let interactive: Bool, status: Binding<String>?
  @State private var date: Date
  @State private var changeCount = 0

  nonisolated init(
    title: String, initialDate: Date, range: ClosedRange<Date>?,
    components: ChoiceDateComponents, interactive: Bool, status: Binding<String>?
  ) {
    self.title = title; self.range = range; self.components = components
    self.interactive = interactive; self.status = status
    self._date = State(initialValue: initialDate)
  }

  private var dateBinding: Binding<Date> {
    guard let status else { return $date }
    let dateB = $date, cntB = $changeCount, comps = components, track = interactive
    return Binding(
      get: { dateB.wrappedValue },
      set: { next in
        guard next != dateB.wrappedValue else { return }
        dateB.wrappedValue = next
        var count: Int?
        if track { let c = cntB.wrappedValue + 1; cntB.wrappedValue = c; count = c }
        status.wrappedValue = Self.formatDate(next, components: comps, count: count)
      }
    )
  }

  var body: some View {
    let picker = datePickerBody(dateBinding).datePickerStyle(.compact).labelsHidden().fixedSize()
    if interactive {
      VStack(spacing: 4) {
        picker
        Text(verbatim: Self.formatShort(date, components: components))
          .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
      }
    } else {
      picker
    }
  }

  @ViewBuilder
  private func datePickerBody(_ binding: Binding<Date>) -> some View {
    let displayed: DatePickerComponents = components == .date ? .date : .hourAndMinute
    if let range {
      DatePicker(selection: binding, in: range, displayedComponents: displayed) { Text(verbatim: title) }
    } else {
      DatePicker(selection: binding, displayedComponents: displayed) { Text(verbatim: title) }
    }
  }

  nonisolated static func formatDate(_ date: Date, components: ChoiceDateComponents, count: Int?) -> String {
    let base = "\(components == .date ? "Date" : "Time"): \(formatShort(date, components: components))"
    return count.map { "\(base) (#\($0))" } ?? base
  }

  nonisolated static func formatShort(_ date: Date, components: ChoiceDateComponents) -> String {
    let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    switch components {
    case .date:
      return "\(parts.year ?? 2026)-\(pad2(parts.month ?? 1))-\(pad2(parts.day ?? 1))"
    case .hourAndMinute:
      return "\(pad2(parts.hour ?? 0)):\(pad2(parts.minute ?? 0))"
    }
  }

  nonisolated private static func pad2(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
}
