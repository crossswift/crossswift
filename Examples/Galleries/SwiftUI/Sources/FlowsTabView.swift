import SwiftUI

enum FlowTag: String, CaseIterable, Identifiable {
    case design = "Design"
    case layout = "Layout"
    case motion = "Motion"
    case review = "Review"

    var id: String { rawValue }

    var tint: Color {
        switch self {
        case .design: .blue
        case .layout: .indigo
        case .motion: .mint
        case .review: Color(red: 0.95, green: 0.40, blue: 0.34)
        }
    }
}

struct ChecklistTask: Identifiable, Hashable {
    let id: UUID
    var title: String
    var notes: String
    var tag: FlowTag
    var isCompleted: Bool

    init(
        id: UUID = UUID(),
        title: String,
        notes: String,
        tag: FlowTag,
        isCompleted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.tag = tag
        self.isCompleted = isCompleted
    }
}

struct FlowsTabView: View {
    let theme: GalleryTheme

    @State private var tasks: [ChecklistTask] = [
        ChecklistTask(
            title: "Verify Dynamic Type hierarchy",
            notes: "Confirm headlines, captions, and monospaced figures stay crisp across default and large sizes.",
            tag: .design,
            isCompleted: true
        ),
        ChecklistTask(
            title: "Audit inset-grouped list rhythm",
            notes: "Check section spacing, corner radii, and safe-area insets against iOS Human Interface Guidelines.",
            tag: .layout,
            isCompleted: true
        ),
        ChecklistTask(
            title: "Test sheet detents & gestures",
            notes: "Pull the medium detent up to large and confirm toolbar contrast in Light and Dark modes.",
            tag: .motion,
            isCompleted: false
        ),
        ChecklistTask(
            title: "Review Light & Dark contrast",
            notes: "Inspect tint pills, badges, and muted labels over grouped backgrounds.",
            tag: .review,
            isCompleted: false
        ),
    ]

    @State private var draftTitle = ""
    @State private var draftTag: FlowTag = .design
    @State private var scratchpadNote = "Keep hierarchy scannable: one focal card, restrained accents, and predictable native navigation."

    private var completedCount: Int {
        tasks.filter(\.isCompleted).count
    }

    private var completionProgress: Double {
        guard !tasks.isEmpty else { return 0 }
        return Double(completedCount) / Double(tasks.count)
    }

    var body: some View {
        NavigationStack {
            List {
                summarySection
                quickAddSection
                checklistSection
                noteComposerSection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Flows")
        }
    }

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Release Checklist")
                            .font(.headline)
                        Text("\(completedCount) of \(tasks.count) completed")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text("\(Int((completionProgress * 100).rounded()))%")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.tintColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(theme.tintColor.opacity(0.14), in: Capsule())
                }

                ProgressView(value: completionProgress)
                    .tint(theme.tintColor)
            }
            .padding(.vertical, 4)
        }
    }

    private var quickAddSection: some View {
        Section("Quick Add") {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    TextField("New checklist item…", text: $draftTitle)
                        .submitLabel(.done)
                        .onSubmit(addTask)

                    Button("Add", action: addTask)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Picker("Category", selection: $draftTag) {
                    ForEach(FlowTag.allCases) { tag in
                        Text(tag.rawValue).tag(tag)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 2)
        }
    }

    private var checklistSection: some View {
        Section("Tasks") {
            ForEach($tasks) { $task in
                HStack(spacing: 12) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            task.isCompleted.toggle()
                        }
                    } label: {
                        Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(task.isCompleted ? theme.tintColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(task.isCompleted ? "Mark incomplete" : "Mark complete")

                    NavigationLink {
                        TaskDetailView(task: $task, tint: theme.tintColor)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(task.title)
                                .font(.body)
                                .strikethrough(task.isCompleted, color: .secondary)
                                .foregroundStyle(task.isCompleted ? .secondary : .primary)

                            HStack(spacing: 8) {
                                Text(task.tag.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(task.tag.tint)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(task.tag.tint.opacity(0.14), in: Capsule())

                                Text(task.notes)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .onDelete { offsets in
                tasks.remove(atOffsets: offsets)
            }
        }
    }

    private var noteComposerSection: some View {
        Section {
            TextField(
                "Capture design or QA notes…",
                text: $scratchpadNote,
                axis: .vertical
            )
            .lineLimit(3...5)
        } header: {
            Text("Note Composer")
        } footer: {
            let words = scratchpadNote.split(whereSeparator: \.isWhitespace).count
            Text("\(words) words · Tap any task above to edit full details")
        }
    }

    private func addTask() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withAnimation(.snappy(duration: 0.2)) {
            tasks.insert(
                ChecklistTask(
                    title: trimmed,
                    notes: "Added from the inline composer.",
                    tag: draftTag,
                    isCompleted: false
                ),
                at: 0
            )
            draftTitle = ""
        }
    }
}

private struct TaskDetailView: View {
    @Binding var task: ChecklistTask
    let tint: Color

    var body: some View {
        Form {
            Section("Task") {
                TextField("Title", text: $task.title)

                Toggle("Completed", isOn: $task.isCompleted)
                    .tint(tint)

                Picker("Category", selection: $task.tag) {
                    ForEach(FlowTag.allCases) { tag in
                        Text(tag.rawValue).tag(tag)
                    }
                }
            }

            Section("Notes") {
                TextField("Details", text: $task.notes, axis: .vertical)
                    .lineLimit(4...8)
            }
        }
        .navigationTitle("Task Detail")
        .navigationBarTitleDisplayMode(.inline)
    }
}
