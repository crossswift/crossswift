import SwiftUI

enum GalleryTab: String, CaseIterable, Hashable, Sendable {
    case catalog
    case flows
    case motion
    case theme
}

enum GalleryAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum GalleryAccent: String, CaseIterable, Identifiable, Sendable {
    case blue
    case indigo
    case mint
    case coral

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .mint: "Mint"
        case .coral: "Coral"
        }
    }

    var hexLabel: String {
        switch self {
        case .blue: "System Blue"
        case .indigo: "System Indigo"
        case .mint: "System Mint"
        case .coral: "#F26657"
        }
    }

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .mint: .mint
        case .coral: Color(red: 0.95, green: 0.40, blue: 0.34)
        }
    }
}

enum GalleryDensity: String, CaseIterable, Identifiable, Sendable {
    case comfortable
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .comfortable: "Comfortable"
        case .compact: "Compact"
        }
    }

    var rowVerticalPadding: CGFloat {
        switch self {
        case .comfortable: 4
        case .compact: 1
        }
    }

    var controlSize: ControlSize {
        switch self {
        case .comfortable: .regular
        case .compact: .small
        }
    }
}

enum GalleryFlowSubpage: String, Sendable {
    case projects
    case release
    case subtask
    case form
    case formError = "form-error"
    case list
    case listLoading = "list-loading"
    case listEmpty = "list-empty"
    case listError = "list-error"

    init?(rawToken: String?) {
        guard let rawToken else { return nil }
        let normalized = rawToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        self.init(rawValue: normalized)
    }
}

struct GalleryLaunchConfig: Sendable {
    let initialTab: GalleryTab
    let initialAppearance: GalleryAppearance
    let initialDetailID: String?
    let initialFlowSubpage: GalleryFlowSubpage?
    let presentSheetOnLaunch: Bool

    static func fromEnvironment(
        _ env: [String: String] = ProcessInfo.processInfo.environment
    ) -> GalleryLaunchConfig {
        let presentSheet: Bool = {
            let raw = env["GALLERY_SHEET"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return raw == "1" || raw == "true" || raw == "yes"
        }()

        let detailID: String? = {
            let raw = env["GALLERY_DETAIL"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return (raw?.isEmpty == false) ? raw : nil
        }()

        let flowSubpage = GalleryFlowSubpage(rawToken: env["GALLERY_FLOW_SUBPAGE"])

        let tab: GalleryTab = {
            switch env["GALLERY_TAB"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            {
            case "catalog", "controls": .catalog
            case "flows": .flows
            case "motion", "layout", "motion-layout": .motion
            case "theme", "appearance", "overlays": .theme
            default:
                if detailID != nil {
                    .catalog
                } else if flowSubpage != nil {
                    .flows
                } else {
                    .catalog
                }
            }
        }()

        let appearance: GalleryAppearance = {
            switch env["GALLERY_SCHEME"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            {
            case "light": .light
            case "dark": .dark
            default: .system
            }
        }()

        return GalleryLaunchConfig(
            initialTab: tab,
            initialAppearance: appearance,
            initialDetailID: detailID,
            initialFlowSubpage: flowSubpage,
            presentSheetOnLaunch: presentSheet
        )
    }
}

@MainActor
@Observable
final class GalleryTheme {
    var selectedTab: GalleryTab
    var appearance: GalleryAppearance
    var accent: GalleryAccent = .blue
    var density: GalleryDensity = .comfortable
    var translucentSheetBackdrop = true

    var pendingDetailID: String?
    var pendingFlowSubpage: GalleryFlowSubpage?
    var isInspectorSheetPresented: Bool
    var lastSheetEvent = "Ready to inspect settings"

    init(config: GalleryLaunchConfig = .fromEnvironment()) {
        self.selectedTab = config.initialTab
        self.appearance = config.initialAppearance
        self.pendingDetailID = config.initialDetailID
        self.pendingFlowSubpage = config.initialFlowSubpage
        self.isInspectorSheetPresented = config.presentSheetOnLaunch
    }

    var tintColor: Color {
        accent.color
    }

    var preferredColorScheme: ColorScheme? {
        appearance.colorScheme
    }

    var isCompact: Bool {
        get { density == .compact }
        set { density = newValue ? .compact : .comfortable }
    }

    func resetDefaults() {
        appearance = .system
        accent = .blue
        density = .comfortable
        translucentSheetBackdrop = true
        lastSheetEvent = "Restored default theme settings"
    }
}
