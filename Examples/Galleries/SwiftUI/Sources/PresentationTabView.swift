import SwiftUI

private struct OverlayPatternItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    let badgeTint: Color
    let action: ActionKind

    enum ActionKind {
        case sheet
        case alert
        case confirmationDialog
        case toggleScheme
    }
}

struct PresentationTabView: View {
    @Bindable var theme: GalleryTheme

    @State private var searchText = ""
    @State private var isSheetPresented = false
    @State private var isAlertPresented = false
    @State private var isDialogPresented = false
    @State private var lastEvent = "Ready to present native overlays"
    @State private var sheetCompactDensity = false
    @State private var sheetBlurBackground = true

    private var catalogItems: [OverlayPatternItem] {
        [
            OverlayPatternItem(
                id: "sheet",
                title: "Inspector Sheet",
                subtitle: "Medium & large detents",
                systemImage: "rectangle.bottomhalf.inset.filled",
                badgeTint: .blue,
                action: .sheet
            ),
            OverlayPatternItem(
                id: "alert",
                title: "Confirmation Alert",
                subtitle: "Primary & cancel modal actions",
                systemImage: "exclamationmark.triangle.fill",
                badgeTint: .orange,
                action: .alert
            ),
            OverlayPatternItem(
                id: "dialog",
                title: "Confirmation Dialog",
                subtitle: "Contextual bottom action sheet",
                systemImage: "ellipsis.circle.fill",
                badgeTint: .indigo,
                action: .confirmationDialog
            ),
            OverlayPatternItem(
                id: "appearance",
                title: "Dynamic Appearance",
                subtitle: "Toggle Light & Dark palettes",
                systemImage: "circle.lefthalf.filled",
                badgeTint: .mint,
                action: .toggleScheme
            ),
        ]
    }

    private var filteredItems: [OverlayPatternItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return catalogItems }
        return catalogItems.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.subtitle.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                appearanceSection
                presentationsSection
                statusSection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Overlays")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Filter overlays & styles"
            )
            .sheet(isPresented: $isSheetPresented) {
                OverlayInspectorSheet(
                    theme: theme,
                    compactDensity: $sheetCompactDensity,
                    blurBackground: $sheetBlurBackground,
                    onApply: {
                        lastEvent = "Applied \(theme.accent.title) inspector settings"
                        isSheetPresented = false
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .tint(theme.tintColor)
                .preferredColorScheme(theme.preferredColorScheme)
            }
            .alert("Publish Snapshot?", isPresented: $isAlertPresented) {
                Button("Publish", role: .none) {
                    lastEvent = "Alert confirmed: snapshot published"
                }
                Button("Cancel", role: .cancel) {
                    lastEvent = "Alert cancelled"
                }
            } message: {
                Text("This verifies native iOS alert typography, contrast, and action hierarchy.")
            }
            .confirmationDialog(
                "Export Options",
                isPresented: $isDialogPresented,
                titleVisibility: .visible
            ) {
                Button("Save PNG Snapshot") {
                    lastEvent = "Dialog selected: Save PNG Snapshot"
                }
                Button("Copy HIG Summary") {
                    lastEvent = "Dialog selected: Copy HIG Summary"
                }
                Button("Clear Recent State", role: .destructive) {
                    lastEvent = "Recent presentation state cleared"
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Choose how to handle the current gallery state.")
            }
            .onAppear {
                if theme.pendingLaunchSheet {
                    theme.pendingLaunchSheet = false
                    isSheetPresented = true
                }
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance & Accent") {
            Picker("Appearance", selection: $theme.appearance) {
                ForEach(GalleryAppearance.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                ForEach(GalleryAccent.allCases) { preset in
                    Button {
                        theme.accent = preset
                        lastEvent = "Accent switched to \(preset.title)"
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(preset.color.gradient)
                                    .frame(width: 34, height: 34)

                                if theme.accent == preset {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .padding(3)
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        theme.accent == preset ? preset.color : .clear,
                                        lineWidth: 2
                                    )
                            }

                            Text(preset.title)
                                .font(.caption.weight(theme.accent == preset ? .semibold : .regular))
                                .foregroundStyle(theme.accent == preset ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(preset.title) accent")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var presentationsSection: some View {
        Section("Native Presentations") {
            if filteredItems.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                ForEach(filteredItems) { item in
                    Button {
                        trigger(item.action)
                    } label: {
                        HStack(spacing: 12) {
                            GalleryIconBadge(systemName: item.systemImage, tint: item.badgeTint)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var statusSection: some View {
        Section("Last Event") {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(theme.tintColor)
                Text(lastEvent)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func trigger(_ action: OverlayPatternItem.ActionKind) {
        switch action {
        case .sheet:
            isSheetPresented = true
        case .alert:
            isAlertPresented = true
        case .confirmationDialog:
            isDialogPresented = true
        case .toggleScheme:
            theme.appearance = theme.appearance == .dark ? .light : .dark
            lastEvent = "Switched to \(theme.appearance.title) appearance"
        }
    }
}

private struct OverlayInspectorSheet: View {
    @Bindable var theme: GalleryTheme
    @Binding var compactDensity: Bool
    @Binding var blurBackground: Bool
    let onApply: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        GalleryIconBadge(
                            systemName: "sparkles",
                            tint: theme.tintColor
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Adaptive Modal Sheet")
                                .font(.headline)
                            Text("\(theme.appearance.title) · \(theme.accent.title) Accent")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section("Sheet Options") {
                    Toggle("Compact Row Density", isOn: $compactDensity)
                    Toggle("Translucent Backdrop", isOn: $blurBackground)

                    Picker("Accent Tint", selection: $theme.accent) {
                        ForEach(GalleryAccent.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .contentMargins(.top, 8, for: .scrollContent)
            .safeAreaInset(edge: .bottom) {
                Button {
                    onApply()
                } label: {
                    Text("Apply Settings")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .navigationTitle("Inspector")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
