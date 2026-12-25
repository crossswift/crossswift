import SwiftUI

struct ThemeTabView: View {
    @Bindable var theme: GalleryTheme
    @Environment(\.colorScheme) private var colorScheme

    private var surface: GallerySurfaceColors {
        GallerySurfaceColors(colorScheme: colorScheme)
    }

    var body: some View {
        NavigationStack {
            List {
                appearanceSection
                accentSection
                densitySection
                semanticTokensSection
                sheetActionSection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Theme")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") {
                        withAnimation(.snappy(duration: 0.25)) {
                            theme.resetDefaults()
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("Appearance", selection: $theme.appearance) {
                ForEach(GalleryAppearance.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                surfaceSwatch(title: "Backdrop", color: surface.groupedBackdrop)
                surfaceSwatch(title: "Card", color: surface.cardBackground)
                surfaceSwatch(title: "Elevated", color: surface.elevatedBackground)
                surfaceSwatch(title: "Accent", color: theme.tintColor)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Appearance")
        } footer: {
            Text("Effective interface style: \(colorScheme == .dark ? "Dark" : "Light") · Override: \(theme.appearance.title)")
        }
    }

    private func surfaceSwatch(title: String, color: Color) -> some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color)
                .frame(height: 36)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(surface.hairlineBorder, lineWidth: 1)
                }
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var accentSection: some View {
        Section("iOS Accent") {
            HStack(spacing: 12) {
                ForEach(GalleryAccent.allCases) { preset in
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            theme.accent = preset
                        }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(preset.color.gradient)
                                    .frame(width: 36, height: 36)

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

            LabeledContent("Active Token", value: theme.accent.hexLabel)
                .font(.subheadline)
        }
    }

    private var densitySection: some View {
        Section("Row Density & Typography") {
            Picker("Density", selection: $theme.density) {
                ForEach(GalleryDensity.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: theme.isCompact ? 3 : 6) {
                Text("Headline · Primary Hierarchy")
                    .font(.headline)
                Text("Subheadline · Supporting metadata and status")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Caption · Monospaced 120.0 Hz · 99.4%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, theme.density.rowVerticalPadding)
        }
    }

    private var semanticTokensSection: some View {
        Section("Semantic Token Preview") {
            tokenRow(name: "Accent Tint", detail: "Primary interactive controls", color: theme.tintColor)
            tokenRow(name: "Success", detail: "Validated forms & completed tasks", color: .green)
            tokenRow(name: "Warning", detail: "Attention states & pinned priorities", color: .orange)
            tokenRow(name: "Destructive", detail: "Irreversible deletes & validation errors", color: .red)
        }
    }

    private func tokenRow(name: String, detail: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(color.gradient)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            GalleryPillBadge(title: "Sample", tint: color)
        }
        .padding(.vertical, theme.density.rowVerticalPadding)
    }

    private var sheetActionSection: some View {
        Section {
            Button {
                theme.isInspectorSheetPresented = true
            } label: {
                HStack(spacing: 12) {
                    GalleryIconBadge(
                        systemName: "rectangle.bottomhalf.inset.filled",
                        tint: theme.tintColor
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open Native Inspector Sheet")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("Preview medium & large detents in \(colorScheme == .dark ? "Dark" : "Light") mode")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
        } footer: {
            Text(theme.lastSheetEvent)
        }
    }
}
