import SwiftUI

// BEGIN DAZZUI GALLERY ASSETS (mobile-ui-gallery-components) — DO NOT EDIT
struct GalleryIconBadge<Icon: View>: View {
    let icon: Icon
    let tint: Color
    var size: CGFloat = 30

    var body: some View {
        icon
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                tint.gradient,
                in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            )
    }
}

extension GalleryIconBadge where Icon == Image {
    init(systemName: String, tint: Color, size: CGFloat = 30) {
        self.init(icon: Image(systemName: systemName), tint: tint, size: size)
    }
}

struct GalleryPillBadge: View {
    let title: String
    var systemImage: String?
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        #if os(Android)
        .glassEffect(.regular.tint(tint.opacity(0.14)), in: Capsule())
        #else
        .background(tint.opacity(0.14), in: Capsule())
        #endif
    }
}

struct GallerySurfaceColors {
    let colorScheme: ColorScheme

    var groupedBackdrop: Color {
        colorScheme == .dark ? Color(white: 0.04) : Color(red: 0.949, green: 0.949, blue: 0.969)
    }

    var cardBackground: Color {
        colorScheme == .dark ? Color(white: 0.11) : Color.white
    }

    var elevatedBackground: Color {
        colorScheme == .dark ? Color(white: 0.16) : Color(red: 0.965, green: 0.967, blue: 0.98)
    }

    var hairlineBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06)
    }

    var codeBackground: Color {
        colorScheme == .dark ? Color(red: 0.07, green: 0.08, blue: 0.10) : Color(red: 0.955, green: 0.96, blue: 0.975)
    }
}
// END DAZZUI GALLERY ASSETS (mobile-ui-gallery-components)

struct NativeInspectorSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var theme: GalleryTheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        GalleryIconBadge(
                            systemName: "slider.horizontal.below.square.and.square.filled",
                            tint: theme.tintColor,
                            size: 38
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Inspector Sheet")
                                .font(.headline)
                                .lineLimit(1)
                            Text("\(theme.appearance.title) · \(theme.accent.title) · \(theme.density.title)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        GalleryPillBadge(title: "Detents", tint: theme.tintColor)
                    }
                    .padding(.vertical, 2)
                }

                Section("Appearance") {
                    Picker("Color Scheme", selection: $theme.appearance) {
                        ForEach(GalleryAppearance.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        ForEach(GalleryAccent.allCases) { preset in
                            Button {
                                theme.accent = preset
                            } label: {
                                VStack(spacing: 5) {
                                    ZStack {
                                        Circle()
                                            .fill(preset.color.gradient)
                                            .frame(width: 30, height: 30)

                                        if theme.accent == preset {
                                            Image(systemName: "checkmark")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .padding(2)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(
                                                theme.accent == preset ? preset.color : .clear,
                                                lineWidth: 2
                                            )
                                    }

                                    Text(preset.title)
                                        .font(.caption2.weight(theme.accent == preset ? .semibold : .regular))
                                        .foregroundStyle(theme.accent == preset ? .primary : .secondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section("Surface & Density") {
                    Toggle("Compact Row Density", isOn: $theme.isCompact)
                    Toggle("Translucent Sheet Backdrop", isOn: $theme.translucentSheetBackdrop)
                }

                Section {
                    Button(role: .destructive) {
                        theme.resetDefaults()
                    } label: {
                        Label("Reset Theme Defaults", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .listStyle(.insetGrouped)
            #if os(Android) || CROSS_SWIFTUI_HARMONY
            .scrollContentBackground(.hidden)
            #endif
            .listSectionSpacing(.compact)
            .contentMargins(.top, 6, for: .scrollContent)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    Button {
                        theme.lastSheetEvent = "Applied \(theme.appearance.title) · \(theme.accent.title) (\(theme.density.title))"
                        dismiss()
                    } label: {
                        Text("Apply Settings")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
                .background(.bar)
            }
            .navigationTitle("Inspector")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        theme.lastSheetEvent = "Closed inspector (\(theme.accent.title))"
                        dismiss()
                    }
                }
            }
        }
        #if os(Android) || CROSS_SWIFTUI_HARMONY
        .presentationBackground(
            (colorScheme == .dark ? Color(white: 0.23) : Color(white: 0.94))
                .opacity(theme.translucentSheetBackdrop ? (colorScheme == .dark ? 0.72 : 0.56) : 1)
        )
        #endif
    }
}
