import SwiftUI

struct CatalogTabView: View {
    @Bindable var theme: GalleryTheme

    @State private var navigationPath: [CatalogComponentKind] = []
    @State private var searchText = ""

    private var filteredCategories: [(category: CatalogCategory, items: [CatalogComponentKind])] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return CatalogCategory.allCases.compactMap { category in
            let categoryItems = CatalogComponentKind.allCases.filter { item in
                guard item.category == category else { return false }
                guard !query.isEmpty else { return true }
                return item.title.localizedCaseInsensitiveContains(query)
                    || item.subtitle.localizedCaseInsensitiveContains(query)
                    || category.title.localizedCaseInsensitiveContains(query)
                    || item.keywords.contains(where: { $0.localizedCaseInsensitiveContains(query) })
            }
            return categoryItems.isEmpty ? nil : (category, categoryItems)
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    overviewHeaderSection
                }

                if filteredCategories.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredCategories, id: \.category.id) { group in
                        Section {
                            ForEach(group.items) { item in
                                NavigationLink(value: item) {
                                    catalogRow(for: item)
                                }
                            }
                        } header: {
                            Label(group.category.title, systemImage: group.category.systemImage)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Catalog")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search components, pickers, sheets…"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        theme.isInspectorSheetPresented = true
                    } label: {
                        Image(systemName: "slider.horizontal.below.square.and.square.filled")
                    }
                    .accessibilityLabel("Open Inspector Sheet")
                }
            }
            .navigationDestination(for: CatalogComponentKind.self) { component in
                ComponentDetailView(component: component, theme: theme)
            }
            .onAppear {
                consumeLaunchDetailIfNeeded()
            }
        }
    }

    private var overviewHeaderSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    GalleryIconBadge(
                        icon: Image("SwiftLogo")
                            .renderingMode(.template)
                            .resizable()
                            .frame(width: 22, height: 22)
                            .accessibilityLabel("Swift"),
                        tint: theme.tintColor,
                        size: 38
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("HIG Component Catalog")
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(CatalogComponentKind.allCases.count) live components · \(CatalogCategory.allCases.count) categories")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    GalleryPillBadge(
                        title: theme.accent.title,
                        tint: theme.tintColor
                    )
                }

                HStack(spacing: 8) {
                    quickJumpChip(title: "Buttons", icon: "capsule.inset.filled", target: .buttons)
                    quickJumpChip(title: "Pickers", icon: "list.bullet.rectangle.portrait.fill", target: .pickers)
                    quickJumpChip(title: "Sheets", icon: "rectangle.bottomhalf.inset.filled", target: .sheets)
                }
            }
            .padding(.vertical, theme.density.rowVerticalPadding)
        }
    }

    private func quickJumpChip(
        title: String,
        icon: String,
        target: CatalogComponentKind
    ) -> some View {
        Button {
            navigationPath = [target]
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func catalogRow(for item: CatalogComponentKind) -> some View {
        HStack(spacing: 12) {
            GalleryIconBadge(
                systemName: item.systemImage,
                tint: item.badgeTint,
                size: theme.isCompact ? 26 : 30
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text("\(item.variantCount)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
        }
        .padding(.vertical, theme.density.rowVerticalPadding)
    }

    private func consumeLaunchDetailIfNeeded() {
        guard let detailID = theme.pendingDetailID else { return }
        theme.pendingDetailID = nil
        if let match = CatalogComponentKind.match(idToken: detailID) {
            navigationPath = [match]
        }
    }
}
