import SwiftUI

struct ProjectsListFlowView: View {
    @Bindable var store: FlowsStore
    let theme: GalleryTheme

    var body: some View {
        List {
            Section {
                ForEach(store.projects) { project in
                    NavigationLink(value: FlowRoute.release(projectID: project.id)) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                GalleryIconBadge(
                                    systemName: project.icon,
                                    tint: project.tintName.color,
                                    size: 32
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(project.name)
                                        .font(.headline)
                                    Text("\(project.releaseVersion) · \(project.branch)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                GalleryPillBadge(
                                    title: "\(project.completedCount)/\(project.subtasks.count)",
                                    tint: project.tintName.color
                                )
                            }

                            ProgressView(value: project.progress)
                                .tint(project.tintName.color)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("Level 1 · Projects")
            } footer: {
                Text("Tap any project to push Release Detail (Level 2) and Subtask Inspector (Level 3).")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Projects")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ReleaseDetailFlowView: View {
    let projectID: String
    @Bindable var store: FlowsStore
    let theme: GalleryTheme

    private var project: GalleryProject? {
        store.projects.first(where: { $0.id == projectID })
    }

    var body: some View {
        if let project {
            List {
                Section("Release Overview") {
                    LabeledContent("Version", value: project.releaseVersion)
                    LabeledContent("Branch", value: project.branch)
                    LabeledContent("Owner", value: project.owner)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Verification Progress")
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int((project.progress * 100).rounded()))%")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(project.tintName.color)
                        }
                        ProgressView(value: project.progress)
                            .tint(project.tintName.color)
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    ForEach(project.subtasks) { subtask in
                        NavigationLink(
                            value: FlowRoute.subtask(projectID: project.id, subtaskID: subtask.id)
                        ) {
                            HStack(spacing: 12) {
                                Image(systemName: subtask.status.systemImage)
                                    .font(.title3)
                                    .foregroundStyle(subtask.status.tint)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(subtask.title)
                                            .font(.subheadline.weight(.medium))
                                        if subtask.isBlocking {
                                            Text("Blocker")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    Text("\(subtask.assignee) · \(subtask.status.rawValue)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("Level 2 · Subtasks")
                } footer: {
                    Text("Select a subtask to open the Level 3 Subtask Inspector.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(project.name)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView(
                "Release Not Found",
                systemImage: "shippingbox",
                description: Text("The selected release could not be located.")
            )
        }
    }
}

struct SubtaskInspectorFlowView: View {
    let projectID: String
    let subtaskID: String
    @Bindable var store: FlowsStore
    let theme: GalleryTheme

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let pIdx = store.projectIndex(for: projectID),
           let sIdx = store.subtaskIndex(projectIndex: pIdx, subtaskID: subtaskID)
        {
            let subtaskBinding = $store.projects[pIdx].subtasks[sIdx]
            let subtask = store.projects[pIdx].subtasks[sIdx]

            Form {
                Section("Level 3 · Subtask Details") {
                    TextField("Subtask Title", text: subtaskBinding.title)
                    TextField("Assignee", text: subtaskBinding.assignee)

                    Picker("Status", selection: subtaskBinding.status) {
                        ForEach(SubtaskStatus.allCases) { status in
                            Label(status.rawValue, systemImage: status.systemImage)
                                .tag(status)
                        }
                    }

                    Toggle("Release Blocker", isOn: subtaskBinding.isBlocking)
                        .tint(.red)
                }

                Section("Verification Notes") {
                    TextField("Inspector notes…", text: subtaskBinding.notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section {
                    Button {
                        store.projects[pIdx].subtasks[sIdx].status = .verified
                        dismiss()
                    } label: {
                        Label("Mark Verified & Return", systemImage: "checkmark.seal.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(subtask.status == .verified)
                }
            }
            .navigationTitle("Subtask Inspector")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Subtask Not Found", systemImage: "doc.questionmark")
        }
    }
}
