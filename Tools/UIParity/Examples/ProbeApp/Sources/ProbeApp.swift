import Foundation
import SwiftUI
import UIParity
import UniformTypeIdentifiers

@main
struct ProbeApp: App {
  var body: some Scene {
    WindowGroup {
      let env = ProcessInfo.processInfo.environment
      if let name = env["PARITY_SHAPE_CHART"],
         let page = ShapePage(rawValue: name) {
        ShapeChart(page: page)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if let pageID = env["PARITY_GALLERY_PAGE"],
                let page = GalleryCatalog.page(id: pageID) {
        GalleryChart(page: page)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(page.appearance.canvasBackground.ignoresSafeArea())
          .preferredColorScheme(page.appearance.colorScheme)
      } else if let demoID = env["PARITY_GALLERY_DEMO"] ?? env["PARITY_GALLERY_ID"],
                !demoID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let appearance = GalleryAppearance(
          rawValue: env["PARITY_GALLERY_APPEARANCE"] ?? GalleryAppearance.light.rawValue
        ) ?? .light
        GallerySingleDemoView(specimenID: demoID, appearance: appearance)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .preferredColorScheme(appearance.colorScheme)
      } else {
        ProbeView()
      }
    }
  }
}

@MainActor
private struct ProbeView: View {
  @Environment(\.displayScale) private var scale
  private enum Experiment: String, CaseIterable {
    case position = "Offset"
    case line = "Line"
    case gray = "Gray"
    case opacity = "Opacity"

    var values: [Double] {
      switch self {
      case .position: [0, 0.25, 0.5, 1]
      case .line: [0, 0.5, 1]
      case .gray: [0, 128, 255]
      case .opacity: [0, 0.25, 0.5, 0.75, 1]
      }
    }
  }

  @State private var experiment: Experiment = .line
  @State private var index = 0
  @State private var summary = ""
  @State private var inspectingShape = false
  @State private var browsingGallery = false

  private var value: Double { experiment.values[min(index, experiment.values.count - 1)] }
  private var unit: String { experiment == .line ? "px" : (experiment == .position ? "pt" : "") }
  private var scene: String { "primitives/" + experiment.rawValue.lowercased() }
  @State private var document: JSONReport?
  @State private var exporting = false
  @State private var failure: String?

  private var samples: some View {
    ZStack(alignment: .topLeading) {
      Color.white
      Color.black
        .frame(width: 192, height: 1 / scale)
        .parityProbe("line")
        .offset(x: 16, y: 16 + (experiment == .line ? value / scale : 0))
      Color(
        .sRGB, white: experiment == .gray ? value / 255 : 0,
        opacity: experiment == .opacity ? value : 1
      )
      .frame(width: 64, height: 32)
      .parityProbe("swatch")
      .offset(x: 16 + (experiment == .position ? value : 0), y: 40)
    }
    .frame(width: 224, height: 88)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("CrossSwift UI Parity").font(.headline)
        Spacer()
        Button("Gallery") { browsingGallery = true }
        Button("Shapes") { inspectingShape = true }
      }
      Picker("Experiment", selection: $experiment) {
        ForEach(Experiment.allCases, id: \.self) { item in
          Text(item.rawValue).tag(item)
        }
      }
      .pickerStyle(.segmented)
      .onChange(of: experiment) { _ in index = 0 }
      samples
        .parityCapture(scene: scene, revision: index, imageSource: .offscreen) {
          measure($0)
        }
        .frame(maxWidth: .infinity)
      Stepper(value: $index, in: 0...(experiment.values.count - 1)) {
        Text("\(experiment.rawValue) \(value, specifier: "%.2f") \(unit)").monospacedDigit()
      }
      Text(summary).font(.body.monospacedDigit())
      Text("Live layout · Offscreen pixels at \(scale, specifier: "%.1f")×")
        .font(.caption)
      if let failure {
        Text(failure).foregroundStyle(.red)
      }
      ScrollView {
        if let document {
          Text(String(decoding: document.data, as: UTF8.self))
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      Button("Export JSON") { exporting = true }
        .disabled(document == nil)
    }
    .padding()
    .sheet(isPresented: $inspectingShape) { ShapeInspector() }
    .sheet(isPresented: $browsingGallery) { GalleryBrowserView() }
    .fileExporter(
      isPresented: $exporting, document: document, contentType: .json,
      defaultFilename: "\(experiment.rawValue)-\(index)"
    ) { result in
      if case .failure(let error) = result { failure = error.localizedDescription }
    }
  }

  private func measure(_ result: Result<ParityReport, Error>) {
    summary = ""
    do {
      var report = try result.get()
      let renderer = ImageRenderer(content: samples.environment(\.displayScale, scale))
      renderer.scale = scale
      guard let image = renderer.cgImage else {
        document = nil
        failure = "Could not render the sample canvas."
        return
      }
      try report.measureLine("line", in: image, axis: .horizontal, margin: 3)
      try report.measureColor("swatch", in: image, inset: 1)
      report.inputs = [experiment.rawValue + unit: value]
      if let line = report.probes["line"]?.line, let swatch = report.probes["swatch"],
        let color = swatch.color
      {
        summary = String(
          format: "Line center %.2f px  ·  Thickness %.2f px\nSwatch x %.2f pt  ·  Gray %.0f",
          line.center, line.thickness, swatch.frame.minX, color.red)
      }
      document = JSONReport(data: try report.jsonData())
      failure = nil
    } catch {
      document = nil
      failure = String(describing: error)
    }
  }
}

struct JSONReport: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }
  let data: Data

  init(data: Data) { self.data = data }

  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    self.data = data
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
