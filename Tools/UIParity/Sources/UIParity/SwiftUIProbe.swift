import SwiftUI

private struct ProbeAnchor {
  let id: String
  let bounds: Anchor<CGRect>
}

private enum ProbeKey: PreferenceKey {
  static let defaultValue: [ProbeAnchor] = []

  static func reduce(value: inout [ProbeAnchor], nextValue: () -> [ProbeAnchor]) {
    value += nextValue()
  }
}

struct ProbeLayout: Equatable, Sendable {
  struct Entry: Equatable, Sendable {
    let id: String
    let frame: CGRect
  }

  let scene: String
  let appearance: String
  let scale: Double
  let size: CGSize
  let entries: [Entry]
  let revision: Int
  let imageSource: ParityImageSource

  func report() throws -> ParityReport {
    var frames: [String: CGRect] = [:]
    for entry in entries {
      guard frames.updateValue(entry.frame, forKey: entry.id) == nil else {
        throw ParityError.duplicateProbe(entry.id)
      }
    }
    return try ParityReport(
      scene: scene, appearance: appearance, imageSource: imageSource, scale: scale,
      canvasSize: size, frames: frames)
  }
}

private struct CaptureModifier: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.displayScale) private var scale
  let scene: String
  let revision: Int
  let imageSource: ParityImageSource
  let receive: @MainActor (Result<ParityReport, Error>) -> Void

  func body(content: Content) -> some View {
    content
      .overlayPreferenceValue(ProbeKey.self) { anchors in
        GeometryReader { geometry in
          let layout = ProbeLayout(
            scene: scene, appearance: scheme == .dark ? "dark" : "light",
            scale: scale, size: geometry.size,
            entries: anchors.map { .init(id: $0.id, frame: geometry[$0.bounds]) },
            revision: revision, imageSource: imageSource)
          Color.clear
            .task(id: layout) { @MainActor in
              guard !Task.isCancelled else { return }
              receive(Result { try layout.report() })
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
      // A nested canvas owns its probes, even if the outer canvas uses the same IDs.
      .transformPreference(ProbeKey.self) { $0.removeAll() }
  }
}

extension View {
  /// Attach at the modifier boundary being measured. Multiple probes can describe one view.
  public func parityProbe(_ id: String) -> some View {
    transformAnchorPreference(key: ProbeKey.self, value: .bounds) { probes, bounds in
      probes.append(ProbeAnchor(id: id, bounds: bounds))
    }
  }

  /// Resolve child bounds in points relative to this view without adding a layout container.
  /// Increment revision to request another sample when colors change without a layout change.
  public func parityCapture(
    scene: String, revision: Int = 0, imageSource: ParityImageSource = .unspecified,
    receive: @escaping @MainActor (Result<ParityReport, Error>) -> Void
  ) -> some View {
    modifier(
      CaptureModifier(scene: scene, revision: revision, imageSource: imageSource, receive: receive))
  }
}
