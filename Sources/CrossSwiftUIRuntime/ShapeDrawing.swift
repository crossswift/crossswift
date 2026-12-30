/// Geometry that the native canvas must retain when the engine optimizes a
/// standard shape into a resizable box. Radius alone cannot distinguish a circle
/// from a capsule, or a circular corner from a continuous one.
package struct ShapeDrawing: Equatable, Sendable {
  package enum Box: Equatable, Sendable {
    case rectangle, rounded(RoundedCornerStyle), circle, capsule

    init?<S: Shape>(_ shape: S) {
      if let erased = shape as? AnyShape, let box = erased.box { self = box }
      else if let rounded = shape as? RoundedRectangle { self = .rounded(rounded.style) }
      else if shape is Rectangle { self = .rectangle }
      else if shape is Circle { self = .circle }
      else if shape is Capsule { self = .capsule }
      else { return nil }
    }
  }

  package enum Stroke: Sendable { case center, inside }
  package var box: Box?
  package var stroke: Stroke?
  package var antialiased = true
  package var strokeStyle: StrokeStyle?

  /// Keep the logical frame unchanged. Only the backing canvas needs extra
  /// space, rounded out to the host's allocation grid.
  package func paintOutset(lineWidth: Double, allocationScale: Double) -> Double {
    guard box != nil, stroke == .center, lineWidth.isFinite, lineWidth > 0,
      allocationScale.isFinite, allocationScale > 0
    else { return 0 }
    return ceil(lineWidth * 0.5 * allocationScale) / allocationScale
  }

  /// Solid strokes are filled even-odd rings. Both edges then have explicit
  /// positions, including for subpixel widths that a native pen can round.
  package func outline(in frame: CGRect, radius: CGFloat, lineWidth: CGFloat) -> Path {
    let half = lineWidth / 2
    let outer = stroke == .center ? -half : 0
    func contour(_ inset: CGFloat) -> Path {
      guard frame.width > 2 * inset, frame.height > 2 * inset else { return Path() }
      let rect = frame.insetBy(dx: inset, dy: inset)
      switch box {
      case .circle:
        return Circle().path(in: rect)
      case .capsule:
        return Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2)
      case .rounded(let style):
        let base = min(radius, frame.width / 2, frame.height / 2)
        return Path(roundedRect: rect, cornerRadius: base > 0 ? max(0, base - inset) : 0, style: style)
      default:
        return Path(rect)
      }
    }
    var path = contour(outer)
    if lineWidth > 0 { path.addPath(contour(outer + lineWidth)) }
    return path
  }

  /// NativeAPI's canvas antialiases vector paths. For axis-aligned edges,
  /// snapping the boundaries to the pixel-center inclusion rule gives exact
  /// binary coverage. Keep curves and diagonals in the native rasterizer.
  package func fillCommands(_ commands: [Double], scale: Double) -> [Double] {
    guard !antialiased, scale.isFinite, scale > 0 else { return commands }
    var result = commands
    var i = 0
    var start = CGPoint.zero, last = CGPoint.zero
    func aligned(_ a: CGPoint, _ b: CGPoint) -> Bool { a.x == b.x || a.y == b.y }
    func snap(_ x: Double) -> Double { ceil(x * scale - 0.5) / scale }
    while i < commands.count {
      let op = commands[i]
      if op == 3 {
        guard aligned(last, start) else { return commands }
        last = start
        i += 1
        continue
      }
      guard (op == 0 || op == 1), i + 2 < commands.count else { return commands }
      let p = CGPoint(x: commands[i + 1], y: commands[i + 2])
      if op == 0 {
        guard aligned(last, start) else { return commands }
        start = p
      } else if !aligned(last, p) { return commands }
      result[i + 1] = snap(p.x)
      result[i + 2] = snap(p.y)
      last = p
      i += 3
    }
    return aligned(last, start) ? result : commands
  }
}
