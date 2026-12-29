import SwiftUI

/// Mobile Swift API Usage disclosure and transient feedback specimens registered under
/// `GalleryButtonEventsGroup`, grounded in `MobileUIGallery/Sources/Catalog/ComponentDetailView.swift`
/// (`apiUsageSection`, ~line 804).
///
/// Matches the original gallery behavior faithfully:
/// - `DisclosureGroup` collapses/expands the monospaced SwiftUI button snippet.
/// - Tapping `Snapshot API` only toggles local transient UI feedback (`Snippet Ready` for 1.5s)
///   and never accesses the system clipboard.
extension GalleryButtonEventsGroup {
  static let mobileAPIUsageSpecimens: [GallerySpecimen] = apiUsageRows.map { $0.build() }

  private static let apiUsageRows: [APIUsageRow] = [
    .init(
      id: "mobile.buttons.apiUsage.collapseAndFeedback",
      styleName: "disclosure.feedback",
      variant: "apiUsage.collapseAndFeedback",
      state: "interactive",
      title: "Swift API Usage",
      summary: "Expanded Swift API Usage DisclosureGroup with Snapshot API button showing transient 1.5s Snippet Ready UI feedback (no clipboard access)",
      initialExpanded: true,
      initialFeedback: false,
      planIDs: ["mobile/catalog/buttons/api-usage/collapse-and-copy"]
    ),
    .init(
      id: "mobile.buttons.apiUsage.collapsed",
      styleName: "disclosure.collapsed",
      variant: "apiUsage.disclosure",
      state: "collapsed",
      title: "API Usage Closed",
      summary: "Collapsed Swift API Usage DisclosureGroup hiding the code snippet until toggled open",
      initialExpanded: false,
      initialFeedback: false
    ),
    .init(
      id: "mobile.buttons.apiUsage.feedbackPreview",
      styleName: "disclosure.feedbackPreview",
      variant: "apiUsage.feedback",
      state: "snippetReady",
      title: "Snippet Ready",
      summary: "Static-safe preview of expanded Swift API Usage showing Snippet Ready checkmark UI feedback (tapping runs the 1.5s reset cycle, no clipboard access)",
      initialExpanded: true,
      initialFeedback: true
    ),
    .init(
      id: "mobile.buttons.apiUsage.disabled",
      styleName: "disclosure.disabled",
      variant: "apiUsage.collapseAndFeedback",
      state: "disabled",
      title: "API Usage Off",
      summary: "Disabled Swift API Usage DisclosureGroup verifying collapse and Snapshot API UI feedback stay inactive",
      initialExpanded: true,
      initialFeedback: false,
      isEnabled: false
    ),
  ]
}

// MARK: - Composable Specimen Row

private struct APIUsageRow: Sendable {
  let id: String
  let styleName: String
  let variant: String
  let state: String
  let title: String
  let summary: String
  let initialExpanded: Bool
  let initialFeedback: Bool
  let isEnabled: Bool
  let planIDs: [String]

  init(
    id: String,
    styleName: String,
    variant: String,
    state: String,
    title: String,
    summary: String,
    initialExpanded: Bool,
    initialFeedback: Bool,
    isEnabled: Bool = true,
    planIDs: [String] = []
  ) {
    self.id = id
    self.styleName = styleName
    self.variant = variant
    self.state = state
    self.title = title
    self.summary = summary
    self.initialExpanded = initialExpanded
    self.initialFeedback = initialFeedback
    self.isEnabled = isEnabled
    self.planIDs = planIDs
  }

  func build() -> GallerySpecimen {
    let expanded = initialExpanded
    let feedback = initialFeedback
    return GalleryButtonEventsGroup.specimen(
      id,
      platform: .mobile,
      controlKind: "apiUsage",
      styleName: styleName,
      variant: variant,
      state: state,
      title: title,
      summary: summary,
      isEnabled: isEnabled,
      initialValueDescription: MobileAPIUsageInteractionView.formatStatus(
        expanded: expanded,
        feedbackActive: feedback,
        toggles: 0,
        taps: 0,
        clears: 0
      ),
      planIDs: planIDs
    ) { status in
      AnyView(
        MobileAPIUsageInteractionView(
          initialExpanded: expanded,
          initialFeedback: feedback,
          status: status
        )
      )
    }
  }
}

// MARK: - Mobile API Usage Interactive View

private struct MobileAPIUsageInteractionView: View {
  private static let feedbackDurationNanoseconds: UInt64 = 1_500_000_000
  private static let buttonSnippet =
    "Button { handleAction() } label: { Label(\"Prominent\", systemImage: \"sparkles\") }.buttonStyle(.borderedProminent)"

  let status: Binding<String>?

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.isEnabled) private var isEnabled

  @State private var isCodeExpanded: Bool
  @State private var isFeedbackActive: Bool
  @State private var toggleCount = 0
  @State private var tapCount = 0
  @State private var clearCount = 0
  @State private var feedbackToken = 0

  nonisolated init(
    initialExpanded: Bool,
    initialFeedback: Bool,
    status: Binding<String>?
  ) {
    self.status = status
    self._isCodeExpanded = State(initialValue: initialExpanded)
    self._isFeedbackActive = State(initialValue: initialFeedback)
  }

  private var cardBackground: Color {
    colorScheme == .dark ? Color(white: 0.13) : Color(red: 0.96, green: 0.962, blue: 0.978)
  }

  private var codeBackground: Color {
    colorScheme == .dark
      ? Color(red: 0.07, green: 0.08, blue: 0.10)
      : Color.white
  }

  private var hairlineBorder: Color {
    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
  }

  var body: some View {
    let expandedState = $isCodeExpanded
    let feedbackState = $isFeedbackActive
    let togglesState = $toggleCount
    let tapsState = $tapCount
    let clearsState = $clearCount
    let enabled = isEnabled
    let statusBinding = status

    let expandedBinding = Binding<Bool>(
      get: { expandedState.wrappedValue },
      set: { nextExpanded in
        guard enabled, nextExpanded != expandedState.wrappedValue else { return }
        expandedState.wrappedValue = nextExpanded
        let nextToggles = togglesState.wrappedValue + 1
        togglesState.wrappedValue = nextToggles
        statusBinding?.wrappedValue = Self.formatStatus(
          expanded: nextExpanded,
          feedbackActive: feedbackState.wrappedValue,
          toggles: nextToggles,
          taps: tapsState.wrappedValue,
          clears: clearsState.wrappedValue
        )
      }
    )

    VStack(alignment: .leading, spacing: 0) {
      DisclosureGroup(isExpanded: expandedBinding) {
        VStack(alignment: .leading, spacing: 3) {
          ScrollView(.horizontal, showsIndicators: false) {
            Text(verbatim: Self.buttonSnippet)
              .font(.system(size: 8.5, design: .monospaced))
              .foregroundStyle(.primary)
              .textSelection(.enabled)
              .lineLimit(1)
              .fixedSize(horizontal: true, vertical: false)
          }
          .frame(height: 13)
          .padding(.horizontal, 5)
          .padding(.vertical, 3)
          .background(
            codeBackground,
            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
              .strokeBorder(hairlineBorder, lineWidth: 0.75)
              .allowsHitTesting(false)
          }

          HStack(spacing: 4) {
            Text(isFeedbackActive ? "1.5s" : "Live")
              .font(.system(size: 8))
              .foregroundStyle(.secondary)
              .lineLimit(1)

            Spacer(minLength: 2)

            Button {
              triggerSnapshotFeedback()
            } label: {
              Label(
                isFeedbackActive ? "Snippet Ready" : "Snapshot API",
                systemImage: isFeedbackActive ? "checkmark" : "doc.on.doc"
              )
              .font(.system(size: 8.5, weight: .semibold))
              .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .layoutPriority(1)
          }
        }
        .padding(.top, 2)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.left.forwardslash.chevron.right")
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(Color.blue)
          Text("Swift API Usage")
            .font(.system(size: 9.5, weight: .semibold))
            .lineLimit(1)
        }
      }
    }
    .padding(.horizontal, 5)
    .padding(.vertical, 4)
    .frame(width: 146)
    .frame(maxHeight: 80)
    .clipped()
    .background(cardBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 9, style: .continuous)
        .strokeBorder(hairlineBorder, lineWidth: 0.75)
        .allowsHitTesting(false)
    }
    .task(id: feedbackToken) {
      await clearFeedbackAfterDelay()
    }
  }

  private func triggerSnapshotFeedback() {
    guard isEnabled else { return }
    let nextTaps = tapCount + 1
    tapCount = nextTaps
    withAnimation(.easeInOut(duration: 0.2)) {
      isFeedbackActive = true
    }
    feedbackToken += 1
    status?.wrappedValue = Self.formatStatus(
      expanded: isCodeExpanded,
      feedbackActive: true,
      toggles: toggleCount,
      taps: nextTaps,
      clears: clearCount
    )
  }

  @MainActor
  private func clearFeedbackAfterDelay() async {
    guard feedbackToken > 0 else { return }
    try? await Task.sleep(nanoseconds: Self.feedbackDurationNanoseconds)
    guard !Task.isCancelled else { return }
    let nextClears = clearCount + 1
    clearCount = nextClears
    withAnimation(.easeInOut(duration: 0.2)) {
      isFeedbackActive = false
    }
    status?.wrappedValue = Self.formatStatus(
      expanded: isCodeExpanded,
      feedbackActive: false,
      toggles: toggleCount,
      taps: tapCount,
      clears: nextClears
    )
  }

  nonisolated static func formatStatus(
    expanded: Bool,
    feedbackActive: Bool,
    toggles: Int,
    taps: Int,
    clears: Int
  ) -> String {
    let disclosure = expanded ? "Expanded" : "Collapsed"
    let feedback: String
    if feedbackActive {
      feedback = taps > 0 ? "Snippet Ready (1.5s UI feedback)" : "Snippet Ready (preview)"
    } else if clears > 0 {
      feedback = "Snapshot API (cleared #\(clears))"
    } else {
      feedback = "Snapshot API"
    }
    return "\(disclosure) · \(feedback) · Toggles: \(toggles) · Taps: \(taps)"
  }
}
