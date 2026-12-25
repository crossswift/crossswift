import SwiftUI

struct InteractiveListFlowView: View {
    @Bindable var store: FlowsStore
    let theme: GalleryTheme

    @State private var viewState: ListStateMode
    @State private var lastSwipeAction = "Swipe rows left/right or pull down to refresh"
    @State private var isRefreshing = false

    init(
        store: FlowsStore,
        theme: GalleryTheme,
        initialState: ListStateMode = .loaded
    ) {
        self.store = store
        self.theme = theme
        _viewState = State(initialValue: initialState)
    }

    private var activeTasks: [WorkspaceTaskItem] {
        store.workspaceTasks.filter { !$0.isArchived }
    }

    private var pinnedTasks: [WorkspaceTaskItem] {
        activeTasks.filter(\.isPinned)
    }

    private var regularTasks: [WorkspaceTaskItem] {
        activeTasks.filter { !$0.isPinned }
    }

    private var archivedCount: Int {
        store.workspaceTasks.filter(\.isArchived).count
    }

    private var completedCount: Int {
        activeTasks.filter(\.isCompleted).count
    }

    var body: some View {
        List {
            stateMachineSection

            switch viewState {
            case .loaded:
                loadedSections
            case .loading:
                loadingSection
            case .empty:
                emptyStateSection
            case .error:
                errorStateSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .refreshable {
            await performRefresh()
        }
        .navigationTitle("Interactive List")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        store.restoreSampleTasks()
                        viewState = .loaded
                        lastSwipeAction = "Restored sample workspace items"
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .accessibilityLabel("Restore Sample Tasks")
            }
        }
    }

    private var stateMachineSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Picker("List State", selection: $viewState) {
                    ForEach(ListStateMode.allCases) { state in
                        Text(state.rawValue).tag(state)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 8) {
                    GalleryPillBadge(
                        title: "\(pinnedTasks.count) Pinned",
                        systemImage: "pin.fill",
                        tint: .orange
                    )
                    GalleryPillBadge(
                        title: "\(completedCount) Done",
                        systemImage: "checkmark.circle.fill",
                        tint: .green
                    )
                    GalleryPillBadge(
                        title: "\(archivedCount) Archived",
                        systemImage: "archivebox.fill",
                        tint: .indigo
                    )
                }

                HStack(spacing: 6) {
                    Image(systemName: isRefreshing ? "arrow.triangle.2.circlepath" : "hand.draw.fill")
                        .font(.caption)
                        .foregroundStyle(theme.tintColor)
                    Text(lastSwipeAction)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("State Machine & Gestures")
        } footer: {
            Text("Pull down to refresh · Leading swipe: Complete / Pin · Trailing swipe: Archive / Delete")
        }
    }

    @ViewBuilder
    private var loadedSections: some View {
        if activeTasks.isEmpty {
            emptyStateSection
        } else {
            if !pinnedTasks.isEmpty {
                Section("Pinned") {
                    ForEach(pinnedTasks) { item in
                        taskRow(item)
                    }
                }
            }

            if !regularTasks.isEmpty {
                Section("Workspace Queue") {
                    ForEach(regularTasks) { item in
                        taskRow(item)
                    }
                }
            }
        }
    }

    private func taskRow(_ item: WorkspaceTaskItem) -> some View {
        HStack(spacing: 12) {
            Button {
                toggleComplete(id: item.id)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isCompleted ? .green : .secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? .secondary : .primary)

                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }

                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            GalleryPillBadge(title: item.priority.rawValue, tint: item.priority.tint)
        }
        .padding(.vertical, theme.density.rowVerticalPadding)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                toggleComplete(id: item.id)
            } label: {
                Label(
                    item.isCompleted ? "Undo" : "Complete",
                    systemImage: item.isCompleted ? "arrow.uturn.backward" : "checkmark.circle.fill"
                )
            }
            .tint(.green)

            Button {
                togglePin(id: item.id)
            } label: {
                Label(
                    item.isPinned ? "Unpin" : "Pin",
                    systemImage: item.isPinned ? "pin.slash.fill" : "pin.fill"
                )
            }
            .tint(.orange)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deleteTask(id: item.id)
            } label: {
                Label("Delete", systemImage: "trash.fill")
            }

            Button {
                archiveTask(id: item.id)
            } label: {
                Label("Archive", systemImage: "archivebox.fill")
            }
            .tint(.indigo)
        }
    }

    private var loadingSection: some View {
        Section("Synchronizing") {
            HStack(spacing: 12) {
                ProgressView()
                    .tint(theme.tintColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Refreshing release checklist…")
                        .font(.subheadline.weight(.medium))
                    Text("Fetching latest verification statuses")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            ForEach(0..<3, id: \.self) { index in
                HStack(spacing: 12) {
                    Circle()
                        .fill(.quaternary)
                        .frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Placeholder release verification task \(index + 1)")
                            .font(.subheadline)
                        Text("Secondary metadata line for shimmer preview")
                            .font(.caption)
                    }
                }
                .redacted(reason: .placeholder)
                .padding(.vertical, 4)
            }
        }
    }

    private var emptyStateSection: some View {
        Section {
            ContentUnavailableView {
                Label("No Active Tasks", systemImage: "tray")
            } description: {
                Text("All release items are cleared or archived. Pull to refresh or restore sample items.")
            } actions: {
                Button("Restore Sample Tasks") {
                    withAnimation(.snappy(duration: 0.25)) {
                        store.restoreSampleTasks()
                        viewState = .loaded
                        lastSwipeAction = "Restored sample queue"
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 12)
        }
    }

    private var errorStateSection: some View {
        Section {
            ContentUnavailableView {
                Label("Sync Interrupted", systemImage: "wifi.exclamationmark")
            } description: {
                Text("Could not reach the release ledger. Check connectivity or retry synchronization.")
            } actions: {
                Button("Retry Sync") {
                    Task {
                        viewState = .loading
                        await performRefresh()
                        viewState = .loaded
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: - Actions

    private func toggleComplete(id: UUID) {
        guard let idx = store.workspaceTasks.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            store.workspaceTasks[idx].isCompleted.toggle()
            let item = store.workspaceTasks[idx]
            lastSwipeAction = item.isCompleted ? "Completed “\(item.title)”" : "Reopened “\(item.title)”"
        }
    }

    private func togglePin(id: UUID) {
        guard let idx = store.workspaceTasks.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            store.workspaceTasks[idx].isPinned.toggle()
            let item = store.workspaceTasks[idx]
            lastSwipeAction = item.isPinned ? "Pinned “\(item.title)”" : "Unpinned “\(item.title)”"
        }
    }

    private func archiveTask(id: UUID) {
        guard let idx = store.workspaceTasks.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            let title = store.workspaceTasks[idx].title
            store.workspaceTasks[idx].isArchived = true
            lastSwipeAction = "Archived “\(title)”"
        }
    }

    private func deleteTask(id: UUID) {
        guard let idx = store.workspaceTasks.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            let title = store.workspaceTasks[idx].title
            store.workspaceTasks.remove(at: idx)
            lastSwipeAction = "Deleted “\(title)”"
        }
    }

    private func performRefresh() async {
        isRefreshing = true
        try? await Task.sleep(for: .milliseconds(500))
        store.lastRefreshedAt = .now
        if viewState == .error {
            viewState = .loaded
        }
        lastSwipeAction = "Synced at \(store.lastRefreshedAt.formatted(date: .omitted, time: .shortened))"
        isRefreshing = false
    }
}
