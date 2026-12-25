import SwiftUI

enum GalleryTab: String, CaseIterable, Hashable {
    case controls
    case overlays
    case flows
}

enum GalleryAppearance: String, CaseIterable, Identifiable {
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

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum GalleryAccent: String, CaseIterable, Identifiable {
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

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .mint: .mint
        case .coral: Color(red: 0.95, green: 0.40, blue: 0.34)
        }
    }
}

struct GalleryLaunchConfig: Sendable {
    let initialTab: GalleryTab
    let initialAppearance: GalleryAppearance
    let presentSheetOnLaunch: Bool

    static func fromEnvironment(
        _ env: [String: String] = ProcessInfo.processInfo.environment
    ) -> GalleryLaunchConfig {
        let presentSheet = {
            let raw = env["GALLERY_SHEET"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return raw == "1" || raw == "true" || raw == "yes"
        }()

        let tab: GalleryTab = {
            switch env["GALLERY_TAB"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "controls": .controls
            case "overlays": .overlays
            case "flows": .flows
            default: presentSheet ? .overlays : .controls
            }
        }()

        let appearance: GalleryAppearance = {
            switch env["GALLERY_SCHEME"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "light": .light
            case "dark": .dark
            default: .system
            }
        }()

        return GalleryLaunchConfig(
            initialTab: tab,
            initialAppearance: appearance,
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
    var pendingLaunchSheet: Bool

    init(config: GalleryLaunchConfig = .fromEnvironment()) {
        self.selectedTab = config.initialTab
        self.appearance = config.initialAppearance
        self.pendingLaunchSheet = config.presentSheetOnLaunch
    }

    var tintColor: Color {
        accent.color
    }

    var preferredColorScheme: ColorScheme? {
        appearance.colorScheme
    }
}

struct GalleryIconBadge: View {
    let systemName: String
    let tint: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
