import Foundation

/// Pure-Swift backend primitives shared by desktop (`CrossSwiftUI`), web (`SwiftUIWeb`),
/// Android (`SwiftUIAndroid`), and HarmonyOS (`SwiftUIHarmony`) hosts.

extension Color {
  /// Packs resolved RGBA components into `0xAARRGGBB`.
  public var argb: UInt32 {
    @inline(__always)
    func byte(_ value: Double) -> UInt32 {
      UInt32(max(0, min(255, (value * 255).rounded())))
    }
    return (byte(opacity) << 24) | (byte(red) << 16) | (byte(green) << 8) | byte(blue)
  }
}

/// Collects leaf scenes recursively from `@SceneBuilder` trees (`TupleScene`, custom `Scene`s).
@MainActor
public func flattenScenes(_ scene: any Scene) -> [any Scene] {
  if let composite = scene as? any _CompositeScene {
    return composite._childScenes.flatMap { flattenScenes($0) }
  }
  if scene is EmptyScene || scene is any _WindowScene || scene is any _MenuBarExtraScene {
    return [scene]
  }
  let body = scene.body
  if body is EmptyScene { return [scene] }
  return flattenScenes(body)
}

extension Element {
  /// Iterates children in visual paint order, respecting `.layerBehind` and explicit `zIndex`.
  public func forEachOrderedChild(_ body: (Element) -> Void) {
    let count = children.count
    if count == 0 { return }
    if count == 1 {
      body(children[0])
      return
    }
    let behind = kind == .layer && props.layerBehind
    if children.contains(where: { $0.props.zIndex != 0 }) {
      let base = behind ? Array(children.reversed()) : children
      let sorted = base.enumerated().sorted {
        $0.element.props.zIndex == $1.element.props.zIndex
          ? $0.offset < $1.offset
          : $0.element.props.zIndex < $1.element.props.zIndex
      }
      for entry in sorted { body(entry.element) }
    } else if behind {
      for i in stride(from: count - 1, through: 0, by: -1) { body(children[i]) }
    } else {
      for i in 0..<count { body(children[i]) }
    }
  }

  /// Returns the first explicit `.preferredColorScheme(_:)` override found in this subtree.
  public func findColorSchemeOverride() -> ColorScheme? {
    if let scheme = props.colorSchemeOverride { return scheme }
    for child in children {
      if let scheme = child.findColorSchemeOverride() { return scheme }
    }
    return nil
  }

  /// Resolves an accessible label by preferring `accessibilityLabel`, then `text`,
  /// then concatenating descendant labels.
  public var resolvedAccessibilityLabel: String {
    if !props.accessibilityLabel.isEmpty { return props.accessibilityLabel }
    if !props.text.isEmpty { return props.text }
    return children.map(\.resolvedAccessibilityLabel).filter { !$0.isEmpty }.joined(separator: " ")
  }
}

extension Rect {
  public var isEmpty: Bool { width <= 0 || height <= 0 }

  public func intersection(_ other: Rect) -> Rect {
    let x = max(minX, other.minX)
    let y = max(minY, other.minY)
    return Rect(
      x: x,
      y: y,
      width: max(0, min(maxX, other.maxX) - x),
      height: max(0, min(maxY, other.maxY) - y)
    )
  }
}

extension Path {
  /// Serializes path commands into an SVG path data string (`M`/`L`/`C`/`Z`),
  /// optionally applying uniform scaling, translation, and device pixel scale.
  public func svgPathData(
    scale: Double = 1,
    offsetX: Double = 0,
    offsetY: Double = 0,
    pixelScale: Double = 1
  ) -> String {
    var parts: [String] = []
    var index = 0
    while index < commands.count {
      let command: String
      let points: Int
      switch commands[index] {
      case 0: (command, points) = ("M", 2)
      case 1: (command, points) = ("L", 2)
      case 2: (command, points) = ("C", 6)
      case 3: (command, points) = ("Z", 0)
      default: return ""
      }
      let end = index + 1 + points
      guard end <= commands.count else { return "" }
      var values: [Double] = []
      values.reserveCapacity(points)
      for i in 0..<points {
        let raw = commands[index + 1 + i]
        let transformed = (i % 2 == 0 ? raw * scale + offsetX : raw * scale + offsetY) * pixelScale
        guard transformed.isFinite else { return "" }
        values.append(transformed)
      }
      parts.append(command + values.map { String($0) }.joined(separator: " "))
      index = end
    }
    return parts.joined(separator: " ")
  }
}

/// Snapshot of animatable visual properties used by retained drawing backends.
public struct AnimatedDrawingValues: Equatable, Sendable {
  public let rotation: Double
  public let scaleX: Double
  public let scaleY: Double
  public let opacity: Double
  public let offsetX: Double
  public let offsetY: Double
  public let background: Color?
  public let foreground: Color?
  public let borderColor: Color

  public init(_ props: NodeProps) {
    self.rotation = props.rotation
    self.scaleX = props.scaleX
    self.scaleY = props.scaleY
    self.opacity = props.opacity
    self.offsetX = props.offsetX
    self.offsetY = props.offsetY
    self.background = props.background
    self.foreground = props.foreground
    self.borderColor = props.borderColor
  }

  public init(
    rotation: Double,
    scaleX: Double,
    scaleY: Double,
    opacity: Double,
    offsetX: Double,
    offsetY: Double,
    background: Color? = nil,
    foreground: Color? = nil,
    borderColor: Color = .clear
  ) {
    self.rotation = rotation
    self.scaleX = scaleX
    self.scaleY = scaleY
    self.opacity = opacity
    self.offsetX = offsetX
    self.offsetY = offsetY
    self.background = background
    self.foreground = foreground
    self.borderColor = borderColor
  }
}

/// Active property interpolation state for one node across paint frames.
public struct DrawingMotion: Sendable {
  public let from: AnimatedDrawingValues
  public let frame: Rect
  public let animation: Animation
  public let start: TimeInterval

  public init(
    from: AnimatedDrawingValues,
    frame: Rect = .zero,
    animation: Animation,
    start: TimeInterval
  ) {
    self.from = from
    self.frame = frame
    self.animation = animation
    self.start = start
  }

  public func isActive(at now: TimeInterval) -> Bool {
    animation.repeats || now < start + animation.duration
  }

  public func interpolated(to target: AnimatedDrawingValues, at now: TimeInterval) -> AnimatedDrawingValues {
    let progress = animation.progress(at: now, start: start)
    func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
    func mixColor(_ a: Color?, _ b: Color?) -> Color? {
      guard let a, let b else { return b }
      return Color(
        red: mix(a.red, b.red),
        green: mix(a.green, b.green),
        blue: mix(a.blue, b.blue),
        opacity: mix(a.opacity, b.opacity)
      )
    }
    return AnimatedDrawingValues(
      rotation: mix(from.rotation, target.rotation),
      scaleX: mix(from.scaleX, target.scaleX),
      scaleY: mix(from.scaleY, target.scaleY),
      opacity: mix(from.opacity, target.opacity),
      offsetX: mix(from.offsetX, target.offsetX),
      offsetY: mix(from.offsetY, target.offsetY),
      background: mixColor(from.background, target.background),
      foreground: mixColor(from.foreground, target.foreground),
      borderColor: mixColor(from.borderColor, target.borderColor) ?? target.borderColor
    )
  }

  /// Applies interpolated visual properties onto `props` and returns the
  /// residual offset translation (`(current.offsetX - props.offsetX, current.offsetY - props.offsetY)`).
  public func apply(to props: inout NodeProps, at now: TimeInterval) -> Point {
    let current = interpolated(to: AnimatedDrawingValues(props), at: now)
    props.rotation = current.rotation
    props.scaleX = current.scaleX
    props.scaleY = current.scaleY
    props.opacity = current.opacity
    props.background = current.background
    props.foreground = current.foreground
    props.borderColor = current.borderColor
    return Point(x: current.offsetX - props.offsetX, y: current.offsetY - props.offsetY)
  }
}

/// Shared loader for extracted app resource directories (`*.xcstrings` catalogs and
/// `*.xcassets` / loose image assets) used by mobile & embedded backends.
public enum BundleResourceLoader {
  public static let defaultSupportedImageExtensions: Set<String> = [
    "svg", "pdf", "png", "jpg", "jpeg", "webp",
  ]

  @MainActor
  public static func configureResources(
    directory: String,
    preferredLanguage: String? = nil,
    supportedImageExtensions: Set<String> = defaultSupportedImageExtensions
  ) {
    if let preferredLanguage, !preferredLanguage.isEmpty {
      XCStringsCatalog.shared.preferredLanguage = preferredLanguage
    }
    let fm = FileManager.default
    let rootURL = URL(fileURLWithPath: directory)
    var rootIsDir: ObjCBool = false
    guard fm.fileExists(atPath: rootURL.path, isDirectory: &rootIsDir), rootIsDir.boolValue else {
      return
    }

    var exactImages: [String: String] = [:]
    var lowerImages: [String: String] = [:]

    func registerImage(name: String, path: String) {
      if exactImages[name] == nil { exactImages[name] = path }
      let lower = name.lowercased()
      if lowerImages[lower] == nil { lowerImages[lower] = path }
    }

    func scan(directory dirURL: URL) {
      guard let children = try? fm.contentsOfDirectory(
        at: dirURL,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
      ) else {
        return
      }
      for fileURL in children {
        let ext = fileURL.pathExtension.lowercased()
        let isDirectory = (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if ext == "xcstrings" {
          if let data = try? Data(contentsOf: fileURL) {
            _ = XCStringsCatalog.shared.load(data: data, merge: true)
          }
        } else if ext == "imageset" {
          let assetName = fileURL.deletingPathExtension().lastPathComponent
          if let bestImage = resolveImagesetFile(in: fileURL, allowedExtensions: supportedImageExtensions) {
            registerImage(name: assetName, path: bestImage.path)
          }
        } else if isDirectory {
          scan(directory: fileURL)
        } else if supportedImageExtensions.contains(ext) {
          let stem = fileURL.deletingPathExtension().lastPathComponent
          registerImage(name: stem, path: fileURL.path)
        }
      }
    }

    scan(directory: rootURL)

    if !exactImages.isEmpty {
      Image.assetPathResolver = { name, _ in
        exactImages[name] ?? lowerImages[name.lowercased()]
      }
    }
  }

  public static func resolveImagesetFile(
    in imagesetDir: URL,
    allowedExtensions: Set<String> = defaultSupportedImageExtensions
  ) -> URL? {
    let fm = FileManager.default
    let contentsURL = imagesetDir.appendingPathComponent("Contents.json")
    if let data = try? Data(contentsOf: contentsURL),
       let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
       let images = root["images"] as? [[String: Any]]
    {
      var ranked: [(score: Int, url: URL)] = []
      for item in images {
        guard let filename = item["filename"] as? String, !filename.isEmpty else { continue }
        let candidate = imagesetDir.appendingPathComponent(filename)
        guard fm.fileExists(atPath: candidate.path) else { continue }
        let ext = candidate.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { continue }
        let scaleStr = (item["scale"] as? String) ?? ""
        let score: Int
        if ext == "svg" || ext == "pdf" { score = 4 }
        else if scaleStr == "3x" { score = 3 }
        else if scaleStr == "2x" { score = 2 }
        else if scaleStr == "1x" { score = 1 }
        else { score = 2 }
        ranked.append((score, candidate))
      }
      if let best = ranked.max(by: { $0.score < $1.score }) {
        return best.url
      }
    }
    if let children = try? fm.contentsOfDirectory(at: imagesetDir, includingPropertiesForKeys: nil) {
      return children.first { allowedExtensions.contains($0.pathExtension.lowercased()) }
    }
    return nil
  }
}
