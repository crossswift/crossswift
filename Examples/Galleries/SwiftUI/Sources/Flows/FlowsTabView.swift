import SwiftUI

struct FlowsTabView: View {
    @Bindable var theme: GalleryTheme

    @State private var store = FlowsStore()
    @State private var path: [FlowRoute] = []

    private var verifiedSubtasks: Int {
        store.projects.flatMap(\.subtasks).filter { $0.status == .verified }.count
    }

    private var totalSubtasks: Int {
        store.projects.flatMap(\.subtasks).count
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                readinessSummarySection
                scenariosSection
                quickDeepLinksSection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Flows")
            .navigationDestination(for: FlowRoute.self) { route in
                switch route {
                case .projects:
                    ProjectsListFlowView(store: store, theme: theme)
                case .release(let projectID):
                    ReleaseDetailFlowView(projectID: projectID, store: store, theme: theme)
                case .subtask(let projectID, let subtaskID):
                    SubtaskInspectorFlowView(
                        projectID: projectID,
                        subtaskID: subtaskID,
                        store: store,
                        theme: theme
                    )
                case .validatedForm(let prefillErrors):
                    ValidatedFormFlowView(
                        store: store,
                        theme: theme,
                        prefillValidationErrors: prefillErrors
                    )
                case .interactiveList(let initialState):
                    InteractiveListFlowView(
                        store: store,
                        theme: theme,
                        initialState: initialState
                    )
                }
            }
            .onAppear {
                consumeLaunchSubpageIfNeeded()
            }
        }
    }

    private var readinessSummarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    GalleryIconBadge(
                        systemName: "arrow.triangle.branch",
                        tint: theme.tintColor,
                        size: 38
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Multi-Page User Flows")
                            .font(.headline)
                        Text("\(store.projects.count) projects · \(verifiedSubtasks)/\(totalSubtasks) subtasks verified")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 6)

                    GalleryPillBadge(title: "3 Flows", tint: theme.tintColor)
                }

                if let lastSubmitted = store.lastSubmittedRelease {
                    Label("Scheduled: \(lastSubmitted)", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                }
            }
            .padding(.vertical, theme.density.rowVerticalPadding)
        }
    }

    private var scenariosSection: some View {
        Section("Real App Scenarios") {
            NavigationLink(value: FlowRoute.projects) {
                flowRow(
                    title: "Multi-Level Navigation",
                    subtitle: "Projects → Release Detail → Subtask Inspector",
                    badge: "3 Levels",
                    icon: "square.stack.3d.forward.dottedline.fill",
                    tint: .blue
                )
            }

            NavigationLink(value: FlowRoute.validatedForm(prefillErrors: false)) {
                flowRow(
                    title: "Validated Form Flow",
                    subtitle: "Inline errors, @FocusState progression & submit alert",
                    badge: "6 Fields",
                    icon: "checkmark.bubble.fill",
                    tint: .green
                )
            }

            NavigationLink(value: FlowRoute.interactiveList(initialState: .loaded)) {
                flowRow(
                    title: "Interactive List & State Machine",
                    subtitle: "Pull-to-refresh, swipe actions & Loaded/Empty/Error",
                    badge: "4 States",
                    icon: "list.bullet.below.rectangle",
                    tint: .indigo
                )
            }
        }
    }

    private var quickDeepLinksSection: some View {
        Section("Direct State Previews") {
            NavigationLink(value: FlowRoute.validatedForm(prefillErrors: true)) {
                Label("Open Form with Validation Errors", systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(.primary)
            }

            NavigationLink(value: FlowRoute.interactiveList(initialState: .empty)) {
                Label("Preview Empty ContentUnavailableView", systemImage: "tray")
                    .foregroundStyle(.primary)
            }

            NavigationLink(value: FlowRoute.interactiveList(initialState: .error)) {
                Label("Preview Network Error Recovery", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.primary)
            }
        }
    }

    private func flowRow(
        title: String,
        subtitle: String,
        badge: String,
        icon: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 12) {
            GalleryIconBadge(systemName: icon, tint: tint, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 6)

            GalleryPillBadge(title: badge, tint: tint)
        }
        .padding(.vertical, theme.density.rowVerticalPadding)
    }

    private func consumeLaunchSubpageIfNeeded() {
        guard let subpage = theme.pendingFlowSubpage else { return }
        theme.pendingFlowSubpage = nil

        let defaultProjectID = store.projects.first?.id ?? "swiftui-kit"
        let defaultSubtaskID = store.projects.first?.subtasks.first?.id ?? "sub-hig"

        switch subpage {
        case .projects:
            path = [.projects]
        case .release:
            path = [.projects, .release(projectID: defaultProjectID)]
        case .subtask:
            path = [
                .projects,
                .release(projectID: defaultProjectID),
                .subtask(projectID: defaultProjectID, subtaskID: defaultSubtaskID),
            ]
        case .form:
            path = [.validatedForm(prefillErrors: false)]
        case .formError:
            path = [.validatedForm(prefillErrors: true)]
        case .list:
            path = [.interactiveList(initialState: .loaded)]
        case .listLoading:
            path = [.interactiveList(initialState: .loading)]
        case .listEmpty:
            path = [.interactiveList(initialState: .empty)]
        case .listError:
            path = [.interactiveList(initialState: .error)]
        }
    }
}
