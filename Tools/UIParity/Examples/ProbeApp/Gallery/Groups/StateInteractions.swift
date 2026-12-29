import SwiftUI

/// Dedicated interactive State & Motion demos appended to `GalleryStateAndMotionGroup`,
/// grounded in DesktopUIGallery (`GesturesAndAnimationGalleryView`, `StateAndStorageGalleryView`,
/// `LifecycleAndTaskGalleryView`) and MobileUIGallery (`MotionLayoutTabView`, excluding liquid glass
/// and adaptive grid/layout specs owned by Layout).
extension GalleryStateAndMotionGroup {
  static let desktopStateInteractionsTemplate = makeInteractionPage(
    "desktop-state-interactions", "Desktop State & Motion Interactive", .desktop, [
      .init("state.envCounterReset", "state.environmentCounter", "interactive", "Env Counter", "Desktop @StateObject & @EnvironmentObject counter badge with -1, +1, and Reset live callbacks", .envCounterReset, status: "Workspace: 0 (changes: 0)", plans: ["desktop/helper/environment-counter-badge/counter/increment"]),
      .init("state.sharedLabelEdit", "state.sharedLabel", "editLabel", "Edit Label", "Desktop @StateObject Workspace Label TextField propagating live via @EnvironmentObject into child badge", .sharedLabelEdit, status: "Label: Workspace · Count: 0", plans: ["desktop/state-storage/shared-object/edit-label"]),
      .init("lifecycle.taskCompleted", "lifecycle.task", "completed", "Task Completed", "Desktop .task(id:) for Releases completing after 450ms async sleep and hiding ProgressView spinner", .taskCompleted, status: "Task: Ready (Releases)", plans: ["desktop/lifecycle-task/task/completed"]),
      .init("gesture.tapReset", "gesture.tapCard", "interactive", "Tap Card", "Desktop onTapGesture blue Tap Count card with live increment callback and Reset button", .tapReset, status: "Tap Count: 0", plans: ["desktop/gestures-animation/tap-card/tap"]),
      .init("gesture.dragClamped", "gesture.dragPuck", "clamped", "Drag Clamped", "Desktop DragGesture orange puck with live clamped offset translation, bounds indicator, and Reset", .dragClamped, status: "Offset: (0, 0)", plans: ["desktop/gestures-animation/drag-puck/drag-clamped"]),
      .init("motion.transformReset", "animation.transformBox", "toggleReset", "Animate & Reset", "Desktop withAnimation square toggling 1.0x/0° to 1.25x/45° purple with explicit Toggle Animation and Reset", .transformReset, status: "State: Resting (1.0x · 0°)", plans: ["desktop/gestures-animation/animation-box/expanded"]),
    ]
  )

  static let mobileMotionInteractionsTemplate = makeInteractionPage(
    "mobile-motion-interactions", "Mobile Motion Interactive", .mobile, [
      .init("motion.heroExpand", "motion.heroCard", "interactive", "Hero Morph", "Mobile Matched Geometry hero card morphing badge and title between compact and expanded with spring physics", .heroExpand, status: "Hero: Compact", plans: ["mobile/motion/hero-card/expanded"]),
      .init("gesture.dragPinch", "gesture.dragPinchCanvas", "interactive", "Drag & Pinch", "Mobile DragGesture and simultaneous MagnifyGesture orb testing clamped offset, rebound, and 75%...160% scale bounds", .dragPinch, status: "Offset: (0, 0) · Scale: 100%", plans: ["mobile/motion/gesture-canvas/drag-and-pinch"]),
      .init("motion.springReset", "motion.springParams", "interactive", "Spring Reset", "Mobile Snappy, Smooth, and Bouncy spring presets with animated indicator and Reset to Smooth defaults", .springReset, status: "Spring: Smooth (0.42s · ζ 0.76)"),
    ]
  )

  private static func makeInteractionPage(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ rows: [StateInteractionRow]) -> GalleryPageTemplate {
    GalleryPageTemplate(slug: slug, title: title, platform: platform, category: .stateAndMotion, specimens: rows.map { $0.build(for: platform) })
  }
}

// MARK: - Models & Actor-Safe Wrapper

private struct StateInteractionRow: Sendable {
  let suffix, variant, state, title, summary: String
  let kind: StateInteractionKind
  let status: String?
  let plans: [String]
  init(_ suffix: String, _ variant: String, _ state: String, _ title: String, _ summary: String, _ kind: StateInteractionKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.variant = variant; self.state = state; self.title = title
    self.summary = summary; self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(controlKind: kind.controlKind, styleName: state, initialValueDescription: status) {
      AnyView(StateInteractionHostView(kind: viewKind, status: $0))
    }
    return GallerySpecimen(id: "\(platform.rawValue).stateAndMotion.\(suffix)", platform: platform, category: .stateAndMotion, variant: variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec))
  }
}

private enum StateInteractionKind: Sendable {
  case envCounterReset, sharedLabelEdit, taskCompleted, tapReset, dragClamped, transformReset
  case heroExpand, dragPinch, springReset
  var controlKind: String {
    switch self {
    case .envCounterReset, .sharedLabelEdit: "state"
    case .taskCompleted: "lifecycle"
    case .tapReset, .dragClamped, .dragPinch: "gesture"
    case .transformReset, .heroExpand, .springReset: "animation"
    }
  }
}

private struct StateInteractionHostView: View {
  let kind: StateInteractionKind; let status: Binding<String>?
  nonisolated init(kind: StateInteractionKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View { StateInteractionBodyView(kind: kind, status: status) }
}

// MARK: - Shared ObservableObject Helpers

private final class SharedInteractionWorkspace: ObservableObject {
  @Published var count = 0
  @Published var label = "Workspace"
}

private struct SharedCounterResetBadge: View {
  let status: Binding<String>?
  @EnvironmentObject private var model: SharedInteractionWorkspace
  @State private var changes = 0
  @State private var resets = 0
  var body: some View {
    VStack(spacing: 5) {
      Text(verbatim: "\(model.label): \(model.count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
      HStack(spacing: 4) {
        Button("-1") { step(-1) }.buttonStyle(.bordered)
        Button("+1") { step(1) }.buttonStyle(.borderedProminent)
        Button("↺") { model.count = 0; resets += 1; status?.wrappedValue = "\(model.label): 0 (reset #\(resets))" }.buttonStyle(.bordered).accessibilityLabel("Reset Counter")
      }.controlSize(.mini)
    }.padding(6).frame(width: 138).background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
  }
  private func step(_ delta: Int) { model.count += delta; changes += 1; status?.wrappedValue = "\(model.label): \(model.count) (changes: \(changes))" }
}

private struct SharedLabelLiveBadge: View {
  let status: Binding<String>?
  @EnvironmentObject private var model: SharedInteractionWorkspace
  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: "link").font(.system(size: 9.5)).foregroundStyle(Color.indigo)
      Text(verbatim: "\(model.label): \(model.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().lineLimit(1)
      Spacer(minLength: 2)
      Button("+1") { model.count += 1; status?.wrappedValue = "Label: \(model.label) · Count: \(model.count)" }.buttonStyle(.borderedProminent).controlSize(.mini)
    }.padding(.horizontal, 6).padding(.vertical, 3).frame(width: 138).background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
  }
}

// MARK: - Stateful Body

private struct InteractionDemoState: Equatable, Sendable {
  var flag = false, isLoading = false, didComplete = false
  var count = 0, aux = 0, resets = 0
  var committed: CGSize = .zero, live: CGSize = .zero
  var baseScale: CGFloat = 1.0
  var label = ""
  init(_ kind: StateInteractionKind) {
    switch kind {
    case .taskCompleted: flag = true; label = "Ready · Releases"
    case .springReset: count = 1
    default: break
    }
  }
}

private struct StateInteractionBodyView: View {
  private struct SpringSpec { let title, short, meta: String; let response, damping: Double; let align: Alignment }
  private static let springs: [SpringSpec] = [
    .init(title: "Snappy", short: "Snp", meta: "0.28s · ζ 0.86", response: 0.28, damping: 0.86, align: .leading),
    .init(title: "Smooth", short: "Smt", meta: "0.42s · ζ 0.76", response: 0.42, damping: 0.76, align: .center),
    .init(title: "Bouncy", short: "Bnc", meta: "0.36s · ζ 0.55", response: 0.36, damping: 0.55, align: .trailing),
  ]

  let kind: StateInteractionKind; let status: Binding<String>?
  @StateObject private var shared = SharedInteractionWorkspace()
  @Namespace private var heroNS
  @GestureState private var orbDrag: CGSize = .zero
  @GestureState private var pinchScale: CGFloat = 1.0
  @Environment(\.colorScheme) private var colorScheme
  @State private var s: InteractionDemoState
  init(kind: StateInteractionKind, status: Binding<String>?) { self.kind = kind; self.status = status; self._s = State(initialValue: InteractionDemoState(kind)) }

  var body: some View {
    switch kind {
    case .envCounterReset:
      SharedCounterResetBadge(status: status).environmentObject(shared)
    case .sharedLabelEdit:
      let labelBind = $shared.label, countBind = $shared.count, out = status
      let fieldBinding = Binding<String>(get: { labelBind.wrappedValue }, set: { next in
        guard next != labelBind.wrappedValue else { return }
        labelBind.wrappedValue = next; out?.wrappedValue = "Label: \(next) · Count: \(countBind.wrappedValue)"
      })
      VStack(spacing: 4) {
        HStack(spacing: 4) {
          TextField("Workspace Label", text: fieldBinding, prompt: Text(verbatim: "Workspace Label")).textFieldStyle(.roundedBorder).font(.system(size: 10)).controlSize(.mini)
          Button("↺") { shared.label = "Workspace"; shared.count = 0; s.resets += 1; status?.wrappedValue = "Label: Workspace · Count: 0 (reset #\(s.resets))" }.buttonStyle(.bordered).controlSize(.mini).accessibilityLabel("Reset Label")
        }
        SharedLabelLiveBadge(status: status).environmentObject(shared)
      }.frame(width: 138)
    case .taskCompleted:
      let interactive = status != nil
      VStack(spacing: 4) {
        HStack(spacing: 4) {
          if s.isLoading && interactive { ProgressView().controlSize(.mini) }
          else { Image(systemName: s.didComplete ? "checkmark.circle.fill" : "clock").font(.system(size: 10.5)).foregroundStyle(s.didComplete ? Color.green : Color.blue) }
          Text(verbatim: s.label).font(.system(size: 10, weight: .semibold)).foregroundStyle(s.isLoading ? Color.blue : Color.primary).lineLimit(1)
        }
        HStack(spacing: 5) {
          Button("Run") { s.flag = true; s.count += 1 }.buttonStyle(.borderedProminent)
          Button("Reset") { s.flag = false; s.count += 1; s.isLoading = false; s.didComplete = false; s.resets += 1; s.label = "Ready · Releases"; status?.wrappedValue = "Task: Ready (Releases · reset #\(s.resets))" }.buttonStyle(.bordered)
        }.controlSize(.mini)
      }.frame(width: 138).task(id: s.count) { await runCompletedTask() }
    case .tapReset:
      VStack(spacing: 4) {
        VStack(spacing: 1) {
          Text(verbatim: "Tap Count: \(s.count)").font(.system(size: 11.5, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
          Text("Click card").font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.85))
        }.frame(width: 134, height: 38).background(Color.blue, in: RoundedRectangle(cornerRadius: 8))
          .onTapGesture { s.count += 1; status?.wrappedValue = "Tap Count: \(s.count)" }
        HStack(spacing: 4) {
          Text(verbatim: "Taps: \(s.count)").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary); Spacer(minLength: 2)
          Button("Reset") { s.count = 0; s.resets += 1; status?.wrappedValue = "Tap Count: 0 (reset #\(s.resets))" }.buttonStyle(.bordered).controlSize(.mini)
        }.frame(width: 134)
      }
    case .dragClamped:
      let pos = clampedDrag(s.live)
      VStack(spacing: 4) {
        ZStack {
          RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.12)).frame(width: 136, height: 42)
          Circle().fill(Color.orange).frame(width: 24, height: 24)
            .overlay { Image(systemName: "hand.tap").font(.system(size: 10.5)).foregroundStyle(Color.white) }
            .offset(x: pos.width, y: pos.height)
            .gesture(DragGesture(minimumDistance: 2)
              .onChanged { v in s.live = v.translation; reportDrag(v.translation) }
              .onEnded { v in reportDrag(v.translation); s.committed = clampedDrag(v.translation); s.live = .zero })
        }.frame(width: 136, height: 42).clipped()
        HStack(spacing: 4) {
          Text(verbatim: "(\(Int(pos.width)), \(Int(pos.height)))").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary); Spacer(minLength: 2)
          Button("Reset") { s.committed = .zero; s.live = .zero; s.resets += 1; status?.wrappedValue = "Offset: (0, 0) (reset #\(s.resets))" }.buttonStyle(.bordered).controlSize(.mini)
        }.frame(width: 136)
      }
    case .transformReset:
      HStack(spacing: 6) {
        ZStack {
          RoundedRectangle(cornerRadius: 7).fill(s.flag ? Color.purple : Color.blue).frame(width: 24, height: 24)
            .scaleEffect(s.flag ? 1.25 : 1.0).rotationEffect(.degrees(s.flag ? 45 : 0)).opacity(s.flag ? 0.95 : 0.75).animation(.easeInOut(duration: 0.3), value: s.flag)
        }.frame(width: 46, height: 46)
        VStack(alignment: .leading, spacing: 4) {
          Text(s.flag ? "1.25× · 45°" : "1.0× · 0°").font(.system(size: 10.5, weight: .semibold)).monospacedDigit().lineLimit(1)
          HStack(spacing: 4) {
            Button("Toggle") {
              let next = !s.flag; s.count += 1; withAnimation(.easeInOut(duration: 0.3)) { s.flag = next }
              status?.wrappedValue = next ? "State: Expanded (1.25x · 45° · #\(s.count))" : "State: Resting (1.0x · 0° · #\(s.count))"
            }.buttonStyle(.borderedProminent).accessibilityLabel("Toggle Animation")
            Button("↺") { s.resets += 1; withAnimation(.easeInOut(duration: 0.2)) { s.flag = false }; status?.wrappedValue = "State: Resting (1.0x · 0° · reset #\(s.resets))" }.buttonStyle(.bordered).accessibilityLabel("Reset Animation")
          }.controlSize(.mini)
        }
      }.frame(width: 140)
    default: mobileBody
    }
  }

  @ViewBuilder private var mobileBody: some View {
    switch kind {
    case .heroExpand:
      Button {
        let next = !s.flag; s.count += 1; withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) { s.flag = next }
        status?.wrappedValue = next ? "Hero: Expanded (#\(s.count))" : "Hero: Compact (#\(s.count))"
      } label: {
        Group {
          if s.flag {
            VStack(alignment: .leading, spacing: 4) {
              HStack(spacing: 5) {
                heroBadge(26, 7)
                VStack(alignment: .leading, spacing: 1) { Text("Matched Hero").font(.system(size: 10, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false).matchedGeometryEffect(id: "heroTitle", in: heroNS); Text("0.42s · ζ 0.76").font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 2)
              }
              HStack(spacing: 4) {
                Text("120 Hz").font(.system(size: 8.5, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false).foregroundStyle(Color.blue).padding(.horizontal, 5).padding(.vertical, 1.5).background(Color.blue.opacity(0.14), in: Capsule()); Spacer(minLength: 4)
                Text("Collapse").font(.system(size: 8.5, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false).foregroundStyle(Color.primary).padding(.horizontal, 6).padding(.vertical, 2).background(Color.gray.opacity(0.16), in: Capsule())
              }
            }
          } else {
            HStack(spacing: 5) {
              heroBadge(22, 6); Text("Hero").font(.system(size: 10, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false).matchedGeometryEffect(id: "heroTitle", in: heroNS); Spacer(minLength: 4)
              Text("Expand").font(.system(size: 8.5, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false).foregroundStyle(Color.white).padding(.horizontal, 6).padding(.vertical, 2.5).background(Color.blue, in: Capsule())
            }
          }
        }.padding(6).frame(width: 140, alignment: .leading).background(surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      }.buttonStyle(.plain).accessibilityLabel(s.flag ? "Matched Hero, Collapse" : "Matched Hero, Expand")
    case .dragPinch:
      let effScale = min(max(s.baseScale * pinchScale, 0.70), 1.60), pct = Int((effScale * 100).rounded())
      VStack(spacing: 4) {
        ZStack {
          RoundedRectangle(cornerRadius: 10, style: .continuous).fill(surface(for: colorScheme)).overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hairline, lineWidth: 1) }
          orbWithGestures(effScale: effScale)
        }.frame(width: 138, height: 46).clipped()
        HStack(spacing: 3) {
          Text(verbatim: "dx:\(Int(orbDrag.width)) \(pct)%").font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1); Spacer(minLength: 2)
          Button("−") { stepPinchScale(-0.20) }.buttonStyle(.bordered).accessibilityLabel("Zoom Out")
          Button("+") { stepPinchScale(0.20) }.buttonStyle(.borderedProminent).accessibilityLabel("Zoom In")
          Button("↺") { s.baseScale = 1.0; s.count = 0; s.resets += 1; status?.wrappedValue = "Offset: (0, 0) · Scale: 100% (reset #\(s.resets))" }.buttonStyle(.bordered).accessibilityLabel("Reset Canvas")
        }.controlSize(.mini).frame(width: 138)
      }
    case .springReset:
      let active = Self.springs[s.count % Self.springs.count]
      VStack(spacing: 5) {
        HStack(spacing: 4) {
          ForEach(0..<Self.springs.count, id: \.self) { i in let p = Self.springs[i]; chipButton(p.short, label: p.title, selected: i == s.count) { withAnimation(.spring(response: p.response, dampingFraction: p.damping)) { s.count = i }; status?.wrappedValue = "Spring: \(p.title) (\(p.meta))" } }
          chipButton("↺", label: "Reset Spring", selected: false, hPad: 5, minWidth: 20) { s.resets += 1; withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) { s.count = 1 }; status?.wrappedValue = "Spring: Smooth (0.42s · ζ 0.76 · reset #\(s.resets))" }
        }
        ZStack(alignment: active.align) { Capsule().fill(Color.gray.opacity(0.18)).frame(width: 118, height: 12); Capsule().fill(Color.blue.gradient).frame(width: 34, height: 12) }
        Text(verbatim: "\(active.title) · \(active.meta)").font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
      }.frame(width: 138)
    default: EmptyView()
    }
  }

  @ViewBuilder private func orbWithGestures(effScale: CGFloat) -> some View {
    let orb = HStack(spacing: 4) {
      Image(systemName: "hand.draw").font(.system(size: 10, weight: .semibold))
      Text("Drag / Pinch").font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
    }.foregroundStyle(Color.white).padding(.horizontal, 8).padding(.vertical, 5)
      .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
      .scaleEffect(effScale).offset(orbDrag).animation(orbDrag == .zero ? .spring(response: 0.42, dampingFraction: 0.76) : nil, value: orbDrag)
      .accessibilityLabel("Drag / Pinch")
      .gesture(DragGesture(minimumDistance: 2)
        .updating($orbDrag) { v, state, _ in state = CGSize(width: max(-32, min(32, v.translation.width)), height: max(-8, min(8, v.translation.height))) }
        .onChanged { v in
          let cx = Int(max(-32, min(32, v.translation.width))), cy = Int(max(-8, min(8, v.translation.height)))
          let p = Int((min(max(s.baseScale * pinchScale, 0.70), 1.60) * 100).rounded())
          status?.wrappedValue = "Offset: (\(cx), \(cy)) · Scale: \(p)%"
        }
        .onEnded { _ in s.count += 1; status?.wrappedValue = "Rebounded · Scale: \(Int((s.baseScale * 100).rounded()))% · Drops: \(s.count)" })
    if #available(macOS 14.0, iOS 17.0, *) {
      orb.simultaneousGesture(MagnifyGesture()
        .updating($pinchScale) { v, state, _ in state = v.magnification }
        .onChanged { v in
          let p = Int((min(max(s.baseScale * v.magnification, 0.70), 1.60) * 100).rounded())
          status?.wrappedValue = "Offset: (\(Int(orbDrag.width)), \(Int(orbDrag.height))) · Scale: \(p)%"
        }
        .onEnded { v in
          let next = min(max(s.baseScale * v.magnification, 0.75), 1.60)
          withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) { s.baseScale = next }
          s.aux += 1; status?.wrappedValue = "Offset: (0, 0) · Scale: \(Int((next * 100).rounded()))% (#\(s.aux))"
        })
    } else { orb }
  }

  @MainActor private func runCompletedTask() async {
    let runOnMount = status != nil && s.count == 0 && s.flag
    guard runOnMount || (s.count > 0 && s.flag) else { return }
    s.aux += 1; let run = s.aux
    s.isLoading = true; s.didComplete = false; s.label = "Loading Releases…"
    status?.wrappedValue = "Task: Loading Releases (#\(run))"
    try? await Task.sleep(nanoseconds: 450_000_000)
    guard !Task.isCancelled else { return }
    s.isLoading = false; s.didComplete = true; s.label = "Loaded Releases (3)"
    status?.wrappedValue = "Task: Completed Releases (3 · #\(run))"
  }
  private func clampedDrag(_ d: CGSize) -> CGSize { CGSize(width: max(-48, min(48, s.committed.width + d.width)), height: max(-8, min(8, s.committed.height + d.height))) }
  private func reportDrag(_ d: CGSize) {
    let rawX = s.committed.width + d.width, rawY = s.committed.height + d.height, p = clampedDrag(d)
    status?.wrappedValue = "Offset: (\(Int(p.width)), \(Int(p.height)))\((rawX != p.width || rawY != p.height) ? " (clamped)" : "")"
  }
  private func stepPinchScale(_ delta: CGFloat) {
    let next = min(max(s.baseScale + delta, 0.75), 1.60), clamped = next == s.baseScale
    withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) { s.baseScale = next }
    s.aux += 1; let pct = Int((next * 100).rounded())
    status?.wrappedValue = clamped ? "Offset: (0, 0) · Scale: \(pct)% (clamped #\(s.aux))" : "Offset: (0, 0) · Scale: \(pct)% (#\(s.aux))"
  }
  private var hairline: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }
  private func surface(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.96, blue: 0.98) }
  private func heroBadge(_ size: CGFloat, _ radius: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.blue.gradient).matchedGeometryEffect(id: "heroBadge", in: heroNS).frame(width: size, height: size)
      .overlay { Image(systemName: "sparkles").font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(Color.white) }
  }
  private func chipButton(_ title: String, label: String, selected: Bool, hPad: CGFloat = 6, minWidth: CGFloat? = nil, action: @escaping () -> Void) -> some View { Button(action: action) { Text(verbatim: title).lineLimit(1).fixedSize(horizontal: true, vertical: false) }.buttonStyle(MotionCompactChipButtonStyle(selected: selected, horizontalPadding: hPad, minWidth: minWidth)).accessibilityLabel(label) }
}

struct MotionCompactChipButtonStyle: ButtonStyle {
  let selected: Bool; let horizontalPadding: CGFloat; let minWidth: CGFloat?
  init(selected: Bool, horizontalPadding: CGFloat = 6, minWidth: CGFloat? = nil) { self.selected = selected; self.horizontalPadding = horizontalPadding; self.minWidth = minWidth }
  func makeBody(configuration: Configuration) -> some View {
    let p = configuration.isPressed
    configuration.label.font(.system(size: 9, weight: selected ? .semibold : .medium)).lineLimit(1).fixedSize(horizontal: true, vertical: false).foregroundStyle(selected ? Color.white : Color.blue).padding(.horizontal, horizontalPadding).padding(.vertical, 3.5).frame(minWidth: minWidth, minHeight: 19).background(Color.blue.opacity(selected ? (p ? 0.78 : 1.0) : (p ? 0.24 : 0.14)), in: Capsule()).scaleEffect(p ? 0.96 : 1.0)
  }
}
