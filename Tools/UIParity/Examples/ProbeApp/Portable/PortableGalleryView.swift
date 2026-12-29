import SwiftUI

/// Minimal pure-SwiftUI gallery viewer shared by ParityDesk and ParityPhone.
/// Launches into GalleryChart at its exact 304 x 672 pt size between two 304 x 2 pt
/// #E11DEC calibration bars with zero vertical overhead and side control rails,
/// and provides a per-page Cases list and standalone GallerySingleDemoView runner.
struct PortableGalleryView: View {
  private enum Route: Equatable, Sendable {
    case chart
    case cases
    case demo(specimenID: String, session: Int)
  }

  private static let backdrop = Color(.sRGB, white: 0.16)
  private static let calibrationColor = Color(
    .sRGB,
    red: 225.0 / 255.0,
    green: 29.0 / 255.0,
    blue: 236.0 / 255.0
  )
  private static let railWidth: CGFloat = 48
  private static let railGap: CGFloat = 10
  private static let buttonHeight: CGFloat = 32
  private static let markerHeight: CGFloat = 2
  private static let framedHeight: CGFloat = GalleryLayout.canvasSize.height + markerHeight * 2

  private let pages: [GalleryPage]
  @State private var pageIndex: Int
  @State private var pageRevision = 0
  @State private var route: Route = .chart
  @State private var demoSession = 0
  @State private var callbackSequence = 0
  @State private var latestSnapshot: GallerySingleDemoView.InteractionSnapshot?

  init(platform: GalleryPlatform) {
    let platformPages = GalleryCatalog.pages(for: platform)
    let initialIndex =
      platformPages.firstIndex {
        $0.category == .buttons && $0.appearance == .light
      } ?? 0
    self.pages = platformPages
    self._pageIndex = State(initialValue: initialIndex)
  }

  private var currentPage: GalleryPage? {
    guard pages.indices.contains(pageIndex) else { return nil }
    return pages[pageIndex]
  }

  var body: some View {
    ZStack {
      backdropColor.ignoresSafeArea()
      if let page = currentPage {
        switch route {
        case .chart:
          chartView(for: page)
        case .cases:
          casesView(for: page)
        case .demo(let specimenID, let session):
          if let specimen = page.template.specimens.first(where: { $0.id == specimenID }) {
            demoView(for: page, specimen: specimen, session: session)
          } else {
            casesView(for: page)
          }
        }
      }
    }
    .preferredColorScheme(currentPage?.appearance.colorScheme)
  }

  private var backdropColor: Color {
    switch route {
    case .chart:
      return Self.backdrop
    case .cases, .demo:
      return currentPage?.appearance.canvasBackground ?? Self.backdrop
    }
  }

  private func chartView(for page: GalleryPage) -> some View {
    HStack(alignment: .center, spacing: 0) {
      leftRail
      framedChart(for: page)
      rightRail(for: page)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
  }

  private func framedChart(for page: GalleryPage) -> some View {
    VStack(spacing: 0) {
      calibrationBar
      GalleryChart(page: page)
      calibrationBar
    }
    .id("\(page.id)-\(pageRevision)")
    .fixedSize()
    .layoutPriority(1)
  }

  private var leftRail: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: (Self.framedHeight - Self.buttonHeight) / 2)
      Button("Prev") { step(by: -1) }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .fixedSize()
        .frame(width: Self.railWidth, height: Self.buttonHeight)
        .accessibilityIdentifier("portable-prev")
      Button("Cases") { openCases() }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.system(size: 10, weight: .medium))
        .lineLimit(1)
        .fixedSize()
        .frame(width: Self.railWidth, height: Self.buttonHeight)
        .accessibilityIdentifier("portable-cases")
        .padding(.top, 8)
      Spacer(minLength: 0)
    }
    .frame(width: Self.railWidth, height: Self.framedHeight, alignment: .top)
    .padding(.trailing, Self.railGap)
    .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
    .clipped()
    .environment(\.colorScheme, .dark)
  }

  private func rightRail(for page: GalleryPage) -> some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: (Self.framedHeight - Self.buttonHeight) / 2)
      Button("Next") { step(by: 1) }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .fixedSize()
        .frame(width: Self.railWidth, height: Self.buttonHeight)
        .accessibilityIdentifier("portable-next")
      Text(page.id)
        .font(.system(size: 9, weight: .medium, design: .monospaced))
        .foregroundStyle(Color.white)
        .multilineTextAlignment(.center)
        .lineLimit(nil)
        .frame(width: Self.railWidth)
        .padding(.top, 8)
        .accessibilityLabel(page.id)
        .accessibilityIdentifier("portable-page-id")
      Spacer(minLength: 0)
    }
    .frame(width: Self.railWidth, height: Self.framedHeight, alignment: .top)
    .padding(.leading, Self.railGap)
    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    .clipped()
    .environment(\.colorScheme, .dark)
  }

  private var calibrationBar: some View {
    Self.calibrationColor
      .frame(width: GalleryLayout.canvasSize.width, height: Self.markerHeight)
  }

  private func casesView(for page: GalleryPage) -> some View {
    let cells = page.cells
    return VStack(spacing: 0) {
      HStack(spacing: 8) {
        Button("Chart") { returnToChart() }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .lineLimit(1)
          .fixedSize()
          .accessibilityIdentifier("portable-back-chart")
        VStack(alignment: .leading, spacing: 2) {
          Text(page.id)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color.primary)
            .lineLimit(2)
            .accessibilityIdentifier("portable-cases-page-id")
          Text("\(cells.count) cases · \(page.appearance.title)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(cells) { cell in
            caseRow(for: cell, appearance: page.appearance)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, page.appearance.colorScheme)
  }

  private func caseRow(for cell: GalleryPlacedCell, appearance: GalleryAppearance) -> some View {
    let slot = slotText(for: cell)
    let title = shortTitle(for: cell.specimen)
    return Button {
      openDemo(specimenID: cell.specimen.id)
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(slot)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
          Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.primary)
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        Text(cell.specimen.id)
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.leading)
          .lineLimit(nil)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(surfaceFill(for: appearance))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(slot) \(cell.specimen.id) \(title)")
    .accessibilityIdentifier("portable-case-\(cell.specimen.id)")
  }

  private func demoView(
    for page: GalleryPage,
    specimen: GallerySpecimen,
    session: Int
  ) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Button("Cases") { returnToCases() }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .lineLimit(1)
          .fixedSize()
          .accessibilityIdentifier("portable-back-cases")
        Button("Chart") { returnToChart() }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .lineLimit(1)
          .fixedSize()
          .accessibilityIdentifier("portable-back-chart")
        Spacer(minLength: 4)
        Text(page.id)
          .font(.system(size: 10, weight: .medium, design: .monospaced))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .accessibilityIdentifier("portable-demo-page-id")
      }
      .padding(.horizontal, 12)
      .padding(.top, 10)
      .padding(.bottom, 6)

      Text(callbackReadoutText)
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .monospacedDigit()
        .foregroundStyle(Color.primary)
        .multilineTextAlignment(.leading)
        .lineLimit(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(surfaceFill(for: page.appearance))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityIdentifier("portable-demo-callback")

      Divider()

      ScrollView {
        GallerySingleDemoView(
          specimen: specimen,
          appearance: page.appearance,
          onInteractionChange: { snapshot in
            recordInteraction(snapshot, specimenID: specimen.id, session: session)
          }
        )
        .id("\(page.id)-\(specimen.id)-\(session)")
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, page.appearance.colorScheme)
  }

  private var callbackReadoutText: String {
    let eventName = latestSnapshot?.event.rawValue ?? "waiting"
    let activations = latestSnapshot?.activationCount ?? 0
    let callbacks = latestSnapshot?.callbackCount ?? 0
    let resets = latestSnapshot?.resetCount ?? 0
    return "CB #\(callbackSequence) · \(eventName) · act \(activations) · cb \(callbacks) · rst \(resets)"
  }

  private func slotText(for cell: GalleryPlacedCell) -> String {
    let number = cell.row * GalleryLayout.columns + cell.column + 1
    let padded = number < 10 ? "0\(number)" : "\(number)"
    return "#\(padded) r\(cell.row)c\(cell.column)"
  }

  private func shortTitle(for specimen: GallerySpecimen) -> String {
    specimen.title.allSatisfy(\.isWhitespace) ? specimen.variant : specimen.title
  }

  private func surfaceFill(for appearance: GalleryAppearance) -> Color {
    switch appearance {
    case .light:
      return Color.gray.opacity(0.12)
    case .dark:
      return Color.gray.opacity(0.20)
    }
  }

  private func step(by delta: Int) {
    guard !pages.isEmpty else { return }
    clearDemoReadout()
    route = .chart
    pageIndex = (pageIndex + delta + pages.count) % pages.count
    pageRevision += 1
  }

  private func openCases() {
    clearDemoReadout()
    route = .cases
  }

  private func openDemo(specimenID: String) {
    demoSession += 1
    clearDemoReadout()
    route = .demo(specimenID: specimenID, session: demoSession)
  }

  private func returnToCases() {
    clearDemoReadout()
    route = .cases
  }

  private func returnToChart() {
    clearDemoReadout()
    route = .chart
  }

  private func clearDemoReadout() {
    callbackSequence = 0
    latestSnapshot = nil
  }

  private func recordInteraction(
    _ snapshot: GallerySingleDemoView.InteractionSnapshot,
    specimenID: String,
    session: Int
  ) {
    guard route == .demo(specimenID: specimenID, session: session),
      snapshot.specimenID == specimenID,
      snapshot.appearance == currentPage?.appearance
    else { return }
    callbackSequence += 1
    latestSnapshot = snapshot
  }
}
