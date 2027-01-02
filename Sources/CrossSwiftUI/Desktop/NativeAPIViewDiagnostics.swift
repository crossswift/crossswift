#if !os(macOS)
  #if canImport(FoundationEssentials) && !canImport(Darwin)
    import FoundationEssentials
  #else
    import Foundation
  #endif
  import CrossSwiftUIRuntime
  import NativeAPI

  // MARK: - Serializable Control-Level Diagnostics Schema

  /// Logical-point rectangle emitted in control-level diagnostics.
  public struct NativeAPIDiagnosticRect: Codable, Equatable, Hashable, Sendable {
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

    init?(native rect: NativeAPI.Rectangle) {
      guard rect.x.isFinite, rect.y.isFinite, rect.width.isFinite, rect.height.isFinite else {
        return nil
      }
      self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    init?(runtime rect: CrossSwiftUIRuntime.Rect) {
      guard rect.origin.x.isFinite, rect.origin.y.isFinite,
        rect.width.isFinite, rect.height.isFinite
      else {
        return nil
      }
      self.init(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }
  }

  /// Logical-point size emitted in control-level diagnostics.
  public struct NativeAPIDiagnosticSize: Codable, Equatable, Hashable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
      self.width = width
      self.height = height
    }

    init?(native size: NativeAPI.Size) {
      guard size.width.isFinite, size.height.isFinite, size.width >= 0, size.height >= 0 else {
        return nil
      }
      self.init(width: size.width, height: size.height)
    }
  }

  /// Logical-point edge insets emitted in control-level diagnostics.
  public struct NativeAPIDiagnosticEdgeInsets: Codable, Equatable, Hashable, Sendable {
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

    init?(native insets: NativeAPI.EdgeInsets) {
      guard insets.top.isFinite, insets.right.isFinite,
        insets.bottom.isFinite, insets.left.isFinite
      else {
        return nil
      }
      self.init(top: insets.top, right: insets.right, bottom: insets.bottom, left: insets.left)
    }
  }

  /// Signed delta between a node's actual native frame and Layer-3 logical frame (`actual - logical`).
  public struct NativeAPIDiagnosticFrameDelta: Codable, Equatable, Hashable, Sendable {
    public let dx: Double
    public let dy: Double
    public let dWidth: Double
    public let dHeight: Double
    public let maxAbsDeltaPt: Double

    public init(logical: NativeAPIDiagnosticRect, actual: NativeAPIDiagnosticRect) {
      let dx = actual.x - logical.x
      let dy = actual.y - logical.y
      let dWidth = actual.width - logical.width
      let dHeight = actual.height - logical.height
      self.dx = dx
      self.dy = dy
      self.dWidth = dWidth
      self.dHeight = dHeight
      self.maxAbsDeltaPt = max(max(abs(dx), abs(dy)), max(abs(dWidth), abs(dHeight)))
    }
  }

  /// Per-node clipping and overflow attribution derived from `NativeAPI.ViewDiagnostics`.
  public struct NativeAPIDiagnosticClipping: Codable, Equatable, Hashable, Sendable {
    public let clippedByParent: Bool
    public let parentClipBoundsInRoot: NativeAPIDiagnosticRect?
    public let insideScrollViewport: Bool
    public let scrollViewportDepth: Int
    public let clippedByScrollViewport: Bool
    public let scrollViewportBoundsInRoot: NativeAPIDiagnosticRect?
    public let hasContentOverflow: Bool
    public let clippedBySelfOverflow: Bool
    public let overflowsHorizontally: Bool
    public let overflowsVertically: Bool

    public init(
      clippedByParent: Bool,
      parentClipBoundsInRoot: NativeAPIDiagnosticRect?,
      insideScrollViewport: Bool,
      scrollViewportDepth: Int,
      clippedByScrollViewport: Bool,
      scrollViewportBoundsInRoot: NativeAPIDiagnosticRect?,
      hasContentOverflow: Bool,
      clippedBySelfOverflow: Bool,
      overflowsHorizontally: Bool,
      overflowsVertically: Bool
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
  }

  /// Resolved font typography metrics from `NativeAPI.View.measureFontMetrics(_:)`.
  public struct NativeAPIDiagnosticFontMetrics: Codable, Equatable, Hashable, Sendable {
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

  /// Non-sensitive text, baseline, ink-bounds, truncation, and font-resolution diagnostics
  /// for a text-bearing control. Raw text content and secure input values are never recorded.
  public struct NativeAPIDiagnosticText: Codable, Equatable, Hashable, Sendable {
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
    public let inkBounds: NativeAPIDiagnosticRect?
    public let layoutBounds: NativeAPIDiagnosticRect?
    public let isTruncated: Bool?
    public let labelContentInsets: NativeAPIDiagnosticEdgeInsets?
    public let labelClipMargins: NativeAPIDiagnosticEdgeInsets?
    public let fontMetrics: NativeAPIDiagnosticFontMetrics?

    public init(
      isTextControl: Bool,
      available: Bool,
      isSecure: Bool,
      hasTextRuns: Bool,
      lineLimit: Int?,
      requestedFontFamily: String?,
      requestedFontSize: Double?,
      requestedFontWeight: Int?,
      requestedFontItalic: Bool?,
      actualFontFamily: String?,
      isFontFallback: Bool?,
      actualFontWeight: Int?,
      actualFontSize: Double?,
      lineCount: Int?,
      firstBaseline: Double?,
      lastBaseline: Double?,
      inkBounds: NativeAPIDiagnosticRect?,
      layoutBounds: NativeAPIDiagnosticRect?,
      isTruncated: Bool?,
      labelContentInsets: NativeAPIDiagnosticEdgeInsets?,
      labelClipMargins: NativeAPIDiagnosticEdgeInsets?,
      fontMetrics: NativeAPIDiagnosticFontMetrics?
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
  }

  /// Complete per-node control-level diagnostic snapshot for one mounted retained node.
  public struct NativeAPINodeDiagnostics: Codable, Equatable, Hashable, Sendable {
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
    public let logicalFrame: NativeAPIDiagnosticRect?
    public let requestedFrame: NativeAPIDiagnosticRect?
    public let actualFrame: NativeAPIDiagnosticRect?
    public let frameDelta: NativeAPIDiagnosticFrameDelta?
    public let boundsInRoot: NativeAPIDiagnosticRect?
    public let visibleBoundsInRoot: NativeAPIDiagnosticRect?
    public let screenBounds: NativeAPIDiagnosticRect?
    public let visibleScreenBounds: NativeAPIDiagnosticRect?
    public let intrinsicSize: NativeAPIDiagnosticSize?
    public let clipping: NativeAPIDiagnosticClipping
    public let text: NativeAPIDiagnosticText?
    public let featureSupport: [String: String]

    public init(
      nodeID: UInt32,
      parentID: UInt32?,
      depth: Int,
      childCount: Int,
      kind: String,
      nativeViewID: UInt32,
      valid: Bool,
      mounted: Bool,
      isVisible: Bool,
      isEnabled: Bool,
      isClipToBounds: Bool,
      cornerRadius: Double,
      opacity: Double,
      requestedBackend: String,
      actualBackend: String,
      backendFellBack: Bool,
      backendName: String?,
      windowScaleFactor: Double?,
      logicalFrame: NativeAPIDiagnosticRect?,
      requestedFrame: NativeAPIDiagnosticRect?,
      actualFrame: NativeAPIDiagnosticRect?,
      frameDelta: NativeAPIDiagnosticFrameDelta?,
      boundsInRoot: NativeAPIDiagnosticRect?,
      visibleBoundsInRoot: NativeAPIDiagnosticRect?,
      screenBounds: NativeAPIDiagnosticRect?,
      visibleScreenBounds: NativeAPIDiagnosticRect?,
      intrinsicSize: NativeAPIDiagnosticSize?,
      clipping: NativeAPIDiagnosticClipping,
      text: NativeAPIDiagnosticText?,
      featureSupport: [String: String]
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
  public struct NativeAPIHostDiagnostics: Codable, Equatable, Hashable, Sendable {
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
    public let boundsInRoot: NativeAPIDiagnosticRect?
    public let visibleBoundsInRoot: NativeAPIDiagnosticRect?
    public let screenBounds: NativeAPIDiagnosticRect?
    public let viewFeatureSupport: [String: String]
    public let backendFeatureSupport: [String: String]

    public init(
      requestedBackend: String,
      actualBackend: String,
      backendFellBack: Bool,
      backendName: String?,
      diagnosticsValid: Bool,
      mounted: Bool,
      isVisible: Bool,
      windowScaleFactor: Double?,
      hostWindowFocused: Bool,
      hostWindowIsKey: Bool?,
      boundsInRoot: NativeAPIDiagnosticRect?,
      visibleBoundsInRoot: NativeAPIDiagnosticRect?,
      screenBounds: NativeAPIDiagnosticRect?,
      viewFeatureSupport: [String: String],
      backendFeatureSupport: [String: String]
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

  /// Aggregate counts across all nodes in a `NativeAPIControlDiagnosticsReport`.
  public struct NativeAPIControlDiagnosticsSummary: Codable, Equatable, Hashable, Sendable {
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

  /// Full read-only control-level diagnostics report for a mounted desktop scene.
  public struct NativeAPIControlDiagnosticsReport: Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    public static let geometryMismatchThresholdPt = 0.5

    public let schemaVersion: Int
    public let host: NativeAPIHostDiagnostics
    public let summary: NativeAPIControlDiagnosticsSummary
    public let nodes: [NativeAPINodeDiagnostics]

    public init(
      schemaVersion: Int = NativeAPIControlDiagnosticsReport.currentSchemaVersion,
      host: NativeAPIHostDiagnostics,
      summary: NativeAPIControlDiagnosticsSummary,
      nodes: [NativeAPINodeDiagnostics]
    ) {
      self.schemaVersion = schemaVersion
      self.host = host
      self.summary = summary
      self.nodes = nodes
    }

    #if canImport(FoundationEssentials) && !canImport(Darwin)
      public func jsonData(prettyPrinted: Bool = true) throws -> FoundationEssentials.Data {
        let encoder = FoundationEssentials.JSONEncoder()
        var formatting: FoundationEssentials.JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if prettyPrinted {
          formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        return try encoder.encode(self)
      }
    #else
      public func jsonData(prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if prettyPrinted {
          formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        return try encoder.encode(self)
      }
    #endif
  }

  // MARK: - Injectable Diagnostic Source Protocol

  /// Minimal read-only projection over `NativeAPI.View` so per-node diagnostics
  /// extraction can be unit-tested deterministically without creating an OS window.
  internal protocol DesktopDiagnosticViewSource: AnyObject {
    var diagnosticViewID: NativeAPI.ViewId { get }
    var diagnosticBackend: NativeAPI.ViewBackend { get }
    var diagnosticSnapshot: NativeAPI.ViewDiagnostics { get }
    var diagnosticIsEnabled: Bool { get }
    var diagnosticIsClipToBounds: Bool { get }
    var diagnosticCornerRadius: Double { get }
    var diagnosticOpacity: Double { get }
    var diagnosticIntrinsicSize: NativeAPI.Size { get }
    var diagnosticLabelTextLayoutMetrics: NativeAPI.TextLayoutMetrics? { get }
    func diagnosticFeatureSupport(_ feature: NativeAPI.ViewFeature) -> NativeAPI.ViewFeatureSupport
  }

  extension NativeAPI.View: DesktopDiagnosticViewSource {
    internal var diagnosticViewID: NativeAPI.ViewId { id }
    internal var diagnosticBackend: NativeAPI.ViewBackend { backend }
    internal var diagnosticSnapshot: NativeAPI.ViewDiagnostics { diagnostics }
    internal var diagnosticIsEnabled: Bool { isEnabled }
    internal var diagnosticIsClipToBounds: Bool { isClipToBounds }
    internal var diagnosticCornerRadius: Double { cornerRadius }
    internal var diagnosticOpacity: Double { opacity }
    internal var diagnosticIntrinsicSize: NativeAPI.Size { intrinsicSize }
    internal var diagnosticLabelTextLayoutMetrics: NativeAPI.TextLayoutMetrics? {
      (self as? NativeAPI.Label)?.textLayoutMetrics
    }
    internal func diagnosticFeatureSupport(
      _ feature: NativeAPI.ViewFeature
    ) -> NativeAPI.ViewFeatureSupport {
      getFeatureSupport(feature)
    }
  }

  // MARK: - Pure Diagnostics Extraction Engine

  /// Read-only extractor translating live `NativeAPI.View.diagnostics`,
  /// `NativeAPI.Label.textLayoutMetrics`, `NativeAPI.View.measureFontMetrics`, and
  /// `NativeAPI.ViewFeature` capability queries into `NativeAPIControlDiagnosticsReport`.
  public enum NativeAPIViewDiagnostics {
    public static let allFeatures: [NativeAPI.ViewFeature] = [
      .fixedLineHeight,
      .textTruncation,
      .fontWeightResolution,
      .roundedCornerClipping,
      .antialiasing,
      .partialCapture,
      .frameNotification,
    ]

    public static func backendName(_ backend: NativeAPI.ViewBackend) -> String {
      switch backend {
      case .native: return "native"
      case .winUi3: return "winUi3"
      }
    }

    public static func featureName(_ feature: NativeAPI.ViewFeature) -> String {
      switch feature {
      case .fixedLineHeight: return "fixedLineHeight"
      case .textTruncation: return "textTruncation"
      case .fontWeightResolution: return "fontWeightResolution"
      case .roundedCornerClipping: return "roundedCornerClipping"
      case .antialiasing: return "antialiasing"
      case .partialCapture: return "partialCapture"
      case .frameNotification: return "frameNotification"
      }
    }

    public static func featureSupportName(_ support: NativeAPI.ViewFeatureSupport) -> String {
      switch support {
      case .unknown: return "unknown"
      case .native: return "native"
      case .approximate: return "approximate"
      case .storedOnly: return "storedOnly"
      case .unavailable: return "unavailable"
      }
    }

    public static func featureSupportMap(for view: NativeAPI.View) -> [String: String] {
      var map: [String: String] = [:]
      map.reserveCapacity(allFeatures.count)
      for feature in allFeatures {
        map[featureName(feature)] = featureSupportName(view.getFeatureSupport(feature))
      }
      return map
    }

    public static func backendFeatureSupportMap(
      for backend: NativeAPI.ViewBackend
    ) -> [String: String] {
      var map: [String: String] = [:]
      map.reserveCapacity(allFeatures.count)
      for feature in allFeatures {
        map[featureName(feature)] = featureSupportName(
          NativeAPI.View.getBackendFeatureSupport(backend, feature: feature)
        )
      }
      return map
    }

    private struct FontMetricsCacheKey: Hashable {
      let family: String
      let sizeMilli: Int
      let weight: Int
      let italic: Bool
    }

    internal struct NodeExtractionInput {
      let nodeID: NativeNodeID
      let parentID: NativeNodeID?
      let depth: Int
      let childCount: Int
      let kind: NativeNodeKind
      let props: NativeNodeProps?
      let logicalFrame: CrossSwiftUIRuntime.Rect?
      let view: any DesktopDiagnosticViewSource
      var hasTruncatedDisplayText = false
    }

    @MainActor
    internal static func buildReport(
      hostView: any DesktopDiagnosticViewSource,
      hostWindowFocused: Bool,
      hostWindowIsKey: Bool?,
      windowScaleFactor: Double?,
      nodes: [NodeExtractionInput],
      backendFeatureSupportProvider: (NativeAPI.ViewBackend, NativeAPI.ViewFeature)
        -> NativeAPI.ViewFeatureSupport = { backend, feature in
          NativeAPI.View.getBackendFeatureSupport(backend, feature: feature)
        },
      fontMetricsProvider: (NativeAPI.FontMetricsOptions) -> NativeAPI.FontMetrics = { options in
        NativeAPI.View.measureFontMetrics(options)
      }
    ) -> NativeAPIControlDiagnosticsReport {
      let hostDiag = hostView.diagnosticSnapshot
      let actualHostBackend = hostDiag.valid ? hostDiag.actualBackend : hostView.diagnosticBackend
      let requestedHostBackend = hostDiag.valid ? hostDiag.requestedBackend : actualHostBackend

      var hostViewSupport: [String: String] = [:]
      var hostBackendSupport: [String: String] = [:]
      hostViewSupport.reserveCapacity(allFeatures.count)
      hostBackendSupport.reserveCapacity(allFeatures.count)
      for feature in allFeatures {
        let key = featureName(feature)
        hostViewSupport[key] = featureSupportName(hostView.diagnosticFeatureSupport(feature))
        hostBackendSupport[key] = featureSupportName(
          backendFeatureSupportProvider(actualHostBackend, feature)
        )
      }

      let resolvedHostScale =
        positiveFinite(hostDiag.hasWindowScaleFactor ? hostDiag.windowScaleFactor : nil)
        ?? positiveFinite(windowScaleFactor)

      let host = NativeAPIHostDiagnostics(
        requestedBackend: backendName(requestedHostBackend),
        actualBackend: backendName(actualHostBackend),
        backendFellBack: hostDiag.backendFellBack || requestedHostBackend != actualHostBackend,
        backendName: normalizedString(hostDiag.backendName),
        diagnosticsValid: hostDiag.valid,
        mounted: hostDiag.mounted,
        isVisible: hostDiag.isVisible,
        windowScaleFactor: resolvedHostScale,
        hostWindowFocused: hostWindowFocused,
        hostWindowIsKey: hostWindowIsKey,
        boundsInRoot: hostDiag.hasBoundsInRoot ? NativeAPIDiagnosticRect(native: hostDiag.boundsInRoot) : nil,
        visibleBoundsInRoot: hostDiag.hasVisibleBounds
          ? NativeAPIDiagnosticRect(native: hostDiag.visibleBoundsInRoot)
          : nil,
        screenBounds: hostDiag.hasScreenBounds ? NativeAPIDiagnosticRect(native: hostDiag.screenBounds) : nil,
        viewFeatureSupport: hostViewSupport,
        backendFeatureSupport: hostBackendSupport
      )

      var fontMetricsCache: [FontMetricsCacheKey: NativeAPIDiagnosticFontMetrics?] = [:]
      var extractedNodes: [NativeAPINodeDiagnostics] = []
      extractedNodes.reserveCapacity(nodes.count)

      for input in nodes {
        let node = extractNode(
          input,
          fontMetricsCache: &fontMetricsCache,
          fontMetricsProvider: fontMetricsProvider
        )
        extractedNodes.append(node)
      }

      let summary = summarize(nodes: extractedNodes)
      return NativeAPIControlDiagnosticsReport(
        schemaVersion: NativeAPIControlDiagnosticsReport.currentSchemaVersion,
        host: host,
        summary: summary,
        nodes: extractedNodes
      )
    }

    @MainActor
    private static func extractNode(
      _ input: NodeExtractionInput,
      fontMetricsCache: inout [FontMetricsCacheKey: NativeAPIDiagnosticFontMetrics?],
      fontMetricsProvider: (NativeAPI.FontMetricsOptions) -> NativeAPI.FontMetrics
    ) -> NativeAPINodeDiagnostics {
      let view = input.view
      let diag = view.diagnosticSnapshot
      let actualBackend = diag.valid ? diag.actualBackend : view.diagnosticBackend
      let requestedBackend = diag.valid ? diag.requestedBackend : actualBackend

      let logicalRect = input.logicalFrame.flatMap(NativeAPIDiagnosticRect.init(runtime:))
      let requestedRect = diag.hasRequestedFrame ? NativeAPIDiagnosticRect(native: diag.requestedFrame) : nil
      let actualRect = diag.hasActualFrame ? NativeAPIDiagnosticRect(native: diag.actualFrame) : nil
      let delta: NativeAPIDiagnosticFrameDelta?
      if let logicalRect, let actualRect {
        delta = NativeAPIDiagnosticFrameDelta(logical: logicalRect, actual: actualRect)
      } else {
        delta = nil
      }

      let clipping = NativeAPIDiagnosticClipping(
        clippedByParent: diag.clippedByParent,
        parentClipBoundsInRoot: diag.hasParentClipBounds
          ? NativeAPIDiagnosticRect(native: diag.parentClipBoundsInRoot)
          : nil,
        insideScrollViewport: diag.insideScrollViewport,
        scrollViewportDepth: Int(diag.scrollViewportDepth),
        clippedByScrollViewport: diag.clippedByScrollViewport,
        scrollViewportBoundsInRoot: diag.hasScrollViewportBounds
          ? NativeAPIDiagnosticRect(native: diag.scrollViewportBoundsInRoot)
          : nil,
        hasContentOverflow: diag.hasContentOverflow,
        clippedBySelfOverflow: diag.clippedBySelfOverflow,
        overflowsHorizontally: diag.overflowsHorizontally,
        overflowsVertically: diag.overflowsVertically
      )

      var supportMap: [String: String] = [:]
      supportMap.reserveCapacity(allFeatures.count)
      for feature in allFeatures {
        supportMap[featureName(feature)] = featureSupportName(view.diagnosticFeatureSupport(feature))
      }

      let isTextKind = input.kind == .text || input.kind == .button || input.kind == .textField
      let textDiag: NativeAPIDiagnosticText?
      if diag.text.isTextControl || isTextKind {
        textDiag = extractTextDiagnostics(
          nativeText: diag.text,
          hasTruncatedDisplayText: input.hasTruncatedDisplayText,
          kind: input.kind,
          props: input.props,
          view: view,
          fontMetricsCache: &fontMetricsCache,
          fontMetricsProvider: fontMetricsProvider
        )
      } else {
        textDiag = nil
      }

      let cornerRadius = view.diagnosticCornerRadius
      let opacity = view.diagnosticOpacity
      return NativeAPINodeDiagnostics(
        nodeID: input.nodeID.rawValue,
        parentID: input.parentID?.rawValue,
        depth: input.depth,
        childCount: input.childCount,
        kind: input.kind.description,
        nativeViewID: diag.valid ? diag.viewId : view.diagnosticViewID,
        valid: diag.valid,
        mounted: diag.mounted,
        isVisible: diag.isVisible,
        isEnabled: view.diagnosticIsEnabled,
        isClipToBounds: view.diagnosticIsClipToBounds,
        cornerRadius: cornerRadius.isFinite ? cornerRadius : 0,
        opacity: opacity.isFinite ? opacity : 1,
        requestedBackend: backendName(requestedBackend),
        actualBackend: backendName(actualBackend),
        backendFellBack: diag.backendFellBack || requestedBackend != actualBackend,
        backendName: normalizedString(diag.backendName),
        windowScaleFactor: positiveFinite(diag.hasWindowScaleFactor ? diag.windowScaleFactor : nil),
        logicalFrame: logicalRect,
        requestedFrame: requestedRect,
        actualFrame: actualRect,
        frameDelta: delta,
        boundsInRoot: diag.hasBoundsInRoot ? NativeAPIDiagnosticRect(native: diag.boundsInRoot) : nil,
        visibleBoundsInRoot: diag.hasVisibleBounds
          ? NativeAPIDiagnosticRect(native: diag.visibleBoundsInRoot)
          : nil,
        screenBounds: diag.hasScreenBounds ? NativeAPIDiagnosticRect(native: diag.screenBounds) : nil,
        visibleScreenBounds: diag.hasVisibleScreenBounds
          ? NativeAPIDiagnosticRect(native: diag.visibleScreenBounds)
          : nil,
        intrinsicSize: NativeAPIDiagnosticSize(native: view.diagnosticIntrinsicSize),
        clipping: clipping,
        text: textDiag,
        featureSupport: supportMap
      )
    }

    @MainActor
    private static func extractTextDiagnostics(
      nativeText: NativeAPI.ViewTextDiagnostics,
      hasTruncatedDisplayText: Bool,
      kind: NativeNodeKind,
      props: NativeNodeProps?,
      view: any DesktopDiagnosticViewSource,
      fontMetricsCache: inout [FontMetricsCacheKey: NativeAPIDiagnosticFontMetrics?],
      fontMetricsProvider: (NativeAPI.FontMetricsOptions) -> NativeAPI.FontMetrics
    ) -> NativeAPIDiagnosticText {
      let isSecure = nativeText.isSecure || (props?.secure == true)
      let requestedFont = props?.font
      let requestedFamily =
        normalizedString(nativeText.requestedFontFamily)
        ?? requestedFont.flatMap { normalizedString($0.family) }
      let requestedSize = requestedFont.flatMap { positiveFinite(Double($0.size)) }
      let requestedWeight = requestedFont.map { Int($0.weight.value.rounded()) }
      let requestedItalic = requestedFont?.isItalic

      let actualFamily = nativeText.hasActualFontFamily
        ? normalizedString(nativeText.actualFontFamily)
        : nil
      let actualWeight = nativeText.hasActualFontWeight ? Int(nativeText.actualFontWeight) : nil
      let actualSize = nativeText.hasActualFontSize ? positiveFinite(nativeText.actualFontSize) : nil

      // Secure controls never export glyph/line/ink/baseline geometry or font-measurement probes.
      if isSecure {
        return NativeAPIDiagnosticText(
          isTextControl: nativeText.isTextControl || kind == .text || kind == .button || kind == .textField,
          available: nativeText.available,
          isSecure: true,
          hasTextRuns: !(props?.textRuns.isEmpty ?? true),
          lineLimit: props?.lineLimit,
          requestedFontFamily: requestedFamily,
          requestedFontSize: requestedSize,
          requestedFontWeight: requestedWeight,
          requestedFontItalic: requestedItalic,
          actualFontFamily: actualFamily,
          isFontFallback: nativeText.hasFontFallback ? nativeText.isFontFallback : nil,
          actualFontWeight: actualWeight,
          actualFontSize: actualSize,
          lineCount: nil,
          firstBaseline: nil,
          lastBaseline: nil,
          inkBounds: nil,
          layoutBounds: nil,
          isTruncated: nil,
          labelContentInsets: nil,
          labelClipMargins: nil,
          fontMetrics: nil
        )
      }

      let labelLayout: NativeAPI.TextLayoutMetrics?
      if kind == .text, let candidate = view.diagnosticLabelTextLayoutMetrics, candidate.valid {
        labelLayout = candidate
      } else {
        labelLayout = nil
      }

      let resolvedFontMetrics: NativeAPIDiagnosticFontMetrics?
      if let fontSize = requestedSize ?? actualSize {
        let weight = requestedWeight ?? actualWeight ?? 400
        let italic = requestedItalic ?? false
        let family = requestedFamily ?? ""
        let cacheKey = FontMetricsCacheKey(
          family: family,
          sizeMilli: Int((fontSize * 1000.0).rounded()),
          weight: weight,
          italic: italic
        )
        if let cached = fontMetricsCache[cacheKey] {
          resolvedFontMetrics = cached
        } else {
          let options = NativeAPI.FontMetricsOptions(
            fontFamily: family.isEmpty ? nil : family,
            fontSize: fontSize,
            fontWeight: CInt(weight),
            italic: italic
          )
          let measured = fontMetricsProvider(options)
          let converted = convertFontMetrics(measured)
          fontMetricsCache[cacheKey] = converted
          resolvedFontMetrics = converted
        }
      } else {
        resolvedFontMetrics = nil
      }

      let lineCount: Int? = nativeText.hasLineCount
        ? Int(nativeText.lineCount)
        : labelLayout.map { Int($0.lineCount) }
      let firstBaseline: Double? = nativeText.hasBaselines
        ? finite(nativeText.firstBaseline)
        : labelLayout.flatMap { finite($0.firstBaseline) }
      let lastBaseline: Double? = nativeText.hasBaselines
        ? finite(nativeText.lastBaseline)
        : labelLayout.flatMap { finite($0.lastBaseline) }
      let inkBounds: NativeAPIDiagnosticRect? = nativeText.hasInkBounds
        ? NativeAPIDiagnosticRect(native: nativeText.inkBounds)
        : labelLayout.flatMap { NativeAPIDiagnosticRect(native: $0.inkBounds) }
      let layoutBounds: NativeAPIDiagnosticRect? = nativeText.hasLayoutBounds
        ? NativeAPIDiagnosticRect(native: nativeText.layoutBounds)
        : labelLayout.flatMap { NativeAPIDiagnosticRect(native: $0.logicalBounds) }
      // A label can already contain an ellipsis before the native layout
      // runs. In that case the displayed string fits, but the source did not.
      let isTruncated: Bool? = hasTruncatedDisplayText
        ? true : (nativeText.hasTruncation ? nativeText.isTruncated : nil)
      let isFontFallback: Bool? = nativeText.hasFontFallback
        ? nativeText.isFontFallback
        : resolvedFontMetrics?.isFallback

      return NativeAPIDiagnosticText(
        isTextControl: nativeText.isTextControl || kind == .text || kind == .button || kind == .textField,
        available: nativeText.available || labelLayout != nil || resolvedFontMetrics != nil,
        isSecure: false,
        hasTextRuns: !(props?.textRuns.isEmpty ?? true),
        lineLimit: props?.lineLimit,
        requestedFontFamily: requestedFamily,
        requestedFontSize: requestedSize,
        requestedFontWeight: requestedWeight,
        requestedFontItalic: requestedItalic,
        actualFontFamily: actualFamily ?? resolvedFontMetrics?.resolvedFamily,
        isFontFallback: isFontFallback,
        actualFontWeight: actualWeight,
        actualFontSize: actualSize ?? resolvedFontMetrics?.fontSize,
        lineCount: lineCount,
        firstBaseline: firstBaseline,
        lastBaseline: lastBaseline,
        inkBounds: inkBounds,
        layoutBounds: layoutBounds,
        isTruncated: isTruncated,
        labelContentInsets: labelLayout.flatMap { NativeAPIDiagnosticEdgeInsets(native: $0.contentInsets) },
        labelClipMargins: labelLayout.flatMap { NativeAPIDiagnosticEdgeInsets(native: $0.clipMargins) },
        fontMetrics: resolvedFontMetrics
      )
    }

    private static func convertFontMetrics(
      _ metrics: NativeAPI.FontMetrics
    ) -> NativeAPIDiagnosticFontMetrics? {
      guard metrics.valid,
        metrics.fontSize.isFinite, metrics.fontSize > 0,
        metrics.ascent.isFinite, metrics.ascent >= 0,
        metrics.descent.isFinite, metrics.descent >= 0,
        metrics.leading.isFinite, metrics.leading >= 0,
        metrics.lineHeight.isFinite, metrics.lineHeight >= 0,
        metrics.capHeight.isFinite, metrics.capHeight >= 0,
        metrics.xHeight.isFinite, metrics.xHeight >= 0
      else {
        return nil
      }
      return NativeAPIDiagnosticFontMetrics(
        resolvedFamily: normalizedString(metrics.resolvedFamily),
        isFallback: metrics.isFallback,
        fontSize: metrics.fontSize,
        ascent: metrics.ascent,
        descent: metrics.descent,
        leading: metrics.leading,
        lineHeight: metrics.lineHeight,
        capHeight: metrics.capHeight,
        xHeight: metrics.xHeight
      )
    }

    public static func summarize(
      nodes: [NativeAPINodeDiagnostics]
    ) -> NativeAPIControlDiagnosticsSummary {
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
          if delta.maxAbsDeltaPt > NativeAPIControlDiagnosticsReport.geometryMismatchThresholdPt {
            geometryMismatchNodes += 1
          }
        }
      }

      return NativeAPIControlDiagnosticsSummary(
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

    private static func normalizedString(_ value: String?) -> String? {
      guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
        !trimmed.isEmpty
      else {
        return nil
      }
      return trimmed
    }

    private static func finite(_ value: Double?) -> Double? {
      guard let value, value.isFinite else { return nil }
      return value
    }

    private static func positiveFinite(_ value: Double?) -> Double? {
      guard let value, value.isFinite, value > 0 else { return nil }
      return value
    }
  }

  // MARK: - Isolated NativeAPIViewBackend Extension

  @MainActor
  extension NativeAPIViewBackend {
    /// Captures a read-only, deterministic control-level diagnostics report for the
    /// host content view and every live retained node mounted in this backend.
    ///
    /// Pass `orderedNodeIDs` (for example from `renderer.encodeTreeDelta(forceFull: true).upserts`)
    /// to preserve exact Layer-3 traversal order; any remaining live backend nodes are appended
    /// in ascending `NativeNodeID` order.
    public func captureControlDiagnostics(
      orderedNodeIDs: [NativeNodeID]? = nil
    ) -> NativeAPIControlDiagnosticsReport {
      let traversal = collectDiagnosticTraversalOrder(preferredIDs: orderedNodeIDs)
      var inputs: [NativeAPIViewDiagnostics.NodeExtractionInput] = []
      inputs.reserveCapacity(traversal.count)

      for (nodeID, depth) in traversal {
        guard let view = nativeView(for: nodeID) else { continue }
        let kind = diagnosticNodeKind(for: nodeID) ?? .container
        let props = diagnosticNodeProps(for: nodeID)
        let frame = diagnosticNodeFrame(for: nodeID)
        let parentID = diagnosticParentID(for: nodeID)
        let childCount = diagnosticChildOrder(for: nodeID).count
        inputs.append(
          NativeAPIViewDiagnostics.NodeExtractionInput(
            nodeID: nodeID,
            parentID: parentID,
            depth: depth,
            childCount: childCount,
            kind: kind,
            props: props,
            logicalFrame: frame,
            view: view,
            hasTruncatedDisplayText: hasTruncatedDisplayText(for: nodeID)
          )
        )
      }

      let window = diagnosticWindow
      let scale = window.scaleFactor
      let isKey: Bool? = NativeAPI.Window.isKeyWindowSupported() ? window.isKeyWindow : nil

      return NativeAPIViewDiagnostics.buildReport(
        hostView: diagnosticHostView,
        hostWindowFocused: window.isFocused,
        hostWindowIsKey: isKey,
        windowScaleFactor: scale.isFinite && scale > 0 ? scale : nil,
        nodes: inputs
      )
    }

    private func collectDiagnosticTraversalOrder(
      preferredIDs: [NativeNodeID]?
    ) -> [(NativeNodeID, Int)] {
      var visited = Set<NativeNodeID>()
      var ordered: [(NativeNodeID, Int)] = []

      func computeDepth(_ id: NativeNodeID) -> Int {
        var depth = 0
        var current = diagnosticParentID(for: id)
        var guardSteps = 0
        while let parent = current, guardSteps < 256 {
          depth += 1
          current = diagnosticParentID(for: parent)
          guardSteps += 1
        }
        return depth
      }

      if let preferredIDs {
        ordered.reserveCapacity(preferredIDs.count)
        for id in preferredIDs where visited.insert(id).inserted {
          ordered.append((id, computeDepth(id)))
        }
      } else {
        func visitTree(_ id: NativeNodeID, depth: Int) {
          guard depth < 256, visited.insert(id).inserted else { return }
          ordered.append((id, depth))
          for child in diagnosticChildOrder(for: id) {
            visitTree(child, depth: depth + 1)
          }
        }
        if let rootID = diagnosticRootNodeID {
          visitTree(rootID, depth: 0)
        }
        for overlayID in diagnosticOverlayRootIDs.sorted() {
          visitTree(overlayID, depth: 0)
        }
      }

      let remaining = diagnosticAllNodeIDs
        .filter { !visited.contains($0) }
        .sorted()
      for id in remaining where visited.insert(id).inserted {
        ordered.append((id, computeDepth(id)))
      }
      return ordered
    }
  }
#endif
