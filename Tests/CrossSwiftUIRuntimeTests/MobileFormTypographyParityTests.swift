import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

final class MobileFormTypographyParityTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)
  private let sampleDate = Date(timeIntervalSince1970: 1_767_225_600)

  @MainActor
  private func mountNative(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size? = nil,
    leafMeasurer: (any LeafMeasurer)? = nil
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = leafMeasurer ?? DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size ?? mobileViewport)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, _ backend: FakeNativeBackend) throws -> Rect {
    var result = try XCTUnwrap(backend.nodeFrames[id])
    var node = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(node) })?.key {
      if let bounds = backend.nodeFrames[parent] {
        result.origin.x += bounds.minX
        result.origin.y += bounds.minY
      }
      node = parent
    }
    return result
  }

  @MainActor
  private func findAncestor(
    of id: NativeNodeID,
    in backend: FakeNativeBackend,
    matching: (NativeNodeID, NativeNodeKind, NativeNodeProps) -> Bool
  ) -> (NativeNodeID, NativeNodeKind, NativeNodeProps)? {
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      if let entry = backend.liveNodes[parent], matching(parent, entry.kind, entry.props) {
        return (parent, entry.kind, entry.props)
      }
      current = parent
    }
    return nil
  }

  @MainActor
  private func findSwitchButton(
    in backend: FakeNativeBackend,
    nearY targetY: Double
  ) throws -> (NativeNodeID, Rect) {
    let match = try XCTUnwrap(
      backend.liveNodes.compactMap { id, node -> (NativeNodeID, Rect)? in
        guard node.kind == .button, let rect = try? rootFrame(id, backend) else { return nil }
        guard abs(rect.width - 63) < 0.5, abs(rect.height - 28) < 0.5 else { return nil }
        guard abs((rect.minY + rect.height * 0.5) - targetY) < 40 else { return nil }
        return (id, rect)
      }.first
    )
    return match
  }

  @MainActor
  func testIOS27GroupedFormDatePickerAndRowTextInherit17ptBodyTypography() async throws {
    let view = Form {
      Section {
        DatePicker("Release Date", selection: .constant(sampleDate), displayedComponents: .date)
        Text("Plain Status Row")
        LabeledContent("Channel", value: "Beta")
        Toggle("Notify Team", isOn: .constant(true))
        Text("Small Footnote").font(.caption)
        Text("Large Callout").font(.system(size: 24))
      } header: {
        Text("Schedule")
      } footer: {
        Text("Applies to the active rollout.")
      }
    }

    let (renderer, backend) = mountNative(
      view,
      configure: { env in
        env.configureAppearance(.iOS27)
        env.locale = Locale(identifier: "en_US")
      }
    )
    defer { renderer.unmount() }

    let dateLabel = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Release Date"
    })
    let plainRow = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Plain Status Row"
    })
    let channelTitle = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Channel"
    })
    let channelValue = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Beta"
    })
    let shortToggleLabel = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Notify Team"
    })
    let smallFootnote = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Small Footnote"
    })
    let largeCallout = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Large Callout"
    })
    let headerText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Schedule"
    })
    let footerText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Applies to the active rollout."
    })

    // Default rows and DatePicker title inherit iOS 27 17pt body typography instead of desktop 13pt.
    XCTAssertEqual(Double(dateLabel.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    XCTAssertEqual(Double(plainRow.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    XCTAssertEqual(Double(channelTitle.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    XCTAssertEqual(Double(channelValue.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    XCTAssertEqual(Double(shortToggleLabel.value.props.font?.size ?? 0), 17, accuracy: 0.1)

    // Short labels keep zero tracking (no universal compression).
    XCTAssertEqual(dateLabel.value.props.tracking, 0, accuracy: 0.001)
    XCTAssertEqual(shortToggleLabel.value.props.tracking, 0, accuracy: 0.001)

    // Explicit custom fonts on rows remain intact.
    XCTAssertLessThan(Double(smallFootnote.value.props.font?.size ?? 99), 14)
    XCTAssertEqual(Double(largeCallout.value.props.font?.size ?? 0), 24, accuracy: 0.1)

    // Section header and footer keep calibrated sizes (17pt / 13pt).
    XCTAssertEqual(Double(headerText.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    XCTAssertEqual(Double(footerText.value.props.font?.size ?? 0), 13, accuracy: 0.1)

    // DatePicker compact pill stays 17pt and aligned on the trailing side with >= 14pt gap.
    let dateLabelFrame = try rootFrame(dateLabel.key, backend)
    let pillText = try XCTUnwrap(backend.liveNodes.first { id, node in
      guard node.kind == .text, id != dateLabel.key, let frame = try? rootFrame(id, backend) else {
        return false
      }
      return abs((frame.minY + frame.height * 0.5) - (dateLabelFrame.minY + dateLabelFrame.height * 0.5)) < 12
        && frame.minX > dateLabelFrame.maxX
    })
    XCTAssertEqual(Double(pillText.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    let pillFrame = try rootFrame(pillText.key, backend)
    XCTAssertGreaterThanOrEqual(pillFrame.minX - dateLabelFrame.maxX, 14 - 0.5)
  }

  @MainActor
  func testIOS27GroupedFormAdaptiveToggleTrackingAndSpacingPreventSpuriousWrapUnderWiderHostMetrics() async throws {
    let confirmationTitle = "Confirm all release steps passed"

    // 1. Moderately wider host font (~8.4pt/char + 3pt cushion at 17pt, mirroring uncalibrated Linux Pango):
    //    without adaptive tracking this 32-char string is 271.8pt and would wrap to 2 lines (~70pt row).
    let linuxLikeMeasurer = DeterministicLeafMeasurer(
      singleLineTextMeasurer: { text, font in
        let perChar = 8.4 * Double(font.size) / 17.0
        let lineHeight = font.size == 17 ? 20.0 : Double(font.size) * 1.18
        return Size(width: Double(text.count) * perChar + 3.0, height: lineHeight)
      }
    )

    let formView = Form {
      Section("Confirmation") {
        Toggle(confirmationTitle, isOn: .constant(true))
      }
    }

    let (renderer, backend) = mountNative(
      formView,
      configure: { $0.configureAppearance(.iOS27) },
      size: mobileViewport,
      leafMeasurer: linuxLikeMeasurer
    )
    defer { renderer.unmount() }

    let label = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == confirmationTitle
    })
    let card = try XCTUnwrap(
      findAncestor(of: label.key, in: backend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      }
    )

    let labelFrame = try rootFrame(label.key, backend)
    let cardFrame = try rootFrame(card.0, backend)
    let (_, switchFrame) = try findSwitchButton(in: backend, nearY: labelFrame.minY + labelFrame.height * 0.5)

    // Bounded negative tracking keeps the font at 17pt with no forced lineLimit truncation.
    XCTAssertEqual(Double(label.value.props.font?.size ?? 0), 17, accuracy: 0.1)
    XCTAssertNil(label.value.props.lineLimit)
    XCTAssertLessThan(label.value.props.tracking, 0)
    XCTAssertGreaterThanOrEqual(label.value.props.tracking, -0.68 - 0.001)

    // Row stays single-line at calibrated 52pt height, preserving 63x28 switch track and 16/20pt insets.
    XCTAssertEqual(labelFrame.height, 20, accuracy: 0.5)
    XCTAssertEqual(cardFrame.minX, 16, accuracy: 0.5)
    XCTAssertEqual(cardFrame.width, 370, accuracy: 0.5)
    XCTAssertEqual(cardFrame.height, 52, accuracy: 0.5)
    XCTAssertEqual(labelFrame.minX, 36, accuracy: 0.5)
    XCTAssertEqual(switchFrame.width, 63, accuracy: 0.5)
    XCTAssertEqual(switchFrame.height, 28, accuracy: 0.5)
    XCTAssertGreaterThanOrEqual(switchFrame.minX - labelFrame.maxX, 14 - 0.5)

    // 2. Borderline wider host font (~8.55pt/char + 3pt cushion):
    //    adaptive horizontal spacing relaxes gently within [8pt, 14pt) to avoid a 2-line wrap.
    let tighterLinuxMeasurer = DeterministicLeafMeasurer(
      singleLineTextMeasurer: { text, font in
        let perChar = 8.55 * Double(font.size) / 17.0
        let lineHeight = font.size == 17 ? 20.0 : Double(font.size) * 1.18
        return Size(width: Double(text.count) * perChar + 3.0, height: lineHeight)
      }
    )

    let (tightRenderer, tightBackend) = mountNative(
      formView,
      configure: { $0.configureAppearance(.iOS27) },
      size: mobileViewport,
      leafMeasurer: tighterLinuxMeasurer
    )
    defer { tightRenderer.unmount() }

    let tightLabel = try XCTUnwrap(tightBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == confirmationTitle
    })
    let tightCard = try XCTUnwrap(
      findAncestor(of: tightLabel.key, in: tightBackend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      }
    )
    let tightLabelFrame = try rootFrame(tightLabel.key, tightBackend)
    let tightCardFrame = try rootFrame(tightCard.0, tightBackend)
    let (_, tightSwitchFrame) = try findSwitchButton(
      in: tightBackend,
      nearY: tightLabelFrame.minY + tightLabelFrame.height * 0.5
    )

    XCTAssertEqual(tightLabelFrame.height, 20, accuracy: 0.5)
    XCTAssertEqual(tightCardFrame.height, 52, accuracy: 0.5)
    let adaptedGap = tightSwitchFrame.minX - tightLabelFrame.maxX
    XCTAssertGreaterThanOrEqual(adaptedGap, 8 - 0.5)
    XCTAssertLessThan(adaptedGap, 14)
  }

  @MainActor
  func testIOS27GroupedFormLongToggleLabelWrapsNaturallyWithFull14ptGap() async throws {
    let longTitle = "Confirm that every migration note, release artifact, and QA review is verified"
    let view = Form {
      Section("Verification") {
        Toggle(longTitle, isOn: .constant(false))
      }
    }

    let (renderer, backend) = mountNative(
      view,
      configure: { $0.configureAppearance(.iOS27) },
      size: mobileViewport
    )
    defer { renderer.unmount() }

    let label = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == longTitle
    })
    let card = try XCTUnwrap(
      findAncestor(of: label.key, in: backend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      }
    )

    let labelFrame = try rootFrame(label.key, backend)
    let cardFrame = try rootFrame(card.0, backend)
    let (_, switchFrame) = try findSwitchButton(in: backend, nearY: labelFrame.minY + labelFrame.height * 0.5)

    // Genuinely long labels are never squeezed or truncated; they wrap with full 14pt native separation.
    XCTAssertEqual(label.value.props.tracking, 0, accuracy: 0.001)
    XCTAssertNil(label.value.props.lineLimit)
    XCTAssertGreaterThanOrEqual(labelFrame.height, 34 - 0.5)
    XCTAssertGreaterThan(cardFrame.height, 52 + 10)
    XCTAssertGreaterThanOrEqual(switchFrame.minX - labelFrame.maxX, 14 - 0.5)
  }

  @MainActor
  func testIOS27GroupedFormRespectsDynamicTypeCustomFontsExplicitTrackingAndWideViewports() async throws {
    let crowdingTitle = "Confirm all release steps passed"

    // 1. Dynamic Type scales DatePicker, Toggle, plain row, header, and footer monotonically,
    //    and disables compact default-size tracking compression when Dynamic Type != .large.
    var dateSizes: [CGFloat] = []
    var toggleSizes: [CGFloat] = []
    var headerSizes: [CGFloat] = []
    var footerSizes: [CGFloat] = []

    for typeSize in [DynamicTypeSize.xSmall, .large, .xxxLarge] {
      let view = Form {
        Section {
          DatePicker("Release Date", selection: .constant(sampleDate), displayedComponents: .date)
          Toggle(crowdingTitle, isOn: .constant(true))
        } header: {
          Text("Schedule")
        } footer: {
          Text("Footer detail")
        }
      }
      .dynamicTypeSize(typeSize)

      let (renderer, backend) = mountNative(
        view,
        configure: { $0.configureAppearance(.iOS27) },
        size: mobileViewport
      )
      defer { renderer.unmount() }

      let dateLabel = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Release Date"
      })
      let toggleLabel = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == crowdingTitle
      })
      let header = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Schedule"
      })
      let footer = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Footer detail"
      })

      let dSize = try XCTUnwrap(dateLabel.value.props.font?.size)
      let tSize = try XCTUnwrap(toggleLabel.value.props.font?.size)
      let hSize = try XCTUnwrap(header.value.props.font?.size)
      let fSize = try XCTUnwrap(footer.value.props.font?.size)

      XCTAssertEqual(dSize, tSize, "DatePicker and Toggle labels share body Dynamic Type scale")
      if typeSize != .large {
        XCTAssertEqual(toggleLabel.value.props.tracking, 0, accuracy: 0.001)
      }
      dateSizes.append(dSize)
      toggleSizes.append(tSize)
      headerSizes.append(hSize)
      footerSizes.append(fSize)
    }

    XCTAssertLessThan(dateSizes[0], dateSizes[1])
    XCTAssertLessThan(dateSizes[1], dateSizes[2])
    XCTAssertLessThan(toggleSizes[0], toggleSizes[1])
    XCTAssertLessThan(toggleSizes[1], toggleSizes[2])
    XCTAssertLessThan(headerSizes[0], headerSizes[1])
    XCTAssertLessThan(headerSizes[1], headerSizes[2])
    XCTAssertLessThan(footerSizes[0], footerSizes[1])
    XCTAssertLessThan(footerSizes[1], footerSizes[2])

    // 2. Custom font on Form/controls and explicit user kerning are never overwritten.
    let customView = Form {
      Section("Custom") {
        DatePicker("Custom Date", selection: .constant(sampleDate), displayedComponents: .date)
          .font(.system(size: 21))
        Toggle(isOn: .constant(true)) {
          Text(crowdingTitle).kerning(1.25)
        }
        Toggle("Oversized Toggle", isOn: .constant(true))
          .font(.system(size: 22))
      }
    }

    let (customRenderer, customBackend) = mountNative(
      customView,
      configure: { $0.configureAppearance(.iOS27) },
      size: mobileViewport
    )
    defer { customRenderer.unmount() }

    let customDate = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Custom Date"
    })
    let customKernedToggle = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == crowdingTitle
    })
    let oversizedToggle = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Oversized Toggle"
    })

    XCTAssertEqual(Double(customDate.value.props.font?.size ?? 0), 21, accuracy: 0.1)
    XCTAssertEqual(customKernedToggle.value.props.tracking, 1.25, accuracy: 0.001)
    XCTAssertEqual(Double(oversizedToggle.value.props.font?.size ?? 0), 22, accuracy: 0.1)
    XCTAssertEqual(oversizedToggle.value.props.tracking, 0, accuracy: 0.001)

    // 3. Regular-width (tablet/wide) viewports do not apply compact crowding tracking.
    let (wideRenderer, wideBackend) = mountNative(
      Form {
        Section("Wide") {
          Toggle(crowdingTitle, isOn: .constant(true))
        }
      },
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 768, height: 1024)
    )
    defer { wideRenderer.unmount() }

    let wideLabel = try XCTUnwrap(wideBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == crowdingTitle
    })
    XCTAssertEqual(wideLabel.value.props.tracking, 0, accuracy: 0.001)
  }

  @MainActor
  func testProtectsMacOS27StandaloneToggleAndDatePickerBehavior() async throws {
    // 1. Standalone fixedSize iOS 27 Toggle hosted inside a compact stage keeps exact 8pt spacing,
    //    63x28 switch track, 17pt label with 0 tracking, and centered placement.
    let (compactRenderer, compactBackend) = mountNative(
      ZStack {
        Color.clear
        Toggle("Alerts", isOn: .constant(true))
          .fixedSize()
      }
      .frame(width: 240, height: 80, alignment: .center),
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 240, height: 80)
    )
    defer { compactRenderer.unmount() }

    let alertsLabel = try XCTUnwrap(compactBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Alerts"
    })
    let alertsFrame = try rootFrame(alertsLabel.key, compactBackend)
    let (_, alertsSwitchFrame) = try findSwitchButton(
      in: compactBackend,
      nearY: alertsFrame.minY + alertsFrame.height * 0.5
    )
    XCTAssertEqual(Double(alertsLabel.value.props.font?.size ?? 0), 17, accuracy: 0.01)
    XCTAssertEqual(alertsLabel.value.props.tracking, 0, accuracy: 0.001)
    XCTAssertEqual(alertsFrame.width, 48, accuracy: 0.01)
    XCTAssertEqual(alertsSwitchFrame.width, 63, accuracy: 0.01)
    XCTAssertEqual(alertsSwitchFrame.height, 28, accuracy: 0.01)
    XCTAssertEqual(alertsSwitchFrame.minX - alertsFrame.maxX, 8, accuracy: 0.01)
    XCTAssertEqual((alertsFrame.minX + alertsSwitchFrame.maxX) * 0.5, 120, accuracy: 0.01)

    // 2. Standalone iOS 27 Toggle in a wide container expands its Spacer(minLength: 8)
    //    to place the 48pt label at leading 0 and the 63x28 switch at trailing 240 (129pt gap).
    let (wideRenderer, wideBackend) = mountNative(
      VStack(alignment: .leading, spacing: 0) {
        Toggle("Alerts", isOn: .constant(true))
      },
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 240, height: 80)
    )
    defer { wideRenderer.unmount() }

    let wideAlertsLabel = try XCTUnwrap(wideBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Alerts"
    })
    let wideAlertsFrame = try rootFrame(wideAlertsLabel.key, wideBackend)
    let (_, wideSwitchFrame) = try findSwitchButton(
      in: wideBackend,
      nearY: wideAlertsFrame.minY + wideAlertsFrame.height * 0.5
    )
    XCTAssertEqual(Double(wideAlertsLabel.value.props.font?.size ?? 0), 17, accuracy: 0.01)
    XCTAssertEqual(wideAlertsLabel.value.props.tracking, 0, accuracy: 0.001)
    XCTAssertEqual(wideAlertsFrame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(wideAlertsFrame.width, 48, accuracy: 0.01)
    XCTAssertEqual(wideSwitchFrame.width, 63, accuracy: 0.01)
    XCTAssertEqual(wideSwitchFrame.height, 28, accuracy: 0.01)
    XCTAssertEqual(wideSwitchFrame.maxX, 240, accuracy: 0.01)
    XCTAssertEqual(wideSwitchFrame.minX - wideAlertsFrame.maxX, 129, accuracy: 0.01)

    // 3. Standalone fixedSize iOS 27 DatePicker uses 17pt label/pill typography and exact 8pt default spacing.
    let (dateRenderer, dateBackend) = mountNative(
      ZStack {
        Color.clear
        DatePicker("Due", selection: .constant(sampleDate), displayedComponents: .date)
          .fixedSize()
      }
      .frame(width: 240, height: 80, alignment: .center),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.locale = Locale(identifier: "en_US")
      },
      size: Size(width: 240, height: 80)
    )
    defer { dateRenderer.unmount() }

    let dueLabel = try XCTUnwrap(dateBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Due"
    })
    let dueLabelFrame = try rootFrame(dueLabel.key, dateBackend)
    let pillButton = try XCTUnwrap(dateBackend.liveNodes.first { $0.value.kind == .button })
    let pillButtonFrame = try rootFrame(pillButton.key, dateBackend)
    XCTAssertEqual(Double(dueLabel.value.props.font?.size ?? 0), 17, accuracy: 0.01)
    XCTAssertEqual(dueLabel.value.props.tracking, 0, accuracy: 0.001)
    XCTAssertEqual(dueLabelFrame.width, 24, accuracy: 0.01)
    XCTAssertEqual(pillButtonFrame.height, 34, accuracy: 0.01)
    XCTAssertEqual(pillButtonFrame.minX - dueLabelFrame.maxX, 8, accuracy: 0.01)
    XCTAssertEqual((dueLabelFrame.minX + pillButtonFrame.maxX) * 0.5, 120, accuracy: 0.01)

    // 4. macOS 27 grouped Form keeps desktop typography (13pt switch label, non-17pt DatePicker).
    let (macRenderer, macBackend) = mountNative(
      Form {
        Section("General") {
          DatePicker("Release Date", selection: .constant(sampleDate), displayedComponents: .date)
          Toggle("Auto Publish", isOn: .constant(true))
        }
      },
      configure: { $0.configureAppearance(.macOS27) },
      size: Size(width: 480, height: 240)
    )
    defer { macRenderer.unmount() }

    let macDateLabel = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Release Date"
    })
    let macToggleLabel = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Auto Publish"
    })
    XCTAssertNil(macDateLabel.value.props.font)
    XCTAssertEqual(Double(macToggleLabel.value.props.font?.size ?? 0), 13, accuracy: 0.1)
    XCTAssertEqual(macToggleLabel.value.props.tracking, 0, accuracy: 0.001)
  }
}
