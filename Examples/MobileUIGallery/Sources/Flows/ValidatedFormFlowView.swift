import SwiftUI

struct ValidatedFormFlowView: View {
    @Bindable var store: FlowsStore
    let theme: GalleryTheme
    let prefillValidationErrors: Bool

    private enum FormField: Hashable {
        case projectName
        case ownerEmail
        case releaseNotes
    }

    @FocusState private var focusedField: FormField?

    @State private var projectName: String
    @State private var ownerEmail: String
    @State private var targetDate: Date
    @State private var priority: ReleasePriority
    @State private var releaseNotes: String
    @State private var acceptedTerms: Bool

    @State private var hasAttemptedSubmit: Bool
    @State private var touchedFields: Set<FormField>
    @State private var showSuccessAlert = false
    @State private var submissionSucceeded = false

    init(
        store: FlowsStore,
        theme: GalleryTheme,
        prefillValidationErrors: Bool
    ) {
        self.store = store
        self.theme = theme
        self.prefillValidationErrors = prefillValidationErrors

        if prefillValidationErrors {
            _projectName = State(initialValue: "Mobile UI Gallery 2.4")
            _ownerEmail = State(initialValue: "alex.chen@invalid")
            _targetDate = State(initialValue: Calendar.current.date(byAdding: .day, value: 5, to: .now) ?? .now)
            _priority = State(initialValue: .high)
            _releaseNotes = State(initialValue: "WIP notes")
            _acceptedTerms = State(initialValue: false)
            _hasAttemptedSubmit = State(initialValue: true)
            _touchedFields = State(initialValue: [.projectName, .ownerEmail, .releaseNotes])
        } else {
            _projectName = State(initialValue: "")
            _ownerEmail = State(initialValue: "")
            _targetDate = State(initialValue: Calendar.current.date(byAdding: .day, value: 5, to: .now) ?? .now)
            _priority = State(initialValue: .medium)
            _releaseNotes = State(initialValue: "")
            _acceptedTerms = State(initialValue: false)
            _hasAttemptedSubmit = State(initialValue: false)
            _touchedFields = State(initialValue: [])
        }
    }

    // MARK: - Validation Rules

    private var projectNameError: String? {
        let trimmed = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Project name is required." }
        if trimmed.count < 3 { return "Enter at least 3 characters." }
        return nil
    }

    private var ownerEmailError: String? {
        let trimmed = ownerEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Owner email is required." }
        let parts = trimmed.split(separator: "@")
        guard parts.count == 2,
              !parts[0].isEmpty,
              parts[1].contains("."),
              !parts[1].hasPrefix("."),
              !parts[1].hasSuffix(".")
        else {
            return "Enter a valid email (e.g. name@domain.com)."
        }
        return nil
    }

    private var targetDateError: String? {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        if targetDate < startOfToday {
            return "Target release date cannot be in the past."
        }
        return nil
    }

    private var releaseNotesError: String? {
        let trimmed = releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 12 {
            return "Add at least 12 characters (\(trimmed.count)/12)."
        }
        return nil
    }

    private var termsError: String? {
        acceptedTerms ? nil : "Confirm HIG & accessibility audit to submit."
    }

    private var activeErrors: [String] {
        [projectNameError, ownerEmailError, targetDateError, releaseNotesError, termsError]
            .compactMap(\.self)
    }

    private var shouldShowProjectError: Bool {
        hasAttemptedSubmit || touchedFields.contains(.projectName)
    }

    private var shouldShowEmailError: Bool {
        hasAttemptedSubmit || touchedFields.contains(.ownerEmail)
    }

    private var shouldShowNotesError: Bool {
        hasAttemptedSubmit || touchedFields.contains(.releaseNotes)
    }

    var body: some View {
        Form {
            statusBannerSection
            identitySection
            scheduleSection
            notesAndComplianceSection
            submitSection
        }
        .listSectionSpacing(10)
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("Release Form")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Autofill Valid") {
                    withAnimation(.snappy(duration: 0.2)) {
                        projectName = "Mobile UI Gallery 2.4"
                        ownerEmail = "maya.lin@swift.dev"
                        targetDate = Calendar.current.date(byAdding: .day, value: 5, to: .now) ?? .now
                        priority = .high
                        releaseNotes = "Verified Dark Mode sheets, adaptive grid reflow, and swipe states."
                        acceptedTerms = true
                        hasAttemptedSubmit = true
                    }
                }
                .font(.subheadline)
            }

            ToolbarItemGroup(placement: .keyboard) {
                Button {
                    moveFocus(backward: true)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(focusedField == .projectName)

                Button {
                    moveFocus(backward: false)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(focusedField == .releaseNotes)

                Spacer()

                Button("Done") {
                    focusedField = nil
                }
                .fontWeight(.semibold)
            }
        }
        .alert("Release Scheduled", isPresented: $showSuccessAlert) {
            Button("OK") {}
        } message: {
            Text("\(projectName) is scheduled for \(targetDate.formatted(date: .abbreviated, time: .omitted)) with \(priority.rawValue) priority.")
        }
    }

    @ViewBuilder
    private var statusBannerSection: some View {
        if submissionSucceeded && activeErrors.isEmpty {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Validation Passed")
                            .font(.subheadline.weight(.semibold))
                        Text("All fields verified and ready for release.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        } else if hasAttemptedSubmit && !activeErrors.isEmpty {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(activeErrors.count) Fields Need Attention")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        Text("Fix the highlighted fields below to schedule.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var identitySection: some View {
        Section("Project Identity") {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    TextField("Project Name", text: $projectName)
                        .focused($focusedField, equals: .projectName)
                        .submitLabel(.next)
                        .textInputAutocapitalization(.words)
                        .onSubmit {
                            touchedFields.insert(.projectName)
                            focusedField = .ownerEmail
                        }

                    validationTrailingIcon(
                        isError: shouldShowProjectError && projectNameError != nil,
                        isValid: projectNameError == nil && !projectName.isEmpty
                    )
                }

                if shouldShowProjectError, let error = projectNameError {
                    inlineErrorLabel(error)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    TextField("Owner Email", text: $ownerEmail)
                        .focused($focusedField, equals: .ownerEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .onSubmit {
                            touchedFields.insert(.ownerEmail)
                            focusedField = .releaseNotes
                        }

                    validationTrailingIcon(
                        isError: shouldShowEmailError && ownerEmailError != nil,
                        isValid: ownerEmailError == nil && !ownerEmail.isEmpty
                    )
                }

                if shouldShowEmailError, let error = ownerEmailError {
                    inlineErrorLabel(error)
                }
            }
        }
    }

    private var scheduleSection: some View {
        Section("Schedule & Priority") {
            VStack(alignment: .leading, spacing: 4) {
                DatePicker(
                    "Target Date",
                    selection: $targetDate,
                    displayedComponents: [.date]
                )

                if hasAttemptedSubmit, let error = targetDateError {
                    inlineErrorLabel(error)
                }
            }

            Picker("Priority", selection: $priority) {
                ForEach(ReleasePriority.allCases) { level in
                    Text(level.rawValue).tag(level)
                }
            }
        }
    }

    private var notesAndComplianceSection: some View {
        Section("Release Notes & Compliance") {
            VStack(alignment: .leading, spacing: 5) {
                TextField(
                    "Summarize user-facing changes (min 12 chars)…",
                    text: $releaseNotes,
                    axis: .vertical
                )
                .lineLimit(2...4)
                .focused($focusedField, equals: .releaseNotes)
                .submitLabel(.done)
                .onSubmit {
                    touchedFields.insert(.releaseNotes)
                    focusedField = nil
                }

                if shouldShowNotesError, let error = releaseNotesError {
                    inlineErrorLabel(error)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Toggle("Confirm HIG & accessibility audit", isOn: $acceptedTerms)
                    .tint(theme.tintColor)

                if hasAttemptedSubmit, let error = termsError {
                    inlineErrorLabel(error)
                }
            }
        }
    }

    private var submitSection: some View {
        Section {
            Button {
                submitForm()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: activeErrors.isEmpty ? "paperplane.fill" : "checkmark.shield.fill")
                    Text("Validate & Schedule Release")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        }
    }

    @ViewBuilder
    private func validationTrailingIcon(isError: Bool, isValid: Bool) -> some View {
        if isError {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
        } else if isValid {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }

    private func inlineErrorLabel(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.red)
    }

    private func moveFocus(backward: Bool) {
        let order: [FormField] = [.projectName, .ownerEmail, .releaseNotes]
        guard let current = focusedField, let idx = order.firstIndex(of: current) else {
            focusedField = order.first
            return
        }
        let targetIndex = backward ? max(0, idx - 1) : min(order.count - 1, idx + 1)
        focusedField = order[targetIndex]
    }

    private func submitForm() {
        focusedField = nil
        withAnimation(.snappy(duration: 0.22)) {
            hasAttemptedSubmit = true
            touchedFields = [.projectName, .ownerEmail, .releaseNotes]
        }

        guard activeErrors.isEmpty else {
            submissionSucceeded = false
            return
        }

        submissionSucceeded = true
        store.lastSubmittedRelease = "\(projectName) (\(priority.rawValue))"
        showSuccessAlert = true
    }
}
