import Foundation

// MARK: - Cross-Platform UIParity Control-Level Diagnostics Schema

/// Logical-point rectangle emitted in `*-diagnostics.json` control diagnostic reports.
public struct ControlDiagnosticRect: Codable, Equatable, Hashable, Sendable {
  public let x: Double
  public let y: Double
  public let width: Double
  public let height: Double

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public var isFinite: Bool {
    x.isFinite && y.isFinite && width.isFinite && height.isFinite
  }
}

/// Logical-point size emitted in `*-diagnostics.json` control diagnostic reports.
public struct ControlDiagnosticSize: Codable, Equatable, Hashable, Sendable {
  public let width: Double
  public let height: Double

  public init(width: Double, height: Double) {
    self.width = width
    self.height = height
  }

  public var isFiniteNonNegative: Bool {
    width.isFinite && height.isFinite && width >= 0 && height >= 0
  }
}

/// Logical-point edge insets emitted in `*-diagnostics.json` control diagnostic reports.
public struct ControlDiagnosticEdgeInsets: Codable, Equatable, Hashable, Sendable {
  public let top: Double
  public let right: Double
  public let bottom: Double
  public let left: Double

  public init(top: Double, right: Double, bottom: Double, left: Double) {
    self.top = top
    self.right = right
    self.bottom = bottom
    self.left = left
  }

  public var isFinite: Bool {
    top.isFinite && right.isFinite && bottom.isFinite && left.isFinite
  }
}

/// Signed delta (`actual - logical`) between a node's native frame and logical layout frame.
public struct ControlDiagnosticFrameDelta: Codable, Equatable, Hashable, Sendable {
  public let dx: Double
  public let dy: Double
  public let dWidth: Double
  public let dHeight: Double
  public let maxAbsDeltaPt: Double

  public init(dx: Double, dy: Double, dWidth: Double, dHeight: Double, maxAbsDeltaPt: Double) {
    self.dx = dx
    self.dy = dy
    self.dWidth = dWidth
    self.dHeight = dHeight
    self.maxAbsDeltaPt = maxAbsDeltaPt
  }
}

/// Per-node clipping and overflow attribution captured from `NativeAPI.View.diagnostics`.
public struct ControlDiagnosticClipping: Codable, Equatable, Hashable, Sendable {
  public let clippedByParent: Bool
  public let parentClipBoundsInRoot: ControlDiagnosticRect?
  public let insideScrollViewport: Bool
  public let scrollViewportDepth: Int
  public let clippedByScrollViewport: Bool
  public let scrollViewportBoundsInRoot: ControlDiagnosticRect?
  public let hasContentOverflow: Bool
  public let clippedBySelfOverflow: Bool
  public let overflowsHorizontally: Bool
  public let overflowsVertically: Bool

  public init(
    clippedByParent: Bool,
    parentClipBoundsInRoot: ControlDiagnosticRect? = nil,
    insideScrollViewport: Bool = false,
    scrollViewportDepth: Int = 0,
    clippedByScrollViewport: Bool = false,
    scrollViewportBoundsInRoot: ControlDiagnosticRect? = nil,
    hasContentOverflow: Bool = false,
    clippedBySelfOverflow: Bool = false,
    overflowsHorizontally: Bool = false,
    overflowsVertically: Bool = false
  ) {
    self.clippedByParent = clippedByParent
    self.parentClipBoundsInRoot = parentClipBoundsInRoot
    self.insideScrollViewport = insideScrollViewport
    self.scrollViewportDepth = scrollViewportDepth
    self.clippedByScrollViewport = clippedByScrollViewport
    self.scrollViewportBoundsInRoot = scrollViewportBoundsInRoot
    self.hasContentOverflow = hasContentOverflow
    self.clippedBySelfOverflow = clippedBySelfOverflow
    self.overflowsHorizontally = overflowsHorizontally
    self.overflowsVertically = overflowsVertically
  }

  public var hasAnyClipping: Bool {
    clippedByParent || clippedByScrollViewport || clippedBySelfOverflow
  }
}

/// Resolved native font typography metrics from `NativeAPI.View.measureFontMetrics(_:)`.
public struct ControlDiagnosticFontMetrics: Codable, Equatable, Hashable, Sendable {
  public let resolvedFamily: String?
  public let isFallback: Bool
  public let fontSize: Double
  public let ascent: Double
  public let descent: Double
  public let leading: Double
  public let lineHeight: Double
  public let capHeight: Double
  public let xHeight: Double

  public init(
    resolvedFamily: String?,
    isFallback: Bool,
    fontSize: Double,
    ascent: Double,
    descent: Double,
    leading: Double,
    lineHeight: Double,
    capHeight: Double,
    xHeight: Double
  ) {
    self.resolvedFamily = resolvedFamily
    self.isFallback = isFallback
    self.fontSize = fontSize
    self.ascent = ascent
    self.descent = descent
    self.leading = leading
    self.lineHeight = lineHeight
    self.capHeight = capHeight
    self.xHeight = xHeight
  }
}

/// Non-sensitive text, baseline, ink-bounds, truncation, and font-resolution diagnostics.
public struct ControlDiagnosticText: Codable, Equatable, Hashable, Sendable {
  public let isTextControl: Bool
  public let available: Bool
  public let isSecure: Bool
  public let hasTextRuns: Bool
  public let lineLimit: Int?
  public let requestedFontFamily: String?
  public let requestedFontSize: Double?
  public let requestedFontWeight: Int?
  public let requestedFontItalic: Bool?
  public let actualFontFamily: String?
  public let isFontFallback: Bool?
  public let actualFontWeight: Int?
  public let actualFontSize: Double?
  public let lineCount: Int?
  public let firstBaseline: Double?
  public let lastBaseline: Double?
  public let inkBounds: ControlDiagnosticRect?
  public let layoutBounds: ControlDiagnosticRect?
  public let isTruncated: Bool?
  public let labelContentInsets: ControlDiagnosticEdgeInsets?
  public let labelClipMargins: ControlDiagnosticEdgeInsets?
  public let fontMetrics: ControlDiagnosticFontMetrics?

  public init(
    isTextControl: Bool,
    available: Bool,
    isSecure: Bool,
    hasTextRuns: Bool,
    lineLimit: Int? = nil,
    requestedFontFamily: String? = nil,
    requestedFontSize: Double? = nil,
    requestedFontWeight: Int? = nil,
    requestedFontItalic: Bool? = nil,
    actualFontFamily: String? = nil,
    isFontFallback: Bool? = nil,
    actualFontWeight: Int? = nil,
    actualFontSize: Double? = nil,
    lineCount: Int? = nil,
    firstBaseline: Double? = nil,
    lastBaseline: Double? = nil,
    inkBounds: ControlDiagnosticRect? = nil,
    layoutBounds: ControlDiagnosticRect? = nil,
    isTruncated: Bool? = nil,
    labelContentInsets: ControlDiagnosticEdgeInsets? = nil,
    labelClipMargins: ControlDiagnosticEdgeInsets? = nil,
    fontMetrics: ControlDiagnosticFontMetrics? = nil
  ) {
    self.isTextControl = isTextControl
    self.available = available
    self.isSecure = isSecure
    self.hasTextRuns = hasTextRuns
    self.lineLimit = lineLimit
    self.requestedFontFamily = requestedFontFamily
    self.requestedFontSize = requestedFontSize
    self.requestedFontWeight = requestedFontWeight
    self.requestedFontItalic = requestedFontItalic
    self.actualFontFamily = actualFontFamily
    self.isFontFallback = isFontFallback
    self.actualFontWeight = actualFontWeight
    self.actualFontSize = actualFontSize
    self.lineCount = lineCount
    self.firstBaseline = firstBaseline
    self.lastBaseline = lastBaseline
    self.inkBounds = inkBounds
    self.layoutBounds = layoutBounds
    self.isTruncated = isTruncated
    self.labelContentInsets = labelContentInsets
    self.labelClipMargins = labelClipMargins
    self.fontMetrics = fontMetrics
  }

  public var hasSensitiveGeometryLeaked: Bool {
    guard isSecure else { return false }
    return lineCount != nil
      || firstBaseline != nil
      || lastBaseline != nil
      || inkBounds != nil
      || layoutBounds != nil
      || isTruncated != nil
      || labelContentInsets != nil
      || labelClipMargins != nil
      || fontMetrics != nil
  }
}

/// Complete per-node diagnostic snapshot decoded from `*-diagnostics.json`.
public struct ControlNodeDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let nodeID: UInt32
  public let parentID: UInt32?
  public let depth: Int
  public let childCount: Int
  public let kind: String
  public let nativeViewID: UInt32
  public let valid: Bool
  public let mounted: Bool
  public let isVisible: Bool
  public let isEnabled: Bool
  public let isClipToBounds: Bool
  public let cornerRadius: Double
  public let opacity: Double
  public let requestedBackend: String
  public let actualBackend: String
  public let backendFellBack: Bool
  public let backendName: String?
  public let windowScaleFactor: Double?
  public let logicalFrame: ControlDiagnosticRect?
  public let requestedFrame: ControlDiagnosticRect?
  public let actualFrame: ControlDiagnosticRect?
  public let frameDelta: ControlDiagnosticFrameDelta?
  public let boundsInRoot: ControlDiagnosticRect?
  public let visibleBoundsInRoot: ControlDiagnosticRect?
  public let screenBounds: ControlDiagnosticRect?
  public let visibleScreenBounds: ControlDiagnosticRect?
  public let intrinsicSize: ControlDiagnosticSize?
  public let clipping: ControlDiagnosticClipping
  public let text: ControlDiagnosticText?
  public let featureSupport: [String: String]

  public init(
    nodeID: UInt32,
    parentID: UInt32? = nil,
    depth: Int = 0,
    childCount: Int = 0,
    kind: String,
    nativeViewID: UInt32,
    valid: Bool,
    mounted: Bool,
    isVisible: Bool,
    isEnabled: Bool = true,
    isClipToBounds: Bool = false,
    cornerRadius: Double = 0,
    opacity: Double = 1,
    requestedBackend: String,
    actualBackend: String,
    backendFellBack: Bool,
    backendName: String? = nil,
    windowScaleFactor: Double? = nil,
    logicalFrame: ControlDiagnosticRect? = nil,
    requestedFrame: ControlDiagnosticRect? = nil,
    actualFrame: ControlDiagnosticRect? = nil,
    frameDelta: ControlDiagnosticFrameDelta? = nil,
    boundsInRoot: ControlDiagnosticRect? = nil,
    visibleBoundsInRoot: ControlDiagnosticRect? = nil,
    screenBounds: ControlDiagnosticRect? = nil,
    visibleScreenBounds: ControlDiagnosticRect? = nil,
    intrinsicSize: ControlDiagnosticSize? = nil,
    clipping: ControlDiagnosticClipping = ControlDiagnosticClipping(clippedByParent: false),
    text: ControlDiagnosticText? = nil,
    featureSupport: [String: String] = [:]
  ) {
    self.nodeID = nodeID
    self.parentID = parentID
    self.depth = depth
    self.childCount = childCount
    self.kind = kind
    self.nativeViewID = nativeViewID
    self.valid = valid
    self.mounted = mounted
    self.isVisible = isVisible
    self.isEnabled = isEnabled
    self.isClipToBounds = isClipToBounds
    self.cornerRadius = cornerRadius
    self.opacity = opacity
    self.requestedBackend = requestedBackend
    self.actualBackend = actualBackend
    self.backendFellBack = backendFellBack
    self.backendName = backendName
    self.windowScaleFactor = windowScaleFactor
    self.logicalFrame = logicalFrame
    self.requestedFrame = requestedFrame
    self.actualFrame = actualFrame
    self.frameDelta = frameDelta
    self.boundsInRoot = boundsInRoot
    self.visibleBoundsInRoot = visibleBoundsInRoot
    self.screenBounds = screenBounds
    self.visibleScreenBounds = visibleScreenBounds
    self.intrinsicSize = intrinsicSize
    self.clipping = clipping
    self.text = text
    self.featureSupport = featureSupport
  }
}

/// Host window and root content-view diagnostics and capability matrix.
public struct ControlHostDiagnostics: Codable, Equatable, Hashable, Sendable {
  public let requestedBackend: String
  public let actualBackend: String
  public let backendFellBack: Bool
  public let backendName: String?
  public let diagnosticsValid: Bool
  public let mounted: Bool
  public let isVisible: Bool
  public let windowScaleFactor: Double?
  public let hostWindowFocused: Bool
  public let hostWindowIsKey: Bool?
  public let boundsInRoot: ControlDiagnosticRect?
  public let visibleBoundsInRoot: ControlDiagnosticRect?
  public let screenBounds: ControlDiagnosticRect?
  public let viewFeatureSupport: [String: String]
  public let backendFeatureSupport: [String: String]

  public init(
    requestedBackend: String,
    actualBackend: String,
    backendFellBack: Bool,
    backendName: String? = nil,
    diagnosticsValid: Bool,
    mounted: Bool,
    isVisible: Bool,
    windowScaleFactor: Double? = nil,
    hostWindowFocused: Bool,
    hostWindowIsKey: Bool? = nil,
    boundsInRoot: ControlDiagnosticRect? = nil,
    visibleBoundsInRoot: ControlDiagnosticRect? = nil,
    screenBounds: ControlDiagnosticRect? = nil,
    viewFeatureSupport: [String: String] = [:],
    backendFeatureSupport: [String: String] = [:]
  ) {
    self.requestedBackend = requestedBackend
    self.actualBackend = actualBackend
    self.backendFellBack = backendFellBack
    self.backendName = backendName
    self.diagnosticsValid = diagnosticsValid
    self.mounted = mounted
    self.isVisible = isVisible
    self.windowScaleFactor = windowScaleFactor
    self.hostWindowFocused = hostWindowFocused
    self.hostWindowIsKey = hostWindowIsKey
    self.boundsInRoot = boundsInRoot
    self.visibleBoundsInRoot = visibleBoundsInRoot
    self.screenBounds = screenBounds
    self.viewFeatureSupport = viewFeatureSupport
    self.backendFeatureSupport = backendFeatureSupport
  }
}

/// Aggregate node counts emitted in `*-diagnostics.json`.
public struct ControlDiagnosticsSummary: Codable, Equatable, Hashable, Sendable {
  public let totalNodes: Int
  public let validDiagnosticsNodes: Int
  public let invalidDiagnosticsNodes: Int
  public let mountedNodes: Int
  public let visibleNodes: Int
  public let backendFallbackNodes: Int
  public let clippedByParentNodes: Int
  public let clippedByScrollViewportNodes: Int
  public let clippedBySelfOverflowNodes: Int
  public let overflowingNodes: Int
  public let textControlNodes: Int
  public let fontFallbackNodes: Int
  public let truncatedTextNodes: Int
  public let secureTextNodes: Int
  public let geometryMismatchNodes: Int
  public let maxFrameDeltaPt: Double

  public init(
    totalNodes: Int,
    validDiagnosticsNodes: Int,
    invalidDiagnosticsNodes: Int,
    mountedNodes: Int,
    visibleNodes: Int,
    backendFallbackNodes: Int,
    clippedByParentNodes: Int,
    clippedByScrollViewportNodes: Int,
    clippedBySelfOverflowNodes: Int,
    overflowingNodes: Int,
    textControlNodes: Int,
    fontFallbackNodes: Int,
    truncatedTextNodes: Int,
    secureTextNodes: Int,
    geometryMismatchNodes: Int,
    maxFrameDeltaPt: Double
  ) {
    self.totalNodes = totalNodes
    self.validDiagnosticsNodes = validDiagnosticsNodes
    self.invalidDiagnosticsNodes = invalidDiagnosticsNodes
    self.mountedNodes = mountedNodes
    self.visibleNodes = visibleNodes
    self.backendFallbackNodes = backendFallbackNodes
    self.clippedByParentNodes = clippedByParentNodes
    self.clippedByScrollViewportNodes = clippedByScrollViewportNodes
    self.clippedBySelfOverflowNodes = clippedBySelfOverflowNodes
    self.overflowingNodes = overflowingNodes
    self.textControlNodes = textControlNodes
    self.fontFallbackNodes = fontFallbackNodes
    self.truncatedTextNodes = truncatedTextNodes
    self.secureTextNodes = secureTextNodes
    self.geometryMismatchNodes = geometryMismatchNodes
    self.maxFrameDeltaPt = maxFrameDeltaPt
  }
}

/// Validation errors for `ControlDiagnosticsReport`.
public enum ControlDiagnosticsValidationError: Error, Equatable, Sendable {
  case unsupportedSchema(Int)
  case invalidBackendName(String)
  case invalidFeatureSupportValue(feature: String, value: String)
  case duplicateNodeID(UInt32)
  case secureGeometryExposed(nodeID: UInt32)
  case summaryMismatch(field: String)
}

/// Cross-platform decoder, validator, and query helper for `*-diagnostics.json` reports
/// generated by `DesktopShapeProbe` / `NativeAPIViewBackend.captureControlDiagnostics`.
public struct ControlDiagnosticsReport: Codable, Equatable, Hashable, Sendable {
  public static let currentSchemaVersion = 1
  public static let geometryMismatchThresholdPt = 0.5
  public static let validBackends: Set<String> = ["native", "winUi3"]
  public static let validFeatureSupportValues: Set<String> = [
    "unknown", "native", "approximate", "storedOnly", "unavailable",
  ]

  public let schemaVersion: Int
  public let host: ControlHostDiagnostics
  public let summary: ControlDiagnosticsSummary
  public let nodes: [ControlNodeDiagnostics]

  public init(
    schemaVersion: Int = ControlDiagnosticsReport.currentSchemaVersion,
    host: ControlHostDiagnostics,
    summary: ControlDiagnosticsSummary,
    nodes: [ControlNodeDiagnostics]
  ) {
    self.schemaVersion = schemaVersion
    self.host = host
    self.summary = summary
    self.nodes = nodes
  }

  public static func decode(from data: Data) throws -> ControlDiagnosticsReport {
    try JSONDecoder().decode(ControlDiagnosticsReport.self, from: data)
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted {
      formatting.insert(.prettyPrinted)
    }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }

  public static func recomputeSummary(
    for nodes: [ControlNodeDiagnostics]
  ) -> ControlDiagnosticsSummary {
    var validNodes = 0
    var invalidNodes = 0
    var mountedNodes = 0
    var visibleNodes = 0
    var backendFallbackNodes = 0
    var clippedByParentNodes = 0
    var clippedByScrollViewportNodes = 0
    var clippedBySelfOverflowNodes = 0
    var overflowingNodes = 0
    var textControlNodes = 0
    var fontFallbackNodes = 0
    var truncatedTextNodes = 0
    var secureTextNodes = 0
    var geometryMismatchNodes = 0
    var maxFrameDeltaPt = 0.0

    for node in nodes {
      if node.valid { validNodes += 1 } else { invalidNodes += 1 }
      if node.mounted { mountedNodes += 1 }
      if node.isVisible { visibleNodes += 1 }
      if node.backendFellBack { backendFallbackNodes += 1 }
      if node.clipping.clippedByParent { clippedByParentNodes += 1 }
      if node.clipping.clippedByScrollViewport { clippedByScrollViewportNodes += 1 }
      if node.clipping.clippedBySelfOverflow { clippedBySelfOverflowNodes += 1 }
      if node.clipping.hasContentOverflow
        || node.clipping.overflowsHorizontally
        || node.clipping.overflowsVertically
      {
        overflowingNodes += 1
      }
      if let text = node.text {
        if text.isTextControl { textControlNodes += 1 }
        if text.isSecure { secureTextNodes += 1 }
        if text.isFontFallback == true || text.fontMetrics?.isFallback == true {
          fontFallbackNodes += 1
        }
        if text.isTruncated == true { truncatedTextNodes += 1 }
      }
      if let delta = node.frameDelta, delta.maxAbsDeltaPt.isFinite {
        maxFrameDeltaPt = max(maxFrameDeltaPt, delta.maxAbsDeltaPt)
        if delta.maxAbsDeltaPt > geometryMismatchThresholdPt {
          geometryMismatchNodes += 1
        }
      }
    }

    return ControlDiagnosticsSummary(
      totalNodes: nodes.count,
      validDiagnosticsNodes: validNodes,
      invalidDiagnosticsNodes: invalidNodes,
      mountedNodes: mountedNodes,
      visibleNodes: visibleNodes,
      backendFallbackNodes: backendFallbackNodes,
      clippedByParentNodes: clippedByParentNodes,
      clippedByScrollViewportNodes: clippedByScrollViewportNodes,
      clippedBySelfOverflowNodes: clippedBySelfOverflowNodes,
      overflowingNodes: overflowingNodes,
      textControlNodes: textControlNodes,
      fontFallbackNodes: fontFallbackNodes,
      truncatedTextNodes: truncatedTextNodes,
      secureTextNodes: secureTextNodes,
      geometryMismatchNodes: geometryMismatchNodes,
      maxFrameDeltaPt: maxFrameDeltaPt
    )
  }

  /// Validates schema version, backend identifiers, capability values, secure-field
  /// redaction, unique node IDs, and exact summary consistency.
  public func validate() throws {
    guard schemaVersion == Self.currentSchemaVersion else {
      throw ControlDiagnosticsValidationError.unsupportedSchema(schemaVersion)
    }
    for backend in [host.requestedBackend, host.actualBackend] {
      guard Self.validBackends.contains(backend) else {
        throw ControlDiagnosticsValidationError.invalidBackendName(backend)
      }
    }
    for (feature, value) in host.viewFeatureSupport {
      guard Self.validFeatureSupportValues.contains(value) else {
        throw ControlDiagnosticsValidationError.invalidFeatureSupportValue(
          feature: feature, value: value)
      }
    }
    for (feature, value) in host.backendFeatureSupport {
      guard Self.validFeatureSupportValues.contains(value) else {
        throw ControlDiagnosticsValidationError.invalidFeatureSupportValue(
          feature: feature, value: value)
      }
    }

    var seenNodeIDs = Set<UInt32>()
    seenNodeIDs.reserveCapacity(nodes.count)
    for node in nodes {
      guard seenNodeIDs.insert(node.nodeID).inserted else {
        throw ControlDiagnosticsValidationError.duplicateNodeID(node.nodeID)
      }
      for backend in [node.requestedBackend, node.actualBackend] {
        guard Self.validBackends.contains(backend) else {
          throw ControlDiagnosticsValidationError.invalidBackendName(backend)
        }
      }
      for (feature, value) in node.featureSupport {
        guard Self.validFeatureSupportValues.contains(value) else {
          throw ControlDiagnosticsValidationError.invalidFeatureSupportValue(
            feature: feature, value: value)
        }
      }
      if node.text?.hasSensitiveGeometryLeaked == true {
        throw ControlDiagnosticsValidationError.secureGeometryExposed(nodeID: node.nodeID)
      }
    }

    let expected = Self.recomputeSummary(for: nodes)
    guard summary.totalNodes == expected.totalNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "totalNodes")
    }
    guard summary.validDiagnosticsNodes == expected.validDiagnosticsNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "validDiagnosticsNodes")
    }
    guard summary.invalidDiagnosticsNodes == expected.invalidDiagnosticsNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "invalidDiagnosticsNodes")
    }
    guard summary.mountedNodes == expected.mountedNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "mountedNodes")
    }
    guard summary.visibleNodes == expected.visibleNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "visibleNodes")
    }
    guard summary.backendFallbackNodes == expected.backendFallbackNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "backendFallbackNodes")
    }
    guard summary.clippedByParentNodes == expected.clippedByParentNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "clippedByParentNodes")
    }
    guard summary.clippedByScrollViewportNodes == expected.clippedByScrollViewportNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "clippedByScrollViewportNodes")
    }
    guard summary.clippedBySelfOverflowNodes == expected.clippedBySelfOverflowNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "clippedBySelfOverflowNodes")
    }
    guard summary.overflowingNodes == expected.overflowingNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "overflowingNodes")
    }
    guard summary.textControlNodes == expected.textControlNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "textControlNodes")
    }
    guard summary.fontFallbackNodes == expected.fontFallbackNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "fontFallbackNodes")
    }
    guard summary.truncatedTextNodes == expected.truncatedTextNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "truncatedTextNodes")
    }
    guard summary.secureTextNodes == expected.secureTextNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "secureTextNodes")
    }
    guard summary.geometryMismatchNodes == expected.geometryMismatchNodes else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "geometryMismatchNodes")
    }
    guard abs(summary.maxFrameDeltaPt - expected.maxFrameDeltaPt) <= 1e-6 else {
      throw ControlDiagnosticsValidationError.summaryMismatch(field: "maxFrameDeltaPt")
    }
  }

  public var clippedNodes: [ControlNodeDiagnostics] {
    nodes.filter { $0.clipping.hasAnyClipping }
  }

  public var fontFallbackNodes: [ControlNodeDiagnostics] {
    nodes.filter { $0.text?.isFontFallback == true || $0.text?.fontMetrics?.isFallback == true }
  }

  public var backendFallbackNodes: [ControlNodeDiagnostics] {
    nodes.filter(\.backendFellBack)
  }
}
