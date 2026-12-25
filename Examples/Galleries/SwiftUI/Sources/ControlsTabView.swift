import SwiftUI

enum ControlsFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case active = "Active"
    case pinned = "Pinned"

    var id: String { rawValue }
}

struct ControlsTabView: View {
    let theme: GalleryTheme

    @State private var interactionCount = 12
    @State private var lastAction = "Ready"
    @State private var selectedFilter: ControlsFilter = .all
    @State private var hapticFeedback = true
    @State private var intensity: Double = 0.68
    @State private var batchSize = 3
    @State private var quickLabel = "Release Candidate"

    private var intensityPercent: Int {
        Int((intensity * 100).rounded())
    }

    var body: some View {
        NavigationStack {
            List {
                statusHeaderSection
                buttonStylesSection
                controlsSection
                inputSection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Controls")
        }
    }

    private var statusHeaderSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "dial.high.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(
                            theme.tintColor.gradient,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Native Control Surface")
                            .font(.headline)
                        Text(lastAction)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Text("\(interactionCount)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.tintColor)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(theme.tintColor.opacity(0.14), in: Capsule())
                        .accessibilityLabel("\(interactionCount) interactions")
                }

                Divider()

                HStack(spacing: 0) {
                    statusMetric(title: "Filter", value: selectedFilter.rawValue)
                    statusMetric(title: "Intensity", value: "\(intensityPercent)%")
                    statusMetric(title: "Batch", value: "\(batchSize)x")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func statusMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttonStylesSection: some View {
        Section("Button Styles") {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        recordAction("Prominent tap", delta: 1)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                            Text("Increment")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        recordAction("Bordered boost", delta: 5)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill")
                            Text("Boost +5")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 10) {
                    Button {
                        recordAction("Borderless ping", delta: 1)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform")
                            Text("Ping")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderless)

                    Button(role: .destructive) {
                        interactionCount = 0
                        lastAction = "Counter reset"
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.counterclockwise")
                            Text("Reset")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var controlsSection: some View {
        Section("Selection & Feedback") {
            Picker("Scope", selection: $selectedFilter) {
                ForEach(ControlsFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedFilter) { _, value in
                lastAction = "Filter set to \(value.rawValue)"
            }

            Toggle(isOn: $hapticFeedback) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Haptic Feedback")
                        Text("Subtle tactile response on tap")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    GalleryIconBadge(systemName: "hand.tap.fill", tint: theme.tintColor)
                }
            }
            .onChange(of: hapticFeedback) { _, enabled in
                lastAction = enabled ? "Haptics enabled" : "Haptics muted"
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Intensity")
                    Spacer()
                    Text("\(intensityPercent)%")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Slider(value: $intensity, in: 0...1)

                ProgressView(value: intensity)
                    .tint(theme.tintColor)
            }
            .padding(.vertical, 2)

            Stepper(value: $batchSize, in: 1...12) {
                HStack {
                    Text("Batch Size")
                    Spacer()
                    Text("\(batchSize) items")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var inputSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "tag.fill")
                    .foregroundStyle(theme.tintColor)
                TextField("Label for next action", text: $quickLabel)
                    .textInputAutocapitalization(.words)
            }
        } header: {
            Text("Text Input")
        } footer: {
            Text("\(quickLabel.count) characters · Active tint: \(theme.accent.title)")
        }
    }

    private func recordAction(_ title: String, delta: Int) {
        interactionCount += delta
        lastAction = title
    }
}
