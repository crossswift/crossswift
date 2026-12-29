import Foundation
import SwiftUI
import UIKit
import XCTest

/// In-process iOS 17+ native system font and Button sizing baseline probe (no app launch or permissions).
///
/// Measures SwiftUI `Text(verbatim:).font(.system(...)).fixedSize()` alongside UIKit `UIFont` /
/// `NSString.size(withAttributes:)`, plus default-font `.bordered` / `.borderedProminent` / `.plain`
/// `Button` and bare `titleOnly` text across `.mini`/`.small`/`.regular`/`.large` control sizes.
///
/// Attachment `mobile-font-metrics.json` fields:
/// - metadata: `schemaVersion`, `platform`, `systemVersion`, `deviceModel`, `displayScale`,
///   `contentSizeCategory`, `uiKitBodyLineHeightPt`, `measurementMethod`, `samples`
/// - `advanceGroups`: ordered 8-entry table (`index` 0...7, `sampleID`, `text`, `characterCount`)
///   matching `DesktopTextAdvances.samples` (reusing `sampleID == "digits"` for index 4)
/// - `textMetrics`: per `(fontSizePt, weight, sampleID)` `swiftUI`, `uiKit`, `uiKitLineHeightPt`, `widthDeltaPt`
/// - `buttonMetrics`: per `(controlSize, sampleID)` `titleOnly`, `plain`, `bordered`, `borderedProminent`,
///   `uiKitBody`, and deltas (`borderedMinusTitleOnly`, `borderedMinusPlain`, `prominentMinusTitleOnly`,
///   `prominentMinusPlain`) separating title width from button padding
/// - `printableASCIIMetrics`: 4 UIKit-only font sets (`15`/`17` pt × `regular`/`medium`), each with
///   95 entries sorted by code point `32...126` (`singleWidthPt` and `repeat8AvgWidthPt`)
/// - `holdoutPhraseMetrics`: UIKit-only measurements for 8 held-out English phrases across the same
///   4 font sets (`15`/`17` pt × `regular`/`medium`) for out-of-sample advance validation
@MainActor
final class MobileTypographyTests: XCTestCase {
  private struct Sample: Encodable, Sendable { let id, category, text: String }
  private struct AdvanceGroup: Encodable, Sendable {
    let index: Int
    let sampleID, text: String
    let characterCount: Int
    init(index: Int, sampleID: String, text: String) {
      self.index = index; self.sampleID = sampleID; self.text = text; self.characterCount = text.count
    }
  }
  private struct SizePt: Encodable, Sendable {
    let widthPt, heightPt: Double
    init(_ s: CGSize) { widthPt = Double(s.width); heightPt = Double(s.height) }
  }
  private struct DeltaPt: Encodable, Sendable {
    let widthPt, heightPt: Double
    init(_ a: CGSize, minus b: CGSize) { widthPt = Double(a.width - b.width); heightPt = Double(a.height - b.height) }
  }
  private struct TextMetric: Encodable, Sendable {
    let sampleID, category, text, weight: String
    let fontSizePt, uiKitLineHeightPt, widthDeltaPt: Double
    let swiftUI, uiKit: SizePt
  }
  private struct ButtonMetric: Encodable, Sendable {
    let sampleID, category, title, controlSize: String
    let titleOnly, plain, bordered, borderedProminent, uiKitBody: SizePt
    let borderedMinusTitleOnly, borderedMinusPlain, prominentMinusTitleOnly, prominentMinusPlain: DeltaPt
  }
  private struct ASCIIAdvance: Encodable, Sendable {
    let codePoint: Int
    let character: String
    let singleWidthPt, repeat8AvgWidthPt: Double
  }
  private struct PrintableASCIIMetricSet: Encodable, Sendable {
    let fontSizePt: Double
    let weight: String
    let lineHeightPt: Double
    let entries: [ASCIIAdvance]
  }
  private struct HoldoutPhraseMetric: Encodable, Sendable {
    let phrase, weight: String
    let fontSizePt, widthPt, heightPt: Double
  }
  private struct Report: Encodable, Sendable {
    let schemaVersion: Int
    let platform, systemVersion, deviceModel, contentSizeCategory, measurementMethod: String
    let displayScale, uiKitBodyLineHeightPt: Double
    let samples: [Sample]
    let advanceGroups: [AdvanceGroup]
    let textMetrics: [TextMetric]
    let buttonMetrics: [ButtonMetric]
    let printableASCIIMetrics: [PrintableASCIIMetricSet]
    let holdoutPhraseMetrics: [HoldoutPhraseMetric]
  }
  private enum ButtonKind { case plain, bordered, borderedProminent }

  private static let unconstrained = CGSize(
    width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
  private static let advanceGroups: [AdvanceGroup] = [
    .init(index: 0, sampleID: "advance.lowercase", text: "aegoscdpxbquvhnkyz"),
    .init(index: 1, sampleID: "advance.narrow", text: "filijlrttfir"),
    .init(index: 2, sampleID: "advance.wide", text: "wmwmwmwm"),
    .init(index: 3, sampleID: "advance.uppercase", text: "ABCDEFGHIJKLMNOPQRSTUVWXYZ"),
    .init(index: 4, sampleID: "digits", text: "0123456789"),
    .init(index: 5, sampleID: "advance.punctuation", text: ".,:-_!?/()"),
    .init(index: 6, sampleID: "advance.spacedA", text: "A A A A A A A A"),
    .init(index: 7, sampleID: "advance.solidA", text: "AAAAAAAA"),
  ]
  private static let baseSamples: [Sample] = [
    .init(id: "short", category: "short", text: "OK"),
    .init(id: "word", category: "englishWord", text: "Settings"),
    .init(id: "digits", category: "digits", text: "0123456789"),
    .init(id: "cjk", category: "chinese", text: "系统字体宽度测量"),
    .init(id: "mixed", category: "mixed", text: "Hello 世界 · SwiftUI 6.0"),
    .init(id: "long", category: "long", text: "Native system font advance measurement without truncation"),
    .init(id: "emoji", category: "emoji", text: "Build 🚀✅🎨 100%"),
    .init(id: "formLabel", category: "formSingleLineLabel", text: "Automatic Updates & Sync"),
  ]
  private static let samples: [Sample] = baseSamples + advanceGroups
    .filter { $0.sampleID != "digits" }
    .map { Sample(id: $0.sampleID, category: "advanceGroup", text: $0.text) }
  private static let holdoutPhrases: [String] = [
    "Settings and Privacy",
    "Warnings",
    "Continue",
    "Width",
    "Help",
    "Cancel",
    "Restore purchase",
    "Release notes",
  ]

  @MainActor
  func testMobileFontMeasurements() async throws {
    let samplesByID = Dictionary(uniqueKeysWithValues: Self.samples.map { ($0.id, $0) })
    XCTAssertEqual(samplesByID.count, Self.samples.count)
    XCTAssertEqual(Self.advanceGroups.count, 8)
    for (offset, group) in Self.advanceGroups.enumerated() {
      XCTAssertEqual(group.index, offset)
      XCTAssertEqual(samplesByID[group.sampleID]?.text, group.text)
    }

    let fontSizes: [CGFloat] = [13, 15, 17, 20]
    let weights: [(String, Font.Weight, UIFont.Weight)] = [
      ("regular", .regular, .regular), ("medium", .medium, .medium), ("semibold", .semibold, .semibold),
    ]
    let controlSizes: [(String, ControlSize)] = [
      ("mini", .mini), ("small", .small), ("regular", .regular), ("large", .large),
    ]

    var textMetrics: [TextMetric] = []
    for (weightName, swiftUIWeight, uiWeight) in weights {
      var bySampleAndSize: [String: [CGFloat: TextMetric]] = [:]
      for sample in Self.samples {
        var widths: [CGFloat: CGFloat] = [:], heights: [CGFloat: CGFloat] = [:]
        for size in fontSizes {
          let swiftUI = measure(
            Text(verbatim: sample.text).font(.system(size: size, weight: swiftUIWeight)).lineLimit(1).fixedSize())
          let uiFont = UIFont.systemFont(ofSize: size, weight: uiWeight)
          let uiKit = (sample.text as NSString).size(withAttributes: [.font: uiFont])
          assertFinitePositive(swiftUI, "text \(sample.id) \(size)pt \(weightName) SwiftUI")
          assertFinitePositive(uiKit, "text \(sample.id) \(size)pt \(weightName) UIKit")
          XCTAssertTrue(uiFont.lineHeight.isFinite && uiFont.lineHeight > 0)
          XCTAssertLessThan(swiftUI.height, max(uiFont.lineHeight, uiKit.height) * 1.75)
          XCTAssertGreaterThan(swiftUI.width, uiKit.width * 0.85)
          widths[size] = swiftUI.width; heights[size] = swiftUI.height
          let metric = TextMetric(
            sampleID: sample.id, category: sample.category, text: sample.text, weight: weightName,
            fontSizePt: Double(size), uiKitLineHeightPt: Double(uiFont.lineHeight),
            widthDeltaPt: Double(swiftUI.width - uiKit.width), swiftUI: SizePt(swiftUI), uiKit: SizePt(uiKit))
          textMetrics.append(metric)
          bySampleAndSize[sample.id, default: [:]][size] = metric
        }
        XCTAssertGreaterThan(try XCTUnwrap(widths[20]), try XCTUnwrap(widths[13]))
        XCTAssertGreaterThan(try XCTUnwrap(heights[20]), try XCTUnwrap(heights[13]))
      }
      for size in fontSizes {
        let spaced = try XCTUnwrap(bySampleAndSize["advance.spacedA"]?[size])
        let solid = try XCTUnwrap(bySampleAndSize["advance.solidA"]?[size])
        XCTAssertGreaterThan(spaced.swiftUI.widthPt, solid.swiftUI.widthPt)
        XCTAssertGreaterThan(spaced.uiKit.widthPt, solid.uiKit.widthPt)
      }
    }

    let bodyFont = UIFont.preferredFont(forTextStyle: .body)
    XCTAssertTrue(bodyFont.lineHeight.isFinite && bodyFont.lineHeight > 0)
    var buttonMetrics: [ButtonMetric] = []
    for (sizeName, controlSize) in controlSizes {
      var byID: [String: ButtonMetric] = [:]
      for sample in Self.samples {
        let titleOnly = measure(Text(verbatim: sample.text).lineLimit(1).fixedSize().controlSize(controlSize))
        let plain = measureButton(sample.text, kind: .plain, controlSize: controlSize)
        let bordered = measureButton(sample.text, kind: .bordered, controlSize: controlSize)
        let prominent = measureButton(sample.text, kind: .borderedProminent, controlSize: controlSize)
        let uiKitBody = (sample.text as NSString).size(withAttributes: [.font: bodyFont])
        for (kind, s) in [
          ("titleOnly", titleOnly), ("plain", plain), ("bordered", bordered),
          ("borderedProminent", prominent), ("uiKitBody", uiKitBody),
        ] { assertFinitePositive(s, "button \(sizeName) \(sample.id) \(kind)") }
        let metric = ButtonMetric(
          sampleID: sample.id, category: sample.category, title: sample.text, controlSize: sizeName,
          titleOnly: SizePt(titleOnly), plain: SizePt(plain), bordered: SizePt(bordered),
          borderedProminent: SizePt(prominent), uiKitBody: SizePt(uiKitBody),
          borderedMinusTitleOnly: DeltaPt(bordered, minus: titleOnly),
          borderedMinusPlain: DeltaPt(bordered, minus: plain),
          prominentMinusTitleOnly: DeltaPt(prominent, minus: titleOnly),
          prominentMinusPlain: DeltaPt(prominent, minus: plain))
        buttonMetrics.append(metric); byID[sample.id] = metric
      }
      let short = try XCTUnwrap(byID["short"]), long = try XCTUnwrap(byID["long"])
      for (a, b) in [
        (short.titleOnly, long.titleOnly), (short.plain, long.plain),
        (short.bordered, long.bordered), (short.borderedProminent, long.borderedProminent),
      ] {
        XCTAssertGreaterThan(b.widthPt, a.widthPt)
        XCTAssertLessThanOrEqual(abs(b.heightPt - a.heightPt), 4.0)
      }
    }

    let asciiFontSpecs: [(CGFloat, String, UIFont.Weight)] = [
      (15, "regular", .regular), (15, "medium", .medium),
      (17, "regular", .regular), (17, "medium", .medium),
    ]
    var printableASCIIMetrics: [PrintableASCIIMetricSet] = []
    var holdoutPhraseMetrics: [HoldoutPhraseMetric] = []
    let expectedCodePoints = Array(32...126)
    for (size, weightName, uiWeight) in asciiFontSpecs {
      let uiFont = UIFont.systemFont(ofSize: size, weight: uiWeight)
      XCTAssertTrue(uiFont.lineHeight.isFinite && uiFont.lineHeight > 0)
      var entries: [ASCIIAdvance] = []
      entries.reserveCapacity(expectedCodePoints.count)
      for codePoint in expectedCodePoints {
        let ch = String(try XCTUnwrap(UnicodeScalar(codePoint)))
        let single = (ch as NSString).size(withAttributes: [.font: uiFont])
        let repeated = (String(repeating: ch, count: 8) as NSString).size(withAttributes: [.font: uiFont])
        let singleWidthPt = Double(single.width)
        let repeat8AvgWidthPt = Double(repeated.width) / 8.0
        XCTAssertTrue(
          singleWidthPt.isFinite && singleWidthPt > 0,
          "Invalid ASCII \(codePoint) single width for \(size)pt \(weightName): \(singleWidthPt)")
        XCTAssertTrue(
          repeat8AvgWidthPt.isFinite && repeat8AvgWidthPt > 0,
          "Invalid ASCII \(codePoint) repeat8 width for \(size)pt \(weightName): \(repeat8AvgWidthPt)")
        entries.append(ASCIIAdvance(
          codePoint: codePoint, character: ch,
          singleWidthPt: singleWidthPt, repeat8AvgWidthPt: repeat8AvgWidthPt))
      }
      XCTAssertEqual(entries.count, 95)
      XCTAssertEqual(entries.map(\.codePoint), expectedCodePoints)
      printableASCIIMetrics.append(PrintableASCIIMetricSet(
        fontSizePt: Double(size), weight: weightName,
        lineHeightPt: Double(uiFont.lineHeight), entries: entries))

      var phraseWidths: [String: Double] = [:]
      for phrase in Self.holdoutPhrases {
        let measured = (phrase as NSString).size(withAttributes: [.font: uiFont])
        assertFinitePositive(measured, "holdout '\(phrase)' \(size)pt \(weightName) UIKit")
        phraseWidths[phrase] = Double(measured.width)
        holdoutPhraseMetrics.append(HoldoutPhraseMetric(
          phrase: phrase, weight: weightName, fontSizePt: Double(size),
          widthPt: Double(measured.width), heightPt: Double(measured.height)))
      }
      XCTAssertGreaterThan(
        try XCTUnwrap(phraseWidths["Settings and Privacy"]),
        try XCTUnwrap(phraseWidths["Help"]))
    }
    XCTAssertEqual(printableASCIIMetrics.count, 4)
    XCTAssertEqual(holdoutPhraseMetrics.count, asciiFontSpecs.count * Self.holdoutPhrases.count)

    let report = Report(
      schemaVersion: 1, platform: "iOS", systemVersion: UIDevice.current.systemVersion,
      deviceModel: UIDevice.current.model,
      contentSizeCategory: UITraitCollection.current.preferredContentSizeCategory.rawValue,
      measurementMethod: "in-process UIHostingController.sizeThatFits(in:) + NSString.size(withAttributes:)",
      displayScale: Double(UITraitCollection.current.displayScale),
      uiKitBodyLineHeightPt: Double(bodyFont.lineHeight),
      samples: Self.samples, advanceGroups: Self.advanceGroups,
      textMetrics: textMetrics, buttonMetrics: buttonMetrics,
      printableASCIIMetrics: printableASCIIMetrics,
      holdoutPhraseMetrics: holdoutPhraseMetrics)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(report)
    XCTAssertFalse(data.isEmpty)
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
    attachment.name = "mobile-font-metrics.json"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func measure<V: View>(_ view: V) -> CGSize {
    let host = UIHostingController(rootView: view)
    host.safeAreaRegions = []
    return host.sizeThatFits(in: Self.unconstrained)
  }

  private func measureButton(_ title: String, kind: ButtonKind, controlSize: ControlSize) -> CGSize {
    let button = Button(action: {}) { Text(verbatim: title).lineLimit(1).fixedSize() }
    switch kind {
    case .plain: return measure(button.buttonStyle(.plain).controlSize(controlSize).fixedSize())
    case .bordered: return measure(button.buttonStyle(.bordered).controlSize(controlSize).fixedSize())
    case .borderedProminent: return measure(button.buttonStyle(.borderedProminent).controlSize(controlSize).fixedSize())
    }
  }

  private func assertFinitePositive(
    _ s: CGSize, _ label: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertTrue(s.width.isFinite && s.width > 0, "Invalid width for \(label): \(s)", file: file, line: line)
    XCTAssertTrue(s.height.isFinite && s.height > 0, "Invalid height for \(label): \(s)", file: file, line: line)
  }
}
