/// Pure-Swift backend primitives shared by all `CrossSwiftUI` platform hosts
/// (Desktop, Web, Android, and HarmonyOS).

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

/// Shared loader for extracted app resource directories (`*.xcstrings` catalogs and
/// `*.xcassets` / loose image assets) used by mobile & embedded backends.
public enum BundleResourceLoader {
  public static let defaultSupportedImageExtensions: Set<String> = [
    "svg", "pdf", "png", "jpg", "jpeg", "webp",
  ]

  @MainActor public private(set) static var resourcesDirectory: String?

  @MainActor
  public static func configureResources(
    directory: String,
    preferredLanguage: String? = nil,
    supportedImageExtensions: Set<String> = defaultSupportedImageExtensions
  ) {
    resourcesDirectory = directory
    BundleLocalizationResolver.shared.configureMainBundle(directory: directory)
    if let preferredLanguage, !preferredLanguage.isEmpty {
      XCStringsCatalog.shared.preferredLanguage = preferredLanguage
    }
    let fm = FileManager.default
    let rootURL = URL(fileURLWithPath: directory)
    guard (try? fm.contentsOfDirectory(atPath: rootURL.path)) != nil else {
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
      guard let names = try? fm.contentsOfDirectory(atPath: dirURL.path) else {
        return
      }
      for name in names where !name.hasPrefix(".") {
        let fileURL = dirURL.appendingPathComponent(name)
        let ext = fileURL.pathExtension.lowercased()
        let isDirectory = (try? fm.contentsOfDirectory(atPath: fileURL.path)) != nil
        if ext == "xcstrings" {
          if let data = try? Data(contentsOf: fileURL) {
            _ = XCStringsCatalog.shared.load(data: data, merge: true)
          }
        } else if ext == "lproj" && isDirectory {
          let lang = fileURL.deletingPathExtension().lastPathComponent
          if !lang.isEmpty, let lprojEntries = try? fm.contentsOfDirectory(atPath: fileURL.path) {
            for entry in lprojEntries where entry.lowercased().hasSuffix(".strings") {
              let tableName = String(entry.dropLast(".strings".count))
              let stringsURL = fileURL.appendingPathComponent(entry)
              if let data = try? Data(contentsOf: stringsURL),
                 let pairs = StringsFileParser.parse(data: data),
                 !pairs.isEmpty
              {
                XCStringsCatalog.shared.loadStringsTable(
                  pairs,
                  tableName: tableName,
                  language: lang
                )
              }
            }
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

  /// SwiftPM packages stage their own catalogs next to the executable. Look up
  /// only the requested image set, keeping same-named assets scoped to their bundle.
  package static func desktopImage(named name: String, in bundle: Bundle) -> URL? {
    let fm = FileManager.default
    let resources = bundle.resourceURL ?? bundle.bundleURL
    let roots = resources == bundle.bundleURL ? [resources] : [resources, bundle.bundleURL]
    for root in roots {
      for suffix in ["", ".png", ".svg", ".pdf", ".jpg", ".jpeg"] {
        let candidate = root.appendingPathComponent(name + suffix)
        if fm.fileExists(atPath: candidate.path) { return candidate }
      }
      guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
      for catalog in entries.sorted() where catalog.lowercased().hasSuffix(".xcassets") {
        let set = root.appendingPathComponent(catalog).appendingPathComponent(name + ".imageset")
        if let image = resolveImagesetFile(in: set) { return image }
      }
    }
    return nil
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
    if let names = try? fm.contentsOfDirectory(atPath: imagesetDir.path) {
      for name in names {
        let candidate = imagesetDir.appendingPathComponent(name)
        if allowedExtensions.contains(candidate.pathExtension.lowercased()) {
          return candidate
        }
      }
    }
    return nil
  }
}
