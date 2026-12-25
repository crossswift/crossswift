import SwiftUI

enum CatalogCategory: String, CaseIterable, Identifiable, Sendable {
    case actions
    case selection
    case inputs
    case feedback
    case layout
    case overlays

    var id: String { rawValue }

    var title: String {
        switch self {
        case .actions: "Actions"
        case .selection: "Selection & Pickers"
        case .inputs: "Inputs & Forms"
        case .feedback: "Progress & Feedback"
        case .layout: "Layout & Grids"
        case .overlays: "Overlays & Sheets"
        }
    }

    var systemImage: String {
        switch self {
        case .actions: "hand.tap.fill"
        case .selection: "slider.horizontal.3"
        case .inputs: "character.cursor.ibeam"
        case .feedback: "chart.bar.fill"
        case .layout: "rectangle.grid.2x2.fill"
        case .overlays: "square.stack.3d.up.fill"
        }
    }
}

enum CatalogComponentKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case buttons
    case menus
    case toggles
    case sliders
    case pickers
    case datePicker
    case textFields
    case formControls
    case progress
    case badges
    case cards
    case grids
    case sheets

    var id: String { rawValue }

    var category: CatalogCategory {
        switch self {
        case .buttons, .menus: .actions
        case .toggles, .sliders, .pickers, .datePicker: .selection
        case .textFields, .formControls: .inputs
        case .progress, .badges: .feedback
        case .cards, .grids: .layout
        case .sheets: .overlays
        }
    }

    var title: String {
        switch self {
        case .buttons: "Buttons & Styles"
        case .menus: "Menus & ControlGroup"
        case .toggles: "Toggles & Switches"
        case .sliders: "Sliders & Steppers"
        case .pickers: "Segmented, Menu & Wheel"
        case .datePicker: "Date & Time Pickers"
        case .textFields: "TextField & SecureField"
        case .formControls: "LabeledContent & Forms"
        case .progress: "Progress & Gauges"
        case .badges: "Badges & Status Views"
        case .cards: "Cards & Disclosure"
        case .grids: "Adaptive Grids"
        case .sheets: "Sheets, Alerts & Dialogs"
        }
    }

    var subtitle: String {
        switch self {
        case .buttons: "Prominent, bordered, borderless, destructive & sizes"
        case .menus: "Pull-down menus, sections & grouped controls"
        case .toggles: "Switch & button styles with live state feedback"
        case .sliders: "Continuous, stepped & monospaced steppers"
        case .pickers: "Segmented bar, pull-down menu & wheel picker"
        case .datePicker: "Compact & graphical date/time selection"
        case .textFields: "Standard input, secure password & multiline notes"
        case .formControls: "Key-value rows, metadata & section footers"
        case .progress: "Linear bars, spinners & capacity gauges"
        case .badges: "Capsule pills, banners & empty-state placeholders"
        case .cards: "Metric surfaces, dividers & expandable sections"
        case .grids: "LazyVGrid adaptive columns & ViewThatFits"
        case .sheets: "Detent sheets, alerts, dialogs & popovers"
        }
    }

    var systemImage: String {
        switch self {
        case .buttons: "capsule.inset.filled"
        case .menus: "ellipsis.circle.fill"
        case .toggles: "switch.2"
        case .sliders: "slider.horizontal.below.rectangle"
        case .pickers: "list.bullet.rectangle.portrait.fill"
        case .datePicker: "calendar.badge.clock"
        case .textFields: "textformat.abc"
        case .formControls: "list.bullet.indent"
        case .progress: "gauge.with.dots.needle.67percent"
        case .badges: "checkmark.seal.fill"
        case .cards: "rectangle.portrait.and.arrow.right.fill"
        case .grids: "square.grid.3x2.fill"
        case .sheets: "rectangle.bottomhalf.inset.filled"
        }
    }

    var badgeTint: Color {
        switch self {
        case .buttons: .blue
        case .menus: .indigo
        case .toggles: .green
        case .sliders: .teal
        case .pickers: .purple
        case .datePicker: .red
        case .textFields: .cyan
        case .formControls: .mint
        case .progress: .orange
        case .badges: .pink
        case .cards: .blue
        case .grids: .indigo
        case .sheets: Color(red: 0.95, green: 0.40, blue: 0.34)
        }
    }

    var variantCount: Int {
        switch self {
        case .buttons: 5
        case .menus: 3
        case .toggles: 4
        case .sliders: 3
        case .pickers: 3
        case .datePicker: 2
        case .textFields: 3
        case .formControls: 3
        case .progress: 4
        case .badges: 4
        case .cards: 3
        case .grids: 3
        case .sheets: 4
        }
    }

    var keywords: [String] {
        switch self {
        case .buttons: ["button", "cta", "prominent", "bordered", "destructive", "tap"]
        case .menus: ["menu", "dropdown", "controlgroup", "action"]
        case .toggles: ["toggle", "switch", "checkbox", "boolean"]
        case .sliders: ["slider", "stepper", "range", "numeric"]
        case .pickers: ["picker", "segmented", "wheel", "menu", "selection"]
        case .datePicker: ["date", "time", "calendar", "schedule"]
        case .textFields: ["textfield", "securefield", "password", "input", "keyboard"]
        case .formControls: ["form", "labeledcontent", "metadata", "rows"]
        case .progress: ["progress", "loading", "spinner", "gauge", "linear"]
        case .badges: ["badge", "pill", "tag", "status", "contentunavailable"]
        case .cards: ["card", "surface", "disclosure", "metrics"]
        case .grids: ["grid", "lazyvgrid", "adaptive", "viewthatfits", "responsive"]
        case .sheets: ["sheet", "detent", "alert", "dialog", "popover", "modal"]
        }
    }

    static func match(idToken: String) -> CatalogComponentKind? {
        let normalized = idToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")

        if let exact = Self.allCases.first(where: { $0.rawValue.lowercased() == normalized }) {
            return exact
        }
        return Self.allCases.first { $0.keywords.contains(normalized) }
    }
}

enum InspectorTone: String, CaseIterable, Identifiable, Sendable {
    case accent
    case success
    case warning
    case destructive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accent: "Accent"
        case .success: "Success"
        case .warning: "Warning"
        case .destructive: "Danger"
        }
    }

    var swiftExpression: String {
        switch self {
        case .accent: ".accentColor"
        case .success: ".green"
        case .warning: ".orange"
        case .destructive: ".red"
        }
    }

    func resolvedColor(accent: Color) -> Color {
        switch self {
        case .accent: accent
        case .success: .green
        case .warning: .orange
        case .destructive: .red
        }
    }
}

struct ComponentInspectorState: Sendable {
    var isDisabled = false
    var isLoading = false
    var isCompact = false
    var showIcons = true
    var tone: InspectorTone = .accent
}
