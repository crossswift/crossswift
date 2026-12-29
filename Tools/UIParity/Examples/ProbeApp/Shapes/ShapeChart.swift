import SwiftUI

/// Every host renders the same chart, without any measuring overlays.
enum ShapePage: String, CaseIterable {
  case paint, corners

  static let cell = CGSize(width: 76, height: 56)
  static let size = CGSize(width: 4 * cell.width, height: 12 * cell.height)
  static let radii: [Double] = [0, 1, 2, 4, 6, 8, 10, 12, 16, 18, 20, 28]

  var samples: [ShapeSample] {
    switch self {
    case .paint:
      return ShapeSample.Paint.allCases.flatMap { paint in
        ShapeSample.Form.allCases.map { ShapeSample(form: $0, paint: paint, radius: 10) }
      }
    case .corners:
      return Self.radii.flatMap { radius in
        [ShapeSample.Paint.black, .aliased].flatMap { paint in
          [ShapeSample.Form.circular, .continuous].map {
            ShapeSample(form: $0, paint: paint, radius: radius)
          }
        }
      }
    }
  }
}

struct ShapeSample: Identifiable {
  enum Form: String, CaseIterable {
    case rectangle, circular, continuous, circle
  }
  enum Paint: String, CaseIterable {
    case black, aliased, shifted, shiftedAliased, blue, halfOpacity
    case strokeHalf, borderHalf, strokeOne, borderOne, strokeTwo, borderTwo

    var lineWidth: Double {
      switch self {
      case .strokeHalf, .borderHalf: 0.5
      case .strokeOne, .borderOne: 1
      case .strokeTwo, .borderTwo: 2
      default: 0
      }
    }

    var antialiased: Bool { self != .aliased && self != .shiftedAliased }
  }

  let form: Form
  let paint: Paint
  let radius: Double
  var id: String {
    let suffix = form == .circular || form == .continuous ? "/r\(Int(radius))" : ""
    return "\(form.rawValue)/\(paint.rawValue)" + suffix
  }
  static let size = CGSize(width: 56, height: 40)
}

struct ShapeSpecimen: View {
  @Environment(\.displayScale) private var displayScale
  let sample: ShapeSample
  var hostScale: Double?
  var geometryScale = 1.0

  private var size: CGSize {
    CGSize(width: ShapeSample.size.width * geometryScale, height: ShapeSample.size.height * geometryScale)
  }

  @ViewBuilder private func draw<S: InsettableShape>(_ shape: S) -> some View {
    let paint = sample.paint
    switch paint {
    case .black, .aliased:
      shape.fill(.black, style: FillStyle(antialiased: paint.antialiased))
    case .shifted, .shiftedAliased:
      // Identical explicit Path on every host. Reserve space for the translated
      // right and bottom edges before the desktop backend clips the native canvas.
      let pad = 2 * geometryScale
      let origin = pad + 0.5 / (hostScale ?? displayScale)
      shape.path(in: CGRect(origin: CGPoint(x: origin, y: origin), size: size))
        .fill(Color.black, style: FillStyle(antialiased: paint.antialiased))
        .frame(width: size.width + 2 * pad, height: size.height + 2 * pad)
    case .blue:
      shape.fill(Color(.sRGB, red: 0.2, green: 0.4, blue: 0.8, opacity: 1))
    case .halfOpacity:
      shape.fill(Color.black.opacity(0.5))
    case .strokeHalf, .strokeOne, .strokeTwo:
      shape.stroke(.black, lineWidth: paint.lineWidth * geometryScale)
    case .borderHalf, .borderOne, .borderTwo:
      shape.strokeBorder(.black, lineWidth: paint.lineWidth * geometryScale)
    }
  }

  var body: some View {
    Group {
      switch sample.form {
      case .rectangle: draw(Rectangle())
      case .circular: draw(RoundedRectangle(cornerRadius: sample.radius * geometryScale, style: .circular))
      case .continuous: draw(RoundedRectangle(cornerRadius: sample.radius * geometryScale, style: .continuous))
      case .circle: draw(Circle())
      }
    }
    .frame(width: size.width, height: size.height)
  }
}

struct ShapeChart: View {
  let page: ShapePage
  var hostScale: Double?
  var geometryScale = 1.0

  var body: some View {
    let samples = page.samples
    VStack(spacing: 0) {
      ForEach(0..<12, id: \.self) { row in
        HStack(spacing: 0) {
          ForEach(0..<4, id: \.self) { column in
            ShapeSpecimen(
              sample: samples[row * 4 + column], hostScale: hostScale, geometryScale: geometryScale
            )
            .frame(width: ShapePage.cell.width * geometryScale, height: ShapePage.cell.height * geometryScale)
          }
        }
      }
    }
    .fixedSize()
    .background(Color.white)
    .environment(\.colorScheme, .light)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("UI Parity shape chart")
    .accessibilityIdentifier("shape-chart-\(page.rawValue)")
  }
}
