import SwiftUI
import UIParity

/// Reuse the same 56 × 40 pt specimen as the chart. Labels and controls stay outside
/// the measured canvas, so that changing a value cannot contaminate the pixels.
@MainActor
struct ShapeInspector: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.displayScale) private var scale
  @State private var page = ShapePage.paint
  @State private var paintColumn = 1
  @State private var paintRow = 0
  @State private var cornerColumn = 0
  @State private var cornerRow = 6
  @State private var snapshot: ShapeChartSnapshot?
  @State private var reading: PixelShape?
  @State private var document: JSONReport?
  @State private var exporting = false
  @State private var failure: String?

  private var index: Int {
    page == .paint ? paintRow * 4 + paintColumn : cornerRow * 4 + cornerColumn
  }

  private var canvas: SingleShapeCanvas { SingleShapeCanvas(page: page, index: index) }

  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Text("Shape inspector").font(.headline)
        Spacer()
        Button("Done") { dismiss() }
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Picker("Chart", selection: $page) {
            Text("Fill & stroke").tag(ShapePage.paint)
            Text("Corners").tag(ShapePage.corners)
          }
          .pickerStyle(.segmented)
          if page == .paint {
            Picker("Shape", selection: $paintColumn) {
              Text("Rectangle").tag(0)
              Text("Circular · 10 pt").tag(1)
              Text("Continuous · 10 pt").tag(2)
              Text("Circle").tag(3)
            }
            Picker("Paint", selection: $paintRow) {
              ForEach(ShapeSample.Paint.allCases.indices, id: \.self) { row in
                Text(ShapeSample.Paint.allCases[row].title).tag(row)
              }
            }
          } else {
            Picker("Corner style", selection: $cornerColumn) {
              Text("Circular · AA on").tag(0)
              Text("Continuous · AA on").tag(1)
              Text("Circular · AA off").tag(2)
              Text("Continuous · AA off").tag(3)
            }
            Picker("Corner radius", selection: $cornerRow) {
              ForEach(ShapePage.radii.indices, id: \.self) { row in
                Text("\(Int(ShapePage.radii[row])) pt").tag(row)
              }
            }
          }
          Divider()
          canvas
            .parityCapture(scene: "shapes/inspector", imageSource: .offscreen) { measure($0) }
            .environment(\.colorScheme, .light)
            .id("\(page.rawValue)/\(index)")
            .frame(maxWidth: .infinity)
          Text("56 × 40 pt · Offscreen chart crop at \(scale, specifier: "%.1f")×").font(.caption)
          if let shape = reading {
            VStack(alignment: .leading, spacing: 6) {
              Text("Outer size \(shape.bounds.width, specifier: "%.3f") × \(shape.bounds.height, specifier: "%.3f") px")
              Text("Mixed pixels \(shape.mixedPixelCount)")
              if let widths = shape.strokeWidths {
                Text("Left / top / right / bottom (px)")
                Text("\(widths.left, specifier: "%.3f") / \(widths.top, specifier: "%.3f") / \(widths.right, specifier: "%.3f") / \(widths.bottom, specifier: "%.3f")")
              } else {
                Text("Center sRGB \(shape.ink.red) · \(shape.ink.green) · \(shape.ink.blue)")
                if let c = shape.corners, shape.kind == .roundedRectangle {
                  Text("Equivalent radii (pt)")
                  Text("\(c.topLeft.equivalentRadius / scale, specifier: "%.3f")     \(c.topRight.equivalentRadius / scale, specifier: "%.3f")")
                  Text("\(c.bottomLeft.equivalentRadius / scale, specifier: "%.3f")     \(c.bottomRight.equivalentRadius / scale, specifier: "%.3f")")
                }
              }
            }
            .monospacedDigit()
            .textSelection(.enabled)
          }
          if let failure { Text(failure).foregroundStyle(.red) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pickerStyle(.menu)
      }
      Button("Export JSON") { exporting = true }.disabled(document == nil)
    }
    .padding()
    .frame(idealWidth: 400, idealHeight: 510)
    .fileExporter(
      isPresented: $exporting, document: document, contentType: .json,
      defaultFilename: page.rawValue + "-" + canvas.sample.id.replacingOccurrences(of: "/", with: "-")
    ) { result in
      if case .failure(let error) = result { failure = error.localizedDescription }
    }
  }

  private func measure(_ result: Result<ParityReport, Error>) {
    do {
      var report = try result.get()
      let chart: ShapeChartSnapshot
      if let snapshot, snapshot.page == page, snapshot.scale == report.scale {
        chart = snapshot
      } else {
        chart = try ShapeChartSnapshot(page: page, scale: report.scale)
        snapshot = chart
      }
      try canvas.measure(chart, into: &report)
      document = JSONReport(data: try report.jsonData())
      reading = report.probes["shape"]?.shape
      failure = nil
    } catch {
      document = nil
      reading = nil
      failure = String(describing: error)
    }
  }
}

private extension ShapeSample.Paint {
  var title: String {
    switch self {
    case .black: "Black · AA on"
    case .aliased: "Black · AA off"
    case .shifted: "Path +0.5 px · AA on"
    case .shiftedAliased: "Path +0.5 px · AA off"
    case .blue: "Blue · #3366CC"
    case .halfOpacity: "Black · 50%"
    case .strokeHalf: "Stroke · 0.5 pt"
    case .borderHalf: "Stroke border · 0.5 pt"
    case .strokeOne: "Stroke · 1 pt"
    case .borderOne: "Stroke border · 1 pt"
    case .strokeTwo: "Stroke · 2 pt"
    case .borderTwo: "Stroke border · 2 pt"
    }
  }
}
