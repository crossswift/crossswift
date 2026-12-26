import SwiftUI

private struct AdaptivePatternTile: Identifiable, Sendable {
    let id: String
    let title: String
    let metric: String
    let detail: String
    let icon: String
    let tint: Color
}

struct MotionLayoutTabView: View {
    @Bindable var theme: GalleryTheme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @Namespace private var heroNamespace

    @State private var isHeroExpanded = false
    @State private var selectedTileID: String? = "spring"
    @State private var springResponse: Double = 0.42
    @State private var springDamping: Double = 0.76
    @State private var dragOffset: CGSize = .zero
    @State private var baseScale: CGFloat = 1.0
    @State private var gestureScale: CGFloat = 1.0
    @State private var adaptiveActionStatus = "Reflows automatically between portrait and landscape"

    private var surface: GallerySurfaceColors {
        GallerySurfaceColors(colorScheme: colorScheme)
    }

    private var activeSpring: Animation {
        .spring(response: springResponse, dampingFraction: springDamping)
    }

    private var patternTiles: [AdaptivePatternTile] {
        [
            AdaptivePatternTile(
                id: "spring",
                title: "Spring Physics",
                metric: "\(String(format: "%.2f", springResponse))s",
                detail: "Interruptible spring interpolation",
                icon: "waveform.path",
                tint: theme.tintColor
            ),
            AdaptivePatternTile(
                id: "geometry",
                title: "Matched Geometry",
                metric: isHeroExpanded ? "Expanded" : "Compact",
                detail: "Shared hero frame & corner morph",
                icon: "rectangle.arrowtriangle.2.outward",
                tint: .indigo
            ),
            AdaptivePatternTile(
                id: "grid",
                title: "Adaptive Columns",
                metric: "≥155 pt",
                detail: "Auto-reflows 2→4 columns",
                icon: "square.grid.3x2.fill",
                tint: .mint
            ),
            AdaptivePatternTile(
                id: "fits",
                title: "ViewThatFits",
                metric: horizontalSizeClass == .regular ? "Wide" : "Adaptive",
                detail: "Picks widest fitting layout",
                icon: "arrow.left.and.right.square.fill",
                tint: .orange
            ),
            AdaptivePatternTile(
                id: "drag",
                title: "Drag Rebound",
                metric: "\(Int(dragOffset.width))×\(Int(dragOffset.height))",
                detail: "Elastic offset with velocity return",
                icon: "hand.draw.fill",
                tint: .pink
            ),
            AdaptivePatternTile(
                id: "scale",
                title: "Pinch Scale",
                metric: "\(String(format: "%.2fx", effectiveScale))",
                detail: "Clamped magnification gesture",
                icon: "arrow.up.left.and.arrow.down.right",
                tint: .teal
            ),
        ]
    }

    private var effectiveScale: CGFloat {
        min(max(baseScale * gestureScale, 0.7), 1.8)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                    Section {
                        VStack(spacing: 12) {
                            adaptiveToolbarCard
                            adaptiveGridView
                        }
                        .padding(.horizontal, 16)
                    } header: {
                        stickyHeader(
                            title: "Responsive Adaptive Layout",
                            badge: "ViewThatFits + LazyVGrid"
                        )
                    }

                    Section {
                        VStack(spacing: 12) {
                            matchedGeometryCard
                            springSlidersCard
                        }
                        .padding(.horizontal, 16)
                    } header: {
                        stickyHeader(
                            title: "Spring & Matched Geometry",
                            badge: "ζ \(String(format: "%.2f", springDamping))"
                        )
                    }

                    Section {
                        gestureCanvasCard
                            .padding(.horizontal, 16)
                    } header: {
                        stickyHeader(
                            title: "Interactive Drag & Scale",
                            badge: "Gestures"
                        )
                    }
                }
                .padding(.bottom, 28)
            }
            .background(surface.groupedBackdrop)
            .navigationTitle("Motion & Layout")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    // MARK: - Sticky Section Header

    private func stickyHeader(title: String, badge: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer()

            GalleryPillBadge(title: badge, tint: theme.tintColor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(surface.hairlineBorder)
                .frame(height: 0.5)
        }
    }

    // MARK: - ViewThatFits Adaptive Bar

    private var adaptiveToolbarCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                // Wide / Landscape single-line bar
                HStack(spacing: 12) {
                    GalleryIconBadge(
                        systemName: "rectangle.split.3x1.fill",
                        tint: theme.tintColor,
                        size: 32
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Adaptive Action Bar · Wide Layout")
                            .font(.subheadline.weight(.semibold))
                            .fixedSize()
                        Text(adaptiveActionStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }

                    Spacer(minLength: 12)

                    HStack(spacing: 8) {
                        Button {
                            withAnimation(activeSpring) {
                                isHeroExpanded.toggle()
                                adaptiveActionStatus = isHeroExpanded ? "Expanded matched card" : "Collapsed matched card"
                            }
                        } label: {
                            Label(isHeroExpanded ? "Collapse" : "Expand", systemImage: "rectangle.arrowtriangle.2.outward")
                                .fixedSize()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            applySpringPreset(response: 0.34, damping: 0.62, label: "Bouncy preset applied")
                        } label: {
                            Label("Bouncy", systemImage: "waveform")
                                .fixedSize()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            resetPlayground()
                        } label: {
                            Label("Reset", systemImage: "arrow.counterclockwise")
                                .fixedSize()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                // Compact / Portrait stacked bar
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        GalleryIconBadge(
                            systemName: "rectangle.split.2x1.fill",
                            tint: theme.tintColor,
                            size: 30
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Adaptive Bar · Compact")
                                .font(.subheadline.weight(.semibold))
                            Text(adaptiveActionStatus)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Button {
                            withAnimation(activeSpring) {
                                isHeroExpanded.toggle()
                            }
                        } label: {
                            Label(isHeroExpanded ? "Collapse" : "Expand", systemImage: "rectangle.arrowtriangle.2.outward")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            applySpringPreset(response: 0.34, damping: 0.62, label: "Bouncy preset applied")
                        } label: {
                            Text("Bouncy")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            resetPlayground()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surface.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(surface.hairlineBorder, lineWidth: 1)
        }
    }

    // MARK: - Responsive Adaptive Grid

    private var adaptiveGridView: some View {
        let columns = [GridItem(.adaptive(minimum: 155), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(patternTiles) { tile in
                let isSelected = selectedTileID == tile.id
                Button {
                    withAnimation(activeSpring) {
                        selectedTileID = tile.id
                        adaptiveActionStatus = "Focused \(tile.title) (\(tile.metric))"
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            GalleryIconBadge(systemName: tile.icon, tint: tile.tint, size: 28)
                            Spacer()
                            Text(tile.metric)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(tile.tint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(tile.tint.opacity(0.14), in: Capsule())
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(tile.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(tile.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        surface.cardBackground,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(
                                isSelected ? tile.tint : surface.hairlineBorder,
                                lineWidth: isSelected ? 1.5 : 1
                            )
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Matched Geometry Card

    private var matchedGeometryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isHeroExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.tintColor.gradient)
                            .matchedGeometryEffect(id: "heroBadge", in: heroNamespace)
                            .frame(width: 54, height: 54)
                            .overlay {
                                Image(systemName: "sparkles")
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(.white)
                            }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Matched Geometry Transition")
                                .font(.headline)
                                .matchedGeometryEffect(id: "heroTitle", in: heroNamespace)
                            Text("Spring response \(String(format: "%.2fs", springResponse)) · damping \(String(format: "%.2f", springDamping))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }

                    Text("Shared geometry IDs interpolate frame, position, and corner radius fluidly across layout state changes while keeping gestures interruptible.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    HStack {
                        GalleryPillBadge(title: "120 Hz Ready", systemImage: "bolt.fill", tint: theme.tintColor)
                        GalleryPillBadge(title: "Interruptible", systemImage: "hand.tap.fill", tint: .green)
                        Spacer()
                        Button("Collapse") {
                            withAnimation(activeSpring) {
                                isHeroExpanded = false
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.tintColor.gradient)
                        .matchedGeometryEffect(id: "heroBadge", in: heroNamespace)
                        .frame(width: 38, height: 38)
                        .overlay {
                            Image(systemName: "sparkles")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Matched Geometry Transition")
                            .font(.subheadline.weight(.semibold))
                            .matchedGeometryEffect(id: "heroTitle", in: heroNamespace)
                        Text("Tap to morph with live spring physics")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Expand") {
                        withAnimation(activeSpring) {
                            isHeroExpanded = true
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surface.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(surface.hairlineBorder, lineWidth: 1)
        }
        .onTapGesture {
            withAnimation(activeSpring) {
                isHeroExpanded.toggle()
            }
        }
    }

    private var springSlidersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Spring Parameters")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                HStack(spacing: 6) {
                    presetChip("Snappy", response: 0.28, damping: 0.86)
                    presetChip("Smooth", response: 0.50, damping: 0.92)
                    presetChip("Bouncy", response: 0.36, damping: 0.55)
                }
            }

            VStack(spacing: 6) {
                HStack {
                    Text("Response")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(String(format: "%.2f", springResponse)) s")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                Slider(value: $springResponse, in: 0.20...0.95)
            }

            VStack(spacing: 6) {
                HStack {
                    Text("Damping Fraction")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.2f", springDamping))
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                Slider(value: $springDamping, in: 0.35...1.0)
            }
        }
        .padding(14)
        .background(surface.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(surface.hairlineBorder, lineWidth: 1)
        }
    }

    private func presetChip(_ title: String, response: Double, damping: Double) -> some View {
        Button(title) {
            applySpringPreset(response: response, damping: damping, label: "\(title) spring selected")
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    // MARK: - Gesture Drag & Scale Playground

    private var gestureCanvasCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Drag & Pinch Canvas")
                        .font(.subheadline.weight(.semibold))
                    Text("Drag orb to test elastic rebound · Pinch to scale")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("dx:\(Int(dragOffset.width)) dy:\(Int(dragOffset.height)) · \(String(format: "%.2fx", effectiveScale))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(surface.elevatedBackground)
                    .frame(height: 150)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(surface.hairlineBorder, lineWidth: 1)
                    }

                VStack(spacing: 4) {
                    Image(systemName: "hand.point.up.left.and.text.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Drag / Pinch")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .frame(width: 96, height: 74)
                .background(theme.tintColor.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: theme.tintColor.opacity(0.28), radius: 10, y: 5)
                .scaleEffect(effectiveScale)
                .offset(dragOffset)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            dragOffset = CGSize(
                                width: min(max(value.translation.width, -110), 110),
                                height: min(max(value.translation.height, -40), 40)
                            )
                        }
                        .onEnded { _ in
                            withAnimation(activeSpring) {
                                dragOffset = .zero
                            }
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            gestureScale = value.magnification
                        }
                        .onEnded { value in
                            withAnimation(activeSpring) {
                                baseScale = min(max(baseScale * value.magnification, 0.75), 1.6)
                                gestureScale = 1.0
                            }
                        }
                )
            }
        }
        .padding(14)
        .background(surface.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(surface.hairlineBorder, lineWidth: 1)
        }
    }

    private func applySpringPreset(response: Double, damping: Double, label: String) {
        withAnimation(.spring(response: response, dampingFraction: damping)) {
            springResponse = response
            springDamping = damping
            adaptiveActionStatus = label
            isHeroExpanded.toggle()
        }
    }

    private func resetPlayground() {
        withAnimation(.snappy(duration: 0.25)) {
            springResponse = 0.42
            springDamping = 0.76
            dragOffset = .zero
            baseScale = 1.0
            gestureScale = 1.0
            isHeroExpanded = false
            selectedTileID = "spring"
            adaptiveActionStatus = "Reflows automatically between portrait and landscape"
        }
    }
}
