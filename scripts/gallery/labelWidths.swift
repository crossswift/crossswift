// Stage beside DesktopControlHostTests.swift in the isolated test checkout.
// The 14 validation labels from fontWidths.swift are never used for fitting.
#if os(Linux)
  @testable import CrossSwiftUI
  import CrossSwiftUIRuntime
  import NativeAPI
  import XCTest

  extension DesktopControlHostTests {
    @MainActor
    func testReportShortLabelWidths() async {
      NativeAPIViewBackend.prepareApplication()
      let measurer = NativeAPILeafMeasurer()
      let labels = [
        "June 2026", "Keyboard", "Amber", "Light rail", "2001-01-01",
        "A narrow street in an old city.", "Email address", "OK", "Microphone",
        "Confidential", "View results", "Sphinx of black quartz, judge my vow.", "Width 800 px",
        "7:45 AM",
      ]
      for weight in [CrossSwiftUIRuntime.Font.Weight.regular, .medium, .semibold, .bold] {
        for size in [11, 12, 13, 14, 15, 16, 20] {
          let font = CrossSwiftUIRuntime.Font.system(size: CGFloat(size), weight: weight)
          for (index, text) in labels.enumerated() {
            let request = TextMeasureRequest(text: text, font: font)
            let metrics = measurer.measureText(request)
            let tracking = measurer.desktopTracking(
              text: text, font: font, tracking: 0, hasRuns: false)
            print(
              "LabelWidth", Int(weight.value), size, index, metrics.width, metrics.height, tracking)
            XCTAssertGreaterThan(metrics.width, 0)
            var finite = request
            finite.maxWidth = metrics.width
            XCTAssertEqual(measurer.measureText(finite), metrics, text)
          }
        }
      }
    }

    // Odd-numbered rows in paragraphWidths.swift.
    @MainActor
    func testReportParagraphAdvances() async {
      NativeAPIViewBackend.prepareApplication()
      let measurer = NativeAPILeafMeasurer()
      let samples = [
        "The autumn sky above the mountains slowly changed from a warm orange to blue.",
        "A slim strip of light through the curtains was the first sign of the new day.",
        "You can view your changes in the preview, then print the file or save a copy.",
        "The old trail winds down the hillside to a small stone bridge across the river.",
        "This room includes a reading lamp, a desk, an armchair, and a small coffee table.",
        "Use the search box above to find a message by subject, sender, or attachment name.",
        "Window size, preferred language, display brightness, and automatic updates.",
        "The ferry runs every 30 minutes on weekdays, and every 45 minutes on Sundays.",
      ]
      for size in 11...16 {
        let face = CrossSwiftUIRuntime.Font.system(size: CGFloat(size))
        for (index, text) in samples.enumerated() {
          let request = TextMeasureRequest(text: text, font: face)
          let measured = measurer.measureText(request)
          let tracking = measurer.desktopTracking(
            text: text, font: face, tracking: 0, hasRuns: false)
          print("ParagraphWidth", size, index * 2 + 1, measured.width, measured.height, tracking)
          var proposal = request
          proposal.maxWidth = measured.width
          XCTAssertEqual(measurer.measureText(proposal), measured)
          proposal.maxWidth = measured.width * 0.8
          XCTAssertGreaterThan(measurer.measureText(proposal).height, measured.height)
        }
      }
    }
  }
#endif
