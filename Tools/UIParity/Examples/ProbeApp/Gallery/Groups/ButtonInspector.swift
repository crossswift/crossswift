import SwiftUI

/// Mobile button inspector & stage specimens registered under `GalleryButtonEventsGroup`,
/// grounded in `MobileUIGallery/Sources/Catalog/ComponentDetailView.swift` (excluding liquid glass).
extension GalleryButtonEventsGroup {
  static let mobileButtonsInspectorTemplate = GalleryPageTemplate(
    slug: "mobile-buttons-inspector",
    title: "Mobile Button Inspector",
    platform: .mobile,
    category: .buttons,
    specimens: [
      specimen(
        "mobile.buttons.inspector.loading",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "loading",
        variant: "inspector.loading",
        state: "interactive",
        title: "Loading",
        summary: "Mobile button inspector Loading switch toggling Publishing… button and spinner badge",
        initialValueDescription: "Loading: Off · Prominent",
        planIDs: ["mobile/catalog/buttons/inspector/loading"]
      ) { status in
        AnyView(MobileInspectorLoadingView(status: status))
      },
      specimen(
        "mobile.buttons.inspector.loadingPreview",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "loadingStatic",
        variant: "inspector.loading",
        state: "staticPreview",
        title: "Publishing…",
        summary: "Static-safe mobile inspector loading preview with determinate progress bar and Loading badge",
        initialValueDescription: "Loading: On · 65%"
      ) { status in
        AnyView(MobileInspectorLoadingPreviewView(status: status))
      },
      specimen(
        "mobile.buttons.inspector.disabledCompactDanger",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "disabledCompactDanger",
        variant: "inspector.combined",
        state: "interactive",
        title: "Inspector",
        summary: "Mobile button inspector toggling Danger tone, Disabled (0.55 opacity), and Compact size live",
        initialValueDescription: "Tone: Accent · Size: Regular · Enabled",
        planIDs: ["mobile/catalog/buttons/inspector/disabled-compact-danger"]
      ) { status in
        AnyView(
          MobileInspectorCombinedView(
            initialDanger: false,
            initialDisabled: false,
            initialCompact: false,
            status: status
          )
        )
      },
      specimen(
        "mobile.buttons.inspector.dangerDisabledCompact.applied",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "disabledCompactDanger.applied",
        variant: "inspector.combined",
        state: "applied",
        title: "Danger Disabled",
        summary: "Mobile button inspector pre-applied with Danger tone, Disabled (0.55 opacity), and Compact small size",
        initialValueDescription: "Tone: Danger · Size: Compact · Disabled (0.55)"
      ) { status in
        AnyView(
          MobileInspectorCombinedView(
            initialDanger: true,
            initialDisabled: true,
            initialCompact: true,
            status: status
          )
        )
      },
      specimen(
        "mobile.buttons.inspector.disabled",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "disabled",
        variant: "inspector.disabled",
        state: "interactive",
        title: "Disabled",
        summary: "Mobile button inspector Disabled switch toggling button disabled state and 0.55 opacity",
        initialValueDescription: "Disabled: Off · Taps: 0"
      ) { status in
        AnyView(MobileInspectorDisabledView(status: status))
      },
      specimen(
        "mobile.buttons.inspector.compact",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "compact",
        variant: "inspector.compact",
        state: "interactive",
        title: "Compact",
        summary: "Mobile button inspector Compact switch toggling button controlSize between regular and small",
        initialValueDescription: "Size: Regular · Taps: 0"
      ) { status in
        AnyView(MobileInspectorCompactView(status: status))
      },
      specimen(
        "mobile.buttons.inspector.danger",
        platform: .mobile,
        controlKind: "buttonInspector",
        styleName: "tone",
        variant: "inspector.tone",
        state: "interactive",
        title: "Tone",
        summary: "Mobile button inspector Tone picker switching button tint between Accent and Danger",
        initialValueDescription: "Tone: Accent · Taps: 0"
      ) { status in
        AnyView(MobileInspectorToneView(status: status))
      },
      specimen(
        "mobile.buttons.stage.resetCounter",
        platform: .mobile,
        controlKind: "buttonStage",
        styleName: "resetCounter",
        variant: "stage.reset",
        state: "interactive",
        title: "Reset (4)",
        summary: "Mobile button stage Prominent increment paired with destructive Reset counter button",
        initialValueDescription: "Count: 4",
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ) { status in
        AnyView(MobileButtonsResetCounterView(status: status))
      },
    ] + mobileAPIUsageSpecimens
  )
}

// MARK: - Mobile Inspector Views

private struct MobileInspectorLoadingView: View {
  let status: Binding<String>?
  @State private var isLoading = false
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let loadingState = $isLoading
    let statusBinding = status
    let loadingBinding = Binding(
      get: { loadingState.wrappedValue },
      set: { nextLoading in
        loadingState.wrappedValue = nextLoading
        statusBinding?.wrappedValue = nextLoading
          ? "Loading: On · Publishing…"
          : "Loading: Off · Prominent"
      }
    )
    // Only render the indeterminate spinner in interactive single-demo mode (`status != nil`)
    // after the user toggles Loading on; chart capture stays 100% deterministic across frames.
    let showLiveSpinner = isLoading && status != nil

    VStack(spacing: 5) {
      HStack(spacing: 5) {
        if isLoading {
          HStack(spacing: 4) {
            if showLiveSpinner {
              ProgressView()
                .controlSize(.mini)
                .tint(.blue)
            } else {
              Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 8.5, weight: .semibold))
            }
            Text("Loading")
              .font(.system(size: 9.5, weight: .semibold))
              .lineLimit(1)
          }
          .foregroundStyle(Color.blue)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Color.blue.opacity(0.14), in: Capsule())
        } else {
          Text("Loading")
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 2)
        Toggle("Loading", isOn: loadingBinding)
          .toggleStyle(.switch)
          .labelsHidden()
          .controlSize(.mini)
          .fixedSize()
      }

      Button {
        let nextCount = tapCount + 1
        tapCount = nextCount
        status?.wrappedValue = "Loading: \(isLoading ? "On" : "Off") · Taps: \(nextCount)"
      } label: {
        HStack(spacing: 5) {
          if showLiveSpinner {
            ProgressView()
              .controlSize(.mini)
              .tint(.white)
          } else if isLoading {
            Image(systemName: "arrow.triangle.2.circlepath")
              .font(.caption2)
          } else {
            Image(systemName: "sparkles")
              .font(.caption2)
          }
          Text(isLoading ? "Publishing…" : "Prominent")
            .font(.caption.weight(.semibold))
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.small)
    }
    .frame(width: 138)
  }
}

private struct MobileInspectorLoadingPreviewView: View {
  private static let progressSteps: [Double] = [0.35, 0.65, 1.0]

  let status: Binding<String>?
  @State private var stepIndex = 1

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let progress = Self.progressSteps[stepIndex % Self.progressSteps.count]
    let percent = Int((progress * 100).rounded())

    VStack(spacing: 5) {
      HStack(spacing: 5) {
        Text("Loading")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(Color.blue)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Color.blue.opacity(0.14), in: Capsule())
        ProgressView(value: progress)
          .tint(.blue)
      }

      Button {
        let nextIndex = (stepIndex + 1) % Self.progressSteps.count
        stepIndex = nextIndex
        let nextPercent = Int((Self.progressSteps[nextIndex] * 100).rounded())
        status?.wrappedValue = "Loading: On · \(nextPercent)%"
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "arrow.triangle.2.circlepath")
            .font(.caption2)
          Text("Publishing… \(percent)%")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.small)
    }
    .frame(width: 138)
  }
}

private struct MobileInspectorCombinedView: View {
  let status: Binding<String>?
  @State private var isDanger: Bool
  @State private var isDisabled: Bool
  @State private var isCompact: Bool
  @State private var tapCount = 0

  nonisolated init(
    initialDanger: Bool,
    initialDisabled: Bool,
    initialCompact: Bool,
    status: Binding<String>?
  ) {
    self.status = status
    self._isDanger = State(initialValue: initialDanger)
    self._isDisabled = State(initialValue: initialDisabled)
    self._isCompact = State(initialValue: initialCompact)
  }

  var body: some View {
    VStack(spacing: 6) {
      HStack(spacing: 4) {
        MobileInspectorChipButton("Danger", active: isDanger, tint: .red) {
          let nextDanger = !isDanger
          isDanger = nextDanger
          reportState(danger: nextDanger, disabled: isDisabled, compact: isCompact)
        }
        MobileInspectorChipButton("Disabled", active: isDisabled, tint: .gray) {
          let nextDisabled = !isDisabled
          isDisabled = nextDisabled
          reportState(danger: isDanger, disabled: nextDisabled, compact: isCompact)
        }
        MobileInspectorChipButton("Compact", active: isCompact, tint: .blue) {
          let nextCompact = !isCompact
          isCompact = nextCompact
          reportState(danger: isDanger, disabled: isDisabled, compact: nextCompact)
        }
      }

      Button {
        guard !isDisabled else { return }
        let nextCount = tapCount + 1
        tapCount = nextCount
        status?.wrappedValue =
          "Tone: \(isDanger ? "Danger" : "Accent") · Size: \(isCompact ? "Compact" : "Regular") · Taps: \(nextCount)"
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "sparkles")
            .font(.caption2)
          Text("Prominent")
            .lineLimit(1)
        }
      }
      .buttonStyle(.borderedProminent)
      .tint(isDanger ? .red : .blue)
      .controlSize(isCompact ? .small : .regular)
      .disabled(isDisabled)
      .opacity(isDisabled ? 0.55 : 1.0)
      .fixedSize()
    }
    .frame(width: 142)
  }

  private func reportState(danger: Bool, disabled: Bool, compact: Bool) {
    let tone = danger ? "Danger" : "Accent"
    let size = compact ? "Compact" : "Regular"
    let availability = disabled ? "Disabled (0.55)" : "Enabled"
    status?.wrappedValue = "Tone: \(tone) · Size: \(size) · \(availability)"
  }
}

private struct MobileInspectorDisabledView: View {
  let status: Binding<String>?
  @State private var isDisabled = false
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let disabledState = $isDisabled
    let tapsState = $tapCount
    let statusBinding = status
    let disabledBinding = Binding(
      get: { disabledState.wrappedValue },
      set: { nextDisabled in
        disabledState.wrappedValue = nextDisabled
        statusBinding?.wrappedValue = nextDisabled
          ? "Disabled: On · Opacity 0.55"
          : "Disabled: Off · Taps: \(tapsState.wrappedValue)"
      }
    )

    VStack(spacing: 5) {
      HStack(spacing: 6) {
        Text("Disabled")
          .font(.system(size: 10.5, weight: .medium))
          .foregroundStyle(.secondary)
          .lineLimit(1)
        Spacer(minLength: 2)
        Toggle("Disabled", isOn: disabledBinding)
          .toggleStyle(.switch)
          .labelsHidden()
          .controlSize(.mini)
          .fixedSize()
      }

      Button {
        guard !isDisabled else { return }
        let nextCount = tapCount + 1
        tapCount = nextCount
        status?.wrappedValue = "Disabled: Off · Taps: \(nextCount)"
      } label: {
        Text("Prominent")
          .font(.caption.weight(.semibold))
          .lineLimit(1)
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.small)
      .disabled(isDisabled)
      .opacity(isDisabled ? 0.55 : 1.0)
    }
    .frame(width: 138)
  }
}

private struct MobileInspectorCompactView: View {
  let status: Binding<String>?
  @State private var isCompact = false
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let compactState = $isCompact
    let tapsState = $tapCount
    let statusBinding = status
    let compactBinding = Binding(
      get: { compactState.wrappedValue },
      set: { nextCompact in
        compactState.wrappedValue = nextCompact
        statusBinding?.wrappedValue =
          "Size: \(nextCompact ? "Compact (Small)" : "Regular") · Taps: \(tapsState.wrappedValue)"
      }
    )

    VStack(spacing: 5) {
      HStack(spacing: 6) {
        Text("Compact")
          .font(.system(size: 10.5, weight: .medium))
          .foregroundStyle(.secondary)
          .lineLimit(1)
        Spacer(minLength: 2)
        Toggle("Compact", isOn: compactBinding)
          .toggleStyle(.switch)
          .labelsHidden()
          .controlSize(.mini)
          .fixedSize()
      }

      Button {
        let nextCount = tapCount + 1
        tapCount = nextCount
        status?.wrappedValue =
          "Size: \(isCompact ? "Compact (Small)" : "Regular") · Taps: \(nextCount)"
      } label: {
        Text("Prominent")
          .lineLimit(1)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(isCompact ? .small : .regular)
      .fixedSize()
    }
    .frame(width: 138)
  }
}

private struct MobileInspectorToneView: View {
  let status: Binding<String>?
  @State private var selectedTone = 0
  @State private var tapCount = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    let toneState = $selectedTone
    let tapsState = $tapCount
    let statusBinding = status
    let toneBinding = Binding(
      get: { toneState.wrappedValue },
      set: { nextTone in
        toneState.wrappedValue = nextTone
        let toneName = nextTone == 1 ? "Danger (Red)" : "Accent"
        statusBinding?.wrappedValue = "Tone: \(toneName) · Taps: \(tapsState.wrappedValue)"
      }
    )
    let isDanger = selectedTone == 1

    VStack(spacing: 5) {
      Picker("Tone", selection: toneBinding) {
        Text("Accent").tag(0)
        Text("Danger").tag(1)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .controlSize(.mini)

      Button {
        let nextCount = tapCount + 1
        tapCount = nextCount
        status?.wrappedValue = "Tone: \(isDanger ? "Danger (Red)" : "Accent") · Taps: \(nextCount)"
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "sparkles")
            .font(.caption2)
          Text("Prominent")
            .font(.caption.weight(.semibold))
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .tint(isDanger ? .red : .blue)
      .controlSize(.small)
    }
    .frame(width: 138)
  }
}

private struct MobileButtonsResetCounterView: View {
  let status: Binding<String>?
  @State private var count = 4

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  var body: some View {
    HStack(spacing: 6) {
      Button("+1") {
        let nextCount = count + 1
        count = nextCount
        status?.wrappedValue = "Count: \(nextCount)"
      }
      .buttonStyle(.borderedProminent)

      Button(role: .destructive) {
        count = 0
        status?.wrappedValue = "Count: 0 (Reset)"
      } label: {
        Text("Reset (\(count))")
          .monospacedDigit()
          .lineLimit(1)
      }
      .buttonStyle(.bordered)
      .tint(.red)
    }
    .controlSize(.small)
    .fixedSize()
  }
}

private struct MobileInspectorChipButton: View {
  let title: String
  let active: Bool
  let tint: Color
  let action: () -> Void

  init(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) {
    self.title = title
    self.active = active
    self.tint = tint
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(verbatim: title)
        .font(.system(size: 8.5, weight: .semibold))
        .foregroundStyle(active ? Color.white : tint)
        .lineLimit(1)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(active ? tint : tint.opacity(0.14), in: Capsule())
    }
    .buttonStyle(.plain)
  }
}
