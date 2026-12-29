import SwiftUI

/// Interactive visual adjustment specimens for Desktop Shapes & Canvas and Gradients & Materials,
/// grounded in `DesktopUIGallery/GraphicsGalleryViews.swift`.
extension GalleryVisualsGroup {
  static let desktopVisualAdjustmentsTemplate = GalleryPageTemplate(
    slug: "desktop-visuals-interactive",
    title: "Desktop Visuals Interactive",
    platform: .desktop,
    category: .visuals,
    specimens: visualAdjustmentRows.map { $0.build() }
  )

  private static let visualAdjustmentRows: [VisualAdjustmentRow] = [
    .init("trimRing.adjust", variant: "shape.trimRing", state: "adjust", title: "Trim Ring",
          summary: "Interactive circular trim ring (0.72 / 259°) driven by Slider and fine-step buttons with live readback",
          kind: .trimRing(initial: 0.72), plans: ["desktop/shapes-canvas/trim-ring/adjust"]),
    .init("trimRing.quarterAdjust", variant: "shape.trimRing", state: "quarter", title: "Trim 25%",
          summary: "Interactive circular trim ring initialized at 0.25 (90°) with Slider and fine-step angle controls",
          kind: .trimRing(initial: 0.25)),
    .init("shadowOpacity.adjust", variant: "effect.shadowOpacity", state: "adjust", title: "Shadow & Opacity",
          summary: "Interactive indigo card with real shadow radius (0...20pt) and opacity (0.20...1.00) sliders and fine-step controls",
          kind: .shadowOpacity(.combined(radius: 8, opacity: 0.90)), plans: ["desktop/gradients-materials/shadow-opacity/adjust"]),
    .init("shadowRadius.adjust", variant: "effect.shadowRadius", state: "adjust", title: "Shadow Radius",
          summary: "Interactive indigo card with dedicated shadow radius Slider (0...20pt), fine-step buttons, and offset readback",
          kind: .shadowOpacity(.shadowOnly(radius: 8))),
    .init("cardOpacity.adjust", variant: "effect.opacity", state: "adjust", title: "Card Opacity",
          summary: "Interactive indigo card with dedicated opacity Slider (0.20...1.00), fine-step buttons, and percentage readback",
          kind: .shadowOpacity(.opacityOnly(opacity: 0.90))),
  ]
}

// MARK: - Composable Models

private struct VisualAdjustmentRow: Sendable {
  let suffix, variant, state, title, summary: String
  let kind: VisualAdjustmentKind
  let plans: [String]
  init(_ suffix: String, variant: String, state: String, title: String, summary: String,
       kind: VisualAdjustmentKind, plans: [String] = []) {
    self.suffix = suffix; self.variant = variant; self.state = state
    self.title = title; self.summary = summary; self.kind = kind; self.plans = plans
  }
  func build() -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(
      controlKind: viewKind.controlKind, styleName: viewKind.styleName,
      initialValueDescription: viewKind.initialStatus
    ) { status in
      switch viewKind {
      case .trimRing(let initial): return AnyView(TrimRingAdjustView(initial: initial, status: status))
      case .shadowOpacity(let mode): return AnyView(ShadowOpacityAdjustView(mode: mode, status: status))
      }
    }
    return GallerySpecimen(
      id: "desktop.visuals.\(suffix)", platform: .desktop, category: .visuals,
      variant: variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec)
    )
  }
}

private enum ShadowOpacityMode: Sendable {
  case combined(radius: Double, opacity: Double), shadowOnly(radius: Double), opacityOnly(opacity: Double)
  var styleName: String {
    switch self {
    case .combined: return "shadowOpacity.adjust"
    case .shadowOnly: return "shadowRadius.adjust"
    case .opacityOnly: return "opacity.adjust"
    }
  }
  var initialRadius: Double {
    switch self { case .combined(let r, _), .shadowOnly(let r): return r; case .opacityOnly: return 6 }
  }
  var initialOpacity: Double {
    switch self { case .combined(_, let a), .opacityOnly(let a): return a; case .shadowOnly: return 0.90 }
  }
}

private enum VisualAdjustmentKind: Sendable {
  case trimRing(initial: Double), shadowOpacity(ShadowOpacityMode)
  var controlKind: String {
    switch self { case .trimRing: return "shape"; case .shadowOpacity: return "effect" }
  }
  var styleName: String {
    switch self { case .trimRing: return "trimRing.adjust"; case .shadowOpacity(let m): return m.styleName }
  }
  var initialStatus: String {
    switch self {
    case .trimRing(let initial): return TrimRingAdjustView.formatStatus(initial, detail: nil)
    case .shadowOpacity(let m): return ShadowOpacityAdjustView.formatStatus(radius: m.initialRadius, opacity: m.initialOpacity, mode: m, detail: nil)
    }
  }
}

// MARK: - Interactive Trim Ring View

private struct TrimRingState: Equatable, Sendable {
  var progress, committed: Double
  var isEditing = false, commits = 0, steps = 0, resets = 0
  init(initial: Double) { progress = initial; committed = initial }
}

private struct TrimRingAdjustView: View {
  let initial: Double
  let status: Binding<String>?
  @State private var s: TrimRingState

  nonisolated init(initial: Double, status: Binding<String>?) {
    self.initial = initial; self.status = status
    self._s = State(initialValue: TrimRingState(initial: initial))
  }

  private var trimBinding: Binding<Double> {
    let stateB = $s, out = status
    return Binding(get: { stateB.wrappedValue.progress }, set: { next in
      let clamped = min(1.0, max(0.05, next)); stateB.wrappedValue.progress = clamped
      out?.wrappedValue = Self.formatStatus(clamped, detail: stateB.wrappedValue.isEditing ? "Editing" : nil)
    })
  }

  var body: some View {
    let percent = Int((s.progress * 100).rounded()), angle = Int((s.progress * 360).rounded())
    VStack(spacing: 4) {
      HStack(spacing: 6) {
        ZStack {
          Circle().stroke(Color.gray.opacity(0.25), lineWidth: 4.5)
          Circle().trim(from: 0, to: CGFloat(s.progress))
            .stroke(Color.blue, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            .rotationEffect(.degrees(-90))
          Text(verbatim: "\(percent)%").font(.system(size: 8.5, weight: .bold)).monospacedDigit().lineLimit(1)
        }
        .frame(width: 34, height: 34)
        VStack(alignment: .leading, spacing: 2) {
          VisualAdjustHeader(VisualAdjustFormat.hundredths(s.progress), "\(angle)°")
          HStack(spacing: 3) {
            VisualAdjustChip("−5%", label: "Decrease Trim") { stepTrim(-0.05) }
            VisualAdjustChip("+5%", label: "Increase Trim", prominent: true) { stepTrim(0.05) }
            VisualAdjustChip("↺", label: "Reset Trim") { resetTrim() }
          }
        }
        .frame(width: 80)
      }
      Slider(value: trimBinding, in: 0.05...1.0) { handleEditing($0) }.controlSize(.mini).accessibilityLabel("Trim End")
    }
    .padding(.horizontal, 8)
  }

  private func handleEditing(_ editing: Bool) {
    if editing { s.isEditing = true; report("Editing"); return }
    let wasEditing = s.isEditing; s.isEditing = false
    if wasEditing || abs(s.committed - s.progress) > 0.0001 { s.committed = s.progress; s.commits += 1 }
    report(s.commits > 0 ? "Commit #\(s.commits)" : nil)
  }
  private func stepTrim(_ delta: Double) {
    let next = min(1.0, max(0.05, ((s.progress + delta) * 100).rounded() / 100)), clamped = abs(next - s.progress) < 0.0001
    s.progress = next; s.committed = next; s.steps += 1
    report(clamped ? "Clamped #\(s.steps)" : "Step #\(s.steps)")
  }
  private func resetTrim() { s.progress = initial; s.committed = initial; s.isEditing = false; s.resets += 1; report("Reset #\(s.resets)") }
  private func report(_ detail: String?) { status?.wrappedValue = Self.formatStatus(s.progress, detail: detail) }

  nonisolated static func formatStatus(_ value: Double, detail: String?) -> String {
    let percent = Int((value * 100).rounded()), angle = Int((value * 360).rounded())
    let base = "Trim: \(VisualAdjustFormat.hundredths(value)) (\(percent)% · \(angle)°)"
    return detail.map { "\(base) · \($0)" } ?? base
  }
}

// MARK: - Interactive Shadow & Opacity View

private struct ShadowOpacityState: Equatable, Sendable {
  var radius, opacity, committedRadius, committedOpacity: Double
  var isEditing = false, commits = 0, steps = 0, resets = 0
  init(mode: ShadowOpacityMode) {
    radius = mode.initialRadius; opacity = mode.initialOpacity
    committedRadius = mode.initialRadius; committedOpacity = mode.initialOpacity
  }
}

private struct ShadowOpacityAdjustView: View {
  let mode: ShadowOpacityMode
  let status: Binding<String>?
  @State private var s: ShadowOpacityState

  nonisolated init(mode: ShadowOpacityMode, status: Binding<String>?) {
    self.mode = mode; self.status = status
    self._s = State(initialValue: ShadowOpacityState(mode: mode))
  }

  private var radiusBinding: Binding<Double> {
    let stateB = $s, out = status, m = mode
    return Binding(get: { stateB.wrappedValue.radius }, set: { next in
      let clamped = min(20.0, max(0.0, next)); stateB.wrappedValue.radius = clamped
      out?.wrappedValue = Self.formatStatus(radius: clamped, opacity: stateB.wrappedValue.opacity, mode: m, detail: stateB.wrappedValue.isEditing ? "Editing" : nil)
    })
  }
  private var opacityBinding: Binding<Double> {
    let stateB = $s, out = status, m = mode
    return Binding(get: { stateB.wrappedValue.opacity }, set: { next in
      let clamped = min(1.0, max(0.2, next)); stateB.wrappedValue.opacity = clamped
      out?.wrappedValue = Self.formatStatus(radius: stateB.wrappedValue.radius, opacity: clamped, mode: m, detail: stateB.wrappedValue.isEditing ? "Editing" : nil)
    })
  }

  var body: some View {
    switch mode {
    case .combined:
      VStack(spacing: 2) {
        Slider(value: radiusBinding, in: 0...20) { handleEditing($0) }.controlSize(.mini).accessibilityLabel("Shadow Radius")
        HStack(spacing: 5) {
          Text(verbatim: "R\(Int(s.radius.rounded())) α\(VisualAdjustFormat.hundredths(s.opacity))")
            .font(.system(size: 8, weight: .semibold)).monospacedDigit().lineLimit(1)
          shadowCard(width: 24, height: 16, cornerRadius: 5)
          HStack(spacing: 3) {
            VisualAdjustChip("R+", label: "Increase Shadow Radius", prominent: true) { stepRadius(2) }
            VisualAdjustChip("α−", label: "Decrease Opacity") { stepOpacity(-0.10) }
          }
        }
        Slider(value: opacityBinding, in: 0.2...1.0) { handleEditing($0) }.controlSize(.mini).accessibilityLabel("Opacity")
      }
      .padding(.horizontal, 8)
    case .shadowOnly:
      singleAxisView(
        leading: "R \(Int(s.radius.rounded()))pt", trailing: "y \(VisualAdjustFormat.tenths(s.radius * 0.4))",
        decTitle: "−2", decLabel: "Decrease Shadow Radius", onDec: { stepRadius(-2) },
        incTitle: "+2", incLabel: "Increase Shadow Radius", onInc: { stepRadius(2) },
        resetLabel: "Reset Shadow Radius", value: radiusBinding, range: 0...20, sliderLabel: "Shadow Radius"
      )
    case .opacityOnly:
      singleAxisView(
        leading: "α \(VisualAdjustFormat.hundredths(s.opacity))", trailing: "\(Int((s.opacity * 100).rounded()))%",
        decTitle: "−.1", decLabel: "Decrease Opacity", onDec: { stepOpacity(-0.10) },
        incTitle: "+.1", incLabel: "Increase Opacity", onInc: { stepOpacity(0.10) },
        resetLabel: "Reset Opacity", value: opacityBinding, range: 0.2...1.0, sliderLabel: "Opacity"
      )
    }
  }
  private func singleAxisView(
    leading: String, trailing: String,
    decTitle: String, decLabel: String, onDec: @escaping () -> Void,
    incTitle: String, incLabel: String, onInc: @escaping () -> Void,
    resetLabel: String, value: Binding<Double>, range: ClosedRange<Double>, sliderLabel: String
  ) -> some View {
    VStack(spacing: 4) {
      HStack(spacing: 6) {
        VStack(alignment: .leading, spacing: 2) {
          VisualAdjustHeader(leading, trailing)
          HStack(spacing: 3) {
            VisualAdjustChip(decTitle, label: decLabel, action: onDec)
            VisualAdjustChip(incTitle, label: incLabel, prominent: true, action: onInc)
            VisualAdjustChip("↺", label: resetLabel) { resetValues() }
          }
        }
        .frame(width: 72)
        shadowCard(width: 26, height: 20, cornerRadius: 6).padding(.top, 6)
      }
      Slider(value: value, in: range) { handleEditing($0) }.controlSize(.mini).accessibilityLabel(sliderLabel)
    }
    .padding(.horizontal, 8)
  }
  private func shadowCard(width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> some View {
    let shadowRadius = CGFloat(s.radius), yOffset = shadowRadius * 0.4
    return Text(verbatim: "Card")
      .font(.system(size: 7.5, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1)
      .frame(width: width, height: height).background(Color.indigo, in: RoundedRectangle(cornerRadius: cornerRadius))
      .opacity(s.opacity).shadow(color: Color.black.opacity(0.28), radius: shadowRadius, x: 0, y: yOffset)
  }

  private func handleEditing(_ editing: Bool) {
    if editing { s.isEditing = true; report("Editing"); return }
    let wasEditing = s.isEditing; s.isEditing = false
    if wasEditing || abs(s.committedRadius - s.radius) > 0.0001 || abs(s.committedOpacity - s.opacity) > 0.0001 {
      s.committedRadius = s.radius; s.committedOpacity = s.opacity; s.commits += 1
    }
    report(s.commits > 0 ? "Commit #\(s.commits)" : nil)
  }
  private func stepRadius(_ delta: Double) {
    let next = min(20.0, max(0.0, (s.radius + delta).rounded())), clamped = abs(next - s.radius) < 0.0001
    s.radius = next; s.committedRadius = next; s.steps += 1
    report(clamped ? "Clamped #\(s.steps)" : "Step #\(s.steps)")
  }
  private func stepOpacity(_ delta: Double) {
    let next = min(1.0, max(0.2, ((s.opacity + delta) * 100).rounded() / 100)), clamped = abs(next - s.opacity) < 0.0001
    s.opacity = next; s.committedOpacity = next; s.steps += 1
    report(clamped ? "Clamped #\(s.steps)" : "Step #\(s.steps)")
  }
  private func resetValues() {
    s.radius = mode.initialRadius; s.opacity = mode.initialOpacity
    s.committedRadius = s.radius; s.committedOpacity = s.opacity; s.isEditing = false; s.resets += 1
    report("Reset #\(s.resets)")
  }
  private func report(_ detail: String?) {
    status?.wrappedValue = Self.formatStatus(radius: s.radius, opacity: s.opacity, mode: mode, detail: detail)
  }

  nonisolated static func formatStatus(radius: Double, opacity: Double, mode: ShadowOpacityMode, detail: String?) -> String {
    let r = Int(radius.rounded()), alpha = VisualAdjustFormat.hundredths(opacity)
    let base: String
    switch mode {
    case .combined: base = "Shadow: \(r)pt · α \(alpha)"
    case .shadowOnly: base = "Shadow: \(r)pt (y \(VisualAdjustFormat.tenths(radius * 0.4))pt)"
    case .opacityOnly: base = "Opacity: \(alpha) (\(Int((opacity * 100).rounded()))%)"
    }
    return detail.map { "\(base) · \($0)" } ?? base
  }
}

// MARK: - Shared Helpers

private struct VisualAdjustHeader: View {
  let leading, trailing: String
  init(_ leading: String, _ trailing: String) { self.leading = leading; self.trailing = trailing }
  var body: some View {
    HStack(spacing: 3) {
      Text(verbatim: leading).font(.system(size: 9.5, weight: .semibold)).monospacedDigit().lineLimit(1)
      Spacer(minLength: 2)
      Text(verbatim: trailing).font(.system(size: 9, weight: .medium)).monospacedDigit()
        .foregroundStyle(.secondary).lineLimit(1)
    }
  }
}

private struct VisualAdjustChip: View {
  let title, label: String; let prominent: Bool; let action: () -> Void
  init(_ title: String, label: String, prominent: Bool = false, action: @escaping () -> Void) {
    self.title = title; self.label = label; self.prominent = prominent; self.action = action
  }
  var body: some View {
    Button(action: action) {
      Text(verbatim: title).font(.system(size: 8, weight: .semibold)).monospacedDigit()
        .foregroundStyle(prominent ? Color.white : Color.primary).lineLimit(1)
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(prominent ? Color.blue : Color.gray.opacity(0.18), in: Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

private enum VisualAdjustFormat {
  static func hundredths(_ value: Double) -> String {
    let scaled = Int((value * 100).rounded()), whole = scaled / 100, frac = abs(scaled % 100)
    return frac < 10 ? "\(whole).0\(frac)" : "\(whole).\(frac)"
  }
  static func tenths(_ value: Double) -> String {
    let scaled = Int((value * 10).rounded())
    return "\(scaled / 10).\(abs(scaled % 10))"
  }
}
