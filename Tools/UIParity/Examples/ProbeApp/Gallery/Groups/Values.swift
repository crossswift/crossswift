import SwiftUI

/// Values group: real SwiftUI Slider, Stepper, determinate ProgressView, and circular Gauge
/// specimens for Desktop and Mobile, grounded in DesktopUIGallery and MobileUIGallery.
enum GalleryValuesGroup: GalleryGroup {
  static let groupID = "values"

  static let templates: [GalleryPageTemplate] = [
    page("desktop-values", "Desktop Values", .desktop, desktopSpecimens()),
    page("mobile-values", "Mobile Values", .mobile, mobileSpecimens()),
    page("desktop-values-interactive", "Desktop Values Interactive", .desktop, desktopInteractiveSpecimens()),
    page("mobile-values-interactive", "Mobile Values Interactive", .mobile, mobileInteractiveSpecimens()),
  ]

  // MARK: - Preserved Matrices (16 specimens each)

  private static func desktopSpecimens() -> [GallerySpecimen] {
    let s = ["desktop/sliders-steppers/all-controls/default"], p = ["desktop/progress-status/indicators/default"]
    return [
      slider("desktop.values.slider.zero", .desktop, "slider.continuous", "zero", "Opacity", "Continuous desktop slider at 0%", 0.0, 0...1),
      slider("desktop.values.slider.continuous", .desktop, "slider.continuous", "mid", "Opacity", "Continuous desktop slider at 62%", 0.62, 0...1, plans: s),
      slider("desktop.values.slider.full", .desktop, "slider.continuous", "full", "Opacity", "Continuous desktop slider at 100%", 1.0, 0...1),
      slider("desktop.values.slider.tinted", .desktop, "slider.tinted", "mid", "Volume", "Orange-tinted desktop slider at 75%", 0.75, 0...1, tint: .orange, plans: s),
      slider("desktop.values.slider.stepped", .desktop, "slider.stepped", "step40", "Stepped", "Stepped desktop slider (0...100, step 10) at 40", 40, 0...100, step: 10, plans: s),
      slider("desktop.values.slider.disabled", .desktop, "slider.continuous", "disabled", "Opacity", "Disabled desktop slider at 35%", 0.35, 0...1, enabled: false, plans: s),
      stepper("desktop.values.stepper.numeric", .desktop, "stepper.numeric", "mid", "Qty", "Range-clamped desktop stepper (1...20) at 2", 2, 1...20, .numeric(prefix: "Qty ", hidden: false, track: false), plans: s),
      stepper("desktop.values.stepper.custom", .desktop, "stepper.custom", "zoom100", "Zoom", "Custom increment/decrement desktop stepper (50...200%, step 25) at 100%", 100, 50...200, .custom(step: 25, suffix: "%", trackBounds: false), plans: s),
      stepper("desktop.values.stepper.minBound", .desktop, "stepper.numeric", "minBound", "Min", "Desktop stepper clamped at lower bound (1 of 1...20)", 1, 1...20, .numeric(prefix: "Min ", hidden: false, track: false)),
      stepper("desktop.values.stepper.maxBound", .desktop, "stepper.numeric", "maxBound", "Max", "Desktop stepper clamped at upper bound (20 of 1...20)", 20, 1...20, .numeric(prefix: "Max ", hidden: false, track: false)),
      stepper("desktop.values.stepper.disabled", .desktop, "stepper.numeric", "disabled", "Qty", "Disabled desktop stepper at 2", 2, 1...20, .numeric(prefix: "Qty ", hidden: false, track: false), enabled: false),
      stepper("desktop.values.stepper.unlabeled", .desktop, "stepper.unlabeled", "mid", "Value", "Desktop stepper with hidden label at 5", 5, 0...10, .numeric(prefix: "", hidden: true, track: false)),
      progress("desktop.values.progress.zero", .desktop, "progress.linear", "zero", "Progress", "Determinate desktop progress bar at 0%", .staticBar(0.0)),
      progress("desktop.values.progress.default", .desktop, "progress.linear", "mid65", "Progress", "Determinate desktop progress bar at 65%", .staticBar(0.65), plans: p),
      progress("desktop.values.progress.warning", .desktop, "progress.tinted", "orange35", "Warning", "Orange-tinted desktop progress bar at 35%", .staticBar(0.35), tint: .orange, plans: p),
      progress("desktop.values.progress.success", .desktop, "progress.tinted", "green85", "Success", "Green-tinted desktop progress bar at 85%", .staticBar(0.85), tint: .green, plans: p),
    ]
  }

  private static func mobileSpecimens() -> [GallerySpecimen] {
    let s = ["mobile/catalog/sliders/stage/default"], p = ["mobile/catalog/progress/stage/default"]
    return [
      slider("mobile.values.slider.zero", .mobile, "slider.continuous", "zero", "Volume", "Continuous mobile slider at 0%", 0.0, 0...1),
      slider("mobile.values.slider.continuous", .mobile, "slider.continuous", "mid", "Volume", "Continuous mobile volume slider at 64%", 0.64, 0...1, plans: s),
      slider("mobile.values.slider.full", .mobile, "slider.continuous", "full", "Volume", "Continuous mobile slider at 100%", 1.0, 0...1),
      slider("mobile.values.slider.tinted", .mobile, "slider.tinted", "mid72", "Upload", "Blue-tinted mobile progress slider at 72%", 0.72, 0...1, tint: .blue, plans: p),
      slider("mobile.values.slider.stepped", .mobile, "slider.stepped", "step60", "Quality", "Stepped mobile slider (30...120, step 30) at 60", 60, 30...120, step: 30, plans: s),
      slider("mobile.values.slider.disabled", .mobile, "slider.continuous", "disabled", "Volume", "Disabled mobile slider at 50%", 0.50, 0...1, enabled: false),
      stepper("mobile.values.stepper.numeric", .mobile, "stepper.numeric", "mid", "Replicas", "Mobile numeric stepper (1...12) at 3", 3, 1...12, .numeric(prefix: "", hidden: false, track: false), plans: s),
      stepper("mobile.values.stepper.custom", .mobile, "stepper.custom", "zoom100", "Zoom", "Custom increment/decrement mobile stepper (50...200%, step 25) at 100%", 100, 50...200, .custom(step: 25, suffix: "%", trackBounds: false)),
      stepper("mobile.values.stepper.minBound", .mobile, "stepper.unlabeled", "minBound", "Min", "Unlabeled mobile stepper clamped at lower bound (1 of 1...12)", 1, 1...12, .numeric(prefix: "", hidden: true, track: false)),
      stepper("mobile.values.stepper.maxBound", .mobile, "stepper.unlabeled", "maxBound", "Max", "Unlabeled mobile stepper clamped at upper bound (12 of 1...12)", 12, 1...12, .numeric(prefix: "", hidden: true, track: false)),
      stepper("mobile.values.stepper.disabled", .mobile, "stepper.unlabeled", "disabled", "Qty", "Disabled unlabeled mobile stepper at 3", 3, 1...12, .numeric(prefix: "", hidden: true, track: false), enabled: false),
      stepper("mobile.values.stepper.unlabeled", .mobile, "stepper.unlabeled", "mid", "Qty", "Unlabeled mobile stepper at 6 of 1...12", 6, 1...12, .numeric(prefix: "", hidden: true, track: false)),
      progress("mobile.values.progress.zero", .mobile, "progress.linear", "zero", "Upload", "Determinate mobile progress bar at 0%", .staticBar(0.0)),
      progress("mobile.values.progress.default", .mobile, "progress.linear", "mid72", "Upload", "Determinate mobile progress bar at 72%", .staticBar(0.72), plans: p),
      progress("mobile.values.progress.full", .mobile, "progress.tinted", "green100", "Done", "Green-tinted mobile progress bar at 100%", .staticBar(1.0), tint: .green),
      progress("mobile.values.progress.disabled", .mobile, "progress.linear", "disabled", "Upload", "Disabled mobile progress bar at 45%", .staticBar(0.45), enabled: false),
    ]
  }

  // MARK: - Interactive Value Demos

  private static func desktopInteractiveSpecimens() -> [GallerySpecimen] {
    [
      slider("desktop.values.slider.continuous.interactive", .desktop, "slider.continuous", "live", "Opacity", "Desktop continuous opacity slider reporting live value, release commit, and re-entry", 0.62, 0...1, mode: .livePercent("Opacity"), plans: ["desktop/sliders-steppers/continuous-slider/adjust"]),
      slider("desktop.values.slider.stepped.commit", .desktop, "slider.stepped", "commit", "Stepped", "Desktop stepped slider (0...100, step 10) tracking live draft, mouse-release commit, and re-entry", 40, 0...100, step: 10, mode: .stepCommit(""), plans: ["desktop/sliders-steppers/stepped-slider/commit"]),
      slider("desktop.values.slider.bounds.interactive", .desktop, "slider.bounds", "bounds", "Bounds", "Desktop stepped slider (0...20, step 10) verifying lower/upper bounds and re-entry", 10, 0...20, step: 10, mode: .stepCommit("")),
      stepper("desktop.values.stepper.zoom.interactive", .desktop, "stepper.custom", "zoomInteractive", "Canvas Zoom", "Desktop Canvas Zoom custom stepper (50...200%, step 25) reporting increments, clamping, and re-entry", 100, 50...200, .custom(step: 25, suffix: "%", trackBounds: true), plans: ["desktop/sliders-steppers/custom-stepper/increment"]),
      stepper("desktop.values.stepper.bounds.interactive", .desktop, "stepper.numeric", "bounds", "Copies", "Desktop numeric stepper (1...3) verifying lower/upper clamping and re-entry", 2, 1...3, .numeric(prefix: "Qty ", hidden: false, track: true)),
      progress("desktop.values.progress.advanceReset", .desktop, "progress.determinate", "advanceReset", "Progress", "Desktop determinate ProgressView at 65% with Advance +15% and Reset actions", .advanceReset(0.65), plans: ["desktop/progress-status/determinate/advance-and-reset"]),
    ]
  }

  private static func mobileInteractiveSpecimens() -> [GallerySpecimen] {
    let adjust = ["mobile/catalog/sliders/controls/adjust"]
    return [
      slider("mobile.values.slider.volume.interactive", .mobile, "slider.continuous", "volumeLive", "Volume", "Mobile continuous volume slider (64%) reporting live value, release commit, and re-entry", 0.64, 0...1, mode: .livePercent("Volume"), plans: adjust),
      slider("mobile.values.slider.quality.interactive", .mobile, "slider.stepped", "qualityLive", "Quality", "Mobile stepped quality slider (30...120 fps, step 30) with live readout and release commit", 60, 30...120, step: 30, mode: .stepCommit(" fps"), plans: adjust),
      stepper("mobile.values.stepper.replicas.interactive", .mobile, "stepper.numeric", "replicasLive", "Replicas", "Mobile Replica Count stepper (1...12, initial 3) reporting live changes and bounds", 3, 1...12, .numeric(prefix: "", hidden: false, track: true), plans: adjust),
      stepper("mobile.values.stepper.bounds.interactive", .mobile, "stepper.custom", "bounds", "Limit", "Mobile custom stepper (0...50, step 25) testing min/max clamp and re-entry", 25, 0...50, .custom(step: 25, suffix: "", trackBounds: true)),
      slider("mobile.values.progress.slider.interactive", .mobile, "progress.linked", "adjustSlider", "Archive Upload", "Mobile slider (72%) driving live linear ProgressView with release tracking", 0.72, 0...1, mode: .linkedProgress("Upload"), tint: .blue, plans: ["mobile/catalog/progress/slider/adjust-progress"]),
      progress("mobile.values.gauge.circular.interactive", .mobile, "gauge.circular", "interactive", "CPU", "Mobile accessoryCircular Gauge (72%) with clamped step controls and live readout", .circularGauge(0.72), tint: .blue, plans: ["mobile/catalog/progress/stage/default"]),
    ]
  }

  // MARK: - Builders

  private static func page(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ specimens: [GallerySpecimen]) -> GalleryPageTemplate {
    GalleryPageTemplate(slug: slug, title: title, platform: platform, category: .values, specimens: specimens)
  }

  private static func slider(
    _ id: String, _ platform: GalleryPlatform, _ variant: String, _ state: String,
    _ title: String, _ summary: String, _ initial: Double, _ range: ClosedRange<Double>,
    step: Double? = nil, mode: ValueSliderMode = .plain, enabled: Bool = true,
    tint: GalleryTint? = nil, plans: [String] = []
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: mode.controlKind, styleName: mode.styleName(step: step),
      initialValueDescription: ValuesSliderView.formatStatus(initial, committed: initial, editing: false, commits: 0, range: range, step: step, mode: mode)
    ) { AnyView(ValuesSliderView(initial: initial, range: range, step: step, mode: mode, status: $0)) }
    return GallerySpecimen(id: id, platform: platform, category: .values, variant: variant, state: state, title: title, summary: summary, isEnabled: enabled, tint: tint, planIDs: plans, control: .custom(spec))
  }

  private static func stepper(
    _ id: String, _ platform: GalleryPlatform, _ variant: String, _ state: String,
    _ title: String, _ summary: String, _ initial: Int, _ range: ClosedRange<Int>,
    _ mode: ValueStepperMode, enabled: Bool = true, plans: [String] = []
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: "stepper", styleName: mode.styleName,
      initialValueDescription: ValuesStepperView.initialStatus(initial, range: range, mode: mode)
    ) { AnyView(ValuesStepperView(initial: initial, range: range, mode: mode, status: $0)) }
    return GallerySpecimen(id: id, platform: platform, category: .values, variant: variant, state: state, title: title, summary: summary, isEnabled: enabled, planIDs: plans, control: .custom(spec))
  }

  private static func progress(
    _ id: String, _ platform: GalleryPlatform, _ variant: String, _ state: String,
    _ title: String, _ summary: String, _ kind: ValueProgressKind, enabled: Bool = true,
    tint: GalleryTint? = nil, plans: [String] = []
  ) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(
      controlKind: kind.controlKind, styleName: kind.styleName,
      initialValueDescription: ValuesProgressView.initialStatus(kind)
    ) { AnyView(ValuesProgressView(kind: kind, status: $0)) }
    return GallerySpecimen(id: id, platform: platform, category: .values, variant: variant, state: state, title: title, summary: summary, isEnabled: enabled, tint: tint, planIDs: plans, control: .custom(spec))
  }
}

// MARK: - Stateful Views

private enum ValueSliderMode: Sendable {
  case plain, livePercent(String), stepCommit(String), linkedProgress(String)
  var controlKind: String { if case .linkedProgress = self { return "progress" }; return "slider" }
  func styleName(step: Double?) -> String {
    switch self {
    case .plain: step == nil ? "continuous" : "stepped"
    case .livePercent: "continuous.live"
    case .stepCommit: "stepped.commit"
    case .linkedProgress: "linear.slider"
    }
  }
}

private enum ValueStepperMode: Sendable {
  case numeric(prefix: String, hidden: Bool, track: Bool)
  case custom(step: Int, suffix: String, trackBounds: Bool)
  var styleName: String {
    switch self {
    case .numeric(_, let hidden, let track): track ? "numeric.bounds" : (hidden ? "unlabeled" : "numeric")
    case .custom(_, _, let trackBounds): trackBounds ? "custom.bounds" : "custom"
    }
  }
}

private enum ValueProgressKind: Sendable {
  case staticBar(Double), advanceReset(Double), circularGauge(Double)
  var controlKind: String { if case .circularGauge = self { return "gauge" }; return "progress" }
  var styleName: String {
    switch self { case .staticBar: "linear"; case .advanceReset: "linear.interactive"; case .circularGauge: "accessoryCircular" }
  }
  var initial: Double { switch self { case .staticBar(let v), .advanceReset(let v), .circularGauge(let v): v } }
}

private struct ValuesSliderView: View {
  let range: ClosedRange<Double>, step: Double?, mode: ValueSliderMode, status: Binding<String>?
  @State private var value: Double
  @State private var committed: Double
  @State private var isEditing = false
  @State private var commits = 0

  nonisolated init(initial: Double, range: ClosedRange<Double>, step: Double?, mode: ValueSliderMode, status: Binding<String>?) {
    self.range = range; self.step = step; self.mode = mode; self.status = status
    self._value = State(initialValue: initial); self._committed = State(initialValue: initial)
  }

  private var valueBinding: Binding<Double> {
    guard let status else { return $value }
    let valB = $value, setB = $committed, editB = $isEditing, cntB = $commits
    let bounds = range, stride = step, m = mode
    return Binding(get: { valB.wrappedValue }, set: { next in
      valB.wrappedValue = next
      status.wrappedValue = Self.formatStatus(next, committed: setB.wrappedValue, editing: editB.wrappedValue, commits: cntB.wrappedValue, range: bounds, step: stride, mode: m)
    })
  }

  var body: some View {
    switch mode {
    case .plain: sliderControl.padding(.horizontal, 14)
    case .livePercent(let label):
      VStack(spacing: 4) { headerRow(label, "\(Int((value * 100).rounded()))%"); sliderControl }.padding(.horizontal, 10)
    case .stepCommit(let unit):
      VStack(spacing: 4) { headerRow("Live \(Int(value.rounded()))\(unit)", "Set \(Int(committed.rounded()))", secondary: true); sliderControl }.padding(.horizontal, 10)
    case .linkedProgress(let label):
      VStack(spacing: 4) { headerRow(label, "\(Int((value * 100).rounded()))%"); ProgressView(value: value); sliderControl }.padding(.horizontal, 10)
    }
  }

  private func headerRow(_ leading: String, _ trailing: String, secondary: Bool = false) -> some View {
    HStack(spacing: 4) {
      Text(verbatim: leading).font(.system(size: 10, weight: .medium)).monospacedDigit().lineLimit(1)
      Spacer(minLength: 4)
      Text(verbatim: trailing).font(.system(size: 10, weight: secondary ? .regular : .semibold))
        .monospacedDigit().foregroundStyle(secondary ? Color.secondary : Color.primary).lineLimit(1)
    }
  }

  @ViewBuilder private var sliderControl: some View {
    if let step { Slider(value: valueBinding, in: range, step: step) { handleEditing($0) } }
    else { Slider(value: valueBinding, in: range) { handleEditing($0) } }
  }

  private func handleEditing(_ editing: Bool) {
    if editing { isEditing = true } else {
      let wasEditing = isEditing; isEditing = false
      if wasEditing || committed != value { committed = value; commits += 1 }
    }
    status?.wrappedValue = Self.formatStatus(value, committed: committed, editing: isEditing, commits: commits, range: range, step: step, mode: mode)
  }

  nonisolated static func formatStatus(_ value: Double, committed: Double, editing: Bool, commits: Int, range: ClosedRange<Double>, step: Double?, mode: ValueSliderMode) -> String {
    switch mode {
    case .plain:
      return (step != nil || range.upperBound > 1)
        ? "Value: \(Int(value.rounded())) (\(Int(range.lowerBound))...\(Int(range.upperBound)))"
        : "Value: \(Int((value * 100).rounded()))%"
    case .livePercent, .linkedProgress:
      let prefix: String; if case .linkedProgress = mode { prefix = "Progress" } else { prefix = "Value" }
      let pct = Int((value * 100).rounded())
      let tail = editing ? "Editing" : (commits > 0 ? "Commit #\(commits)" : "Idle")
      return "\(prefix): \(pct)% · \(tail)"
    case .stepCommit(let u):
      let live = Int(value.rounded()), setVal = Int(committed.rounded())
      return editing ? "Live: \(live)\(u) · Editing (Committed: \(setVal)\(u) #\(commits))" : "Live: \(live)\(u) · Committed: \(setVal)\(u) (#\(commits))"
    }
  }
}

private struct ValuesStepperView: View {
  let range: ClosedRange<Int>, mode: ValueStepperMode, status: Binding<String>?
  @State private var value: Int
  @State private var hits = 0

  nonisolated init(initial: Int, range: ClosedRange<Int>, mode: ValueStepperMode, status: Binding<String>?) {
    self.range = range; self.mode = mode; self.status = status; self._value = State(initialValue: initial)
  }

  var body: some View {
    switch mode {
    case .numeric(let prefix, let hidden, let track):
      let valB = $value, cntB = $hits, bounds = range, out = status
      let binding: Binding<Int> = out == nil ? $value : Binding(get: { valB.wrappedValue }, set: { next in
        guard next != valB.wrappedValue else { return }
        valB.wrappedValue = next
        var count: Int?
        if track { let c = cntB.wrappedValue + 1; cntB.wrappedValue = c; count = c }
        out?.wrappedValue = Self.formatNumeric(next, range: bounds, count: count)
      })
      let stepper = Stepper(value: binding, in: range) { Text("\(prefix)\(value)").monospacedDigit() }
      if hidden { stepper.labelsHidden().fixedSize() } else { stepper.fixedSize() }
    case .custom(let step, let suffix, let trackBounds):
      Stepper { Text("\(value)\(suffix)").monospacedDigit() } onIncrement: {
        applyCustom(min(range.upperBound, value + step), suffix: suffix, bound: "max", trackBounds: trackBounds)
      } onDecrement: {
        applyCustom(max(range.lowerBound, value - step), suffix: suffix, bound: "min", trackBounds: trackBounds)
      }.fixedSize()
    }
  }

  private func applyCustom(_ next: Int, suffix: String, bound: String, trackBounds: Bool) {
    let clamped = next == value; value = next
    guard let status else { return }
    guard trackBounds else { status.wrappedValue = "Value: \(value)\(suffix)"; return }
    hits += 1
    status.wrappedValue = clamped
      ? "Value: \(value)\(suffix) (clamped \(bound) #\(hits))"
      : "Value: \(value)\(suffix) (\(range.lowerBound)...\(range.upperBound) #\(hits))"
  }

  nonisolated static func initialStatus(_ value: Int, range: ClosedRange<Int>, mode: ValueStepperMode) -> String {
    switch mode {
    case .numeric: formatNumeric(value, range: range, count: nil)
    case .custom(_, let suffix, let track): track ? "Value: \(value)\(suffix) (\(range.lowerBound)...\(range.upperBound))" : "Value: \(value)\(suffix)"
    }
  }

  nonisolated private static func formatNumeric(_ value: Int, range: ClosedRange<Int>, count: Int?) -> String {
    count.map { "Value: \(value) (\(range.lowerBound)...\(range.upperBound) #\($0))" } ?? "Value: \(value) (\(range.lowerBound)...\(range.upperBound))"
  }
}

private struct ValuesProgressView: View {
  let kind: ValueProgressKind, status: Binding<String>?
  @State private var value: Double
  @State private var count = 0

  nonisolated init(kind: ValueProgressKind, status: Binding<String>?) {
    self.kind = kind; self.status = status; self._value = State(initialValue: kind.initial)
  }

  var body: some View {
    let pct = Int((value * 100).rounded())
    switch kind {
    case .staticBar:
      ProgressView(value: value).padding(.horizontal, 14)
    case .advanceReset:
      VStack(spacing: 5) {
        HStack(spacing: 4) {
          Text("Build").font(.system(size: 10, weight: .medium)).lineLimit(1)
          Spacer(minLength: 4)
          Text(verbatim: "\(pct)%").font(.system(size: 10, weight: .semibold)).monospacedDigit()
        }
        ProgressView(value: value)
        HStack(spacing: 6) {
          Button("+15%") { value = min(1.0, value + 0.15); count += 1; status?.wrappedValue = "Progress: \(Int((value * 100).rounded()))% (#\(count))" }
            .buttonStyle(.borderedProminent).accessibilityLabel("Advance +15%")
          Button("Reset") { value = 0.0; count += 1; status?.wrappedValue = "Progress: 0% (reset #\(count))" }
            .buttonStyle(.bordered)
        }.controlSize(.mini)
      }.padding(.horizontal, 10)
    case .circularGauge:
      HStack(spacing: 10) {
        Gauge(value: value) { Text("CPU") } currentValueLabel: { Text(verbatim: "\(pct)").font(.caption2).monospacedDigit() }
          .gaugeStyle(.accessoryCircular)
        VStack(spacing: 4) {
          Button("+") { stepGauge(0.25) }.buttonStyle(.borderedProminent).accessibilityLabel("Increment Gauge")
          Button("−") { stepGauge(-0.25) }.buttonStyle(.bordered).accessibilityLabel("Decrement Gauge")
        }.controlSize(.mini)
      }
    }
  }

  private func stepGauge(_ delta: Double) {
    let next = min(1.0, max(0.0, value + delta)), clamped = next == value
    value = next; count += 1
    let p = Int((value * 100).rounded())
    status?.wrappedValue = clamped ? "Gauge: \(p)% (clamped #\(count))" : "Gauge: \(p)% (#\(count))"
  }

  nonisolated static func initialStatus(_ kind: ValueProgressKind) -> String {
    let p = Int((kind.initial * 100).rounded())
    if case .circularGauge = kind { return "Gauge: \(p)%" }
    return "Progress: \(p)%"
  }
}
