import SwiftUI

/// Fixed canvas geometry shared by every gallery page across all hosts.
enum GalleryLayout {
  static let columns = 2
  static let rows = 8
  static let capacity = columns * rows
  static let cellWidthPt: Double = 152
  static let cellHeightPt: Double = 84
  static let canvasWidthPt: Double = Double(columns) * cellWidthPt
  static let canvasHeightPt: Double = Double(rows) * cellHeightPt
  static let cellSize = CGSize(width: cellWidthPt, height: cellHeightPt)
  static let canvasSize = CGSize(width: canvasWidthPt, height: canvasHeightPt)

  static func cellOrigin(row: Int, column: Int) -> CGPoint {
    CGPoint(
      x: Double(column) * cellWidthPt,
      y: Double(row) * cellHeightPt
    )
  }

  static func cellRect(row: Int, column: Int) -> CGRect {
    CGRect(origin: cellOrigin(row: row, column: column), size: cellSize)
  }
}

enum GalleryPlatform: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
  case desktop
  case mobile

  var id: String { rawValue }

  var title: String {
    switch self {
    case .desktop: "Desktop"
    case .mobile: "Mobile"
    }
  }
}

enum GalleryAppearance: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
  case light
  case dark

  var id: String { rawValue }

  var title: String {
    switch self {
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  var colorScheme: ColorScheme {
    switch self {
    case .light: .light
    case .dark: .dark
    }
  }

  var canvasBackground: Color {
    switch self {
    case .light: .white
    case .dark: .black
    }
  }

  var backgroundHex: String {
    switch self {
    case .light: "#FFFFFF"
    case .dark: "#000000"
    }
  }
}

enum GalleryWindowActivity: String, CaseIterable, Codable, Hashable, Sendable {
  case inactive
  case active
}

enum GalleryWindowActivityMode: String, Codable, Hashable, Sendable {
  case hostInactiveWindow = "host-inactive-window"
  case simulatedControlActiveState = "simulated-control-active-state"
  case hostInactiveWindowFallback = "host-inactive-window-fallback"
  case hostForeground = "host-foreground"
}

struct GalleryWindowActivityInfo: Codable, Equatable, Hashable, Sendable {
  let requested: GalleryWindowActivity
  let effective: GalleryWindowActivity
  let mode: GalleryWindowActivityMode
  let isSimulated: Bool
}

struct GalleryCategory: RawRepresentable, Codable, Hashable, Identifiable, Sendable {
  let rawValue: String

  var id: String { rawValue }

  init(rawValue: String) {
    self.rawValue = rawValue
  }

  static let buttons = GalleryCategory(rawValue: "buttons")
  static let toggles = GalleryCategory(rawValue: "toggles")
  static let values = GalleryCategory(rawValue: "values")
  static let choices = GalleryCategory(rawValue: "choices")
  static let textInputs = GalleryCategory(rawValue: "textInputs")
  static let content = GalleryCategory(rawValue: "content")
  static let layout = GalleryCategory(rawValue: "layout")
  static let actions = GalleryCategory(rawValue: "actions")
  static let navigation = GalleryCategory(rawValue: "navigation")
  static let visuals = GalleryCategory(rawValue: "visuals")
  static let stateAndMotion = GalleryCategory(rawValue: "stateAndMotion")
  static let composition = GalleryCategory(rawValue: "composition")

  var title: String {
    switch rawValue {
    case "buttons": "Buttons"
    case "toggles": "Toggles"
    case "values": "Values"
    case "choices": "Choices"
    case "textInputs": "Text Inputs"
    case "content": "Content"
    case "layout": "Layout"
    case "actions": "Actions"
    case "navigation": "Navigation"
    case "visuals": "Visuals"
    case "stateAndMotion": "State & Motion"
    case "composition": "Composition"
    default: rawValue
    }
  }
}

/// Self-contained extension point implemented by each file under `Gallery/Groups/`.
/// Return `[]` when a group is not yet implemented; never register placeholder specimens.
protocol GalleryGroup {
  static var groupID: String { get }
  static var templates: [GalleryPageTemplate] { get }
}

enum GalleryControlSize: String, CaseIterable, Codable, Hashable, Sendable {
  case mini
  case small
  case regular
  case large

  var swiftUIValue: ControlSize {
    switch self {
    case .mini: .mini
    case .small: .small
    case .regular: .regular
    case .large: .large
    }
  }
}

enum GalleryTint: String, CaseIterable, Codable, Hashable, Sendable {
  case blue
  case green
  case orange
  case purple
  case red

  var color: Color {
    switch self {
    case .blue: .blue
    case .green: .green
    case .orange: .orange
    case .purple: .purple
    case .red: .red
    }
  }
}

enum GalleryButtonStyleKind: String, CaseIterable, Codable, Hashable, Sendable {
  case automatic
  case bordered
  case borderedProminent
  case borderless
  case plain
}

enum GalleryButtonRoleKind: String, CaseIterable, Codable, Hashable, Sendable {
  case destructive
}

enum GalleryToggleStyleKind: String, CaseIterable, Codable, Hashable, Sendable {
  case automatic
  case `switch`
  case checkbox
  case button
  case buttonBordered
  case buttonBorderedProminent
}

struct GalleryButtonSpec: Equatable, Hashable, Sendable {
  let style: GalleryButtonStyleKind
  let role: GalleryButtonRoleKind?

  init(style: GalleryButtonStyleKind, role: GalleryButtonRoleKind? = nil) {
    self.style = style
    self.role = role
  }
}

struct GalleryToggleSpec: Equatable, Hashable, Sendable {
  let style: GalleryToggleStyleKind
  let initialIsOn: Bool
  let labelsHidden: Bool

  init(style: GalleryToggleStyleKind, initialIsOn: Bool, labelsHidden: Bool = false) {
    self.style = style
    self.initialIsOn = initialIsOn
    self.labelsHidden = labelsHidden
  }
}

struct GalleryCustomControlSpec: Equatable, Hashable, Sendable {
  let controlKind: String
  let styleName: String
  let roleName: String?
  let initialValueDescription: String?
  private let makeBody: @Sendable (Binding<String>?) -> AnyView

  init(
    controlKind: String,
    styleName: String,
    roleName: String? = nil,
    initialValueDescription: String? = nil,
    makeView: @escaping @Sendable (Binding<String>?) -> AnyView
  ) {
    self.controlKind = controlKind
    self.styleName = styleName
    self.roleName = roleName
    self.initialValueDescription = initialValueDescription
    self.makeBody = makeView
  }

  func makeView(status: Binding<String>?) -> AnyView {
    makeBody(status)
  }

  static func == (lhs: GalleryCustomControlSpec, rhs: GalleryCustomControlSpec) -> Bool {
    lhs.controlKind == rhs.controlKind
      && lhs.styleName == rhs.styleName
      && lhs.roleName == rhs.roleName
      && lhs.initialValueDescription == rhs.initialValueDescription
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(controlKind)
    hasher.combine(styleName)
    hasher.combine(roleName)
    hasher.combine(initialValueDescription)
  }
}

enum GalleryControlSpec: Equatable, Hashable, Sendable {
  case button(GalleryButtonSpec)
  case toggle(GalleryToggleSpec)
  case custom(GalleryCustomControlSpec)

  var controlKind: String {
    switch self {
    case .button: "button"
    case .toggle: "toggle"
    case .custom(let spec): spec.controlKind
    }
  }

  var styleName: String {
    switch self {
    case .button(let spec): spec.style.rawValue
    case .toggle(let spec): spec.style.rawValue
    case .custom(let spec): spec.styleName
    }
  }

  var roleName: String? {
    switch self {
    case .button(let spec): spec.role?.rawValue
    case .toggle: nil
    case .custom(let spec): spec.roleName
    }
  }

  var initialIsOn: Bool? {
    switch self {
    case .button, .custom: nil
    case .toggle(let spec): spec.initialIsOn
    }
  }

  var labelsHidden: Bool? {
    switch self {
    case .button, .custom: nil
    case .toggle(let spec): spec.labelsHidden
    }
  }

  var initialValueDescription: String? {
    switch self {
    case .button, .toggle: nil
    case .custom(let spec): spec.initialValueDescription
    }
  }
}

struct GallerySpecimen: Identifiable, Equatable, Hashable, Sendable {
  let id: String
  let platform: GalleryPlatform
  let category: GalleryCategory
  let variant: String
  let state: String
  let title: String
  let summary: String
  let controlSize: GalleryControlSize
  let isEnabled: Bool
  let tint: GalleryTint?
  let planIDs: [String]
  let control: GalleryControlSpec

  init(
    id: String,
    platform: GalleryPlatform,
    category: GalleryCategory,
    variant: String,
    state: String,
    title: String,
    summary: String,
    controlSize: GalleryControlSize = .regular,
    isEnabled: Bool = true,
    tint: GalleryTint? = nil,
    planIDs: [String] = [],
    control: GalleryControlSpec
  ) {
    self.id = id
    self.platform = platform
    self.category = category
    self.variant = variant
    self.state = state
    self.title = title
    self.summary = summary
    self.controlSize = controlSize
    self.isEnabled = isEnabled
    self.tint = tint
    self.planIDs = planIDs
    self.control = control
  }
}

struct GalleryPlacedCell: Identifiable, Equatable, Hashable, Sendable {
  let row: Int
  let column: Int
  let specimen: GallerySpecimen

  var id: String { specimen.id }

  var rect: CGRect {
    GalleryLayout.cellRect(row: row, column: column)
  }
}

struct GalleryPageTemplate: Identifiable, Equatable, Hashable, Sendable {
  let slug: String
  let title: String
  let platform: GalleryPlatform
  let category: GalleryCategory
  let specimens: [GallerySpecimen]

  var id: String { slug }
}

struct GalleryPage: Identifiable, Equatable, Hashable, Sendable {
  let template: GalleryPageTemplate
  let appearance: GalleryAppearance

  var id: String { "\(template.slug)-\(appearance.rawValue)" }
  var title: String { "\(template.title) · \(appearance.title)" }
  var platform: GalleryPlatform { template.platform }
  var category: GalleryCategory { template.category }
  var accessibilityIdentifier: String { "gallery-chart-\(id)" }

  var cells: [GalleryPlacedCell] {
    template.specimens.enumerated().map { index, specimen in
      GalleryPlacedCell(
        row: index / GalleryLayout.columns,
        column: index % GalleryLayout.columns,
        specimen: specimen
      )
    }
  }

  func cell(row: Int, column: Int) -> GalleryPlacedCell? {
    guard (0..<GalleryLayout.rows).contains(row),
      (0..<GalleryLayout.columns).contains(column)
    else { return nil }
    let index = row * GalleryLayout.columns + column
    guard template.specimens.indices.contains(index) else { return nil }
    return GalleryPlacedCell(row: row, column: column, specimen: template.specimens[index])
  }
}
