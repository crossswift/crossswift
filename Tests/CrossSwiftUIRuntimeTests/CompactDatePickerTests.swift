import Foundation
import XCTest

#if os(Linux)
  #if canImport(Glibc)
    import Glibc
  #elseif canImport(Musl)
    import Musl
  #endif
#endif

@testable import CrossSwiftUIRuntime

final class CompactDatePickerTests: XCTestCase {
  private func makeLocalDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
    var comps = DateComponents()
    comps.calendar = Calendar.current
    comps.timeZone = TimeZone.current
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = hour
    comps.minute = minute
    comps.second = 0
    return Calendar.current.date(from: comps)!
  }

  @MainActor
  private func makeBackend(appearance: CrossSwiftUIAppearance) -> FakeNativeBackend {
    let backend = FakeNativeBackend()
    backend.environment.crossSwiftUIAppearance = appearance
    backend.leafMeasurer = DeterministicLeafMeasurer()
    return backend
  }

  @MainActor
  private func subtreeIDs(
    from root: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [NativeNodeID] {
    var visited: [NativeNodeID] = [root]
    var idx = 0
    while idx < visited.count {
      let current = visited[idx]
      idx += 1
      if let children = backend.childrenByParent[current] {
        visited.append(contentsOf: children)
      }
    }
    return visited
  }

  @MainActor
  private func buttonID(
    containingText text: String,
    in backend: FakeNativeBackend,
    under roots: [NativeNodeID]? = nil
  ) -> NativeNodeID? {
    let candidateIDs: [NativeNodeID]
    if let roots {
      candidateIDs = roots.flatMap { subtreeIDs(from: $0, in: backend) }
    } else {
      candidateIDs = Array(backend.liveNodes.keys)
    }
    return candidateIDs.first { id in
      guard let entry = backend.liveNodes[id], entry.kind == .button else { return false }
      if entry.props.text == text { return true }
      return subtreeIDs(from: id, in: backend).contains {
        backend.liveNodes[$0]?.props.text == text
      }
    }
  }

  @MainActor
  private func texts(
    in backend: FakeNativeBackend,
    under root: NativeNodeID? = nil
  ) -> [String] {
    let ids = root.map { subtreeIDs(from: $0, in: backend) } ?? Array(backend.liveNodes.keys)
    return ids.compactMap { id in
      guard let entry = backend.liveNodes[id], entry.kind == .text, !entry.props.text.isEmpty else {
        return nil
      }
      return entry.props.text
    }
  }

  func testMacOS27CompactDatePickerLabelsHiddenAndLabeledRenderNonEmptyAnchor() {
    MainActor.assumeIsolated {
      let sampleDate = makeLocalDate(year: 2026, month: 6, day: 15, hour: 9, minute: 30)

      // 1. `.datePickerStyle(.compact).labelsHidden().fixedSize()` (date only)
      do {
        let backend = makeBackend(appearance: .macOS27)
        let view = DatePicker("Date", selection: .constant(sampleDate), displayedComponents: .date)
          .datePickerStyle(.compact)
          .labelsHidden()
          .fixedSize()
          .frame(width: 152, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 152, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        XCTAssertFalse(
          backend.liveNodes.values.contains { $0.kind == .zStack },
          "Compact DatePicker must not collapse into an empty ZStack"
        )
        guard let anchorID = buttonID(containingText: "2026-06-15", in: backend) else {
          return XCTFail("Expected compact DatePicker anchor button containing 2026-06-15")
        }
        let anchorNodes = subtreeIDs(from: anchorID, in: backend).compactMap { backend.liveNodes[$0] }
        XCTAssertTrue(anchorNodes.contains { $0.kind == .path }, "macOS27 compact DatePicker should render calendar icon")
        XCTAssertTrue(anchorNodes.contains { $0.kind == .text && $0.props.text == "2026-06-15" })
        let anchorFrame = backend.nodeFrames[anchorID]
        XCTAssertGreaterThan(anchorFrame?.width ?? 0, 80)
        XCTAssertGreaterThan(anchorFrame?.height ?? 0, 20)
        XCTAssertFalse(
          texts(in: backend).contains("Date"),
          "labelsHidden() must omit the leading label text"
        )
      }

      // 2. `.datePickerStyle(.compact).labelsHidden()` (time only)
      do {
        let backend = makeBackend(appearance: .macOS27)
        let view = DatePicker("Time", selection: .constant(sampleDate), displayedComponents: .hourAndMinute)
          .datePickerStyle(.compact)
          .labelsHidden()
          .frame(width: 152, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 152, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        guard let anchorID = buttonID(containingText: "09:30", in: backend) else {
          return XCTFail("Expected compact time DatePicker anchor button containing 09:30")
        }
        let anchorNodes = subtreeIDs(from: anchorID, in: backend).compactMap { backend.liveNodes[$0] }
        XCTAssertTrue(anchorNodes.contains { $0.kind == .path }, "macOS27 time DatePicker should render clock icon")
        XCTAssertEqual(backend.liveNodes[anchorID]?.props.enabled, true)
      }

      // 3. Labeled `.datePickerStyle(.compact)` renders both label and summary anchor
      do {
        let backend = makeBackend(appearance: .macOS27)
        let view = DatePicker("Date", selection: .constant(sampleDate), displayedComponents: [.date, .hourAndMinute])
          .datePickerStyle(.compact)
          .frame(width: 260, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 260, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        XCTAssertTrue(texts(in: backend).contains("Date"))
        XCTAssertNotNil(buttonID(containingText: "2026-06-15 09:30", in: backend))
      }
    }
  }

  func testIOS27CompactDatePickerSummaryCapsuleAppearanceLocaleAndDynamicDates() {
    MainActor.assumeIsolated {
      let juneDate = makeLocalDate(year: 2026, month: 6, day: 15, hour: 9, minute: 30)
      let novDate = makeLocalDate(year: 2026, month: 11, day: 4, hour: 16, minute: 45)

      // 1. iOS27 date-only pill: "Jun 15, 2026", no icon, 17pt, height 34, capsule #EFEFF0
      do {
        let backend = makeBackend(appearance: .iOS27)
        let view = DatePicker("Date", selection: .constant(juneDate), displayedComponents: .date)
          .datePickerStyle(.compact)
          .labelsHidden()
          .environment(\.locale, Locale(identifier: "en_US"))
          .frame(width: 180, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 180, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        guard let anchorID = buttonID(containingText: "Jun 15, 2026", in: backend) else {
          return XCTFail("Expected iOS27 compact DatePicker pill displaying Jun 15, 2026; got \(texts(in: backend))")
        }
        let anchorSubtreeIDs = subtreeIDs(from: anchorID, in: backend)
        let anchorNodes = anchorSubtreeIDs.compactMap { backend.liveNodes[$0] }
        XCTAssertFalse(
          anchorNodes.contains { $0.kind == .path || $0.kind == .image },
          "iOS27 compact DatePicker pill must omit leading icon"
        )
        let summaryText = anchorNodes.first { $0.kind == .text && $0.props.text == "Jun 15, 2026" }
        XCTAssertEqual(summaryText?.props.font?.size, 17)
        let pillEntry = anchorSubtreeIDs.compactMap { id -> (NativeNodeID, (kind: NativeNodeKind, props: NativeNodeProps))? in
          guard let node = backend.liveNodes[id], let bg = node.props.background, bg.opacity > 0.9 else {
            return nil
          }
          return (id, node)
        }.first
        XCTAssertNotNil(pillEntry, "Expected filled capsule background for iOS27 compact DatePicker")
        if let (pillID, pillNode) = pillEntry {
          XCTAssertEqual(pillNode.props.background?.red ?? 0, 239.0 / 255.0, accuracy: 0.005)
          XCTAssertEqual(pillNode.props.background?.green ?? 0, 239.0 / 255.0, accuracy: 0.005)
          XCTAssertEqual(pillNode.props.background?.blue ?? 0, 240.0 / 255.0, accuracy: 0.005)
          XCTAssertGreaterThanOrEqual(pillNode.props.cornerRadius, 17)
          XCTAssertEqual(backend.nodeFrames[pillID]?.height ?? 0, 34, accuracy: 0.5)
        }
        XCTAssertEqual(backend.nodeFrames[anchorID]?.height ?? 0, 34, accuracy: 0.5)
      }

      // 2. iOS27 time-only pill: "09:30", no icon, 17pt, height 34, capsule #EFEFF0
      do {
        let backend = makeBackend(appearance: .iOS27)
        let view = DatePicker("Time", selection: .constant(juneDate), displayedComponents: .hourAndMinute)
          .datePickerStyle(.compact)
          .labelsHidden()
          .environment(\.locale, Locale(identifier: "en_US"))
          .frame(width: 152, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 152, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        guard let anchorID = buttonID(containingText: "09:30", in: backend) else {
          return XCTFail("Expected iOS27 compact time pill displaying 09:30; got \(texts(in: backend))")
        }
        let anchorNodes = subtreeIDs(from: anchorID, in: backend).compactMap { backend.liveNodes[$0] }
        XCTAssertFalse(anchorNodes.contains { $0.kind == .path || $0.kind == .image })
        XCTAssertEqual(anchorNodes.first { $0.kind == .text }?.props.font?.size, 17)
        XCTAssertEqual(backend.nodeFrames[anchorID]?.height ?? 0, 34, accuracy: 0.5)
      }

      // 3. Dynamic date + dateAndTime (two pills) + Locale adaptation
      do {
        let backend = makeBackend(appearance: .iOS27)
        let view = VStack(spacing: 8) {
          DatePicker("Both", selection: .constant(novDate), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_US"))
          DatePicker("CN", selection: .constant(juneDate), displayedComponents: .date)
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "zh_CN"))
        }
        .frame(width: 280, height: 140)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 280, height: 140))
        renderer.mount()
        defer { renderer.unmount() }

        let allTexts = texts(in: backend)
        XCTAssertTrue(allTexts.contains("Nov 4, 2026"), "Dynamic English date must format Nov 4, 2026; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("16:45"), "Dynamic time must format 16:45; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("2026年6月15日"), "zh_CN locale must format 2026年6月15日; got \(allTexts)")
      }
    }
  }

  func testCompactDatePickerDisabledStaysVisibleAndBlocksPopoverInBothAppearances() {
    MainActor.assumeIsolated {
      let sampleDate = makeLocalDate(year: 2026, month: 6, day: 15, hour: 9, minute: 30)

      for (appearance, expectedSummary) in [
        (CrossSwiftUIAppearance.macOS27, "2026-06-15"),
        (CrossSwiftUIAppearance.iOS27, "Jun 15, 2026"),
      ] {
        let backend = makeBackend(appearance: appearance)
        let view = DatePicker("Date", selection: .constant(sampleDate), displayedComponents: .date)
          .datePickerStyle(.compact)
          .labelsHidden()
          .disabled(true)
          .environment(\.locale, Locale(identifier: "en_US"))
          .frame(width: 180, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 180, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        guard let anchorID = buttonID(containingText: expectedSummary, in: backend) else {
          return XCTFail("Expected disabled DatePicker to remain visible with \(expectedSummary) in \(appearance)")
        }
        XCTAssertEqual(backend.liveNodes[anchorID]?.props.enabled, false)
        let anchorSubtree = subtreeIDs(from: anchorID, in: backend).compactMap { backend.liveNodes[$0] }
        XCTAssertTrue(
          anchorSubtree.contains { $0.props.opacity < 0.9 },
          "Disabled compact DatePicker should apply dimmed opacity in \(appearance)"
        )

        backend.simulateTap(anchorID)
        XCTAssertTrue(
          backend.overlayRootIDs.isEmpty,
          "Tapping a disabled compact DatePicker must not open its popover in \(appearance)"
        )
      }
    }
  }

  func testCompactDatePickerOpenEditSyncRangeClampAndDismissMacOS27AndIOS27() {
    MainActor.assumeIsolated {
      let minDate = makeLocalDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0)
      let initialDate = makeLocalDate(year: 2026, month: 6, day: 15, hour: 9, minute: 30)
      let maxDate = makeLocalDate(year: 2026, month: 6, day: 20, hour: 11, minute: 0)

      final class DateBox {
        var value: Date
        init(_ value: Date) { self.value = value }
      }

      struct InteractiveDateFixture: View {
        @State var selected: Date
        let range: ClosedRange<Date>
        let components: DatePickerComponents
        let box: DateBox

        init(initial: Date, range: ClosedRange<Date>, components: DatePickerComponents, box: DateBox) {
          self._selected = State(initialValue: initial)
          self.range = range
          self.components = components
          self.box = box
        }

        var body: some View {
          let binding = Binding<Date>(
            get: { selected },
            set: {
              selected = $0
              box.value = $0
            }
          )
          DatePicker("Schedule", selection: binding, in: range, displayedComponents: components)
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_US"))
            .frame(width: 260, height: 84)
        }
      }

      // 1. macOS27 date + time: open popover, pick day 18, clamp day 25 -> 20, clamp day 5 -> 12, edit time +1h/+15m, dismiss via Escape
      do {
        let box = DateBox(initialDate)
        let backend = makeBackend(appearance: .macOS27)
        let renderer = NativeRenderer(
          backend: backend,
          root: AnyView(
            InteractiveDateFixture(
              initial: initialDate,
              range: minDate...maxDate,
              components: [.date, .hourAndMinute],
              box: box
            )
          )
        )
        renderer.resize(to: Size(width: 400, height: 400))
        renderer.mount()
        defer { renderer.unmount() }

        let rootBefore = renderer.rootNodeID
        guard let anchorID = buttonID(containingText: "2026-06-15 09:30", in: backend) else {
          return XCTFail("Expected initial macOS27 anchor button")
        }
        backend.simulateTap(anchorID)
        XCTAssertEqual(renderer.rootNodeID, rootBefore, "Opening DatePicker popover must not recreate root")
        XCTAssertEqual(backend.overlayRootIDs.count, 1)
        let overlayID = backend.overlayRootIDs[0]
        XCTAssertEqual(backend.liveNodes[overlayID]?.props.popupAnchorID, anchorID)
        XCTAssertEqual(backend.liveNodes[overlayID]?.props.popupStyle, 1)

        // Pick day 18 inside popover
        guard let day18 = buttonID(containingText: "18", in: backend, under: [overlayID]) else {
          return XCTFail("Expected day 18 button in DatePicker popover")
        }
        backend.simulateTap(day18)
        XCTAssertEqual(Calendar.current.component(.day, from: box.value), 18)
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("2026-06-18 09:30"))

        // Pick day 25 -> clamped to maxDate (June 20 11:00)
        guard let day25 = buttonID(containingText: "25", in: backend, under: backend.overlayRootIDs) else {
          return XCTFail("Expected day 25 button in DatePicker popover")
        }
        backend.simulateTap(day25)
        XCTAssertEqual(box.value, maxDate)
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("2026-06-20 11:00"))

        // Pick day 5 -> clamped to minDate (June 12 08:00)
        guard let day5 = buttonID(containingText: "5", in: backend, under: backend.overlayRootIDs) else {
          return XCTFail("Expected day 5 button in DatePicker popover")
        }
        backend.simulateTap(day5)
        XCTAssertEqual(box.value, minDate)
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("2026-06-12 08:00"))

        // Shift +1h and +15m -> 09:15
        guard let plusHour = buttonID(containingText: "+1h", in: backend, under: backend.overlayRootIDs) else {
          return XCTFail("Expected +1h button in DatePicker popover")
        }
        backend.simulateTap(plusHour)
        guard let plusQuarter = buttonID(containingText: "+15m", in: backend, under: backend.overlayRootIDs) else {
          return XCTFail("Expected +15m button in DatePicker popover")
        }
        backend.simulateTap(plusQuarter)
        XCTAssertEqual(Calendar.current.component(.hour, from: box.value), 9)
        XCTAssertEqual(Calendar.current.component(.minute, from: box.value), 15)
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("2026-06-12 09:15"))

        // Dismiss via Escape
        XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .escape, characters: "\u{1B}")))
        XCTAssertTrue(backend.overlayRootIDs.isEmpty)
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("2026-06-12 09:15"))
      }

      // 2. iOS27 date-only: open, edit day 19 -> "Jun 19, 2026", dismiss via popupDismiss and re-tap toggle
      do {
        let box = DateBox(initialDate)
        let backend = makeBackend(appearance: .iOS27)
        let renderer = NativeRenderer(
          backend: backend,
          root: AnyView(
            InteractiveDateFixture(
              initial: initialDate,
              range: minDate...maxDate,
              components: .date,
              box: box
            )
          )
        )
        renderer.resize(to: Size(width: 400, height: 400))
        renderer.mount()
        defer { renderer.unmount() }

        guard let anchorID = buttonID(containingText: "Jun 15, 2026", in: backend) else {
          return XCTFail("Expected initial iOS27 pill button")
        }
        backend.simulateTap(anchorID)
        XCTAssertEqual(backend.overlayRootIDs.count, 1)
        let overlayID = backend.overlayRootIDs[0]
        XCTAssertEqual(backend.liveNodes[overlayID]?.props.popupAnchorID, anchorID)

        guard let day19 = buttonID(containingText: "19", in: backend, under: [overlayID]) else {
          return XCTFail("Expected day 19 button in iOS27 DatePicker popover")
        }
        backend.simulateTap(day19)
        XCTAssertEqual(Calendar.current.component(.day, from: box.value), 19)
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("Jun 19, 2026"))

        // Dismiss via backend popup dismiss
        backend.simulatePopupDismiss(overlayID)
        XCTAssertTrue(backend.overlayRootIDs.isEmpty)

        // Re-open and dismiss by tapping the anchor again
        guard let updatedAnchorID = buttonID(containingText: "Jun 19, 2026", in: backend) else {
          return XCTFail("Expected updated iOS27 pill button")
        }
        backend.simulateTap(updatedAnchorID)
        XCTAssertEqual(backend.overlayRootIDs.count, 1)
        backend.simulateTap(updatedAnchorID)
        XCTAssertTrue(backend.overlayRootIDs.isEmpty)
      }
    }
  }

  func testNativeSemanticControlsAndMobileDatePickerMetadataRemainIntact() {
    MainActor.assumeIsolated {
      let minDate = makeLocalDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0)
      let initialDate = makeLocalDate(year: 2026, month: 6, day: 15, hour: 9, minute: 30)
      let maxDate = makeLocalDate(year: 2026, month: 6, day: 20, hour: 23, minute: 59)

      // 1. Default non-desktop NativeEngine still lowers Picker(.menu) to native `.picker`
      do {
        struct MenuPickerFixture: View {
          @State var choice = 0
          var body: some View {
            Picker("Mode", selection: $choice) {
              Text("Auto").tag(0)
              Text("Manual").tag(1)
            }
            .pickerStyle(.menu)
          }
        }
        let backend = FakeNativeBackend()
        let renderer = NativeRenderer(backend: backend, root: AnyView(MenuPickerFixture()))
        renderer.mount()
        defer { renderer.unmount() }

        XCTAssertTrue(
          backend.liveNodes.values.contains { $0.kind == .picker && $0.props.pickerItems == ["Auto", "Manual"] },
          "Default FakeNativeBackend must continue lowering native menu Picker to .picker"
        )
      }

      // 2. DatePicker Element tree preserves SemanticControl(kind: "datePicker") & doubleAction for HarmonyOS/Android hosts
      do {
        var current = initialDate
        let binding = Binding<Date>(get: { current }, set: { current = $0 })
        let saved = EnvironmentValues.current
        var env = EnvironmentValues()
        env.crossSwiftUIAppearance = .iOS27
        EnvironmentValues.current = env
        defer { EnvironmentValues.current = saved }

        let rendered = _render(
          DatePicker("Event", selection: binding, in: minDate...maxDate, displayedComponents: .date)
            .datePickerStyle(.compact),
          path: ViewPath()
        )
        func findDatePickerElement(_ el: Element) -> Element? {
          if el.props.semanticControl?.kind == "datePicker" { return el }
          for child in el.children {
            if let found = findDatePickerElement(child) { return found }
          }
          return nil
        }
        guard let semanticEl = findDatePickerElement(rendered),
          let semantic = semanticEl.props.semanticControl
        else {
          return XCTFail("Expected DatePicker Element to retain SemanticControl(kind: \"datePicker\")")
        }
        XCTAssertEqual(semantic.usesComposedContent, false)
        XCTAssertEqual(semantic.title, "Event")
        XCTAssertEqual(semantic.subtitle, "date")
        XCTAssertEqual(semantic.styleName, "compact")
        XCTAssertEqual(semantic.doubleValue, initialDate.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(semantic.minValue, minDate.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(semantic.maxValue, maxDate.timeIntervalSince1970, accuracy: 0.001)

        // Native mobile host updates via semanticDoubleAction respect range clamping
        let beyondMax = makeLocalDate(year: 2026, month: 6, day: 28, hour: 12, minute: 0)
        semanticEl.semanticDoubleAction?(beyondMax.timeIntervalSince1970, true)
        XCTAssertEqual(current, maxDate)
      }
    }
  }

  // MARK: - Local TimeZone Fallback & Environment Respect Tests

  private func makeGMTCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    return cal
  }

  private func makeUTCDate(
    year: Int,
    month: Int,
    day: Int,
    hour: Int,
    minute: Int,
    second: Int = 0
  ) -> Date {
    let cal = makeGMTCalendar()
    var comps = DateComponents()
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = hour
    comps.minute = minute
    comps.second = second
    return cal.date(from: comps)!
  }

  func testDatePickerLocalFallbackYearBoundaryCompactAndExpandedConsistency() {
    MainActor.assumeIsolated {
      // Dec 30 02:00 Asia/Shanghai (+08:00) == Dec 29 18:00 UTC.
      // Adding 5 days yields Jan 3 18:00 UTC == Jan 4 02:00 Asia/Shanghai.
      let dec30Local0200 = makeUTCDate(year: 2026, month: 12, day: 29, hour: 18, minute: 0)
      let gmtCal = makeGMTCalendar()
      let jan4Local0200 = gmtCal.date(byAdding: .day, value: 5, to: dec30Local0200)!
      let shanghaiFallback = _DatePickerSystemFallbackOverride(baseCalendar: gmtCal) { _ in 28_800 }

      final class DateBox {
        var value: Date
        init(_ value: Date) { self.value = value }
      }

      struct FallbackDateFixture: View {
        @State var selected: Date
        let fallback: _DatePickerSystemFallbackOverride
        let box: DateBox

        init(initial: Date, fallback: _DatePickerSystemFallbackOverride, box: DateBox) {
          self._selected = State(initialValue: initial)
          self.fallback = fallback
          self.box = box
        }

        var body: some View {
          let binding = Binding<Date>(
            get: { selected },
            set: {
              selected = $0
              box.value = $0
            }
          )
          DatePicker("Release", selection: binding, displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\._datePickerSystemFallbackOverride, fallback)
            .frame(width: 260, height: 84)
        }
      }

      // 1. iOS27 compact + expanded popover + day selection + backward year-boundary month shift
      do {
        let box = DateBox(jan4Local0200)
        let backend = makeBackend(appearance: .iOS27)
        let renderer = NativeRenderer(
          backend: backend,
          root: AnyView(FallbackDateFixture(initial: jan4Local0200, fallback: shanghaiFallback, box: box))
        )
        renderer.resize(to: Size(width: 400, height: 400))
        renderer.mount()
        defer { renderer.unmount() }

        let rootTexts = texts(in: backend, under: backend.rootID)
        XCTAssertTrue(rootTexts.contains("Jan 4, 2027"), "Expected Jan 4, 2027 in local +08:00; got \(rootTexts)")
        XCTAssertTrue(rootTexts.contains("02:00"), "Expected 02:00 in local +08:00; got \(rootTexts)")
        XCTAssertFalse(rootTexts.contains("Jan 3, 2027"), "Must not display GMT date Jan 3, 2027")

        guard let anchorID = buttonID(containingText: "Jan 4, 2027", in: backend) else {
          return XCTFail("Expected iOS27 compact anchor containing Jan 4, 2027")
        }
        backend.simulateTap(anchorID)
        XCTAssertEqual(backend.overlayRootIDs.count, 1)
        let overlayID = backend.overlayRootIDs[0]
        let overlayTexts = texts(in: backend, under: overlayID)
        XCTAssertTrue(overlayTexts.contains("2027-01"), "Expanded popover header must match Jan 2027; got \(overlayTexts)")
        XCTAssertTrue(overlayTexts.contains("02:00"), "Expanded popover time must match 02:00; got \(overlayTexts)")

        // Pick day 10 -> 2027-01-10 02:00 +08:00 == 2027-01-09 18:00 UTC
        guard let day10 = buttonID(containingText: "10", in: backend, under: [overlayID]) else {
          return XCTFail("Expected day 10 button in expanded DatePicker popover")
        }
        backend.simulateTap(day10)
        XCTAssertEqual(
          box.value.timeIntervalSince1970,
          makeUTCDate(year: 2027, month: 1, day: 9, hour: 18, minute: 0).timeIntervalSince1970,
          accuracy: 0.001
        )
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("Jan 10, 2027"))

        // Shift month backward across year boundary -> 2026-12-10 02:00 +08:00 == 2026-12-09 18:00 UTC
        guard let prevMonth = buttonID(containingText: "‹", in: backend, under: backend.overlayRootIDs) else {
          return XCTFail("Expected previous month button in expanded DatePicker popover")
        }
        backend.simulateTap(prevMonth)
        XCTAssertEqual(
          box.value.timeIntervalSince1970,
          makeUTCDate(year: 2026, month: 12, day: 9, hour: 18, minute: 0).timeIntervalSince1970,
          accuracy: 0.001
        )
        XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("Dec 10, 2026"))
        XCTAssertTrue(texts(in: backend, under: backend.overlayRootIDs.first).contains("2026-12"))
      }

      // 2. macOS27 compact summary also uses resolved local calendar
      do {
        let backend = makeBackend(appearance: .macOS27)
        let view = DatePicker("Release", selection: .constant(jan4Local0200), displayedComponents: [.date, .hourAndMinute])
          .datePickerStyle(.compact)
          .labelsHidden()
          .environment(\._datePickerSystemFallbackOverride, shanghaiFallback)
          .frame(width: 260, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 260, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        XCTAssertNotNil(buttonID(containingText: "2027-01-04 02:00", in: backend))
      }
    }
  }

  func testDatePickerLocalFallbackHandlesDSTNegativeTimestampsAndFailureFallback() {
    MainActor.assumeIsolated {
      let gmtCal = makeGMTCalendar()
      let dstResolver: DatePickerLocalCalendar.OffsetResolver = { date in
        // Inline 2026 US Eastern DST window so closure stays @Sendable.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 7, minute: 0))!
        let end = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 6, minute: 0))!
        return (date >= start && date < end) ? -14_400 : -18_000
      }
      let dstContext = DatePickerCalendarContext(
        baseCalendar: gmtCal,
        offsetResolver: dstResolver
      )

      // 1. Winter (EST -05:00) vs Summer (EDT -04:00)
      let winterInstant = makeUTCDate(year: 2026, month: 1, day: 15, hour: 3, minute: 30)
      let winterComps = dstContext.dateComponents([.year, .month, .day, .hour, .minute], from: winterInstant)
      XCTAssertEqual(winterComps.year, 2026)
      XCTAssertEqual(winterComps.month, 1)
      XCTAssertEqual(winterComps.day, 14)
      XCTAssertEqual(winterComps.hour, 22)
      XCTAssertEqual(winterComps.minute, 30)

      let summerInstant = makeUTCDate(year: 2026, month: 7, day: 15, hour: 3, minute: 30)
      let summerComps = dstContext.dateComponents([.year, .month, .day, .hour, .minute], from: summerInstant)
      XCTAssertEqual(summerComps.year, 2026)
      XCTAssertEqual(summerComps.month, 7)
      XCTAssertEqual(summerComps.day, 14)
      XCTAssertEqual(summerComps.hour, 23)
      XCTAssertEqual(summerComps.minute, 30)

      // 2. Picking a day across spring-forward preserves local wall clock 09:30
      let mar1MorningEST = makeUTCDate(year: 2026, month: 3, day: 1, hour: 14, minute: 30)
      var mar15Comps = dstContext.dateComponents([.year, .month, .day, .hour, .minute], from: mar1MorningEST)
      mar15Comps.day = 15
      let pickedMar15 = dstContext.date(from: mar15Comps, referenceDate: mar1MorningEST)
      XCTAssertEqual(
        pickedMar15?.timeIntervalSince1970 ?? 0,
        makeUTCDate(year: 2026, month: 3, day: 15, hour: 13, minute: 30).timeIntervalSince1970,
        accuracy: 0.001
      )

      // 3. Nonexistent spring-forward wall time (Mar 8 02:30) advances forward to 03:30 EDT
      let mar1GapHourEST = makeUTCDate(year: 2026, month: 3, day: 1, hour: 7, minute: 30)
      var mar8GapComps = dstContext.dateComponents([.year, .month, .day, .hour, .minute], from: mar1GapHourEST)
      mar8GapComps.day = 8
      let resolvedGap = dstContext.date(from: mar8GapComps, referenceDate: mar1GapHourEST)
      XCTAssertEqual(
        resolvedGap?.timeIntervalSince1970 ?? 0,
        makeUTCDate(year: 2026, month: 3, day: 8, hour: 7, minute: 30).timeIntervalSince1970,
        accuracy: 0.001
      )

      // 4. Month shifts across spring-forward and fall-back preserve wall clock; +1h shifts elapsed instant
      let feb15EST = makeUTCDate(year: 2026, month: 2, day: 15, hour: 14, minute: 30)
      let shiftedToMar = dstContext.date(byAdding: .month, value: 1, to: feb15EST)
      XCTAssertEqual(
        shiftedToMar?.timeIntervalSince1970 ?? 0,
        makeUTCDate(year: 2026, month: 3, day: 15, hour: 13, minute: 30).timeIntervalSince1970,
        accuracy: 0.001
      )

      let oct15EDT = makeUTCDate(year: 2026, month: 10, day: 15, hour: 13, minute: 30)
      let shiftedToNov = dstContext.date(byAdding: .month, value: 1, to: oct15EDT)
      XCTAssertEqual(
        shiftedToNov?.timeIntervalSince1970 ?? 0,
        makeUTCDate(year: 2026, month: 11, day: 15, hour: 14, minute: 30).timeIntervalSince1970,
        accuracy: 0.001
      )

      let preSpringForward = makeUTCDate(year: 2026, month: 3, day: 8, hour: 6, minute: 30)
      let plusOneHour = dstContext.date(byAdding: .hour, value: 1, to: preSpringForward)
      XCTAssertEqual(
        plusOneHour?.timeIntervalSince1970 ?? 0,
        makeUTCDate(year: 2026, month: 3, day: 8, hour: 7, minute: 30).timeIntervalSince1970,
        accuracy: 0.001
      )

      // 5. Negative pre-1970 timestamps & fractional negative timestamps
      let shanghaiFallback = _DatePickerSystemFallbackOverride(baseCalendar: gmtCal) { _ in 28_800 }
      let preEpochCrossYear = Date(timeIntervalSince1970: -19_800) // 1969-12-31T18:30:00Z -> 1970-01-01 02:30 +08:00
      let preEpochFractional = Date(timeIntervalSince1970: -28_800.5) // 1969-12-31T15:59:59.5Z -> 1969-12-31 23:59 +08:00
      do {
        let backend = makeBackend(appearance: .iOS27)
        let view = VStack(spacing: 8) {
          DatePicker("A", selection: .constant(preEpochCrossYear), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
          DatePicker("B", selection: .constant(preEpochFractional), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
        }
        .environment(\.locale, Locale(identifier: "en_US"))
        .environment(\._datePickerSystemFallbackOverride, shanghaiFallback)
        .frame(width: 280, height: 140)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 280, height: 140))
        renderer.mount()
        defer { renderer.unmount() }

        let allTexts = texts(in: backend)
        XCTAssertTrue(allTexts.contains("Jan 1, 1970"), "Expected Jan 1, 1970 for -19800s at +08:00; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("02:30"), "Expected 02:30 for -19800s at +08:00; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("Dec 31, 1969"), "Expected Dec 31, 1969 for -28800.5s at +08:00; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("23:59"), "Expected 23:59 for -28800.5s at +08:00; got \(allTexts)")
      }

      // 6. Failure and out-of-range offset fallbacks preserve base calendar safely
      let sampleUTC = makeUTCDate(year: 2027, month: 1, day: 3, hour: 18, minute: 0)
      let nilContext = DatePickerCalendarContext(baseCalendar: gmtCal) { _ in nil }
      let nilComps = nilContext.dateComponents([.year, .month, .day, .hour, .minute], from: sampleUTC)
      XCTAssertEqual(nilComps.year, 2027)
      XCTAssertEqual(nilComps.month, 1)
      XCTAssertEqual(nilComps.day, 3)
      XCTAssertEqual(nilComps.hour, 18)

      let invalidOffsetContext = DatePickerCalendarContext(baseCalendar: gmtCal) { _ in 100_000 }
      let invalidComps = invalidOffsetContext.dateComponents([.year, .month, .day, .hour], from: sampleUTC)
      XCTAssertEqual(invalidComps.day, 3)
      XCTAssertEqual(invalidComps.hour, 18)

      XCTAssertNil(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: Date(timeIntervalSince1970: .nan)))
      XCTAssertNil(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: Date(timeIntervalSince1970: .infinity)))
    }
  }

  func testDatePickerRespectsExplicitEnvironmentTimeZoneAndCalendar() {
    MainActor.assumeIsolated {
      let gmtCal = makeGMTCalendar()
      let sampleUTC = makeUTCDate(year: 2027, month: 1, day: 3, hour: 18, minute: 0)
      let shanghaiFallback = _DatePickerSystemFallbackOverride(baseCalendar: gmtCal) { _ in 28_800 }

      // 1. Explicit `.environment(\.timeZone, GMT)` must NOT be overridden by +08:00 fallback
      do {
        let backend = makeBackend(appearance: .iOS27)
        let view = DatePicker("Release", selection: .constant(sampleUTC), displayedComponents: [.date, .hourAndMinute])
          .datePickerStyle(.compact)
          .labelsHidden()
          .environment(\.locale, Locale(identifier: "en_US"))
          .environment(\._datePickerSystemFallbackOverride, shanghaiFallback)
          .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
          .frame(width: 260, height: 84)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 260, height: 84))
        renderer.mount()
        defer { renderer.unmount() }

        let allTexts = texts(in: backend)
        XCTAssertTrue(allTexts.contains("Jan 3, 2027"), "Explicit GMT timeZone must display Jan 3, 2027; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("18:00"), "Explicit GMT timeZone must display 18:00; got \(allTexts)")
      }

      // 2. Explicit non-GMT `.environment(\.timeZone, -05:00)` and `.environment(\.calendar, -03:00)`
      do {
        var minusThreeCal = Calendar(identifier: .gregorian)
        minusThreeCal.timeZone = TimeZone(secondsFromGMT: -3 * 3600)!
        let backend = makeBackend(appearance: .iOS27)
        let view = VStack(spacing: 8) {
          DatePicker("TZ", selection: .constant(sampleUTC), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.timeZone, TimeZone(secondsFromGMT: -5 * 3600)!)
          DatePicker("Cal", selection: .constant(sampleUTC), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.calendar, minusThreeCal)
          DatePicker("Both", selection: .constant(sampleUTC), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.calendar, minusThreeCal)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 2 * 3600)!)
        }
        .environment(\.locale, Locale(identifier: "en_US"))
        .environment(\._datePickerSystemFallbackOverride, shanghaiFallback)
        .frame(width: 280, height: 180)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        renderer.resize(to: Size(width: 280, height: 180))
        renderer.mount()
        defer { renderer.unmount() }

        let allTexts = texts(in: backend)
        XCTAssertTrue(allTexts.contains("13:00"), "Explicit -05:00 timeZone must display 13:00; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("15:00"), "Explicit -03:00 calendar must display 15:00; got \(allTexts)")
        XCTAssertTrue(allTexts.contains("20:00"), "Explicit +02:00 timeZone over calendar must display 20:00; got \(allTexts)")
      }

      // 3. Base calendar that already carries a non-GMT timezone is not overridden
      var tokyoCal = Calendar(identifier: .gregorian)
      tokyoCal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
      let context = DatePickerCalendarContext(baseCalendar: tokyoCal) { _ in -5 * 3600 }
      let comps = context.dateComponents([.year, .month, .day, .hour], from: sampleUTC)
      XCTAssertEqual(comps.day, 4)
      XCTAssertEqual(comps.hour, 3)
    }
  }

  #if os(Linux)
    @MainActor
    private func withLinuxTZ(_ tz: String, _ body: @MainActor () -> Void) {
      let previous = getenv("TZ").map { String(cString: $0) }
      setenv("TZ", tz, 1)
      tzset()
      defer {
        if let previous {
          setenv("TZ", previous, 1)
        } else {
          unsetenv("TZ")
        }
        tzset()
      }
      body()
    }

    func testLinuxSystemTimeZoneRegressionForDatePicker() {
      MainActor.assumeIsolated {
        let jan4ShanghaiInstant = makeUTCDate(year: 2027, month: 1, day: 3, hour: 18, minute: 0)

        guard DatePickerLocalCalendar.usesLinuxEssentialsSystemTimeZoneFallback else {
          // Full Foundation build on Linux preserves original Calendar.current behavior.
          XCTAssertNil(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: jan4ShanghaiInstant))
          let expected = Calendar.current.dateComponents([.hour, .minute], from: jan4ShanghaiInstant)
          let expectedTime = String(format: "%02d:%02d", expected.hour ?? 0, expected.minute ?? 0)
          let backend = makeBackend(appearance: .iOS27)
          let view = DatePicker("Release", selection: .constant(jan4ShanghaiInstant), displayedComponents: .hourAndMinute)
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_US"))
            .frame(width: 200, height: 84)
          let renderer = NativeRenderer(backend: backend, root: AnyView(view))
          renderer.resize(to: Size(width: 200, height: 84))
          renderer.mount()
          defer { renderer.unmount() }

          XCTAssertTrue(texts(in: backend).contains(expectedTime))
          return
        }

        let shanghaiTZ = FileManager.default.fileExists(atPath: "/usr/share/zoneinfo/Asia/Shanghai")
          ? "Asia/Shanghai"
          : "CST-8"
        let newYorkTZ = FileManager.default.fileExists(atPath: "/usr/share/zoneinfo/America/New_York")
          ? "America/New_York"
          : "EST5EDT,M3.2.0,M11.1.0"

        // 1. Asia/Shanghai (+08:00): year-boundary Jan 3 18:00Z -> Jan 4, 2027 02:00, negative & invalid timestamps
        withLinuxTZ(shanghaiTZ) {
          XCTAssertEqual(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: jan4ShanghaiInstant), 28_800)
          XCTAssertEqual(
            DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: Date(timeIntervalSince1970: -0.5)),
            28_800
          )
          XCTAssertNil(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: Date(timeIntervalSince1970: .nan)))
          XCTAssertNil(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: Date(timeIntervalSince1970: .infinity)))
          XCTAssertNil(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: Date(timeIntervalSince1970: 1e20)))

          final class DateBox {
            var value: Date
            init(_ value: Date) { self.value = value }
          }

          struct LinuxDateFixture: View {
            @State var selected: Date
            let box: DateBox
            init(initial: Date, box: DateBox) {
              self._selected = State(initialValue: initial)
              self.box = box
            }
            var body: some View {
              let binding = Binding<Date>(
                get: { selected },
                set: {
                  selected = $0
                  box.value = $0
                }
              )
              DatePicker("Release", selection: binding, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.compact)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "en_US"))
                .frame(width: 260, height: 84)
            }
          }

          let box = DateBox(jan4ShanghaiInstant)
          let backend = makeBackend(appearance: .iOS27)
          let renderer = NativeRenderer(
            backend: backend,
            root: AnyView(LinuxDateFixture(initial: jan4ShanghaiInstant, box: box))
          )
          renderer.resize(to: Size(width: 400, height: 400))
          renderer.mount()
          defer { renderer.unmount() }

          let rootTexts = texts(in: backend, under: backend.rootID)
          XCTAssertTrue(rootTexts.contains("Jan 4, 2027"), "Linux Essentials must format Jan 4, 2027; got \(rootTexts)")
          XCTAssertTrue(rootTexts.contains("02:00"), "Linux Essentials must format 02:00; got \(rootTexts)")

          guard let anchorID = buttonID(containingText: "Jan 4, 2027", in: backend) else {
            return XCTFail("Expected iOS27 compact anchor button for Jan 4, 2027")
          }
          backend.simulateTap(anchorID)
          XCTAssertEqual(backend.overlayRootIDs.count, 1)
          let overlayID = backend.overlayRootIDs[0]
          let overlayTexts = texts(in: backend, under: overlayID)
          XCTAssertTrue(overlayTexts.contains("2027-01"))
          XCTAssertTrue(overlayTexts.contains("02:00"))

          guard let day5 = buttonID(containingText: "5", in: backend, under: [overlayID]) else {
            return XCTFail("Expected day 5 button in expanded Linux DatePicker popover")
          }
          backend.simulateTap(day5)
          XCTAssertEqual(
            box.value.timeIntervalSince1970,
            makeUTCDate(year: 2027, month: 1, day: 4, hour: 18, minute: 0).timeIntervalSince1970,
            accuracy: 0.001
          )
          XCTAssertTrue(texts(in: backend, under: backend.rootID).contains("Jan 5, 2027"))

          // Explicit GMT environment timezone is still respected under Asia/Shanghai TZ.
          let explicitBackend = makeBackend(appearance: .iOS27)
          let explicitView = DatePicker("UTC", selection: .constant(jan4ShanghaiInstant), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .frame(width: 260, height: 84)
          let explicitRenderer = NativeRenderer(backend: explicitBackend, root: AnyView(explicitView))
          explicitRenderer.resize(to: Size(width: 260, height: 84))
          explicitRenderer.mount()
          defer { explicitRenderer.unmount() }

          let explicitTexts = texts(in: explicitBackend)
          XCTAssertTrue(explicitTexts.contains("Jan 3, 2027"))
          XCTAssertTrue(explicitTexts.contains("18:00"))
        }

        // 2. America/New_York: verifies winter EST (-05:00) vs summer EDT (-04:00) DST via localtime_r
        withLinuxTZ(newYorkTZ) {
          let winterInstant = makeUTCDate(year: 2026, month: 1, day: 15, hour: 3, minute: 30)
          let summerInstant = makeUTCDate(year: 2026, month: 7, day: 15, hour: 3, minute: 30)
          XCTAssertEqual(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: winterInstant), -18_000)
          XCTAssertEqual(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: summerInstant), -14_400)

          let backend = makeBackend(appearance: .iOS27)
          let view = VStack(spacing: 8) {
            DatePicker("Winter", selection: .constant(winterInstant), displayedComponents: [.date, .hourAndMinute])
              .datePickerStyle(.compact)
              .labelsHidden()
            DatePicker("Summer", selection: .constant(summerInstant), displayedComponents: [.date, .hourAndMinute])
              .datePickerStyle(.compact)
              .labelsHidden()
          }
          .environment(\.locale, Locale(identifier: "en_US"))
          .frame(width: 280, height: 140)
          let renderer = NativeRenderer(backend: backend, root: AnyView(view))
          renderer.resize(to: Size(width: 280, height: 140))
          renderer.mount()
          defer { renderer.unmount() }

          let allTexts = texts(in: backend)
          XCTAssertTrue(allTexts.contains("Jan 14, 2026"), "Winter EST must render Jan 14, 2026; got \(allTexts)")
          XCTAssertTrue(allTexts.contains("22:30"), "Winter EST must render 22:30; got \(allTexts)")
          XCTAssertTrue(allTexts.contains("Jul 14, 2026"), "Summer EDT must render Jul 14, 2026; got \(allTexts)")
          XCTAssertTrue(allTexts.contains("23:30"), "Summer EDT must render 23:30; got \(allTexts)")
        }

        // 3. Explicit UTC TZ stays at offset 0
        withLinuxTZ("UTC") {
          XCTAssertEqual(DatePickerLocalCalendar.systemTimeZoneOffsetSeconds(for: jan4ShanghaiInstant), 0)
          let backend = makeBackend(appearance: .iOS27)
          let view = DatePicker("Release", selection: .constant(jan4ShanghaiInstant), displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_US"))
            .frame(width: 260, height: 84)
          let renderer = NativeRenderer(backend: backend, root: AnyView(view))
          renderer.resize(to: Size(width: 260, height: 84))
          renderer.mount()
          defer { renderer.unmount() }

          let allTexts = texts(in: backend)
          XCTAssertTrue(allTexts.contains("Jan 3, 2027"))
          XCTAssertTrue(allTexts.contains("18:00"))
        }
      }
    }
  #endif
}
