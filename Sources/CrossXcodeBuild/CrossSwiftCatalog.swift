import Foundation

/// Single source of truth for CrossSwift's published modules, platform module
/// allowlists, HarmonyOS desktop shim build order, and pinned toolchain/dependency
/// versions. Parity against `Package.swift` is enforced by `ArchitectureGovernanceTests`.
public enum CrossSwiftCatalog {
  public static let javaScriptKitRepositoryURL = "https://github.com/swiftwasm/JavaScriptKit.git"
  public static let javaScriptKitVersion = "0.63.0"
  public static let javaScriptKitPackageDeclaration =
    ".package(url: \"\(javaScriptKitRepositoryURL)\", exact: \"\(javaScriptKitVersion)\")"

  public static let defaultSwiftToolchainVersion = "6.4.2"
  public static let defaultStackSizeBytes = 16_777_216

  /// Ordered public desktop products exported by CrossSwift (`Package.swift`
  /// `desktopProducts` + `SQLite3`) that an Xcode project may import.
  public static let orderedDesktopModules: [String] = [
    "SwiftUI",
    "CrossSwiftUI",
    "AppKit",
    "UIKit",
    "QuartzCore",
    "CrossFoundation",
    "CoreFoundation",
    "Darwin",
    "ApplicationServices",
    "ServiceManagement",
    "Security",
    "CloudKit",
    "EventKit",
    "AVFoundation",
    "AVKit",
    "CoreAudio",
    "AudioToolbox",
    "CoreMedia",
    "CoreServices",
    "CoreText",
    "ImageIO",
    "ColorSync",
    "PDFKit",
    "QuickLookUI",
    "QuickLookThumbnailing",
    "Network",
    "SystemConfiguration",
    "AuthenticationServices",
    "JavaScriptCore",
    "IOKit",
    "Compression",
    "System",
    "AppleArchive",
    "Accelerate",
    "notify",
    "CommonCrypto",
    "FoundationModels",
    "NaturalLanguage",
    "Translation",
    "Cocoa",
    "Sparkle",
    "Vision",
    "StoreKit",
    "UserNotifications",
    "AppIntents",
    "SwiftData",
    "Combine",
    "CoreGraphics",
    "Carbon",
    "CryptoKit",
    "OSLog",
    "os",
    "UniformTypeIdentifiers",
    "SQLite3",
  ]

  public static let desktopModules: Set<String> = Set(orderedDesktopModules)

  /// Desktop modules excluded from automatic third-party SwiftPM package adaptation:
  /// POSIX/cross-platform modules packages already guard with `#if canImport(...)`,
  /// plus internal CrossSwift runtime glue.
  public static let implicitAppleAdapterExclusions: Set<String> = [
    "CrossFoundation",
    "CrossSwiftUI",
    "Darwin",
    "SQLite3",
    "System",
    "notify",
  ]

  /// Modules provided by CrossSwift that unmodified Apple SwiftPM packages import
  /// implicitly from the Apple SDK.
  public static let adapterProvidedModules: Set<String> =
    desktopModules.subtracting(implicitAppleAdapterExclusions)

  /// Modules available in the `CROSS_SWIFTUI_WEB=1` SwiftPM build graph.
  public static let wasmAllowedModules: Set<String> = [
    "SwiftUI",
    "CrossSwiftUIRuntime",
    "Combine",
    "OSLog",
    "os",
    "CoreText",
    "AppKit",
  ]

  /// Modules available in the mobile SwiftPM graphs (Android and non-desktop HarmonyOS).
  public static let mobileAllowedModules: Set<String> = [
    "SwiftUI",
    "CrossSwiftUIRuntime",
  ]

  /// Modules whose import indicates an Xcode project requires desktop compatibility
  /// shims when cross-compiling for HarmonyOS.
  public static let desktopIndicatorModules: Set<String> =
    desktopModules.subtracting(["SwiftUI"]).union(["CrossAppKit", "CrossUIKit"])

  public static func allowedModules(
    for platform: TargetPlatform,
    forPackageAdaptation: Bool = false
  ) -> Set<String> {
    switch platform {
    case .wasm:
      return wasmAllowedModules
    case .android, .harmonyos:
      return mobileAllowedModules
    case .windows, .linux:
      return forPackageAdaptation ? adapterProvidedModules : desktopModules
    }
  }

  public struct HarmonySwiftShimSpec: Sendable, Equatable {
    public let name: String
    public let relativePath: String
    public let excludes: Set<String>
    public let extraFlags: [String]

    public init(
      name: String,
      relativePath: String,
      excludes: Set<String> = [],
      extraFlags: [String] = []
    ) {
      self.name = name
      self.relativePath = relativePath
      self.excludes = excludes
      self.extraFlags = extraFlags
    }
  }

  public struct HarmonyCShimSpec: Sendable, Equatable {
    public let name: String
    public let relativeDirectory: String
    public let cFile: String

    public init(name: String, relativeDirectory: String, cFile: String) {
      self.name = name
      self.relativeDirectory = relativeDirectory
      self.cFile = cFile
    }
  }

  /// C shim include directories exposed to `swiftc` when compiling HarmonyOS desktop shims.
  public static let harmonyDesktopCShimIncludePaths: [String] = [
    "Sources/AppleShims/CDarwinShims/include",
    "Sources/AppleShims/Carbon/include",
    "Sources/AppleShims/IOKit/include",
    "Sources/AppleShims/SQLite3/include",
    "Sources/CQuickJS/include",
  ]

  /// C shim sources compiled into the HarmonyOS native shared library.
  public static let harmonyDesktopCShims: [HarmonyCShimSpec] = [
    HarmonyCShimSpec(name: "CDarwinShims", relativeDirectory: "Sources/AppleShims/CDarwinShims", cFile: "CDarwinShims.c"),
    HarmonyCShimSpec(name: "Carbon", relativeDirectory: "Sources/AppleShims/Carbon", cFile: "Carbon.c"),
    HarmonyCShimSpec(name: "IOKit", relativeDirectory: "Sources/AppleShims/IOKit", cFile: "IOKit.c"),
    HarmonyCShimSpec(name: "SQLite3", relativeDirectory: "Sources/AppleShims/SQLite3", cFile: "SQLite3.c"),
  ]

  /// Topological compilation order for HarmonyOS desktop Swift compatibility shims.
  public static let harmonyDesktopSwiftShims: [HarmonySwiftShimSpec] = [
    HarmonySwiftShimSpec(name: "CoreFoundation", relativePath: "Sources/AppleShims/CoreFoundation"),
    HarmonySwiftShimSpec(name: "Combine", relativePath: "Sources/AppleShims/Combine"),
    HarmonySwiftShimSpec(name: "UniformTypeIdentifiers", relativePath: "Sources/AppleShims/UniformTypeIdentifiers"),
    HarmonySwiftShimSpec(name: "OSLog", relativePath: "Sources/AppleShims/OSLog"),
    HarmonySwiftShimSpec(name: "os", relativePath: "Sources/AppleShims/os"),
    HarmonySwiftShimSpec(name: "CryptoKit", relativePath: "Sources/AppleShims/CryptoKit"),
    HarmonySwiftShimSpec(name: "Darwin", relativePath: "Sources/AppleShims/Darwin"),
    HarmonySwiftShimSpec(name: "CoreGraphics", relativePath: "Sources/AppleShims/CoreGraphics"),
    HarmonySwiftShimSpec(name: "CoreServices", relativePath: "Sources/AppleShims/CoreServices"),
    HarmonySwiftShimSpec(name: "ApplicationServices", relativePath: "Sources/AppleShims/ApplicationServices"),
    HarmonySwiftShimSpec(name: "CrossFoundation", relativePath: "Sources/CrossFoundation"),
    HarmonySwiftShimSpec(name: "CrossAppKit", relativePath: "Sources/CrossAppKit"),
    HarmonySwiftShimSpec(name: "CrossUIKit", relativePath: "Sources/CrossUIKit"),
    HarmonySwiftShimSpec(name: "ServiceManagement", relativePath: "Sources/AppleShims/ServiceManagement"),
    HarmonySwiftShimSpec(name: "Security", relativePath: "Sources/AppleShims/Security"),
    HarmonySwiftShimSpec(name: "CloudKit", relativePath: "Sources/AppleShims/CloudKit"),
    HarmonySwiftShimSpec(name: "EventKit", relativePath: "Sources/AppleShims/EventKit"),
    HarmonySwiftShimSpec(name: "AudioToolbox", relativePath: "Sources/AppleShims/AudioToolbox"),
    HarmonySwiftShimSpec(name: "CoreMedia", relativePath: "Sources/AppleShims/CoreMedia"),
    HarmonySwiftShimSpec(name: "AVFoundation", relativePath: "Sources/AppleShims/AVFoundation"),
    HarmonySwiftShimSpec(name: "AVKit", relativePath: "Sources/AppleShims/AVKit"),
    HarmonySwiftShimSpec(name: "QuartzCore", relativePath: "Sources/AppleShims/QuartzCore"),
    HarmonySwiftShimSpec(name: "CoreAudio", relativePath: "Sources/AppleShims/CoreAudio"),
    HarmonySwiftShimSpec(name: "CoreText", relativePath: "Sources/AppleShims/CoreText"),
    HarmonySwiftShimSpec(name: "ImageIO", relativePath: "Sources/AppleShims/ImageIO"),
    HarmonySwiftShimSpec(name: "ColorSync", relativePath: "Sources/AppleShims/ColorSync"),
    HarmonySwiftShimSpec(name: "PDFKit", relativePath: "Sources/AppleShims/PDFKit"),
    HarmonySwiftShimSpec(name: "QuickLookUI", relativePath: "Sources/AppleShims/QuickLookUI"),
    HarmonySwiftShimSpec(name: "QuickLookThumbnailing", relativePath: "Sources/AppleShims/QuickLookThumbnailing"),
    HarmonySwiftShimSpec(name: "Network", relativePath: "Sources/AppleShims/Network"),
    HarmonySwiftShimSpec(name: "SystemConfiguration", relativePath: "Sources/AppleShims/SystemConfiguration"),
    HarmonySwiftShimSpec(name: "AuthenticationServices", relativePath: "Sources/AppleShims/AuthenticationServices"),
    HarmonySwiftShimSpec(name: "JavaScriptCore", relativePath: "Sources/AppleShims/JavaScriptCore"),
    HarmonySwiftShimSpec(name: "Compression", relativePath: "Sources/AppleShims/Compression"),
    HarmonySwiftShimSpec(name: "System", relativePath: "Sources/AppleShims/System"),
    HarmonySwiftShimSpec(name: "AppleArchive", relativePath: "Sources/AppleShims/AppleArchive"),
    HarmonySwiftShimSpec(name: "Accelerate", relativePath: "Sources/AppleShims/Accelerate"),
    HarmonySwiftShimSpec(name: "notify", relativePath: "Sources/AppleShims/notify"),
    HarmonySwiftShimSpec(name: "CommonCrypto", relativePath: "Sources/AppleShims/CommonCrypto"),
    HarmonySwiftShimSpec(name: "FoundationModels", relativePath: "Sources/AppleShims/FoundationModels"),
    HarmonySwiftShimSpec(name: "NaturalLanguage", relativePath: "Sources/AppleShims/NaturalLanguage"),
    HarmonySwiftShimSpec(name: "Translation", relativePath: "Sources/AppleShims/Translation"),
    HarmonySwiftShimSpec(name: "Vision", relativePath: "Sources/AppleShims/Vision"),
    HarmonySwiftShimSpec(name: "StoreKit", relativePath: "Sources/AppleShims/StoreKit"),
    HarmonySwiftShimSpec(name: "UserNotifications", relativePath: "Sources/AppleShims/UserNotifications"),
    HarmonySwiftShimSpec(name: "Sparkle", relativePath: "Sources/AppleShims/Sparkle"),
    HarmonySwiftShimSpec(name: "AppIntents", relativePath: "Sources/AppleShims/AppIntents"),
    HarmonySwiftShimSpec(name: "SwiftData", relativePath: "Sources/AppleShims/SwiftData"),
    HarmonySwiftShimSpec(name: "AppKit", relativePath: "Sources/Facades/AppKit"),
    HarmonySwiftShimSpec(name: "Cocoa", relativePath: "Sources/Facades/Cocoa"),
    HarmonySwiftShimSpec(name: "UIKit", relativePath: "Sources/Facades/UIKit"),
    HarmonySwiftShimSpec(
      name: "CrossSwiftUI",
      relativePath: "Sources/CrossSwiftUI/Desktop",
      excludes: [
        "GTK4Backend.swift",
        "WinUIBackend.swift",
      ],
      extraFlags: ["-package-name", "CrossSwiftUI"]
    ),
  ]
}
