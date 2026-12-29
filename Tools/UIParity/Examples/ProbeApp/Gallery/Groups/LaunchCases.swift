import Foundation
import SwiftUI

/// Launch-presented mobile root inspector sheet (`GALLERY_SHEET=1`) and genuine `SwiftLogo`
/// template asset specimens grounded in `MobileUIGallery`.
enum GalleryLaunchCasesGroup: GalleryGroup {
  static let groupID = "composition"

  static let templates: [GalleryPageTemplate] = [
    GalleryPageTemplate(
      slug: "mobile-launch-cases",
      title: "Mobile Launch & Template Cases",
      platform: .mobile,
      category: .composition,
      specimens: [
        GallerySpecimen(
          id: "mobile.launch.root.sheet.launchPresented",
          platform: .mobile,
          category: .composition,
          variant: "root.launchPresented",
          state: "launchPresented",
          title: "Launch Sheet",
          summary: "Launch-presented root inspector sheet (GALLERY_SHEET=1) with static launch entry card and interactive auto-presented sheet",
          planIDs: ["mobile/root/sheet/launch-presented"],
          control: .custom(
            GalleryCustomControlSpec(
              controlKind: "sheet",
              styleName: "launchPresented",
              initialValueDescription: LaunchInspectorSheetView.initialStatus
            ) { status in
              AnyView(LaunchInspectorSheetView(status: status))
            }
          )
        ),
        GallerySpecimen(
          id: "mobile.launch.iconBadge.swiftLogo",
          platform: .mobile,
          category: .composition,
          variant: "iconBadge.swiftLogo",
          state: "template38",
          title: "SwiftLogo Badge",
          summary: "38pt GalleryIconBadge initialized with genuine SwiftLogo template asset image",
          planIDs: ["mobile/shared/icon-badge/icon/custom-template-image"],
          control: .custom(
            GalleryCustomControlSpec(
              controlKind: "iconBadge",
              styleName: "template38",
              initialValueDescription: "Badge: SwiftLogo · Blue · 38pt"
            ) { status in
              AnyView(LaunchSwiftLogoBadgeView(isDisabled: false, status: status))
            }
          )
        ),
        GallerySpecimen(
          id: "mobile.launch.iconBadge.swiftLogo.tinted",
          platform: .mobile,
          category: .composition,
          variant: "image.swiftLogo",
          state: "templateTinted",
          title: "SwiftLogo Template",
          summary: "Direct 28pt SwiftLogo asset image rendered in template mode with interactive accent tint",
          control: .custom(
            GalleryCustomControlSpec(
              controlKind: "iconBadge",
              styleName: "templateTinted",
              initialValueDescription: "Image: SwiftLogo · Blue · 28pt"
            ) { status in
              AnyView(LaunchSwiftLogoImageView(status: status))
            }
          )
        ),
        GallerySpecimen(
          id: "mobile.launch.iconBadge.swiftLogo.disabled",
          platform: .mobile,
          category: .composition,
          variant: "iconBadge.swiftLogo",
          state: "disabled",
          title: "SwiftLogo Disabled",
          summary: "Disabled 38pt GalleryIconBadge hosting SwiftLogo template asset image",
          isEnabled: false,
          control: .custom(
            GalleryCustomControlSpec(
              controlKind: "iconBadge",
              styleName: "disabled",
              initialValueDescription: "Badge: SwiftLogo · 38pt"
            ) { status in
              AnyView(LaunchSwiftLogoBadgeView(isDisabled: true, status: status))
            }
          )
        ),
      ]
    )
  ]
}

// MARK: - Shared Theme Models (Mirrored from MobileUIGallery)

private enum LaunchAppearanceMode: Int, CaseIterable, Identifiable, Sendable {
  case system = 0
  case light = 1
  case dark = 2

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

private enum LaunchAccentPreset: Int, CaseIterable, Identifiable, Sendable {
  case blue = 0
  case indigo = 1
  case mint = 2
  case coral = 3

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .blue: "Blue"
    case .indigo: "Indigo"
    case .mint: "Mint"
    case .coral: "Coral"
    }
  }

  var color: Color {
    switch self {
    case .blue: .blue
    case .indigo: .indigo
    case .mint: .mint
    case .coral: Color(red: 0.95, green: 0.40, blue: 0.34)
    }
  }
}

private enum LaunchDetentChoice: Int, CaseIterable, Identifiable, Sendable {
  case medium = 0
  case large = 1

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .medium: "Medium"
    case .large: "Large"
    }
  }

  var detent: PresentationDetent {
    switch self {
    case .medium: .medium
    case .large: .large
    }
  }

  static func from(_ detent: PresentationDetent) -> LaunchDetentChoice {
    detent == .large ? .large : .medium
  }
}

// MARK: - Template Icon Badge & SwiftLogo Specimens

private struct LaunchIconBadge<Icon: View>: View {
  let icon: Icon
  let tint: Color
  let size: CGFloat

  init(icon: Icon, tint: Color, size: CGFloat = 38) {
    self.icon = icon
    self.tint = tint
    self.size = size
  }

  var body: some View {
    icon
      .font(.system(size: size * 0.48, weight: .semibold))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(
        tint.gradient,
        in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
      )
  }
}

private struct LaunchSwiftLogoBadgeView: View {
  let isDisabled: Bool
  let status: Binding<String>?

  @State private var accentIndex = 0

  nonisolated init(isDisabled: Bool, status: Binding<String>?) {
    self.isDisabled = isDisabled
    self.status = status
  }

  private var accent: LaunchAccentPreset {
    LaunchAccentPreset(rawValue: accentIndex % LaunchAccentPreset.allCases.count) ?? .blue
  }

  var body: some View {
    Button {
      accentIndex = (accentIndex + 1) % LaunchAccentPreset.allCases.count
      status?.wrappedValue = "Badge: SwiftLogo · \(accent.title) · 38pt"
    } label: {
      LaunchIconBadge(
        icon: GalleryHostPlatform.templateImage(named: "SwiftLogo")
          .renderingMode(.template)
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 22, height: 22)
          .accessibilityLabel("Swift"),
        tint: isDisabled ? .gray : accent.color,
        size: 38
      )
      .opacity(isDisabled ? 0.55 : 1.0)
    }
    .buttonStyle(.plain)
  }
}

private struct LaunchSwiftLogoImageView: View {
  let status: Binding<String>?

  @State private var accentIndex = 0

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  private var accent: LaunchAccentPreset {
    LaunchAccentPreset(rawValue: accentIndex % LaunchAccentPreset.allCases.count) ?? .blue
  }

  var body: some View {
    Button {
      accentIndex = (accentIndex + 1) % LaunchAccentPreset.allCases.count
      status?.wrappedValue = "Image: SwiftLogo · \(accent.title) · 28pt"
    } label: {
      GalleryHostPlatform.templateImage(named: "SwiftLogo")
        .renderingMode(.template)
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(width: 28, height: 28)
        .foregroundStyle(accent.color)
        .accessibilityLabel("Swift")
    }
    .buttonStyle(.plain)
  }
}

// MARK: - Launch-Presented Inspector Sheet Specimen

private struct LaunchInspectorSheetView: View {
  nonisolated static let initialStatus =
    "Sheet: Launch Open · Medium · System · Blue · Comfortable · Translucent"

  let status: Binding<String>?

  @State private var isSheetPresented = false
  @State private var didAutoPresent = false
  @State private var presentationDetent: PresentationDetent = .medium
  @State private var detentChoice: LaunchDetentChoice = .medium
  @State private var appearance: LaunchAppearanceMode = .system
  @State private var accent: LaunchAccentPreset = .blue
  @State private var isCompact = false
  @State private var translucentBackdrop = true

  @Environment(\.colorScheme) private var colorScheme

  nonisolated init(status: Binding<String>?) {
    self.status = status
  }

  private var densityTitle: String {
    isCompact ? "Compact" : "Comfortable"
  }

  private var backdropTitle: String {
    translucentBackdrop ? "Translucent" : "Opaque"
  }

  private var stateSummary: String {
    "\(detentChoice.title) · \(appearance.title) · \(accent.title) · \(densityTitle) · \(backdropTitle)"
  }

  private var cardBackground: Color {
    colorScheme == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.958, blue: 0.975)
  }

  private var resolvedSheetScheme: ColorScheme {
    appearance.colorScheme ?? colorScheme
  }

  private var sectionBackground: Color {
    resolvedSheetScheme == .dark ? Color(white: 0.15) : Color(red: 0.955, green: 0.958, blue: 0.975)
  }

  var body: some View {
    if let status {
      interactiveHost(status: status)
    } else {
      // Static 304x672 chart & 152x84 canvas: never mount or present `.sheet` over the canvas.
      hostEntryCard(isInteractive: false, status: nil)
    }
  }

  private func interactiveHost(status: Binding<String>) -> some View {
    let presentedState = $isSheetPresented
    let summaryText = stateSummary

    let presentBinding = Binding<Bool>(
      get: { presentedState.wrappedValue },
      set: { next in
        presentedState.wrappedValue = next
        if !next {
          let current = status.wrappedValue
          if !current.hasPrefix("Applied:")
            && !current.hasPrefix("Sheet: Closed")
            && !current.hasPrefix("Sheet: Canceled")
          {
            status.wrappedValue = "Sheet: Dismissed · \(summaryText)"
          }
        }
      }
    )

    return hostEntryCard(isInteractive: true, status: status)
      .onAppear {
        guard !didAutoPresent else { return }
        didAutoPresent = true
        isSheetPresented = true
      }
      .onChange(of: detentChoice) { next in
        if presentationDetent != next.detent {
          presentationDetent = next.detent
        }
      }
      .onChange(of: presentationDetent) { next in
        let mapped = LaunchDetentChoice.from(next)
        if detentChoice != mapped {
          detentChoice = mapped
          if isSheetPresented {
            status.wrappedValue =
              "Detent: \(mapped.title) · \(appearance.title) · \(accent.title) · \(densityTitle) · \(backdropTitle)"
          }
        }
      }
      .sheet(isPresented: presentBinding) {
        inspectorSheetContent(status: status)
          .presentationDetents([.medium, .large], selection: $presentationDetent)
          .presentationDragIndicator(.visible)
          .tint(accent.color)
          .preferredColorScheme(appearance.colorScheme)
      }
  }

  private func hostEntryCard(isInteractive: Bool, status: Binding<String>?) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 5) {
        LaunchIconBadge(
          icon: Image(systemName: "slider.horizontal.below.square.and.square.filled"),
          tint: accent.color,
          size: 18
        )
        Text("Inspector")
          .font(.system(size: 9.5, weight: .semibold))
          .lineLimit(1)
        Spacer(minLength: 2)
        Text(verbatim: detentChoice.title)
          .font(.system(size: 8, weight: .semibold))
          .foregroundStyle(accent.color)
          .lineLimit(1)
          .padding(.horizontal, 5)
          .padding(.vertical, 1.5)
          .background(accent.color.opacity(0.14), in: Capsule())
      }

      Text("GALLERY_SHEET=1 · Launch")
        .font(.system(size: 7.5, design: .monospaced))
        .foregroundStyle(.secondary)
        .lineLimit(1)

      HStack(spacing: 5) {
        Button("Open") {
          guard isInteractive else { return }
          isSheetPresented = true
          status?.wrappedValue = "Sheet: Open · \(stateSummary)"
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("launch-inspector-open")

        Button("Reset") {
          guard isInteractive else { return }
          resetThemeDefaults(keepSheetOpen: false, status: status)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("launch-inspector-host-reset")
      }
      .controlSize(.mini)
    }
    .padding(6)
    .frame(width: 140, alignment: .leading)
    .background(cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private func inspectorSheetContent(status: Binding<String>) -> some View {
    let detentState = $detentChoice
    let appearanceState = $appearance
    let compactState = $isCompact
    let backdropState = $translucentBackdrop
    let currentAppearance = appearance
    let currentAccent = accent
    let currentCompact = isCompact
    let currentBackdrop = translucentBackdrop
    let currentDetent = detentChoice

    let detentBinding = Binding<LaunchDetentChoice>(
      get: { detentState.wrappedValue },
      set: { next in
        detentState.wrappedValue = next
        let density = currentCompact ? "Compact" : "Comfortable"
        let backdrop = currentBackdrop ? "Translucent" : "Opaque"
        status.wrappedValue =
          "Detent: \(next.title) · \(currentAppearance.title) · \(currentAccent.title) · \(density) · \(backdrop)"
      }
    )

    let appearanceBinding = Binding<LaunchAppearanceMode>(
      get: { appearanceState.wrappedValue },
      set: { next in
        appearanceState.wrappedValue = next
        let density = currentCompact ? "Compact" : "Comfortable"
        let backdrop = currentBackdrop ? "Translucent" : "Opaque"
        status.wrappedValue =
          "Appearance: \(next.title) · \(currentDetent.title) · \(currentAccent.title) · \(density) · \(backdrop)"
      }
    )

    let compactBinding = Binding<Bool>(
      get: { compactState.wrappedValue },
      set: { next in
        compactState.wrappedValue = next
        let density = next ? "Compact" : "Comfortable"
        let backdrop = currentBackdrop ? "Translucent" : "Opaque"
        status.wrappedValue =
          "Density: \(density) · \(currentDetent.title) · \(currentAppearance.title) · \(currentAccent.title) · \(backdrop)"
      }
    )

    let backdropBinding = Binding<Bool>(
      get: { backdropState.wrappedValue },
      set: { next in
        backdropState.wrappedValue = next
        let density = currentCompact ? "Compact" : "Comfortable"
        let backdrop = next ? "Translucent" : "Opaque"
        status.wrappedValue =
          "Backdrop: \(backdrop) · \(currentDetent.title) · \(currentAppearance.title) · \(currentAccent.title) · \(density)"
      }
    )

    return VStack(spacing: 0) {
      HStack {
        Button("Cancel") {
          isSheetPresented = false
          status.wrappedValue = "Sheet: Canceled · \(stateSummary)"
        }
        .buttonStyle(.borderless)

        Spacer()

        Text("Inspector")
          .font(.headline)

        Spacer()

        Button("Done") {
          isSheetPresented = false
          status.wrappedValue = "Sheet: Closed · \(stateSummary)"
        }
        .buttonStyle(.borderless)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 12) {
            LaunchIconBadge(
              icon: Image(systemName: "slider.horizontal.below.square.and.square.filled"),
              tint: accent.color,
              size: 38
            )

            VStack(alignment: .leading, spacing: 2) {
              Text("Inspector Sheet")
                .font(.headline)
                .lineLimit(1)
              Text("\(appearance.title) · \(accent.title) · \(densityTitle)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text("Detents")
              .font(.caption.weight(.semibold))
              .foregroundStyle(accent.color)
              .padding(.horizontal, 9)
              .padding(.vertical, 4)
              .background(accent.color.opacity(0.14), in: Capsule())
          }
          .padding(12)
          .background(sectionBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

          VStack(alignment: .leading, spacing: 8) {
            Text("Detent")
              .font(.caption.weight(.semibold))
              .foregroundStyle(.secondary)

            Picker("Detent", selection: detentBinding) {
              ForEach(LaunchDetentChoice.allCases) { option in
                Text(option.title).tag(option)
              }
            }
            .pickerStyle(.segmented)
          }
          .padding(12)
          .background(sectionBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

          VStack(alignment: .leading, spacing: 10) {
            Text("Appearance")
              .font(.caption.weight(.semibold))
              .foregroundStyle(.secondary)

            Picker("Color Scheme", selection: appearanceBinding) {
              ForEach(LaunchAppearanceMode.allCases) { mode in
                Text(mode.title).tag(mode)
              }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
              ForEach(LaunchAccentPreset.allCases) { preset in
                let isSelected = accent == preset
                Button {
                  accent = preset
                  status.wrappedValue =
                    "Accent: \(preset.title) · \(detentChoice.title) · \(appearance.title) · \(densityTitle) · \(backdropTitle)"
                } label: {
                  VStack(spacing: 5) {
                    ZStack {
                      Circle()
                        .fill(preset.color.gradient)
                        .frame(width: 30, height: 30)

                      if isSelected {
                        Image(systemName: "checkmark")
                          .font(.caption2.weight(.bold))
                          .foregroundStyle(.white)
                      }
                    }
                    .padding(2)
                    .overlay {
                      Circle()
                        .strokeBorder(isSelected ? preset.color : .clear, lineWidth: 2)
                    }

                    Text(preset.title)
                      .font(.caption2.weight(isSelected ? .semibold : .regular))
                      .foregroundStyle(isSelected ? .primary : .secondary)
                  }
                  .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.title)
              }
            }
          }
          .padding(12)
          .background(sectionBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

          VStack(alignment: .leading, spacing: 8) {
            Text("Surface & Density")
              .font(.caption.weight(.semibold))
              .foregroundStyle(.secondary)

            Toggle("Compact Row Density", isOn: compactBinding)
            Toggle("Translucent Sheet Backdrop", isOn: backdropBinding)
          }
          .padding(12)
          .background(sectionBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

          Button(role: .destructive) {
            resetThemeDefaults(keepSheetOpen: true, status: status)
          } label: {
            Label("Reset Theme Defaults", systemImage: "arrow.counterclockwise")
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .buttonStyle(.bordered)
          .accessibilityIdentifier("launch-inspector-sheet-reset")
        }
        .padding(16)
      }

      Divider()

      Button {
        isSheetPresented = false
        status.wrappedValue = "Applied: \(stateSummary)"
      } label: {
        Text("Apply Settings")
          .font(.body.weight(.semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
      }
      .buttonStyle(.borderedProminent)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .accessibilityIdentifier("launch-inspector-apply")
    }
  }

  private func resetThemeDefaults(keepSheetOpen: Bool, status: Binding<String>?) {
    detentChoice = .medium
    presentationDetent = .medium
    appearance = .system
    accent = .blue
    isCompact = false
    translucentBackdrop = true
    if !keepSheetOpen {
      isSheetPresented = false
    }
    status?.wrappedValue =
      "Reset: \(keepSheetOpen ? "Open" : "Closed") · Medium · System · Blue · Comfortable · Translucent"
  }
}
