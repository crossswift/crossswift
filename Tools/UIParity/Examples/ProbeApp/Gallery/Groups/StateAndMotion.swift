import SwiftUI

/// State & Motion group: genuine stateful SwiftUI specimens for Desktop gestures,
/// one-shot animations, shared state, in-memory persistence, lifecycle/task, and
/// Mobile MotionLayoutTabView + Theme controls (excluding liquid glass).
enum GalleryStateAndMotionGroup: GalleryGroup {
  static let groupID = "stateAndMotion"
  static let templates: [GalleryPageTemplate] = [
    page("desktop-gestures-motion", "Desktop Gestures & Motion", .desktop, desktopGestureRows),
    page("desktop-state-lifecycle", "Desktop State & Lifecycle", .desktop, desktopStateRows),
    page("mobile-motion-theme", "Mobile Motion & Theme", .mobile, mobileMotionThemeRows),
    page("desktop-lifecycle-task", "Desktop Lifecycle & Task", .desktop, desktopLifecycleRows),
    desktopStateInteractionsTemplate,
    mobileMotionInteractionsTemplate,
    desktopPreferencesInteractionTemplate,
  ]

  private static let gesturePlans = ["desktop/gestures-animation/interactive-cards/default"], statePlans = ["desktop/state-storage/sections/default"]
  private static let motionPlans = ["mobile/motion/layout/portrait-default"], themePlans = ["mobile/theme/sections/default"]
  private static let desktopGestureRows: [StateMotionRow] = [
    .init("gesture.tap", "resting", "Tap Card", "Desktop onTapGesture card incrementing count from 0", .tapCard, status: "Taps: 0", plans: gesturePlans + ["desktop/gestures-animation/tap-card/tap"]),
    .init("gesture.longPress", "resting", "Long Press", "Desktop LongPressGesture card tracking hold state and count", .longPress(mobile: false), status: "Holds: 0"),
    .init("gesture.hover", "resting", "Hover Target", "Desktop onHover target highlighting teal while hovered", .hoverCard, status: "Hover: idle", plans: gesturePlans + ["desktop/gestures-animation/hover-card/hover"]),
    .init("gesture.drag", "centered", "Drag Puck", "Desktop DragGesture puck with clamped offset and reset button", .dragPuck, status: "Offset: (0, 0)", plans: gesturePlans + ["desktop/gestures-animation/drag-puck/drag-clamped"]),
    .init("motion.transformStart", "resting", "Transform Start", "Interactive withAnimation box starting at 1.0x and 0 deg", .transformBox(expanded: false), variant: "animation.transform", status: "State: 1.0x · 0°", plans: gesturePlans + ["desktop/gestures-animation/animation-box/expanded"]),
    .init("motion.transformEnd", "transformed", "Transform End", "Interactive withAnimation box initialized at 1.25x and 45 deg", .transformBox(expanded: true), variant: "animation.transform", status: "State: 1.25x · 45°"),
    .init("motion.layoutSwitch", "horizontal", "Layout Switch", "Animated AnyLayout switching chips between horizontal and vertical", .layoutSwitch, variant: "animation.layout", status: "Layout: Row"),
    .init("motion.transition", "hidden", "Transition Toggle", "One-shot opacity and scale transition triggered on tap", .transitionToggle, variant: "animation.transition", status: "Detail: Hidden"),
  ]
  private static let desktopStateRows: [StateMotionRow] = [
    .init("state.envCounter", "zero", "Env Counter", "@StateObject counter shared via @EnvironmentObject with -1/+1", .envCounter, variant: "state.environmentObject", status: "Workspace: 0", plans: ["desktop/helper/environment-counter-badge/counter/default", "desktop/helper/environment-counter-badge/counter/increment", "desktop/state-storage/sections/default"]),
    .init("state.sharedLabel", "default", "Shared Label", "@StateObject label propagating live into child @EnvironmentObject", .sharedLabel, variant: "state.environmentObject", status: "Label: Workspace", plans: statePlans),
    .init("state.memoryStore", "saved", "Memory Store", "In-memory note draft with Edit, Save, and Reload round-trip", .memoryStore, variant: "state.memoryStorage", status: "Saved: Note v1"),
    .init("state.preservedPanes", "paneA", "Preserved State", "Child @Binding counter preserving separate per-pane counts on switch", .preservedPanes, variant: "state.preserved", status: "Pane A · A:1 B:0"),
    .init("lifecycle.childMount", "mounted", "Child Mount", "Toggle mounting/unmounting child view with onAppear and onDisappear", .childMount(checkbox: false), variant: "lifecycle.mount", status: "Child: Mounted"),
    .init("lifecycle.onChange", "idle", "onChange", "Stepping counter observed through onChange(of:) readout", .onChangeStep, status: "Value: 0 (idle)"),
    .init("lifecycle.taskCancel", "idle", "Cancellable Task", "Interactive .task(id:) topic loader cancelling prior runs on switch", .taskLoader, variant: "lifecycle.task", status: "Task: Idle (Rel)"),
  ]
  private static let desktopLifecycleRows: [StateMotionRow] = [
    .init("lifecycle.taskInitialLoading", "ready", "Task Initial", "Lifecycle .task(id:) mounting with ProgressView and mounted child in single demo (static ready state in chart)", .taskPicker(autoStart: true), variant: "lifecycle.task", status: "Task: Ready (Rel) · Child: Mounted", plans: ["desktop/lifecycle-task/task/initial-loading"]),
    .init("lifecycle.taskTopicCancel", "switchCancel", "Switch Topic", "Segmented Topic picker driving cancellable .task(id:) reloads across Rel, Com, and Iss", .taskPicker(autoStart: false), variant: "lifecycle.task", status: "Topic: Rel · Idle", plans: ["desktop/lifecycle-task/task/switch-topic-cancel"]),
    .init("lifecycle.childUnmount", "mounted", "Mount Child", "Checkbox toggle mounting/unmounting green child banner with onAppear and onDisappear", .childMount(checkbox: true), variant: "lifecycle.mount", status: "Child: Mounted", plans: ["desktop/lifecycle-task/child-lifecycle/unmount-child"]),
  ]

  private static let mobileMotionThemeRows: [StateMotionRow] = [
    .init("motion.heroCompact", "compact", "Hero Compact", "Mobile matchedGeometryEffect hero card starting compact", .matchedHero(expanded: false), variant: "motion.matchedGeometry", status: "Hero: Compact", plans: motionPlans + ["mobile/motion/hero-card/expanded"]),
    .init("motion.heroExpanded", "expanded", "Hero Expanded", "Mobile matchedGeometryEffect hero card initialized expanded", .matchedHero(expanded: true), variant: "motion.matchedGeometry", status: "Hero: Expanded"),
    .init("motion.springPresets", "smooth", "Spring Presets", "Mobile Snappy, Smooth, and Bouncy spring preset switcher", .springPresets, variant: "motion.spring", status: "Spring: Smooth (0.42s)", plans: motionPlans),
    .init("motion.dragRebound", "resting", "Drag Rebound", "Mobile @GestureState DragGesture orb with elastic spring rebound", .dragRebound, status: "Orb: resting · drops 0", plans: motionPlans),
    .init("motion.scaleStep", "default", "Scale Bounds", "Mobile spring-animated scaleEffect stepped within 75%...125%", .scaleStep, variant: "motion.scale", status: "Scale: 100%"),
    .init("motion.longPress", "resting", "Long Press", "Mobile LongPressGesture tile with pressing highlight and hold count", .longPress(mobile: true), variant: "gesture.longPress", status: "Holds: 0"),
    .init("theme.appearance", "auto", "Appearance", "Mobile Auto, Light, and Dark appearance switcher with scoped preview", .themeAppearance, status: "Scheme: Auto", plans: themePlans),
    .init("theme.accent", "blue", "Accent Swatch", "Mobile Blue, Indigo, Mint, and Coral accent circle selector", .themeAccent, status: "Accent: Blue (#007AFF)", plans: themePlans),
    .init("theme.density", "regular", "Row Density", "Mobile Regular and Compact typography density switcher with reset", .themeDensity, status: "Density: Regular", plans: themePlans),
  ]

  private static func page(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ rows: [StateMotionRow]) -> GalleryPageTemplate {
    GalleryPageTemplate(slug: slug, title: title, platform: platform, category: .stateAndMotion, specimens: rows.map { $0.build(for: platform) })
  }
}

// MARK: - Models & Actor-Safe Wrapper

private struct StateMotionRow: Sendable {
  let suffix, state, title, summary, variant: String; let kind: StateMotionKind; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: StateMotionKind, variant: String? = nil, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.variant = variant ?? suffix; self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(controlKind: kind.controlKind, styleName: state, initialValueDescription: status) { AnyView(StateMotionSpecimenView(kind: viewKind, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).stateAndMotion.\(suffix)", platform: platform, category: .stateAndMotion, variant: variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec))
  }
}

private enum StateMotionKind: Sendable {
  case tapCard, longPress(mobile: Bool), hoverCard, dragPuck, transformBox(expanded: Bool), layoutSwitch, transitionToggle
  case envCounter, sharedLabel, memoryStore, preservedPanes, childMount(checkbox: Bool), onChangeStep, taskLoader, taskPicker(autoStart: Bool)
  case matchedHero(expanded: Bool), springPresets, dragRebound, scaleStep, themeAppearance, themeAccent, themeDensity
  var controlKind: String {
    switch self {
    case .tapCard, .longPress, .hoverCard, .dragPuck, .dragRebound: "gesture"
    case .transformBox, .layoutSwitch, .transitionToggle, .matchedHero, .springPresets, .scaleStep: "animation"
    case .envCounter, .sharedLabel, .memoryStore, .preservedPanes: "state"
    case .childMount, .onChangeStep, .taskLoader, .taskPicker: "lifecycle"
    case .themeAppearance, .themeAccent, .themeDensity: "theme"
    }
  }
}

private struct StateMotionSpecimenView: View {
  let kind: StateMotionKind; let status: Binding<String>?
  nonisolated init(kind: StateMotionKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View { StateMotionBodyView(kind: kind, status: status) }
}

private final class SharedWorkspaceModel: ObservableObject { @Published var count = 0; @Published var label = "Workspace" }

private struct EnvWorkspaceBadge: View {
  let interactive: Bool; let status: Binding<String>?; @EnvironmentObject private var model: SharedWorkspaceModel
  var body: some View {
    if interactive {
      VStack(spacing: 5) {
        Text(verbatim: "\(model.label): \(model.count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
        HStack(spacing: 6) {
          Button("-1") { model.count -= 1; status?.wrappedValue = "\(model.label): \(model.count)" }.buttonStyle(.bordered)
          Button("+1") { model.count += 1; status?.wrappedValue = "\(model.label): \(model.count)" }.buttonStyle(.borderedProminent)
        }.controlSize(.mini)
      }.padding(6).frame(width: 136).background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    } else {
      HStack(spacing: 5) { Image(systemName: "link").font(.system(size: 10)).foregroundStyle(Color.indigo); Text(verbatim: model.label).font(.system(size: 11, weight: .semibold)).lineLimit(1) }
        .padding(.horizontal, 8).padding(.vertical, 4).background(Color.indigo.opacity(0.12), in: Capsule())
    }
  }
}

private struct BindingStepRow: View {
  let label: String; @Binding var value: Int; let onChange: () -> Void
  var body: some View { HStack(spacing: 5) { Text(verbatim: "\(label): \(value)").font(.system(size: 11, weight: .semibold)).monospacedDigit(); Button("−") { value -= 1; onChange() }.buttonStyle(.bordered); Button("+") { value += 1; onChange() }.buttonStyle(.borderedProminent) }.controlSize(.mini) }
}
private struct DemoState: Equatable, Sendable {
  var flag = false, auxFlag = false, step = 0, auxCount = 0, paneA = 1; var committed: CGSize = .zero, live: CGSize = .zero, primary = "", secondary = ""
  init(_ kind: StateMotionKind) {
    switch kind {
    case .transformBox(let e), .matchedHero(let e): flag = e
    case .childMount: flag = true; case .springPresets: step = 1; case .scaleStep: step = 100
    case .memoryStore: primary = "Note v1"; secondary = "Note v1"; case .taskLoader: primary = "Rel"; secondary = "Idle · Rel"
    case .taskPicker(let auto): primary = "Rel"; secondary = auto ? "Ready · Rel" : "Topic: Rel · Idle"
    case .themeAppearance: primary = "Auto"; case .onChangeStep: primary = "onChange: idle"; default: break
    }
  }
}

private struct StateMotionBodyView: View {
  private struct SpringPreset { let title, short, detail: String; let response, damping: Double; let align: Alignment }
  private static let springs: [SpringPreset] = [.init(title: "Snappy", short: "Snp", detail: "0.28s", response: 0.28, damping: 0.86, align: .leading), .init(title: "Smooth", short: "Smt", detail: "0.42s", response: 0.42, damping: 0.76, align: .center), .init(title: "Bouncy", short: "Bnc", detail: "0.36s", response: 0.36, damping: 0.55, align: .trailing)]
  private static let chips: [(String, Color)] = [("A", .blue), ("B", .teal), ("C", .purple)], labels = ["Workspace", "Parity Lab", "Core Kit"], notes = ["Note v1", "Note v2", "Verified"], topics = ["Rel", "Com", "Iss"]
  private static let accents: [(title: String, hex: String, color: Color)] = [("Blue", "#007AFF", .blue), ("Indigo", "#5856D6", .indigo), ("Mint", "#00C7BE", .mint), ("Coral", "#F26657", Color(red: 0.95, green: 0.40, blue: 0.34))]
  let kind: StateMotionKind; let status: Binding<String>?
  @StateObject private var model = SharedWorkspaceModel(); @Namespace private var heroNS
  @GestureState private var dragOffset: CGSize = .zero; @Environment(\.colorScheme) private var colorScheme
  @State private var s: DemoState
  init(kind: StateMotionKind, status: Binding<String>?) { self.kind = kind; self.status = status; self._s = State(initialValue: DemoState(kind)) }

  var body: some View {
    switch kind {
    case .tapCard:
      gestureCard("Taps: \(s.step)", "Click card", bg: .blue, active: true).onTapGesture { s.step += 1; status?.wrappedValue = "Taps: \(s.step)" }
    case .longPress(let mobile):
      let accent: Color = mobile ? .indigo : .purple, r: CGFloat = mobile ? 14 : 10
      gestureCard("Holds: \(s.step)", s.flag ? "Holding…" : "Long press", bg: s.flag ? accent : accent.opacity(0.14), active: s.flag, radius: r)
        .overlay { RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(s.flag ? accent : accent.opacity(0.35), lineWidth: s.flag ? 2 : 1) }
        .gesture(LongPressGesture(minimumDuration: 0.35, maximumDistance: 12)
          .onChanged { down in s.flag = down; if down { status?.wrappedValue = "Holding…" } }
          .onEnded { _ in s.flag = false; s.step += 1; status?.wrappedValue = "Holds: \(s.step)" })
    case .hoverCard:
      gestureCard(s.flag ? "Hovering" : "Hover Target", s.flag ? "onHover(true)" : "onHover(false)", bg: s.flag ? .teal : Color.gray.opacity(0.14), active: s.flag)
        .onHover { active in s.flag = active; status?.wrappedValue = active ? "Hover: active" : "Hover: idle" }
    case .dragPuck:
      let pos = clamp(s.live)
      VStack(spacing: 4) {
        ZStack {
          RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.12)).frame(width: 134, height: 42)
          Circle().fill(Color.orange).frame(width: 24, height: 24).overlay { Image(systemName: "hand.tap").font(.system(size: 11)).foregroundStyle(Color.white) }
            .offset(x: pos.width, y: pos.height)
            .gesture(DragGesture(minimumDistance: 2)
              .onChanged { v in let p = clamp(v.translation); s.live = v.translation; status?.wrappedValue = "Offset: (\(Int(p.width)), \(Int(p.height)))" }
              .onEnded { v in let p = clamp(v.translation); s.committed = p; s.live = .zero; status?.wrappedValue = "Offset: (\(Int(p.width)), \(Int(p.height)))" })
        }
        HStack(spacing: 4) { Text(verbatim: "(\(Int(pos.width)), \(Int(pos.height)))").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary); Spacer(minLength: 2); Button("Reset") { s.committed = .zero; s.live = .zero; status?.wrappedValue = "Offset: (0, 0)" }.buttonStyle(.bordered).controlSize(.mini) }.frame(width: 134)
      }
    case .transformBox:
      HStack(spacing: 8) {
        ZStack { RoundedRectangle(cornerRadius: 7).fill(s.flag ? Color.purple : Color.blue).frame(width: 26, height: 26).scaleEffect(s.flag ? 1.25 : 1.0).rotationEffect(.degrees(s.flag ? 45 : 0)).opacity(s.flag ? 0.95 : 0.75).animation(.easeInOut(duration: 0.3), value: s.flag) }.frame(width: 48, height: 48)
        VStack(alignment: .leading, spacing: 4) {
          Text(s.flag ? "1.25× · 45°" : "1.0× · 0°").font(.system(size: 10.5, weight: .semibold)).monospacedDigit().lineLimit(1)
          Button("Toggle") { let n = !s.flag; withAnimation(.easeInOut(duration: 0.3)) { s.flag = n }; status?.wrappedValue = n ? "State: 1.25x · 45°" : "State: 1.0x · 0°" }.buttonStyle(.borderedProminent).controlSize(.mini)
        }
      }.frame(width: 136)
    case .layoutSwitch:
      let layout = s.flag ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
      HStack(spacing: 6) {
        layout { ForEach(0..<Self.chips.count, id: \.self) { i in Text(verbatim: Self.chips[i].0).font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.white).padding(.horizontal, 5).padding(.vertical, 2).background(Self.chips[i].1, in: Capsule()) } }
          .frame(width: 82, height: 58).background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        Button(s.flag ? "Row" : "Col") { let n = !s.flag; withAnimation(.easeInOut(duration: 0.25)) { s.flag = n }; status?.wrappedValue = n ? "Layout: Column" : "Layout: Row" }.buttonStyle(.bordered).controlSize(.mini)
      }.frame(width: 136)
    case .transitionToggle:
      VStack(spacing: 6) {
        Button(s.flag ? "Hide" : "Show") { let n = !s.flag; withAnimation(.easeInOut(duration: 0.25)) { s.flag = n }; status?.wrappedValue = n ? "Detail: Shown" : "Detail: Hidden" }.buttonStyle(.bordered).controlSize(.mini)
        ZStack {
          if s.flag { Text("Visible").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.white).padding(.horizontal, 10).padding(.vertical, 3).background(Color.green, in: Capsule()).transition(.opacity.combined(with: .scale(scale: 0.85))) }
          else { Text("Hidden").font(.system(size: 10)).foregroundStyle(.secondary) }
        }.frame(height: 22)
      }.frame(width: 130)
    default: stateAndMobileBody
    }
  }

  @ViewBuilder private var stateAndMobileBody: some View {
    switch kind {
    case .envCounter: EnvWorkspaceBadge(interactive: true, status: status).environmentObject(model)
    case .sharedLabel:
      VStack(spacing: 5) {
        Button("Next Label") { s.step = (s.step + 1) % Self.labels.count; model.label = Self.labels[s.step]; status?.wrappedValue = "Label: \(model.label)" }.buttonStyle(.bordered).controlSize(.mini)
        EnvWorkspaceBadge(interactive: false, status: nil).environmentObject(model)
      }.frame(width: 136)
    case .memoryStore:
      VStack(spacing: 4) {
        Text(verbatim: "\(s.primary) · Mem: \(s.secondary)").font(.system(size: 9.5, weight: .medium)).lineLimit(1)
        HStack(spacing: 4) {
          Button("Edit") { s.step = (s.step + 1) % Self.notes.count; s.primary = Self.notes[s.step]; status?.wrappedValue = "Draft: \(s.primary)" }.buttonStyle(.bordered)
          Button("Save") { s.secondary = s.primary; status?.wrappedValue = "Saved: \(s.secondary)" }.buttonStyle(.borderedProminent)
          Button("Load") { s.primary = s.secondary; status?.wrappedValue = "Reloaded: \(s.secondary)" }.buttonStyle(.bordered)
        }.controlSize(.mini)
      }.frame(width: 136)
    case .preservedPanes:
      let st = $s, isB = s.flag
      let val = Binding(get: { isB ? st.wrappedValue.auxCount : st.wrappedValue.paneA }, set: { if isB { st.wrappedValue.auxCount = $0 } else { st.wrappedValue.paneA = $0 } })
      VStack(spacing: 5) {
        HStack(spacing: 4) { activeButton("Pane A", selected: !s.flag) { s.flag = false; reportPane() }; activeButton("Pane B", selected: s.flag) { s.flag = true; reportPane() } }.controlSize(.mini)
        BindingStepRow(label: isB ? "B" : "A", value: val, onChange: reportPane)
      }.frame(width: 136)
    case .childMount(let checkbox):
      let st = $s, mount = Binding(get: { st.wrappedValue.flag }, set: { st.wrappedValue.flag = $0 })
      VStack(spacing: 4) {
        if checkbox { Toggle("Mount Child", isOn: mount).galleryCheckboxToggleStyle().controlSize(.mini).fixedSize() }
        else { Toggle("Mount", isOn: mount).toggleStyle(.switch).controlSize(.mini).fixedSize() }
        ZStack {
          if s.flag {
            HStack(spacing: 4) { Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(Color.green); Text(verbatim: s.step == 0 ? "Mounted" : "Appeared (\(s.step))").font(.system(size: 10, weight: .semibold)).lineLimit(1) }
              .padding(.horizontal, 8).padding(.vertical, 3).background(Color.green.opacity(0.14), in: Capsule())
              .onAppear { if s.auxFlag { s.step += 1; status?.wrappedValue = "Child: onAppear #\(s.step)" } else { s.auxFlag = true } }
              .onDisappear { s.auxCount += 1; status?.wrappedValue = "Child: onDisappear #\(s.auxCount)" }
          } else { Text(verbatim: "Unmounted (\(s.auxCount))").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
        }.frame(height: 22)
      }.frame(width: 136)
    case .onChangeStep:
      VStack(spacing: 4) {
        HStack(spacing: 6) { Text(verbatim: "Val: \(s.step)").font(.system(size: 11, weight: .semibold)).monospacedDigit(); Button("Step") { s.step = (s.step + 1) % 4 }.buttonStyle(.bordered).controlSize(.mini) }
        Text(verbatim: s.primary).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
      }.frame(width: 134).onChange(of: s.step) { next in let msg = "Prev \(s.auxCount) → \(next)"; s.auxCount = next; s.primary = msg; status?.wrappedValue = msg }
    case .taskLoader:
      VStack(spacing: 5) {
        HStack(spacing: 3) { ForEach(Self.topics, id: \.self) { t in activeButton(t, selected: s.primary == t) { s.primary = t; s.step += 1 } } }.controlSize(.mini)
        Text(verbatim: s.secondary).font(.system(size: 10, weight: .medium)).foregroundStyle(s.auxFlag ? Color.blue : Color.secondary).lineLimit(1)
      }.frame(width: 136).task(id: s.step) { await runTask(sleepNs: 250_000_000, label: false) }
    case .taskPicker(let autoStart):
      let st = $s, interactive = status != nil
      let topicBind = Binding(get: { st.wrappedValue.primary }, set: { next in guard next != st.wrappedValue.primary else { return }; st.wrappedValue.primary = next; st.wrappedValue.step += 1 })
      VStack(spacing: autoStart ? 3 : 5) {
        Picker("Topic", selection: topicBind) { ForEach(Self.topics, id: \.self) { Text(verbatim: $0).tag($0) } }.pickerStyle(.segmented).labelsHidden().controlSize(.mini)
        HStack(spacing: 4) {
          if s.auxFlag && interactive { ProgressView().controlSize(.mini) }
          Text(verbatim: s.secondary).font(.system(size: 9.5, weight: .medium)).foregroundStyle(s.auxFlag ? Color.blue : Color.secondary).lineLimit(1)
          if autoStart { Button("↺") { s.step += 1 }.buttonStyle(.bordered).controlSize(.mini).accessibilityLabel("Reload Task") }
        }
        if autoStart {
          HStack(spacing: 3) { Image(systemName: "checkmark.circle.fill").font(.system(size: 9)).foregroundStyle(Color.green); Text("Child Mounted").font(.system(size: 9, weight: .semibold)).lineLimit(1) }
            .padding(.horizontal, 6).padding(.vertical, 2).background(Color.green.opacity(0.14), in: Capsule())
        }
      }.frame(width: 138).task(id: s.step) { await runTask(sleepNs: 450_000_000, label: true, autoStart: autoStart) }
    default: mobileBody
    }
  }

  @ViewBuilder private var mobileBody: some View {
    switch kind {
    case .matchedHero:
      Button { let n = !s.flag; withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) { s.flag = n }; status?.wrappedValue = n ? "Hero: Expanded" : "Hero: Compact" } label: {
        Group {
          if s.flag {
            VStack(alignment: .leading, spacing: 4) {
              HStack(spacing: 7) { heroBadge(28, 8); Text("Matched Hero").font(.system(size: 11, weight: .semibold)).lineLimit(1).matchedGeometryEffect(id: "title", in: heroNS); Spacer(minLength: 2) }
              Text("Spring 0.42s · ζ 0.76").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
            }
          } else { HStack(spacing: 7) { heroBadge(24, 7); Text("Matched Hero").font(.system(size: 10.5, weight: .semibold)).lineLimit(1).matchedGeometryEffect(id: "title", in: heroNS); Spacer(minLength: 2); Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 9)).foregroundStyle(Color.blue) } }
        }.padding(7).frame(width: 136, alignment: .leading).background(surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      }.buttonStyle(.plain)
    case .springPresets:
      let active = Self.springs[s.step % Self.springs.count]
      VStack(spacing: 5) {
        HStack(spacing: 5) { ForEach(0..<Self.springs.count, id: \.self) { i in let p = Self.springs[i]; compactChip(p.short, label: p.title, selected: i == s.step, hPad: 7) { withAnimation(.spring(response: p.response, dampingFraction: p.damping)) { s.step = i }; status?.wrappedValue = "Spring: \(p.title) (\(p.detail))" } } }
        ZStack(alignment: active.align) { Capsule().fill(Color.gray.opacity(0.18)).frame(width: 118, height: 14); Capsule().fill(Color.blue.gradient).frame(width: 34, height: 14) }; Text(verbatim: "\(active.title) · \(active.detail)").font(.system(size: 9.5)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
      }.frame(width: 136)
    case .dragRebound:
      ZStack {
        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(surface(for: colorScheme)).frame(width: 134, height: 54)
        HStack(spacing: 4) { Image(systemName: "hand.draw").font(.system(size: 11, weight: .semibold)); Text("Drag").font(.system(size: 10.5, weight: .semibold)) }
          .foregroundStyle(Color.white).padding(.horizontal, 10).padding(.vertical, 6).background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .offset(dragOffset).animation(dragOffset == .zero ? .spring(response: 0.42, dampingFraction: 0.76) : nil, value: dragOffset)
          .gesture(DragGesture(minimumDistance: 2).updating($dragOffset) { v, state, _ in state = CGSize(width: max(-30, min(30, v.translation.width)), height: max(-10, min(10, v.translation.height))) }.onEnded { _ in s.step += 1; status?.wrappedValue = "Orb: rebounded · drops \(s.step)" })
      }
    case .scaleStep:
      HStack(spacing: 8) {
        ZStack { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.teal.gradient).frame(width: 34, height: 28).overlay { Text(verbatim: "\(s.step)%").font(.system(size: 9.5, weight: .bold)).monospacedDigit().foregroundStyle(Color.white) }.scaleEffect(CGFloat(s.step) / 100.0) }.frame(width: 48, height: 42)
        HStack(spacing: 4) { Button("−") { stepScale(-25) }.buttonStyle(.bordered); Button("+") { stepScale(25) }.buttonStyle(.borderedProminent) }.controlSize(.mini)
      }.frame(width: 132)
    case .themeAppearance:
      let resolved: ColorScheme = s.primary == "Dark" ? .dark : (s.primary == "Light" ? .light : colorScheme), isDark = resolved == .dark, sb = $s, st = status
      let binding = Binding(get: { sb.wrappedValue.primary }, set: { next in sb.wrappedValue.primary = next; st?.wrappedValue = "Scheme: \(next)" })
      VStack(spacing: 5) {
        Picker("Mode", selection: binding) { ForEach(["Auto", "Light", "Dark"], id: \.self) { Text(verbatim: $0).tag($0) } }.pickerStyle(.segmented).labelsHidden().controlSize(.mini)
        HStack(spacing: 6) { Circle().fill(isDark ? Color.indigo : Color.blue).frame(width: 10, height: 10); Text(isDark ? "Dark Surface" : "Light Surface").font(.system(size: 10, weight: .medium)).lineLimit(1) }
          .padding(.horizontal, 8).padding(.vertical, 4).frame(width: 134).background(surface(for: resolved), in: RoundedRectangle(cornerRadius: 7)).environment(\.colorScheme, resolved)
      }.frame(width: 136)
    case .themeAccent:
      let active = Self.accents[s.step % Self.accents.count]
      VStack(spacing: 5) {
        HStack(spacing: 7) {
          ForEach(0..<Self.accents.count, id: \.self) { i in
            let item = Self.accents[i], sel = i == s.step
            Button { s.step = i; status?.wrappedValue = "Accent: \(item.title) (\(item.hex))" } label: {
              ZStack { Circle().fill(item.color.gradient).frame(width: 22, height: 22); if sel { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.white) } }
                .padding(2).overlay { Circle().strokeBorder(sel ? item.color : .clear, lineWidth: 1.5) }
            }.buttonStyle(.plain)
          }
        }
        Text(verbatim: "\(active.title) · \(active.hex)").font(.system(size: 9.5)).foregroundStyle(.secondary).monospacedDigit()
      }.frame(width: 136)
    case .themeDensity:
      VStack(spacing: 5) {
        HStack(spacing: 5) { compactChip("Reg", label: "Regular", selected: !s.flag, hPad: 7) { s.flag = false; status?.wrappedValue = "Density: Regular" }; compactChip("Cmp", label: "Compact", selected: s.flag, hPad: 7) { s.flag = true; status?.wrappedValue = "Density: Compact" }; compactChip("↺", label: "Reset Density", selected: false, hPad: 5, minWidth: 22) { s.flag = false; status?.wrappedValue = "Density: Regular" } }
        VStack(alignment: .leading, spacing: s.flag ? 1 : 3) { Text("Headline").font(.system(size: 10.5, weight: .semibold)).lineLimit(1); Text("120.0 Hz · 99.4%").font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
          .padding(.horizontal, 8).padding(.vertical, s.flag ? 3 : 5).frame(width: 134, alignment: .leading).background(surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 7))
      }.frame(width: 136)
    default: EmptyView()
    }
  }

  @MainActor private func runTask(sleepNs: UInt64, label: Bool, autoStart: Bool = false) async {
    let runOnMount = autoStart && status != nil; guard runOnMount || s.step > 0 else { return }
    let topic = s.primary, run = runOnMount ? s.step + 1 : s.step
    s.auxFlag = true; s.secondary = "Loading \(topic)…"; status?.wrappedValue = label ? "Task: Loading \(topic) (#\(run))" : "Task: Loading \(topic)"
    try? await Task.sleep(nanoseconds: sleepNs); guard !Task.isCancelled else { return }
    s.auxFlag = false; s.secondary = label ? "Loaded \(topic) (3)" : "Loaded \(topic)"; status?.wrappedValue = label ? "Task: Loaded \(topic) (#\(run))" : "Task: Loaded \(topic)"
  }
  private func surface(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.96, blue: 0.98) }
  private func clamp(_ d: CGSize) -> CGSize { CGSize(width: max(-46, min(46, s.committed.width + d.width)), height: max(-8, min(8, s.committed.height + d.height))) }
  private func reportPane() { status?.wrappedValue = "Pane \(s.flag ? "B" : "A") · A:\(s.paneA) B:\(s.auxCount)" }
  private func stepScale(_ delta: Int) { let n = max(75, min(125, s.step + delta)); withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) { s.step = n }; status?.wrappedValue = "Scale: \(n)%" }
  private func gestureCard(_ title: String, _ sub: String, bg: Color, active: Bool, radius: CGFloat = 10) -> some View {
    VStack(spacing: 3) { Text(verbatim: title).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(active ? Color.white : Color.primary); Text(verbatim: sub).font(.system(size: 10)).foregroundStyle(active ? Color.white.opacity(0.85) : Color.secondary) }.frame(width: 124, height: 50).background(bg, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
  }
  private func heroBadge(_ size: CGFloat, _ radius: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.blue.gradient).matchedGeometryEffect(id: "badge", in: heroNS).frame(width: size, height: size).overlay { Image(systemName: "sparkles").font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(Color.white) }
  }
  @ViewBuilder private func activeButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View { if selected { Button(title, action: action).buttonStyle(.borderedProminent) } else { Button(title, action: action).buttonStyle(.bordered) } }
  private func compactChip(_ title: String, label: String, selected: Bool, hPad: CGFloat = 6, minWidth: CGFloat? = nil, action: @escaping () -> Void) -> some View { Button(action: action) { Text(verbatim: title).lineLimit(1).fixedSize(horizontal: true, vertical: false) }.buttonStyle(MotionCompactChipButtonStyle(selected: selected, horizontalPadding: hPad, minWidth: minWidth)).accessibilityLabel(label) }
}
