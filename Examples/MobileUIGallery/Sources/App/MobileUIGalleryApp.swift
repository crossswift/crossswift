import SwiftUI

@main
struct MobileUIGalleryApp: App {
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
            Tab("Catalog", systemImage: "square.grid.2x2.fill", value: GalleryTab.catalog) {
                CatalogTabView(theme: theme)
            }

            Tab("Flows", systemImage: "point.topleft.down.curvedto.point.bottomright.up", value: GalleryTab.flows) {
                FlowsTabView(theme: theme)
            }

            Tab("Motion", systemImage: "wand.and.sparkles", value: GalleryTab.motion) {
                MotionLayoutTabView(theme: theme)
            }

            Tab("Theme", systemImage: "paintpalette.fill", value: GalleryTab.theme) {
                ThemeTabView(theme: theme)
            }
        }
        .sheet(isPresented: $theme.isInspectorSheetPresented) {
            NativeInspectorSheet(theme: theme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.disabled)
                .tint(theme.tintColor)
                .preferredColorScheme(theme.preferredColorScheme)
        }
    }
}
