import SwiftCompose

// MARK: - Top-Level Navigation & Models

public enum GalleryTab: Int, CaseIterable, Sendable {
  case catalog = 0
  case flows = 1
  case adaptive = 2
  case theme = 3

  public var title: String {
    switch self {
    case .catalog: return "Catalog"
    case .flows: return "Flows"
    case .adaptive: return "Adaptive"
    case .theme: return "Theme"
    }
  }

  public var topBarTitle: String {
    switch self {
    case .catalog: return "Material 3 Catalog"
    case .flows: return "Flows"
    case .adaptive: return "Adaptive & Motion"
    case .theme: return "Theme Studio"
    }
  }

  public var iconPath: String {
    switch self {
    case .catalog: return PhosphorIcons.grid
    case .flows: return PhosphorIcons.folder
    case .adaptive: return PhosphorIcons.sparkle
    case .theme: return PhosphorIcons.palette
    }
  }
}

public enum CatalogCategory: Int, CaseIterable, Hashable, Sendable {
  case actions = 0
  case selection = 1
  case inputs = 2
  case progress = 3
  case layout = 4
  case overlays = 5

  public var title: String {
    switch self {
    case .actions: return "Actions"
    case .selection: return "Selection & Pickers"
    case .inputs: return "Inputs & Forms"
    case .progress: return "Progress & Badges"
    case .layout: return "Layout & Grids"
    case .overlays: return "Overlays & Feedback"
    }
  }

  public var chipLabel: String {
    switch self {
    case .actions: return "Actions"
    case .selection: return "Selection"
    case .inputs: return "Inputs"
    case .progress: return "Progress"
    case .layout: return "Layout"
    case .overlays: return "Overlays"
    }
  }

  public var iconPath: String {
    switch self {
    case .actions: return PhosphorIcons.sparkle
    case .selection: return PhosphorIcons.slidersHorizontal
    case .inputs: return PhosphorIcons.tag
    case .progress: return PhosphorIcons.sync
    case .layout: return PhosphorIcons.grid
    case .overlays: return PhosphorIcons.info
    }
  }

  public var componentCount: Int {
    switch self {
    case .actions: return 5
    case .selection: return 6
    case .inputs: return 2
    case .progress: return 5
    case .layout: return 15
    case .overlays: return 4
    }
  }
}

public struct CatalogEntry: Equatable, Sendable {
  public let id: String
  public let title: String
  public let subtitle: String
  public let category: CatalogCategory
  public let components: [String]
  public let badge: String
  public let iconPath: String
}

public enum InspectorTone: Int, CaseIterable, Sendable {
  case filled = 0
  case tonal = 1
  case outlined = 2
  case text = 3

  public var label: String {
    switch self {
    case .filled: return "Filled"
    case .tonal: return "Tonal"
    case .outlined: return "Outlined"
    case .text: return "Text"
    }
  }

  public var buttonVariant: ButtonVariant {
    switch self {
    case .filled: return .filled
    case .tonal: return .tonal
    case .outlined: return .outlined
    case .text: return .text
    }
  }

  public var iconButtonVariant: IconButtonVariant {
    switch self {
    case .filled: return .filled
    case .tonal: return .tonal
    case .outlined: return .outlined
    case .text: return .standard
    }
  }

  public var cardVariant: CardVariant {
    switch self {
    case .filled: return .filled
    case .tonal: return .elevated
    case .outlined: return .outlined
    case .text: return .outlined
    }
  }

  public var swiftLiteral: String {
    switch self {
    case .filled: return ".filled"
    case .tonal: return ".tonal"
    case .outlined: return ".outlined"
    case .text: return ".text"
    }
  }
}

public enum FlowsSubpage: Int, CaseIterable, Sendable {
  case projects = 0
  case form = 1
  case queue = 2

  public var label: String {
    switch self {
    case .projects: return "Projects"
    case .form: return "Form"
    case .queue: return "Queue"
    }
  }
}

public enum QueueViewState: Int, CaseIterable, Sendable {
  case loaded = 0
  case loading = 1
  case empty = 2
  case error = 3

  public var label: String {
    switch self {
    case .loaded: return "Loaded"
    case .loading: return "Loading"
    case .empty: return "Empty"
    case .error: return "Error"
    }
  }
}

public struct ReleaseSubtask: Equatable, Sendable {
  public let id: String
  public let title: String
  public let owner: String
  public var done: Bool
}

public struct ProjectRelease: Equatable, Sendable {
  public let id: String
  public let version: String
  public let channel: String
  public let summary: String
  public var subtasks: [ReleaseSubtask]

  public var completionFraction: Double {
    guard !subtasks.isEmpty else { return 0.0 }
    let completed = subtasks.filter { $0.done }.count
    return Double(completed) / Double(subtasks.count)
  }
}

public struct GalleryProject: Equatable, Sendable {
  public let id: String
  public let name: String
  public let lead: String
  public let badge: String
  public var releases: [ProjectRelease]
}

public struct QueueItem: Equatable, Sendable {
  public let id: String
  public let title: String
  public let detail: String
  public let tag: String
  public var completed: Bool
  public var archived: Bool
}

public struct AdaptiveCardItem: Equatable, Sendable {
  public let id: String
  public let title: String
  public let metric: String
  public let tag: String
  public let iconPath: String
  public let summary: String
  public let expandedNote: String
  public let progress: Double
}

public enum AdaptiveDensity: Int, CaseIterable, Sendable {
  case compact = 0
  case standard = 1
  case spacious = 2

  public var label: String {
    switch self {
    case .compact: return "120dp"
    case .standard: return "160dp"
    case .spacious: return "220dp"
    }
  }

  public var minColumnWidth: Double {
    switch self {
    case .compact: return 120.0
    case .standard: return 160.0
    case .spacious: return 220.0
    }
  }
}
