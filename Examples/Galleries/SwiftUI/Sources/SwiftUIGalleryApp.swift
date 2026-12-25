import SwiftUI

@main
struct SwiftUIGalleryApp: App {
    @State private var theme = GalleryTheme()

    var body: some Scene {
        WindowGroup {
            GalleryRootView(theme: theme)
                .tint(theme.tintColor)
                .preferredColorScheme(theme.preferredColorScheme)
        }
    }
}

private struct GalleryRootView: View {
    @Bindable var theme: GalleryTheme

    var body: some View {
        TabView(selection: $theme.selectedTab) {
            Tab("Controls", systemImage: "slider.horizontal.3", value: GalleryTab.controls) {
                ControlsTabView(theme: theme)
            }

            Tab("Overlays", systemImage: "square.stack.3d.up", value: GalleryTab.overlays) {
                PresentationTabView(theme: theme)
            }

            Tab("Flows", systemImage: "checklist", value: GalleryTab.flows) {
                FlowsTabView(theme: theme)
            }
        }
    }
}
