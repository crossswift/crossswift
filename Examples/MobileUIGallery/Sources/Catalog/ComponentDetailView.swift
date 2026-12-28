import SwiftUI

struct ComponentDetailView: View {
    let component: CatalogComponentKind
    @Bindable var theme: GalleryTheme

    @Environment(\.colorScheme) private var colorScheme

    @State private var inspector = ComponentInspectorState()
    @State private var isCodeExpanded = true
    @State private var copiedFeedback = false

    // Live interactive stage state
    @State private var tapCount = 4
    @State private var togglePrimary = true
    @State private var toggleSecondary = false
    @State private var sliderValue: Double = 0.64
    @State private var steppedValue: Double = 60
    @State private var stepperCount = 3
    @State private var selectedSegment = "Standard"
    @State private var selectedMenuRole = "Editor"
    @State private var selectedWheelChannel = "Beta"
    @State private var selectedDate = Calendar.current.date(byAdding: .day, value: 3, to: .now) ?? .now
    @State private var textInput = "SwiftUI 6 Release"
    @State private var secureInput = "s3cr3t-token"
    @State private var revealPassword = false
    @State private var notesInput = "Adaptive spacing and Dynamic Type verified."
    @State private var progressValue: Double = 0.72
    @State private var isCardDisclosed = true
    @State private var isAlertPresented = false
    @State private var isDialogPresented = false
    @State private var isPopoverPresented = false
    @State private var lastOverlayEvent = "Tap any presentation trigger"

    private var activeTint: Color {
        inspector.tone.resolvedColor(accent: theme.tintColor)
    }

    private var activeControlSize: ControlSize {
        inspector.isCompact ? .small : .regular
    }

    private var surface: GallerySurfaceColors {
        GallerySurfaceColors(colorScheme: colorScheme)
    }

    var body: some View {
        List {
            #if os(Android)
            if component == .buttons {
                Section("Liquid Glass") { GlassShowcase() }
            }
            #endif
            liveStageSection
            inspectorSection
            apiUsageSection
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 4, for: .scrollContent)
        #if os(Android)
        .overlay(alignment: .bottomTrailing) {
            if component == .buttons {
                Button { tapCount += 1 } label: {
                    Image(systemName: "plus")
                        .frame(width: 48, height: 48)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Increment")
                .padding(16)
            }
        }
        #endif
        .navigationTitle(component.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            #if os(Android)
            if component == .buttons {
                ToolbarItem(placement: .bottomBar) {
                    ControlGroup {
                        Button("−") { tapCount -= 1 }
                        Button("+") { tapCount += 1 }
                    }
                    .controlGroupStyle(.navigation)
                }
                ToolbarItem(placement: .bottomBar) { Button("Clear count") { tapCount = 0 } }
            }
            if component == .textFields {
                ToolbarItem(placement: .keyboard) {
                    Button("Clear") { textInput = "" }
                }
            }
            #endif
            ToolbarItem(placement: .topBarTrailing) {
                Button("Reset") {
                    withAnimation(.snappy(duration: 0.22)) {
                        inspector = ComponentInspectorState()
                        tapCount = 4
                    }
                }
                .font(.subheadline)
            }
        }
        .alert("Publish Component Snapshot?", isPresented: $isAlertPresented) {
            Button("Publish") {
                lastOverlayEvent = "Confirmed native alert"
            }
            Button("Cancel", role: .cancel) {
                lastOverlayEvent = "Dismissed native alert"
            }
        } message: {
            Text("Native alerts adapt automatically to Light, Dark, and Dynamic Type.")
        }
        .confirmationDialog("Export Asset", isPresented: $isDialogPresented, titleVisibility: .visible) {
            Button("Save PNG Snapshot") {
                lastOverlayEvent = "Dialog selected: Save PNG"
            }
            Button("Share Swift Snippet") {
                lastOverlayEvent = "Dialog selected: Share Snippet"
            }
            Button("Clear State", role: .destructive) {
                lastOverlayEvent = "Dialog selected: Clear State"
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Live Stage

    private var liveStageSection: some View {
        Section {
            VStack(alignment: .leading, spacing: inspector.isCompact ? 8 : 12) {
                HStack(spacing: 8) {
                    if inspector.showIcons {
                        GalleryIconBadge(
                            systemName: component.systemImage,
                            tint: activeTint,
                            size: inspector.isCompact ? 24 : 28
                        )
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(component.title)
                            .font(inspector.isCompact ? .subheadline.weight(.semibold) : .headline)
                        Text(stageStateSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 6)

                    if inspector.isLoading {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(activeTint)
                            Text("Loading")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(activeTint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(activeTint.opacity(0.14), in: Capsule())
                    } else {
                        GalleryPillBadge(
                            title: inspector.isDisabled ? "Disabled" : inspector.tone.title,
                            tint: inspector.isDisabled ? .secondary : activeTint
                        )
                    }
                }

                Divider()

                stageContent
                    .tint(activeTint)
                    .controlSize(activeControlSize)
                    .disabled(inspector.isDisabled)
                    .opacity(inspector.isDisabled ? 0.55 : 1)
            }
            .padding(.vertical, inspector.isCompact ? 2 : 4)
        } header: {
            Text("Live Stage")
        }
    }

    private var stageStateSummary: String {
        var flags: [String] = []
        flags.append(inspector.isCompact ? "Compact" : "Regular")
        flags.append(inspector.showIcons ? "Icons On" : "Text Only")
        if inspector.isLoading { flags.append("Loading") }
        if inspector.isDisabled { flags.append("Disabled") }
        return flags.joined(separator: " · ")
    }

    @ViewBuilder
    private var stageContent: some View {
        switch component {
        case .buttons:
            buttonsStage
        case .menus:
            menusStage
        case .toggles:
            togglesStage
        case .sliders:
            slidersStage
        case .pickers:
            pickersStage
        case .datePicker:
            datePickerStage
        case .textFields:
            textFieldsStage
        case .formControls:
            formControlsStage
        case .progress:
            progressStage
        case .badges:
            badgesStage
        case .cards:
            cardsStage
        case .grids:
            gridsStage
        case .sheets:
            sheetsStage
        }
    }

    private var buttonsStage: some View {
        VStack(spacing: inspector.isCompact ? 7 : 10) {
            HStack(spacing: 8) {
                Button {
                    tapCount += 1
                } label: {
                    HStack(spacing: 6) {
                        if inspector.isLoading {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else if inspector.showIcons {
                            Image(systemName: "sparkles")
                        }
                        Text(inspector.isLoading ? "Publishing…" : "Prominent")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    tapCount += 1
                } label: {
                    HStack(spacing: 6) {
                        if inspector.showIcons {
                            Image(systemName: "bolt.fill")
                        }
                        Text("Bordered")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 8) {
                Button {
                    tapCount += 1
                } label: {
                    HStack(spacing: 5) {
                        if inspector.showIcons {
                            Image(systemName: "arrow.up.right")
                        }
                        Text("Borderless")
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)

                Button(role: .destructive) {
                    tapCount = 0
                } label: {
                    HStack(spacing: 5) {
                        if inspector.showIcons {
                            Image(systemName: "trash")
                        }
                        Text("Reset (\(tapCount))")
                            .monospacedDigit()
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.red)
            }

            HStack(spacing: 8) {
                Text("Sizes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Mini") { tapCount += 1 }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Button("Small") { tapCount += 1 }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Regular") { tapCount += 1 }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
            }
        }
    }

    private var menusStage: some View {
        VStack(spacing: 10) {
            HStack {
                Menu {
                    Button("Editor", systemImage: "pencil") { selectedMenuRole = "Editor" }
                    Button("Reviewer", systemImage: "checkmark.seal") { selectedMenuRole = "Reviewer" }
                    Divider()
                    Button("Revoke Access", systemImage: "person.badge.minus", role: .destructive) {
                        selectedMenuRole = "Viewer"
                    }
                } label: {
                    HStack(spacing: 6) {
                        if inspector.showIcons {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                        }
                        Text("Role: \(selectedMenuRole)")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }

            ControlGroup {
                Button {
                    tapCount += 1
                } label: {
                    if inspector.showIcons {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    } else {
                        Text("Duplicate")
                    }
                }
                Button {
                    tapCount += 1
                } label: {
                    if inspector.showIcons {
                        Label("Pin", systemImage: "pin.fill")
                    } else {
                        Text("Pin")
                    }
                }
                Button(role: .destructive) {
                    tapCount = 0
                } label: {
                    if inspector.showIcons {
                        Label("Remove", systemImage: "trash")
                    } else {
                        Text("Remove")
                    }
                }
            }
        }
    }

    private var togglesStage: some View {
        VStack(spacing: 10) {
            Toggle(isOn: $togglePrimary) {
                HStack(spacing: 8) {
                    if inspector.showIcons {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(activeTint)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Release Notifications")
                            .font(.subheadline.weight(.medium))
                        Text("Native iOS switch control")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 8) {
                Toggle(isOn: $toggleSecondary) {
                    if inspector.showIcons {
                        Label("Pin Banner", systemImage: toggleSecondary ? "pin.fill" : "pin")
                    } else {
                        Text("Pin Banner")
                    }
                }
                .toggleStyle(.button)
                .buttonStyle(.bordered)

                Toggle(isOn: $togglePrimary) {
                    if inspector.showIcons {
                        Label("Active", systemImage: "checkmark.circle.fill")
                    } else {
                        Text("Active")
                    }
                }
                .toggleStyle(.button)
                .buttonStyle(.borderedProminent)
            }
            #if os(Android)
            Toggle("Pin Banner", isOn: $toggleSecondary).toggleStyle(.checkbox)
            #endif
        }
    }

    private var slidersStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Continuous Volume")
                    .font(.subheadline)
                Spacer()
                Text("\(Int((sliderValue * 100).rounded()))%")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(activeTint)
            }
            Slider(value: $sliderValue, in: 0...1) {
                Text("Volume")
            } minimumValueLabel: {
                if inspector.showIcons {
                    Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
                }
            } maximumValueLabel: {
                if inspector.showIcons {
                    Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("Stepped Quality")
                    .font(.subheadline)
                Spacer()
                Text("\(Int(steppedValue)) fps")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $steppedValue, in: 30...120, step: 30)

            Stepper(value: $stepperCount, in: 1...12) {
                HStack {
                    if inspector.showIcons {
                        Image(systemName: "square.stack.fill").foregroundStyle(activeTint)
                    }
                    Text("Replica Count: \(stepperCount)")
                        .font(.subheadline.monospacedDigit())
                }
            }
        }
    }

    private var pickersStage: some View {
        VStack(spacing: 10) {
            Picker("Mode", selection: $selectedSegment) {
                Text("Standard").tag("Standard")
                Text("Pro").tag("Pro")
                Text("Custom").tag("Custom")
            }
            .pickerStyle(.segmented)

            HStack {
                if inspector.showIcons {
                    Image(systemName: "shippingbox.fill").foregroundStyle(activeTint)
                }
                Text("Release Channel")
                    .font(.subheadline)
                Spacer()
                Picker("Channel", selection: $selectedWheelChannel) {
                    Text("Alpha").tag("Alpha")
                    Text("Beta").tag("Beta")
                    Text("Stable").tag("Stable")
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }

            Picker("Wheel Channel", selection: $selectedWheelChannel) {
                Text("Alpha").tag("Alpha")
                Text("Beta").tag("Beta")
                Text("Stable").tag("Stable")
            }
            .pickerStyle(.wheel)
            .frame(height: 88)
            .clipped()
        }
    }

    private var datePickerStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker(
                "Target Launch",
                selection: $selectedDate,
                displayedComponents: [.date, .hourAndMinute]
            )
            .font(.subheadline)

            HStack {
                if inspector.showIcons {
                    Image(systemName: "calendar").foregroundStyle(activeTint)
                }
                Text("Selected: \(selectedDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var textFieldsStage: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if inspector.showIcons {
                    Image(systemName: "tag.fill").foregroundStyle(activeTint)
                }
                TextField("Release title", text: $textInput)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                if inspector.showIcons {
                    Image(systemName: "lock.fill").foregroundStyle(activeTint)
                }
                Group {
                    if revealPassword {
                        TextField("Signing secret", text: $secureInput)
                    } else {
                        SecureField("Signing secret", text: $secureInput)
                    }
                }
                .textFieldStyle(.roundedBorder)

                Button {
                    revealPassword.toggle()
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                }
                .buttonStyle(.bordered)
            }

            TextField("Release summary…", text: $notesInput, axis: .vertical)
                .lineLimit(2...3)
                .textFieldStyle(.roundedBorder)
        }
    }

    private var formControlsStage: some View {
        VStack(spacing: 8) {
            LabeledContent("Bundle ID", value: "dev.crossswift.examples.gallery.mobile")
                .font(.subheadline)
            Divider()
            LabeledContent("Minimum OS", value: "iOS 18.0")
                .font(.subheadline)
            Divider()
            LabeledContent {
                GalleryPillBadge(title: "Swift 6 Strict", tint: activeTint)
            } label: {
                if inspector.showIcons {
                    Label("Concurrency", systemImage: "checkmark.shield.fill")
                } else {
                    Text("Concurrency")
                }
            }
            .font(.subheadline)
        }
    }

    private var progressStage: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Archive Upload")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(Int((progressValue * 100).rounded()))%")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(activeTint)
                }
                ProgressView(value: progressValue)
            }

            HStack(spacing: 16) {
                Gauge(value: progressValue) {
                    Text("CPU")
                } currentValueLabel: {
                    Text("\(Int((progressValue * 100).rounded()))")
                        .font(.caption2.monospacedDigit())
                }
                .gaugeStyle(.accessoryCircular)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        ProgressView()
                        Text("Indeterminate activity")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Slider(value: $progressValue, in: 0...1)
                }
            }
        }
    }

    private var badgesStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                GalleryPillBadge(title: "Verified", systemImage: inspector.showIcons ? "checkmark.seal.fill" : nil, tint: .green)
                GalleryPillBadge(title: "Beta", systemImage: inspector.showIcons ? "sparkles" : nil, tint: activeTint)
                GalleryPillBadge(title: "3 Warnings", systemImage: inspector.showIcons ? "exclamationmark.triangle.fill" : nil, tint: .orange)
            }

            HStack(spacing: 10) {
                Image(systemName: "tray")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Empty State Pattern")
                        .font(.subheadline.weight(.semibold))
                    Text("Use ContentUnavailableView for zero-result screens.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(surface.elevatedBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var cardsStage: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                metricTile(title: "Latency", value: "14 ms", icon: "bolt.fill")
                metricTile(title: "Frame Rate", value: "120 Hz", icon: "waveform.path.ecg")
            }

            DisclosureGroup("Release Notes Preview", isExpanded: $isCardDisclosed) {
                Text("Grouped surfaces separate hierarchy without heavy shadows or borders.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .font(.subheadline.weight(.medium))
        }
    }

    private func metricTile(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if inspector.showIcons {
                    Image(systemName: icon)
                        .font(.caption)
                        .foregroundStyle(activeTint)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(surface.elevatedBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var gridsStage: some View {
        let columns = [GridItem(.adaptive(minimum: inspector.isCompact ? 85 : 105), spacing: 8)]
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(["Alpha", "Beta", "Gamma", "Delta"], id: \.self) { name in
                VStack(spacing: 4) {
                    if inspector.showIcons {
                        Image(systemName: "square.grid.2x2.fill")
                            .foregroundStyle(activeTint)
                    }
                    Text(name)
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, inspector.isCompact ? 8 : 12)
                .background(surface.elevatedBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var sheetsStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    theme.isInspectorSheetPresented = true
                } label: {
                    if inspector.showIcons {
                        Label("Sheet", systemImage: "rectangle.bottomhalf.inset.filled")
                    } else {
                        Text("Sheet")
                    }
                }
                .buttonStyle(.borderedProminent)

                Button {
                    isAlertPresented = true
                } label: {
                    if inspector.showIcons {
                        Label("Alert", systemImage: "exclamationmark.triangle")
                    } else {
                        Text("Alert")
                    }
                }
                .buttonStyle(.bordered)

                Button {
                    isDialogPresented = true
                } label: {
                    if inspector.showIcons {
                        Label("Dialog", systemImage: "ellipsis.circle")
                    } else {
                        Text("Dialog")
                    }
                }
                .buttonStyle(.bordered)
            }

            HStack {
                Button {
                    isPopoverPresented = true
                } label: {
                    Text("Inspect Popover")
                        .font(.caption.weight(.semibold))
                }
                .popover(isPresented: $isPopoverPresented) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Native Popover")
                            .font(.headline)
                        Text("Adapts cleanly across compact and regular size classes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .presentationCompactAdaptation(.popover)
                }

                Spacer()

                Text(lastOverlayEvent)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Interactive Inspector

    private var inspectorSection: some View {
        Section("Interactive Inspector") {
            VStack(spacing: 10) {
                Picker("Tone", selection: $inspector.tone) {
                    ForEach(InspectorTone.allCases) { tone in
                        Text(tone.title).tag(tone)
                    }
                }
                .pickerStyle(.segmented)

                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        inspectorToggleCell("Disabled", isOn: $inspector.isDisabled)
                        inspectorToggleCell("Loading", isOn: $inspector.isLoading)
                    }
                    GridRow {
                        inspectorToggleCell("Compact", isOn: $inspector.isCompact)
                        inspectorToggleCell("Icons", isOn: $inspector.showIcons)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func inspectorToggleCell(
        _ title: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            Toggle(title, isOn: isOn)
                .labelsHidden()
                .controlSize(.mini)
                .tint(activeTint)
                .scaleEffect(0.84, anchor: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(surface.elevatedBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Swift API Usage

    private var apiUsageSection: some View {
        Section {
            DisclosureGroup(isExpanded: $isCodeExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(generatedSwiftSnippet)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .background(
                        surface.codeBackground,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(surface.hairlineBorder, lineWidth: 1)
                    }

                    HStack {
                        Text("Live SwiftUI modifier preview")
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        Spacer()

                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                copiedFeedback = true
                            }
                            Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                copiedFeedback = false
                            }
                        } label: {
                            Label(
                                copiedFeedback ? "Snippet Ready" : "Snapshot API",
                                systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(activeTint)
                    Text("Swift API Usage")
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
    }

    private var generatedSwiftSnippet: String {
        var lines: [String] = []
        switch component {
        case .buttons:
            lines.append("Button { handleAction() } label: {")
            if inspector.isLoading {
                lines.append("    ProgressView().controlSize(.mini)")
                lines.append("    Text(\"Publishing…\")")
            } else if inspector.showIcons {
                lines.append("    Label(\"Prominent\",")
                lines.append("          systemImage: \"sparkles\")")
            } else {
                lines.append("    Text(\"Prominent\")")
            }
            lines.append("}")
            lines.append(".buttonStyle(.borderedProminent)")
        case .toggles:
            lines.append("Toggle(isOn: $isEnabled) {")
            lines.append(inspector.showIcons ? "    Label(\"Notifications\", systemImage: \"bell.badge.fill\")" : "    Text(\"Notifications\")")
            lines.append("}")
        case .sliders:
            lines.append("Slider(value: $volume, in: 0...1)")
            lines.append("Stepper(\"Replicas: \\(count)\", value: $count, in: 1...12)")
        case .pickers:
            lines.append("Picker(\"Mode\", selection: $mode) {")
            lines.append("    ForEach(Mode.allCases) { Text($0.title) }")
            lines.append("}.pickerStyle(.segmented)")
        case .sheets:
            lines.append(".sheet(isPresented: $showInspector) {")
            lines.append("    InspectorSheet()")
            lines.append("        .presentationDetents([.medium, .large])")
            lines.append("}")
        default:
            lines.append("// \(component.title)")
            lines.append(inspector.showIcons
                ? "Label(\"\(component.title)\", systemImage: \"\(component.systemImage)\")"
                : "Text(\"\(component.title)\")")
        }

        if inspector.isCompact {
            lines.append(".controlSize(.small)")
        }
        if inspector.tone != .accent {
            lines.append(".tint(\(inspector.tone.swiftExpression))")
        }
        if inspector.isDisabled {
            lines.append(".disabled(true)")
        }
        return lines.joined(separator: "\n")
    }
}

#if os(Android)
private struct GlassShowcase: View {
    @Namespace private var glass
    @State private var joined = false
    @State private var count = 0
    @State private var message = "Long press for actions"

    var body: some View {
        VStack(spacing: 14) {
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: joined ? 8 : 28) {
                    Image(systemName: "sparkles")
                        .frame(width: 48, height: 48)
                        .glassEffect(.clear.interactive(), in: Circle())
                        .glassEffectID("sparkle", in: glass)
                        .glassEffectUnion(id: joined ? "actions" : nil, namespace: glass)
                    Text(joined ? "Joined" : "Glass")
                        .font(.headline)
                        .frame(width: joined ? 108 : 78, height: 48)
                        .glassEffect(.regular.tint(.blue.opacity(0.25)).interactive())
                        .glassEffectID("label", in: glass)
                        .glassEffectUnion(id: joined ? "actions" : nil, namespace: glass)
                        .glassEffectTransition(.matchedGeometry)
                    if !joined {
                        Image(systemName: "heart.fill")
                            .frame(width: 48, height: 48)
                            .glassEffect(.regular, in: Circle())
                            .glassEffectTransition(.materialize)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 92)
                .background {
                    LinearGradient(colors: [.blue, .mint, .orange], startPoint: .leading, endPoint: .trailing)
                }
            }
            HStack {
                Button(joined ? "Separate" : "Join") { joined.toggle() }
                    .buttonStyle(.glass)
                Button("Add") { count += 1 }
                    .buttonStyle(.glassProminent)
                    .badge(count)
            }
            Text(message)
                .font(.subheadline)
                .padding(10)
                .glassEffect(.regular.interactive())
                .contextMenu {
                    Button("Reset count") {
                        count = 0
                        message = "Count reset"
                    }
                    Button("Add one") {
                        count += 1
                        message = "Added one"
                    }
                }
        }
        .padding(.vertical, 6)
    }
}
#endif
