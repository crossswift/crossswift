import SwiftUI

enum ReleasePriority: String, CaseIterable, Identifiable, Hashable, Sendable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    case critical = "Critical"

    var id: String { rawValue }

    var tint: Color {
        switch self {
        case .low: .secondary
        case .medium: .blue
        case .high: .orange
        case .critical: .red
        }
    }
}

enum SubtaskStatus: String, CaseIterable, Identifiable, Hashable, Sendable {
    case pending = "Pending"
    case inProgress = "In Progress"
    case verified = "Verified"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .pending: "circle.dashed"
        case .inProgress: "clock.arrow.circlepath"
        case .verified: "checkmark.seal.fill"
        }
    }

    var tint: Color {
        switch self {
        case .pending: .secondary
        case .inProgress: .orange
        case .verified: .green
        }
    }
}

struct ReleaseSubtask: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var assignee: String
    var status: SubtaskStatus
    var isBlocking: Bool
    var notes: String
}

struct GalleryProject: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var releaseVersion: String
    var branch: String
    var owner: String
    var icon: String
    var tintName: GalleryAccent
    var subtasks: [ReleaseSubtask]

    var completedCount: Int {
        subtasks.filter { $0.status == .verified }.count
    }

    var progress: Double {
        guard !subtasks.isEmpty else { return 0 }
        return Double(completedCount) / Double(subtasks.count)
    }
}

enum ListStateMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case loaded = "Loaded"
    case loading = "Loading"
    case empty = "Empty"
    case error = "Error"

    var id: String { rawValue }
}

struct WorkspaceTaskItem: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var subtitle: String
    var category: String
    var priority: ReleasePriority
    var isCompleted: Bool
    var isPinned: Bool
    var isArchived: Bool

    init(
        id: UUID = UUID(),
        title: String,
        subtitle: String,
        category: String,
        priority: ReleasePriority,
        isCompleted: Bool = false,
        isPinned: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.priority = priority
        self.isCompleted = isCompleted
        self.isPinned = isPinned
        self.isArchived = isArchived
    }
}

enum FlowRoute: Hashable, Sendable {
    case projects
    case release(projectID: String)
    case subtask(projectID: String, subtaskID: String)
    case validatedForm(prefillErrors: Bool)
    case interactiveList(initialState: ListStateMode)
}

@MainActor
@Observable
final class FlowsStore {
    var projects: [GalleryProject] = [
        GalleryProject(
            id: "swiftui-kit",
            name: "SwiftUI Native Gallery",
            releaseVersion: "v2.4.0-rc1",
            branch: "release/2.4",
            owner: "maya.lin@swift.dev",
            icon: "sparkles.rectangle.stack.fill",
            tintName: .blue,
            subtasks: [
                ReleaseSubtask(
                    id: "sub-hig",
                    title: "Audit Dynamic Type & inset spacing",
                    assignee: "Maya Lin",
                    status: .verified,
                    isBlocking: true,
                    notes: "Confirmed Large and AX1 text scaling across Catalog and Form rows."
                ),
                ReleaseSubtask(
                    id: "sub-sheet",
                    title: "Verify sheet detents in Dark Mode",
                    assignee: "Devon Park",
                    status: .inProgress,
                    isBlocking: true,
                    notes: "Check grabber legibility and toolbar contrast at medium and large detents."
                ),
                ReleaseSubtask(
                    id: "sub-landscape",
                    title: "Validate adaptive grid reflow",
                    assignee: "Sora Tanaka",
                    status: .pending,
                    isBlocking: false,
                    notes: "Confirm 2-column portrait to 4-column landscape transition with ViewThatFits."
                ),
            ]
        ),
        GalleryProject(
            id: "motion-core",
            name: "Adaptive Motion Engine",
            releaseVersion: "v1.9.0",
            branch: "main",
            owner: "devon.park@swift.dev",
            icon: "wand.and.stars",
            tintName: .indigo,
            subtasks: [
                ReleaseSubtask(
                    id: "sub-spring",
                    title: "Tune default spring damping curve",
                    assignee: "Devon Park",
                    status: .verified,
                    isBlocking: false,
                    notes: "0.42s response with 0.78 damping matches native iOS card expansion."
                ),
                ReleaseSubtask(
                    id: "sub-gesture",
                    title: "Clamp pinch scale bounds",
                    assignee: "Maya Lin",
                    status: .inProgress,
                    isBlocking: true,
                    notes: "Keep interactive canvas zoom between 0.7x and 1.8x with elastic rebound."
                ),
            ]
        ),
        GalleryProject(
            id: "telemetry-sync",
            name: "Simulator Snapshot Pipeline",
            releaseVersion: "v1.3.2",
            branch: "ci/sim-capture",
            owner: "sora.tanaka@swift.dev",
            icon: "camera.viewfinder",
            tintName: .mint,
            subtasks: [
                ReleaseSubtask(
                    id: "sub-env",
                    title: "Wire deterministic launch routes",
                    assignee: "Sora Tanaka",
                    status: .verified,
                    isBlocking: true,
                    notes: "GALLERY_TAB, GALLERY_DETAIL, and GALLERY_FLOW_SUBPAGE tested."
                ),
            ]
        ),
    ]

    var workspaceTasks: [WorkspaceTaskItem] = FlowsStore.sampleTasks()
    var lastSubmittedRelease: String?
    var lastRefreshedAt: Date = .now

    static func sampleTasks() -> [WorkspaceTaskItem] {
        [
            WorkspaceTaskItem(
                title: "Verify Dark Mode sheet contrast",
                subtitle: "Medium & large detents · Grabber & toolbar chrome",
                category: "Overlays",
                priority: .critical,
                isCompleted: false,
                isPinned: true
            ),
            WorkspaceTaskItem(
                title: "Check swipe-action accessibility labels",
                subtitle: "Leading Complete/Pin · Trailing Archive/Delete",
                category: "Accessibility",
                priority: .high,
                isCompleted: false,
                isPinned: true
            ),
            WorkspaceTaskItem(
                title: "Validate @FocusState field progression",
                subtitle: "Next/Done submit labels across Release Form",
                category: "Forms",
                priority: .high,
                isCompleted: true,
                isPinned: false
            ),
            WorkspaceTaskItem(
                title: "Inspect Landscape adaptive columns",
                subtitle: "LazyVGrid(minimum: 155) + ViewThatFits bar",
                category: "Layout",
                priority: .medium,
                isCompleted: false,
                isPinned: false
            ),
            WorkspaceTaskItem(
                title: "Confirm zero UIKit imports & Swift 6 clean",
                subtitle: "Complete strict concurrency · 0 warnings",
                category: "Build",
                priority: .medium,
                isCompleted: true,
                isPinned: false
            ),
        ]
    }

    func restoreSampleTasks() {
        workspaceTasks = Self.sampleTasks()
        lastRefreshedAt = .now
    }

    func projectIndex(for id: String) -> Int? {
        projects.firstIndex(where: { $0.id == id })
    }

    func subtaskIndex(projectIndex: Int, subtaskID: String) -> Int? {
        projects[projectIndex].subtasks.firstIndex(where: { $0.id == subtaskID })
    }
}
