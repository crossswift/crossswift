#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class DesktopTextTruncationTests: XCTestCase {
  private static func proportionalWidth(_ text: String, scale: Double = 1.0, tracking: Double = 0.0) -> Double {
    guard !text.isEmpty else { return 0 }
    var total = 0.0
    for ch in text {
      let base: Double
      switch ch {
      case "i", "l", "1", ".", ",", ":", " ":
        base = 4.0
      case "W", "M", "m", "w", "\u{2026}":
        base = 11.0
      default:
        base = 7.0
      }
      total += base * scale
    }
    if text.count > 1 && tracking != 0 {
      total += Double(text.count - 1) * tracking
    }
    return max(0, total)
  }

  func testInlineTrackingRespectsExplicitSpacingAndBackend() {
    var calls = 0
    let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in
      calls += 1
      return NativeAPI.Size(width: 79, height: 18)
    })
    let mono = CrossSwiftUIRuntime.Font.system(size: 13, design: .monospaced)
    let bold = CrossSwiftUIRuntime.Font.system(size: 13, weight: .bold)
    func spacing(_ font: CrossSwiftUIRuntime.Font, _ text: String, _ value: Double = 0) -> Double {
      measurer.runTracking(value, font: font, text: text, lineLimit: 2, paragraph: text)
    }
    #if os(Windows)
      measurer.usesWinUILabels = false
      XCTAssertEqual(spacing(bold, "bold words…"), 0)
      XCTAssertEqual(spacing(mono, "123"), 0)
      measurer.usesWinUILabels = true
    #endif
    XCTAssertEqual(spacing(bold, "bold words…", -0.5), -0.5)
    XCTAssertEqual(spacing(mono, "123", 1.5), 1.5)
    XCTAssertEqual(spacing(bold, "plain"), 0)
    XCTAssertEqual(spacing(bold, "word "), 0)
    XCTAssertEqual(spacing(bold, "中文 ABC…"), 0)
    XCTAssertEqual(measurer.runTracking(0, font: bold, text: "one two", lineLimit: 1, paragraph: "one two"), 0)
    XCTAssertEqual(spacing(.system(size: 18, weight: .bold), "bold words…"), 0)
    XCTAssertEqual(spacing(bold, "bold words…"), 13.0 * 0.015, accuracy: 0.0001)
    let first = calls
    XCTAssertEqual(spacing(bold, "other words…"), 13.0 * 0.015, accuracy: 0.0001)
    XCTAssertEqual(calls, first)
    measurer.invalidateCaches()
    XCTAssertGreaterThan(spacing(bold, "some words"), 0)
    XCTAssertGreaterThan(calls, first)
    #if os(Windows)
      let expected = (13.0 * 0.6181640625 * 10 - 78) / 10
    #else
      let expected = (13.0 * 0.6181640625 * 10 - 76) / 9
    #endif
    XCTAssertEqual(spacing(mono, "123"), expected, accuracy: 0.0001)
  }

  func testWrappingCalibrationPreservesExplicitSpacingAndFallbacks() {
    let m = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 68, height: 17) })
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.text = "Several ordinary words that can wrap at different widths"
    #if os(Windows)
      XCTAssertFalse(m.usesParagraphSpacing(props))
      m.usesWinUILabels = true
    #endif
    XCTAssertTrue(m.usesParagraphSpacing(props))
    props.lineLimit = 1
    XCTAssertFalse(m.usesParagraphSpacing(props))
    props.lineLimit = nil
    props.textRuns = [.init(text: props.text)]
    XCTAssertFalse(m.usesParagraphSpacing(props))
    props.textRuns = []
    props.text += " 中文"
    XCTAssertFalse(m.usesParagraphSpacing(props))
    props.text = "First line\nSecond line"
    props.textAlignment = .trailing
    props.lineSpacing = 3
    XCTAssertTrue(m.usesHardLineRuns(props))
    props.tracking = -0.5
    let tight = m.labelTracking(props, width: 90)
    props.tracking = 2
    XCTAssertEqual(m.labelTracking(props, width: 90) - tight, 2.5, accuracy: 0.0001)
    props.text = "First line\n中文"
    #if os(Windows)
      XCTAssertEqual(m.labelTracking(props, width: 90), 2)
    #else
      XCTAssertEqual(m.labelTracking(props, width: 90),
        m.desktopTracking(text: props.text, font: props.font, tracking: 2, hasRuns: false))
    #endif
  }

  func testHardLinesKeepBreaksAndRespectTracking() {
    let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 50, height: 17) })
    #if os(Windows)
      measurer.usesWinUILabels = true
    #endif
    let input = "One\r\n\r\nTwo\nEnd"
    let lines = NativeAPILeafMeasurer.hardLines(input)
    XCTAssertEqual(lines, ["One\r\n", "\r\n", "Two\n", "End"])
    XCTAssertEqual(Array(lines.joined().utf8), Array(input.utf8))
    var props = NativeNodeProps()
    props.text = input
    props.font = .system(size: 13)
    props.textAlignment = .leading
    XCTAssertTrue(measurer.usesHardLineRuns(props))
    props.tracking = 0.3
    XCTAssertFalse(measurer.usesHardLineRuns(props))
    props.tracking = 0
    props.lineLimit = 1
    XCTAssertFalse(measurer.usesHardLineRuns(props))
    props.lineLimit = nil
    props.text = "Latin\n👩‍💻"
    XCTAssertFalse(measurer.usesHardLineRuns(props))
    props.text = "Latin\n字体 Test"
    XCTAssertTrue(measurer.usesHardLineRuns(props))
    props.textRuns = [.init(text: props.text)]
    XCTAssertFalse(measurer.usesHardLineRuns(props))
  }

  #if os(Linux)
    func testLinuxEllipsisInsetRequiresOverflowAndPlainLeadingText() {
      let m = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
        NativeAPI.Size(width: Double(text.count) * options.fontSize * 0.5 + 3, height: 17)
      })
      var props = NativeNodeProps()
      props.font = .system(size: 13)
      props.text = "More than one word inside the text frame"
      props.lineLimit = 1
      props.textAlignment = .leading
      props.truncationMode = .head
      XCTAssertEqual(m.linuxEllipsisInset(props, width: 600), 0)
      XCTAssertGreaterThan(m.linuxEllipsisInset(props, width: 112), 0)
      props.truncationMode = .middle
      XCTAssertLessThan(m.labelTracking(props, width: 112), m.labelTracking(props, width: 600))
      props.textAlignment = .center
      XCTAssertEqual(m.linuxEllipsisInset(props, width: 112), 0)
      props.textAlignment = .leading
      props.truncationMode = .tail
      XCTAssertEqual(m.linuxEllipsisInset(props, width: 112), 0)
    }

    func testLinuxHardLinesEnableAlignmentAndLineSpacingWhilePreservingTracking() {
      let m = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 110, height: 17) })
      var props = NativeNodeProps()
      props.text = "Short\nMiddle line\nLonger third line"
      props.font = .system(size: 13)
      props.textAlignment = .center
      XCTAssertTrue(m.usesHardLineRuns(props))
      props.textAlignment = .trailing
      XCTAssertTrue(m.usesHardLineRuns(props))
      props.textAlignment = .leading
      props.lineSpacing = 2
      XCTAssertTrue(m.usesHardLineRuns(props))
      props.lineSpacing = 5
      XCTAssertTrue(m.usesHardLineRuns(props))
      props.lineSpacing = -1
      XCTAssertFalse(m.usesHardLineRuns(props))
      props.lineSpacing = 0
      props.tracking = -0.5
      XCTAssertFalse(m.usesHardLineRuns(props))
      props.tracking = 2.0
      XCTAssertFalse(m.usesHardLineRuns(props))
    }

    func testLinuxHardLinesUseIndependentAdvancesAndPreserveEllipsis() throws {
      let m = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 70, height: 17) })
      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let line = "文字 ABC 中文"
      let target = try XCTUnwrap(TextMeasureRequest.DesktopTextAdvances.lineAdvance(line[...], face: font))
      XCTAssertFalse(target.asciiOnly)
      XCTAssertEqual(target.gaps, line.count - 1)
      XCTAssertNil(TextMeasureRequest.DesktopTextAdvances.lineAdvance("a\u{301}bc", face: font))
      let paragraph = "Intro\n" + line
      let first = m.trackingForLine("Intro\n", face: font, paragraph: paragraph)
      let second = m.trackingForLine(line, face: font, paragraph: paragraph)
      XCTAssertLessThan(first, 0)
      XCTAssertGreaterThan(second, 0)
      XCTAssertEqual(second, m.trackingForLine(line + "…", face: font, paragraph: paragraph))
    }

    func testLinuxStyledLinesRespectTrackingAndScript() {
      let m = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 70, height: 17) })
      let italic = CrossSwiftUIRuntime.Font.system(size: 13).italic()
      func spacing(_ text: String, _ value: Double = 0) -> Double {
        m.runTracking(value, font: italic, text: text, lineLimit: 2, paragraph: "Title\n" + text,
          previous: "Title\n")
      }
      XCTAssertGreaterThan(spacing("Note …"), 0)
      XCTAssertEqual(spacing("Note …", -0.3), -0.3)
      XCTAssertEqual(spacing("中文"), 0)
    }
  #endif

  #if os(Windows)
    func testWinUIWrappedRunsKeepSpacesAndRestorePlainLayout() {
      let m = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
        NativeAPI.Size(width: Double(text.count) * options.fontSize * 0.5 + 1, height: 17)
      })
      var props = NativeNodeProps()
      props.font = .system(size: 13)
      props.text = "Some  words in a long paragraph with  extra  spaces"
      XCTAssertNil(m.winUIWrappedRuns(props, width: 100))
      m.usesWinUILabels = true
      XCTAssertNil(m.winUIWrappedRuns(props, width: 900))
      let runs = m.winUIWrappedRuns(props, width: 100)
      XCTAssertEqual(runs?.map { $0.0 }.joined(), props.text)
      XCTAssertEqual(runs?.last?.0, "spaces")
      props.lineLimit = 2
      XCTAssertNil(m.winUIWrappedRuns(props, width: 100))
      props.lineLimit = nil
      props.tracking = -0.4
      XCTAssertNil(m.winUIWrappedRuns(props, width: 100))
    }

    func testWinUISingleLineMiddleEllipsisTrackingAdjustsOverflowOnly() {
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
        NativeAPI.Size(width: Double(text.count) * (options.fontSize * 0.5) + 1, height: 18)
      })
      var props = NativeNodeProps()
      props.text = "Two or more words that overflow a single line"
      props.font = .system(size: 13)
      props.lineLimit = 1
      props.truncationMode = .middle

      // Win32 GDI stays untouched.
      measurer.usesWinUILabels = false
      let gdiBase = measurer.labelTracking(props, width: nil)
      XCTAssertEqual(measurer.labelTracking(props, width: 124), gdiBase, accuracy: 0.0001)

      measurer.usesWinUILabels = true
      let base = measurer.labelTracking(props, width: nil)
      let fitted = measurer.displayFont(text: props.text, font: props.font, tracking: 0, hasRuns: false)

      // Head mode and non-overflowing widths stay at baseline.
      XCTAssertEqual(measurer.labelTracking(props, width: 600), base, accuracy: 0.0001)
      props.truncationMode = .head
      XCTAssertEqual(measurer.labelTracking(props, width: 124), base, accuracy: 0.0001)

      // Tail mode keeps its existing negative tightening when tracking == 0.
      props.truncationMode = .tail
      XCTAssertEqual(
        measurer.labelTracking(props, width: 124),
        base - Double(fitted.size) * 0.006,
        accuracy: 0.0001
      )

      // Middle mode applies positive spacing on overflow.
      props.truncationMode = .middle
      XCTAssertEqual(
        measurer.labelTracking(props, width: 124),
        base + Double(fitted.size) * 0.004,
        accuracy: 0.0001
      )
      props.tracking = 0.5
      XCTAssertEqual(measurer.labelTracking(props, width: 124), 0.5)
      props.tracking = 0
      props.textRuns = [.init(text: props.text)]
      XCTAssertEqual(measurer.labelTracking(props, width: 124), 0)
    }

    func testWinUILabelXOffsetCompensatesLeadingHardBrokenItalicLinesOnly() {
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in
        NativeAPI.Size(width: 73, height: 34)
      })
      let base = CrossSwiftUIRuntime.Font.system(size: 13)
      var props = NativeNodeProps()
      props.font = base
      props.textAlignment = .leading
      props.textRuns = [
        NativeTextRun(text: "Heading\n", font: base.weight(.bold)),
        NativeTextRun(text: "Italic line ", font: base.italic()),
        NativeTextRun(text: "\nTail"),
      ]
      measurer.usesWinUILabels = false
      XCTAssertEqual(measurer.winUILabelXOffset(props), 0)
      measurer.usesWinUILabels = true
      XCTAssertEqual(measurer.winUILabelXOffset(props), -13.0 * 0.05, accuracy: 0.0001)

      // Inline italic (mid-line), centered alignment, explicit tracking, single-line,
      // bold italic, CJK italic, and plain text all remain at zero X offset.
      var centered = props
      centered.textAlignment = .center
      XCTAssertEqual(measurer.winUILabelXOffset(centered), 0)

      var tracked = props
      tracked.tracking = 0.25
      XCTAssertEqual(measurer.winUILabelXOffset(tracked), 0)

      var inlineItalic = props
      inlineItalic.textRuns = [
        NativeTextRun(text: "Prefix "),
        NativeTextRun(text: "italic", font: base.italic()),
        NativeTextRun(text: "\nTail"),
      ]
      XCTAssertEqual(measurer.winUILabelXOffset(inlineItalic), 0)

      var trackedRun = props
      trackedRun.textRuns[0].tracking = -0.25
      XCTAssertEqual(measurer.winUILabelXOffset(trackedRun), 0)
      var singleLine = props
      singleLine.textRuns = [NativeTextRun(text: "Italic only", font: base.italic())]
      XCTAssertEqual(measurer.winUILabelXOffset(singleLine), 0)

      var cjkItalic = props
      cjkItalic.textRuns = [
        NativeTextRun(text: "Heading\n"),
        NativeTextRun(text: "中文斜体", font: base.italic()),
      ]
      XCTAssertEqual(measurer.winUILabelXOffset(cjkItalic), 0)

      var plain = NativeNodeProps()
      plain.font = base.italic()
      plain.text = "Line one\nLine two"
      XCTAssertEqual(measurer.winUILabelXOffset(plain), 0)
    }

    func testWinUITrailingHardBreakUsesMeasuredAdvanceOnlyForCompleteLines() throws {
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in
        NativeAPI.Size(width: 73, height: 34)
      })
      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let tail = "\nClosing note"
      func spacing(_ text: String, limit: Int? = nil, tracking: Double = 0, suffix: String = "") -> Double {
        measurer.runTracking(tracking, font: font, text: text, lineLimit: limit,
          paragraph: "First\nSecond" + text + suffix, previous: "First\nSecond",
          next: suffix.isEmpty ? nil : suffix)
      }
      measurer.usesWinUILabels = false
      XCTAssertEqual(spacing(tail), 0)
      measurer.usesWinUILabels = true
      let target = try XCTUnwrap(TextMeasureRequest.DesktopTextAdvances.widestLine(tail, face: font))
      let expected = (target.width - 72) / Double(target.count)
      XCTAssertGreaterThan(expected, 0.1)
      XCTAssertEqual(spacing(tail), expected, accuracy: 0.0001)
      XCTAssertEqual(spacing("\r\nClosing note", limit: 3), expected, accuracy: 0.0001)
      XCTAssertEqual(spacing(tail, limit: 2), 0)
      XCTAssertEqual(spacing(tail, limit: 1), 0)
      XCTAssertEqual(spacing(tail, tracking: -0.5), -0.5)
      XCTAssertEqual(spacing(tail + "…"), 0)
      XCTAssertEqual(spacing(tail, suffix: tail), 0)
      XCTAssertEqual(spacing("Closing note"), 0)
    }

    func testWinUIItalicLineDistinguishesIdenticalInlineWordsAndEllipsis() {
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 73, height: 34) })
      let font = CrossSwiftUIRuntime.Font.system(size: 13).italic()
      func spacings(_ tail: String, tracking: Double = 0) -> [Double] {
        let runs: [TextMeasureRun] = [
          .init(text: "Before "), .init(text: "word", font: font), .init(text: "\r\n"),
          .init(text: tail, font: font), .init(text: "\nAfter"),
        ]
        return measurer.makeTextRuns(for: .init(text: runs.map(\.text).joined(), runs: runs,
          tracking: tracking)).map(\.tracking)
      }
      measurer.usesWinUILabels = false
      XCTAssertEqual(spacings("word")[3], 0)
      measurer.usesWinUILabels = true
      let measured = spacings("word")
      XCTAssertLessThan(measured[1], 0)
      XCTAssertLessThan(measured[3], measured[1])
      XCTAssertEqual(spacings("word …")[3], 0)
      XCTAssertEqual(spacings("word ")[3], measured[3])
      XCTAssertEqual(spacings("文字")[3], 0)
      XCTAssertEqual(spacings("word", tracking: 0.25)[3], 0.25)
    }

    func testWinUIIsolatedBoldHeadingSharesMeasurementButNotTheProseCap() {
      let bold = CrossSwiftUIRuntime.Font.system(size: 13, weight: .bold)
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in
        NativeAPI.Size(width: 291, height: 18)
      })
      func spacing(_ text: String, limit: Int = 2, tracking: Double = 0) -> Double {
        measurer.runTracking(tracking, font: bold, text: text, lineLimit: limit, paragraph: text + "Body")
      }
      measurer.usesWinUILabels = false
      XCTAssertEqual(spacing("Title\n"), 0)
      measurer.usesWinUILabels = true
      let expected = (304.0 - 290.0) / Double(TextMeasureRequest.desktopSample.utf8.count)
      XCTAssertEqual(spacing("Title\n"), expected, accuracy: 0.0001)
      XCTAssertEqual(spacing("Two words"), 13 * 0.015, accuracy: 0.0001)
      XCTAssertEqual(spacing("Title\r\n"), expected, accuracy: 0.0001)
      XCTAssertEqual(spacing("Title"), 0)
      XCTAssertEqual(spacing("Two words\n"), 0)
      XCTAssertEqual(spacing("标题\n"), 0)
      XCTAssertEqual(spacing("Title\n", limit: 1), 0)
      XCTAssertEqual(spacing("Title\n", tracking: 0.25), 0.25)
    }

    func testWinUIMixedTrackingKeepsExplicitValuesAndInlineItalics() {
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { _, _ in
        NativeAPI.Size(width: 83, height: 36)
      })
      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let text = "Hello 世界\n字体 ABC 中文\nTail"
      func spacing(_ tracking: Double) -> Double {
        measurer.desktopTracking(text: text, font: font, tracking: tracking, hasRuns: false)
      }
      measurer.usesWinUILabels = false
      XCTAssertEqual(spacing(0), 0)
      measurer.usesWinUILabels = true
      XCTAssertGreaterThan(spacing(0), 0)
      XCTAssertEqual(spacing(-0.25), -0.25)
      XCTAssertEqual(spacing(0.5), 0.5)
      XCTAssertEqual(measurer.desktopTracking(text: text, font: font, tracking: 0, hasRuns: true), 0)
      let line = "An introductory line\n"
      func prefix(_ paragraph: String) -> Double {
        measurer.runTracking(0, font: font, text: line, lineLimit: 2, paragraph: paragraph)
      }
      XCTAssertGreaterThan(prefix(line + "next"), 0)
      XCTAssertEqual(prefix("earlier " + line + "next"), 0)
      func italic(_ paragraph: String) -> Double {
        measurer.runTracking(0, font: font.italic(), text: "italic", lineLimit: nil, paragraph: paragraph)
      }
      XCTAssertEqual(italic("plain italic"), 0)
      XCTAssertLessThan(italic("plain\nitalic"), 0)
    }
  #endif

  func testHardBreakTailPreservesBlankParagraphsAndCRLF() {
    for separator in ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}"] {
      let first = "Title" + separator
      XCTAssertEqual(DesktopTextTruncation.paragraphTail(first + separator + "End", limit: 2), first)
      XCTAssertEqual(DesktopTextTruncation.paragraphTail(first + "Part" + separator + "End", limit: 2),
        first + "Part…")
      XCTAssertNil(DesktopTextTruncation.paragraphTail(first + "Part", limit: 2))
    }
    XCTAssertEqual(DesktopTextTruncation.paragraphTail("A\nB…\nC", limit: 2), "A\nB…")
  }

  func testStyledTailUsesJoinedGraphemeBoundariesAndPreservesAttributes() {
    let a = NativeTextRun(text: "Start\ne", font: .system(size: 11))
    var b = NativeTextRun(text: "\u{301}👩‍💻继续", font: .system(size: 17, weight: .bold),
      foreground: .blue, underline: true, tracking: 0.25, linkIndex: 4)
    let runs = [a, b, NativeTextRun(text: "Other")]
    let clipped = DesktopTextTruncation.displayedRuns(
      runs, display: "Start\ne\u{301}👩‍💻…", text: \.text)
    b.text = "\u{301}👩‍💻…"
    XCTAssertEqual(clipped, [a, b])
    b.text = "\u{301}👩‍💻"
    let boundary = DesktopTextTruncation.displayedRuns(
      [a, b, NativeTextRun(text: "hidden")], display: "Start\ne\u{301}👩‍💻…", text: \.text)
    XCTAssertEqual(boundary, clipped)
    XCTAssertEqual(runs.map(\.text).joined(), "Start\ne\u{301}👩‍💻继续Other")
  }

  func testTailDoesNotSplitCRLFAcrossRunBoundaries() throws {
    let heading = NativeTextRun(text: "Header\r", foreground: .blue)
    let next = NativeTextRun(text: "\nBody\r", font: .system(size: 18))
    let source = [heading, next, NativeTextRun(text: "\nHidden")]
    let display = try XCTUnwrap(DesktopTextTruncation.paragraphTail(source.map(\.text).joined(), limit: 2))
    XCTAssertEqual(display, "Header\r\nBody…")
    var visible = next
    visible.text = "\nBody…"
    XCTAssertEqual(DesktopTextTruncation.displayedRuns(source, display: display, text: \.text),
      [heading, visible])
  }

  @MainActor
  func testRichTailUpdatesAndRestoresOriginalRuns() async throws {
    #if os(Windows)
      guard NativeAPI.View.getDefaultBackend() == .winUi3 else { throw XCTSkip("Requires WinUI 3") }
    #endif
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else { throw XCTSkip("No display") }
    defer {
      #if os(Windows)
        NativeAPIViewBackend.destroyWindowOnExit(window)
      #else
        _ = window.close()
      #endif
    }
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let root = NativeNodeID(rawValue: 1)
    let id = NativeNodeID(rawValue: 2)
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.lineLimit = 2
    props.textRuns = [
      NativeTextRun(text: "Top\r\n"),
      NativeTextRun(text: "Larger", font: .system(size: 18, weight: .bold), foreground: .blue),
      NativeTextRun(text: "\r\nEnd"),
    ]
    let original = props.textRuns.map(\.text).joined()
    backend.beginCommit()
    backend.apply([
      .create(id: root, kind: .container, props: .init()), .setRoot(id: root),
      .create(id: id, kind: .text, props: props), .insert(id: id, parent: root, index: 0),
    ])
    backend.batchSetFrames([
      (root, .init(x: 0, y: 0, width: 320, height: 140)),
      (id, .init(x: 0, y: 0, width: 190, height: 42)),
    ])
    backend.endCommit()
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), "Top\r\nLarger…")
    XCTAssertEqual(backend.truncationAccessibilityFallback(for: id), original)
    props.foreground = .red
    backend.apply([.updateProps(id: id, changed: [.foreground], props: props)])
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), "Top\r\nLarger…")
    backend.batchSetFrames([(id, .init(x: 0, y: 0, width: 48, height: 42))])
    let narrow = try XCTUnwrap(backend.effectiveLabelDisplayText(for: id))
    XCTAssertTrue(narrow.hasSuffix("…"))
    XCTAssertFalse(narrow.contains("Larger"))
    XCTAssertEqual(backend.truncationAccessibilityFallback(for: id), original)
    backend.batchSetFrames([(id, .init(x: 0, y: 0, width: 190, height: 42))])
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), "Top\r\nLarger…")
    props.accessibilityLabel = "Summary"
    backend.apply([.updateProps(id: id, changed: [.accessibility], props: props)])
    XCTAssertNil(backend.truncationAccessibilityFallback(for: id))
    props.lineLimit = nil
    backend.apply([.updateProps(id: id, changed: [.text], props: props)])
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), original)
    XCTAssertFalse(backend.hasTruncatedDisplayText(for: id))
  }

  func testMultilineTailPreservesGraphemesAndTrimsOnlyTheBreak() {
    let prefix = "  One two e\u{301}👨‍👩‍👧"
    let source = prefix + "  next word"
    let result = DesktopTextTruncation.multilineTail(source, limit: 2) { candidate in
      candidate.count <= prefix.count + 2 ? 2 : 3
    }
    XCTAssertEqual(result, prefix + "…")
    XCTAssertEqual(DesktopTextTruncation.multilineTail(source, limit: 3) { _ in 3 }, source)
    XCTAssertEqual(DesktopTextTruncation.multilineTail(source, limit: 2) {
      $0 == source ? 3 : nil
    }, source)
  }

  func testLongTailBoundsProbesAndAvoidsDuplicateEllipsis() {
    let source = "alpha beta…   " + String(repeating: "word ", count: 10_000)
    var calls = 0
    let result = DesktopTextTruncation.multilineTail(source, limit: 2) { candidate in
      calls += 1
      XCTAssertLessThanOrEqual(candidate.count, 64)
      return candidate.count <= 14 ? 2 : 3
    }
    XCTAssertEqual(result, "alpha beta…")
    XCTAssertLessThanOrEqual(calls, 8)
  }

  #if os(Windows)
    func testWinUIKeepsProposedWidthOnlyWhenLineLimitHidesText() {
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
        guard options.maxWidth > 0 else {
          return NativeAPI.Size(width: Double(text.count) * options.fontSize, height: 18)
        }
        if text.hasPrefix("Rounded") && options.lineLimit == 0 {
          return NativeAPI.Size(width: 108, height: 37)
        }
        let lines = text.hasPrefix("Long") && options.lineLimit == 0 ? 3 : 2
        return NativeAPI.Size(width: 108, height: Double(lines * 18))
      })
      measurer.usesWinUILabels = true
      var request = TextMeasureRequest(
        text: "Long label with several words to wrap", font: .system(size: 13),
        maxWidth: 120, lineLimit: 2)
      XCTAssertEqual(measurer.measureText(request).width, 120)
      request.lineSpacing = 2
      XCTAssertEqual(measurer.measureText(request).width, 120)
      request.lineSpacing = 0
      request.truncationMode = .middle
      XCTAssertLessThan(measurer.measureText(request).width, 120)
      request.truncationMode = .tail
      request.text = "Rounded two-line label"
      XCTAssertLessThan(measurer.measureText(request).width, 120)
      request.text = "Short wrapped label"
      XCTAssertLessThan(measurer.measureText(request).width, 120)
      measurer.usesWinUILabels = false
      request.text = "Long label with several words to wrap"
      XCTAssertEqual(measurer.measureText(request).width, 108)
    }
  #elseif os(Linux)
    @MainActor
    func testLinuxMultilineTailRestoresOriginalAndAccessibilityOnResize() async throws {
      NativeAPIViewBackend.prepareApplication()
      guard let window = NativeAPI.Window.create() else { throw XCTSkip("No display") }
      defer { _ = window.close() }
      let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
      let root = NativeNodeID(rawValue: 1)
      let id = NativeNodeID(rawValue: 2)
      var props = NativeNodeProps()
      props.text = "Some words to fill several short lines with an extra word at the end"
      props.font = .system(size: 13)
      props.lineLimit = 2
      backend.beginCommit()
      backend.apply([
        .create(id: root, kind: .container, props: .init()), .setRoot(id: root),
        .create(id: id, kind: .text, props: props), .insert(id: id, parent: root, index: 0),
      ])
      backend.batchSetFrames([
        (root, .init(x: 0, y: 0, width: 600, height: 160)),
        (id, .init(x: 0, y: 0, width: 116, height: 32)),
      ])
      backend.endCommit()
      let displayed = try XCTUnwrap(backend.effectiveLabelDisplayText(for: id))
      XCTAssertTrue(displayed.hasSuffix("…"))
      XCTAssertFalse(displayed.hasSuffix(" …"))
      XCTAssertEqual(backend.truncationAccessibilityFallback(for: id), props.text)
      XCTAssertEqual(backend.captureControlDiagnostics().nodes.first { $0.kind == "Text" }?.text?.isTruncated, true)

      // Explicit accessibilityLabel overrides fallback. Clearing restores full logical text.
      var customA11y = props
      customA11y.accessibilityLabel = "Custom summary"
      backend.apply([.updateProps(id: id, changed: [.accessibility], props: customA11y)])
      XCTAssertNil(backend.truncationAccessibilityFallback(for: id))

      backend.apply([.updateProps(id: id, changed: [.accessibility], props: props)])
      XCTAssertEqual(backend.truncationAccessibilityFallback(for: id), props.text)

      backend.batchSetFrames([(id, .init(x: 0, y: 0, width: 600, height: 32))])
      XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), props.text)
      XCTAssertFalse(backend.hasTruncatedDisplayText(for: id))
      backend.batchSetFrames([(id, .init(x: 0, y: 0, width: 116, height: 32))])
      XCTAssertTrue(backend.hasTruncatedDisplayText(for: id))
      props.lineLimit = nil
      backend.apply([.updateProps(id: id, changed: [.text], props: props)])
      XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), props.text)
      XCTAssertFalse(backend.hasTruncatedDisplayText(for: id))
      props.text = "A new value"
      backend.apply([.updateProps(id: id, changed: [.text], props: props)])
      XCTAssertEqual(backend.effectiveLabelDisplayText(for: id), props.text)
      XCTAssertEqual(backend.truncationAccessibilityFallback(for: id), props.text)
    }
  #endif

  func testHeadMiddleTailSemanticsExactFitAndNarrowBounds() {
    let sample = "Quick brown fox jumps over lazy dog 42"
    let measure: (String) -> Double = { Self.proportionalWidth($0) }
    let fullWidth = measure(sample)

    // Sufficient width leaves the original string completely untouched.
    XCTAssertEqual(
      DesktopTextTruncation.truncate(sample, mode: .tail, maxWidth: fullWidth, measureWidth: measure),
      sample
    )
    XCTAssertEqual(
      DesktopTextTruncation.truncate(sample, mode: .head, maxWidth: fullWidth + 20, measureWidth: measure),
      sample
    )
    XCTAssertEqual(
      DesktopTextTruncation.truncate(sample, mode: .middle, maxWidth: fullWidth, measureWidth: measure),
      sample
    )

    // Non-positive width leaves text untouched.
    XCTAssertEqual(
      DesktopTextTruncation.truncate(sample, mode: .tail, maxWidth: 0, measureWidth: measure),
      sample
    )
    XCTAssertEqual(
      DesktopTextTruncation.truncate(sample, mode: .head, maxWidth: -12, measureWidth: measure),
      sample
    )

    // Overflow produces distinct .head, .middle, and .tail strings that fit within maxWidth.
    let constrained = 115.0
    let tail = DesktopTextTruncation.truncate(sample, mode: .tail, maxWidth: constrained, measureWidth: measure)
    let head = DesktopTextTruncation.truncate(sample, mode: .head, maxWidth: constrained, measureWidth: measure)
    let middle = DesktopTextTruncation.truncate(sample, mode: .middle, maxWidth: constrained, measureWidth: measure)

    XCTAssertTrue(tail.hasSuffix("\u{2026}"), "Tail truncation must end with ellipsis: \(tail)")
    XCTAssertTrue(tail.hasPrefix("Quick"), "Tail truncation must preserve leading text: \(tail)")
    XCTAssertFalse(tail.hasSuffix(" \u{2026}"), "Tail truncation should trim trailing space before ellipsis")

    XCTAssertTrue(head.hasPrefix("\u{2026}"), "Head truncation must start with ellipsis: \(head)")
    XCTAssertTrue(head.hasSuffix("42"), "Head truncation must preserve trailing text: \(head)")
    XCTAssertFalse(head.hasPrefix("\u{2026} "), "Head truncation should trim leading space after ellipsis")

    XCTAssertTrue(middle.contains("\u{2026}"), "Middle truncation must contain ellipsis: \(middle)")
    XCTAssertFalse(middle.hasPrefix("\u{2026}"), "Middle truncation should retain prefix: \(middle)")
    XCTAssertFalse(middle.hasSuffix("\u{2026}"), "Middle truncation should retain suffix: \(middle)")
    XCTAssertTrue(middle.hasPrefix("Quick"), "Middle truncation should retain leading chars: \(middle)")
    XCTAssertTrue(middle.hasSuffix("42"), "Middle truncation should retain trailing chars: \(middle)")

    XCTAssertEqual(Set([head, middle, tail]).count, 3)
    XCTAssertLessThanOrEqual(measure(tail), constrained)
    XCTAssertLessThanOrEqual(measure(head), constrained)
    XCTAssertLessThanOrEqual(measure(middle), constrained)

    // Proportional middle truncation balances visual width rather than raw character count.
    let lopsided = "WWWWWWWWWWiiiiiiiiii"
    let balanced = DesktopTextTruncation.truncate(lopsided, mode: .middle, maxWidth: 60, measureWidth: measure)
    XCTAssertLessThanOrEqual(measure(balanced), 60)
    let parts = balanced.split(separator: "\u{2026}", omittingEmptySubsequences: false)
    XCTAssertEqual(parts.count, 2)
    XCTAssertGreaterThan(parts[1].count, parts[0].count)

    // Very narrow box falls back cleanly to a single ellipsis.
    XCTAssertEqual(
      DesktopTextTruncation.truncate(sample, mode: .middle, maxWidth: 5, measureWidth: measure),
      "\u{2026}"
    )
  }

  func testPreservesCompleteSwiftCharactersAcrossGraphemeClusters() {
    let text = "A\u{0301}e\u{0301}👨‍👩‍👧‍👦🇺🇸👍🏽中文字"
    let originalChars = Array(text)
    let charWidth: (String) -> Double = { Double($0.count) * 10.0 }

    for mode in [CrossSwiftUIRuntime.Text.TruncationMode.head, .middle, .tail] {
      for width in stride(from: 10.0, through: Double(originalChars.count + 1) * 10.0, by: 10.0) {
        let result = DesktopTextTruncation.truncate(text, mode: mode, maxWidth: width, measureWidth: charWidth)
        XCTAssertLessThanOrEqual(charWidth(result), width)
        let kept = Array(result).filter { $0 != "\u{2026}" }
        for ch in kept {
          XCTAssertTrue(
            originalChars.contains(ch),
            "Grapheme cluster broken in \(mode) at width \(width): \(result)"
          )
        }
        if width >= charWidth(text) {
          XCTAssertEqual(result, text)
        } else {
          XCTAssertTrue(result.contains("\u{2026}"))
        }
      }
    }
  }

  func testWideningAndFontOrTrackingChangesRestoreOriginalText() {
    let text = "Status indicator for workspace synchronization"

    let narrow = DesktopTextTruncation.truncate(
      text,
      mode: .middle,
      maxWidth: 110,
      measureWidth: { Self.proportionalWidth($0, scale: 1.0, tracking: 0.0) }
    )
    XCTAssertNotEqual(narrow, text)
    XCTAssertTrue(narrow.contains("\u{2026}"))

    // Widening restores the full original string.
    let widened = DesktopTextTruncation.truncate(
      text,
      mode: .middle,
      maxWidth: 400,
      measureWidth: { Self.proportionalWidth($0, scale: 1.0, tracking: 0.0) }
    )
    XCTAssertEqual(widened, text)

    // Larger font size triggers truncation at a width where smaller font fits.
    let fitAt1x = DesktopTextTruncation.truncate(
      text,
      mode: .tail,
      maxWidth: 320,
      measureWidth: { Self.proportionalWidth($0, scale: 1.0, tracking: 0.0) }
    )
    let overflowAt15x = DesktopTextTruncation.truncate(
      text,
      mode: .tail,
      maxWidth: 320,
      measureWidth: { Self.proportionalWidth($0, scale: 1.5, tracking: 0.0) }
    )
    XCTAssertEqual(fitAt1x, text)
    XCTAssertNotEqual(overflowAt15x, text)
    XCTAssertTrue(overflowAt15x.hasSuffix("\u{2026}"))

    // Positive tracking can push a tight string into overflow; zero tracking restores it.
    let tightWidth = Self.proportionalWidth(text, scale: 1.0, tracking: 0.0)
    let withTracking = DesktopTextTruncation.truncate(
      text,
      mode: .head,
      maxWidth: tightWidth,
      measureWidth: { Self.proportionalWidth($0, scale: 1.0, tracking: 1.0) }
    )
    let withoutTracking = DesktopTextTruncation.truncate(
      text,
      mode: .head,
      maxWidth: tightWidth,
      measureWidth: { Self.proportionalWidth($0, scale: 1.0, tracking: 0.0) }
    )
    XCTAssertTrue(withTracking.hasPrefix("\u{2026}"))
    XCTAssertEqual(withoutTracking, text)
  }

  func testEligibilityFastPathAndGDIFrameAdjustmentPreserved() {
    var props = NativeNodeProps()
    props.text = "Single line label"
    props.lineLimit = 1
    XCTAssertTrue(DesktopTextTruncation.isEligible(props))

    var unbounded = props
    unbounded.lineLimit = nil
    XCTAssertFalse(DesktopTextTruncation.isEligible(unbounded))

    var twoLines = props
    twoLines.lineLimit = 2
    XCTAssertFalse(DesktopTextTruncation.isEligible(twoLines))

    var rich = props
    rich.textRuns = [NativeTextRun(text: "Rich")]
    XCTAssertFalse(DesktopTextTruncation.isEligible(rich))

    var multilineString = props
    multilineString.text = "First\nSecond"
    XCTAssertFalse(DesktopTextTruncation.isEligible(multilineString))

    var empty = props
    empty.text = ""
    XCTAssertFalse(DesktopTextTruncation.isEligible(empty))

    XCTAssertTrue(DesktopTextTruncation.propsAffectTruncation([.text]))
    XCTAssertTrue(DesktopTextTruncation.propsAffectTruncation([.font]))
    XCTAssertFalse(DesktopTextTruncation.propsAffectTruncation([.foreground, .opacity]))

    // Plain-text fast path remains active for same-mode text replacement,
    // and yields to full label update when truncationMode changes.
    var nextSameMode = props
    nextSameMode.text = "Updated label"
    XCTAssertTrue(
      NativeAPIViewBackend.canUsePlainTextFastPath(
        previous: props,
        current: nextSameMode,
        changed: [.text]
      )
    )

    var nextDifferentMode = nextSameMode
    nextDifferentMode.truncationMode = .head
    XCTAssertFalse(
      NativeAPIViewBackend.canUsePlainTextFastPath(
        previous: props,
        current: nextDifferentMode,
        changed: [.text]
      )
    )

    var modeOnlyChange = props
    modeOnlyChange.truncationMode = .middle
    XCTAssertFalse(
      NativeAPIViewBackend.canUsePlainTextFastPath(
        previous: props,
        current: modeOnlyChange,
        changed: [.text]
      )
    )

    // Win32 GDI vertical label frame adjustment stays intact alongside single-line truncation.
    let logicalRect = CrossSwiftUIRuntime.Rect(x: 8, y: 12, width: 124, height: 16)
    let gdiRect = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logicalRect,
      usesWinUI: false,
      centersNativeLabels: false,
      gdiAdjustment: { NativeAPILeafMeasurer.LabelFrameAdjustment(yOffset: -2, heightExpansion: 4) }
    )
    XCTAssertEqual(gdiRect.x, 8)
    XCTAssertEqual(gdiRect.y, 10)
    XCTAssertEqual(gdiRect.width, 124)
    XCTAssertEqual(gdiRect.height, 20)
  }

  @MainActor
  func testLiveBackendTruncatesRefreshesRestoresAndRecyclesLabels() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable")
    }
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 520, height: 260))
    guard let backend = NativeAPIViewBackend(window: window) else {
      throw XCTSkip("NativeAPI.Window.contentView unavailable")
    }
    guard backend.supportsDesktopSingleLineTruncation else {
      throw XCTSkip("Desktop truncation unavailable")
    }

    let rootID = NativeNodeID(rawValue: 1)
    let singleID = NativeNodeID(rawValue: 2)
    let richID = NativeNodeID(rawValue: 3)
    let multiID = NativeNodeID(rawValue: 4)
    let unboundedID = NativeNodeID(rawValue: 5)

    let original = "One two three four five six seven eight 99"
    var singleProps = NativeNodeProps()
    singleProps.text = original
    singleProps.font = .system(size: 13)
    singleProps.lineLimit = 1
    singleProps.truncationMode = .tail

    var richProps = NativeNodeProps()
    richProps.text = "Leading run trailing run overflow check"
    richProps.textRuns = [
      NativeTextRun(text: "Leading run "),
      NativeTextRun(text: "trailing run overflow check"),
    ]
    richProps.font = .system(size: 13)
    richProps.lineLimit = 1
    richProps.truncationMode = .head

    var multiProps = NativeNodeProps()
    multiProps.text = original
    multiProps.font = .system(size: 13)
    multiProps.lineLimit = 2
    multiProps.truncationMode = .head

    var unboundedProps = NativeNodeProps()
    unboundedProps.text = original
    unboundedProps.font = .system(size: 13)
    unboundedProps.lineLimit = nil
    unboundedProps.truncationMode = .middle

    backend.beginCommit()
    backend.apply([
      .create(id: rootID, kind: .container, props: NativeNodeProps()),
      .setRoot(id: rootID),
      .create(id: singleID, kind: .text, props: singleProps),
      .insert(id: singleID, parent: rootID, index: 0),
      .create(id: richID, kind: .text, props: richProps),
      .insert(id: richID, parent: rootID, index: 1),
      .create(id: multiID, kind: .text, props: multiProps),
      .insert(id: multiID, parent: rootID, index: 2),
      .create(id: unboundedID, kind: .text, props: unboundedProps),
      .insert(id: unboundedID, parent: rootID, index: 3),
    ])
    backend.batchSetFrames([
      (rootID, CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 520, height: 260)),
      (singleID, CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 120, height: 20)),
      (richID, CrossSwiftUIRuntime.Rect(x: 0, y: 24, width: 120, height: 20)),
      (multiID, CrossSwiftUIRuntime.Rect(x: 0, y: 48, width: 120, height: 40)),
      (unboundedID, CrossSwiftUIRuntime.Rect(x: 0, y: 92, width: 120, height: 40)),
    ])
    backend.endCommit()

    let label = try XCTUnwrap(backend.nativeLabel(for: singleID))
    let native = label.getFeatureSupport(.textTruncation) == .native
    func checkNative(_ mode: NativeAPI.TextTruncationMode, _ text: String) {
      XCTAssertEqual(label.truncationMode, mode)
      XCTAssertEqual(label.lineLimit, 1)
      XCTAssertEqual(label.text, text)
      XCTAssertEqual(backend.effectiveLabelDisplayText(for: singleID), text)
      XCTAssertNil(backend.truncationAccessibilityFallback(for: singleID))
    }
    let tailDisplayed = try XCTUnwrap(backend.effectiveLabelDisplayText(for: singleID))
    if native {
      checkNative(.tail, original)
    } else {
      XCTAssertTrue(tailDisplayed.hasSuffix("\u{2026}"), "Expected tail ellipsis, got \(tailDisplayed)")
      XCTAssertEqual(backend.truncationAccessibilityFallback(for: singleID), original)
    }

    // Rich text, multi-line, and unbounded labels stay untouched.
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: richID), richProps.text)
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: multiID), original)
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: unboundedID), original)

    // Switching only truncationMode updates the displayed text cleanly.
    var headProps = singleProps
    headProps.truncationMode = .head
    backend.apply([.updateProps(id: singleID, changed: [.text], props: headProps)])
    let headDisplayed = try XCTUnwrap(backend.effectiveLabelDisplayText(for: singleID))
    if native {
      checkNative(.head, original)
    } else {
      XCTAssertTrue(headDisplayed.hasPrefix("\u{2026}"), "Expected head ellipsis, got \(headDisplayed)")
    }

    var middleProps = headProps
    middleProps.truncationMode = .middle
    backend.apply([.updateProps(id: singleID, changed: [.text], props: middleProps)])
    let middleDisplayed = try XCTUnwrap(backend.effectiveLabelDisplayText(for: singleID))
    if native {
      checkNative(.middle, original)
    } else {
      XCTAssertTrue(middleDisplayed.contains("\u{2026}"))
      XCTAssertEqual(Set([tailDisplayed, headDisplayed, middleDisplayed]).count, 3)
    }

    // Widening restores the full original string without altering logical props.
    backend.batchSetFrames([
      (singleID, CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 480, height: 20)),
    ])
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: singleID), original)

    // Transitioning a previously-truncated (now widened) label to unbounded
    // lineLimit with new text keeps the accessibility fallback in sync.
    var unboundedReplacedProps = middleProps
    unboundedReplacedProps.lineLimit = nil
    unboundedReplacedProps.text = "Unbounded replacement text after widening"
    backend.apply([.updateProps(id: singleID, changed: [.text], props: unboundedReplacedProps)])
    XCTAssertEqual(
      backend.effectiveLabelDisplayText(for: singleID),
      unboundedReplacedProps.text
    )
    #if os(Linux)
      XCTAssertEqual(
        backend.truncationAccessibilityFallback(for: singleID),
        native ? nil : unboundedReplacedProps.text
      )
    #else
      XCTAssertNil(backend.truncationAccessibilityFallback(for: singleID))
    #endif

    // Restore single-line mode and test increasing font size at a mid-size width.
    backend.apply([.updateProps(id: singleID, changed: [.text], props: middleProps)])
    backend.batchSetFrames([
      (singleID, CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 220, height: 28)),
    ])
    var largerFontProps = middleProps
    largerFontProps.font = .system(size: 24)
    backend.apply([.updateProps(id: singleID, changed: [.font], props: largerFontProps)])
    let largerDisplayed = try XCTUnwrap(backend.effectiveLabelDisplayText(for: singleID))
    if native {
      checkNative(.middle, original)
    } else {
      XCTAssertNotEqual(largerDisplayed, original)
      XCTAssertTrue(largerDisplayed.contains("\u{2026}"))
    }

    // Plain-text replacement refreshes truncation and updates accessibility fallback.
    var replacedProps = largerFontProps
    replacedProps.text = "Another long string for fast-path truncation check 88"
    backend.apply([.updateProps(id: singleID, changed: [.text], props: replacedProps)])
    let replacedDisplayed = try XCTUnwrap(backend.effectiveLabelDisplayText(for: singleID))
    if native {
      checkNative(.middle, replacedProps.text)
    } else {
      XCTAssertTrue(replacedDisplayed.contains("\u{2026}"))
      XCTAssertEqual(backend.truncationAccessibilityFallback(for: singleID), replacedProps.text)
    }

    // Recycling a truncated label clears prior truncation and accessibility state.
    backend.apply([.remove(id: singleID)])
    XCTAssertNil(backend.effectiveLabelDisplayText(for: singleID))
    XCTAssertNil(backend.truncationAccessibilityFallback(for: singleID))

    let recycledID = NativeNodeID(rawValue: 6)
    var shortProps = NativeNodeProps()
    shortProps.text = "Short"
    shortProps.font = .system(size: 13)
    shortProps.lineLimit = 1
    backend.beginCommit()
    backend.apply([
      .create(id: recycledID, kind: .text, props: shortProps),
      .insert(id: recycledID, parent: rootID, index: 0),
    ])
    backend.batchSetFrames([
      (recycledID, CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 120, height: 20)),
    ])
    backend.endCommit()
    XCTAssertEqual(backend.nativeLabel(for: recycledID)?.truncationMode, .tail)
    XCTAssertEqual(backend.effectiveLabelDisplayText(for: recycledID), "Short")
    XCTAssertNil(backend.truncationAccessibilityFallback(for: recycledID))
  }
}
#endif
