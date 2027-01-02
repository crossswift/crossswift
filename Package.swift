// swift-tools-version:5.9

import CompilerPluginSupport
import Foundation
import PackageDescription

// CrossSwift (`crossswift`) — cross-platform SwiftUI, AppKit, Apple-framework
// compatibility shims, and an `xcodebuild`-compatible build tool for Windows,
// Linux, WebAssembly, HarmonyOS, and Android.
// Unofficial; not affiliated with Apple.
//
// `CrossSwift` is the SwiftPM package. `CrossSwiftUI` is the unified
// platform backend target (`Desktop/`, `Web/`, `Android/`, `Harmony/`).
//
// Core module groups:
//   CrossSwiftUIRuntime  platform-independent SwiftUI engine (views, layout, diff,
//                   state, observation, controls, vector graphics, localization)
//                   paired with `CrossSwiftUIRuntimeMacros` (`@Entry`, `#Preview`).
//   CrossSwiftUI    unified platform backend module (`Sources/CrossSwiftUI/`):
//                   Desktop (pure-Swift `NativeAPIViewBackend` over `NativeAPI`
//                   on Windows/Linux, `App`/`MenuBarExtra` runner, `CrossAppKit`/
//                   `CrossUIKit` hosting), WebAssembly (`Web/` DOM backend),
//                   Android (`Android/` JNI bridge via `CSwiftUIAndroid` + Compose),
//                   and HarmonyOS (`Harmony/` backend + ArkTS host).
//   CrossAppKit     cross-platform AppKit implementation (re-exported as `AppKit`
//                   on Windows/Linux, backed by NativeAPI; the few `WinSDK` helpers
//                   left in `Win32AppKitBridge.swift` cover capabilities nativeapi-core
//                   has not exposed yet (nativeapi-core #249/#250/#251) and are marked
//                   as such — never a second channel for a capability NativeAPI has).
//   CrossFoundation Apple Foundation extensions plus `Sources/AppleShims/*`
//                   (49 Apple system/framework shims, including `CoreGraphics`,
//                   `Combine`, `CryptoKit`, `Carbon`, `UniformTypeIdentifiers`,
//                   `OSLog`, `os`, and `SQLite3`).
//   Facades         user-facing `import SwiftUI` / `AppKit` / `UIKit` / `Cocoa`
//                   facades on non-Apple targets (`Sources/Facades/*`).
//   CrossXcodeBuild pure-Swift `.xcodeproj`/`.xcworkspace` parser, adapter, and
//                   multi-platform builder powering `CrossXcodeBuildCLI` (`crossxcodebuild`).
//
// On macOS, the desktop package graph builds `CrossSwiftUIRuntime`, `CrossAppKit`,
// `CrossXcodeBuild` (`crossxcodebuild`), their test suites, and `Counter` compiled
// against Apple's native SwiftUI. WebAssembly (`CROSS_SWIFTUI_WEB=1`) and Android
// (`CROSS_SWIFTUI_ANDROID=1`) select isolated cross-compilation package graphs.
//
// The nativeapi Swift package is consumed as a sibling checkout at
// ../nativeapi/bindings/swift (see README "Requirements"). It is intentionally
// a path dependency: this project is not published to a package registry.

// SwiftPM evaluates the manifest on the host. Select the cross-build graph
// explicitly so it never resolves desktop SDK dependencies.
let buildForAndroid = ProcessInfo.processInfo.environment["CROSS_SWIFTUI_ANDROID"] == "1"
let buildAndroidNativeAPI = buildForAndroid && ProcessInfo.processInfo.environment["NATIVEAPI_ANDROID"] == "1"
let buildForHarmony = !buildForAndroid && ProcessInfo.processInfo.environment["CROSS_SWIFTUI_HARMONY"] == "1"
let buildForWeb = !buildForAndroid && !buildForHarmony && ProcessInfo.processInfo.environment["CROSS_SWIFTUI_WEB"] == "1"
let buildWebWindows = buildForWeb && ProcessInfo.processInfo.environment["NATIVEAPI_WASI_WEB"] == "1"
let buildForDesktop = !buildForWeb && !buildForAndroid && !buildForHarmony
let foundationMode = ProcessInfo.processInfo.environment["CROSS_SWIFTUI_FOUNDATION"]?.lowercased() ?? "full"
let useZeroFoundation = foundationMode == "none" && (buildForWeb || buildForDesktop)
let useFoundationEssentials = useZeroFoundation || foundationMode == "essentials"
let defaultAppearanceMode = ProcessInfo.processInfo.environment["CROSS_SWIFTUI_DEFAULT_APPEARANCE"]?
  .trimmingCharacters(in: .whitespacesAndNewlines)
  .lowercased()
let defaultAppearanceSwiftSettings: [SwiftSetting] =
  defaultAppearanceMode == "ios27" ? [.define("CROSS_SWIFTUI_DEFAULT_IOS27")] : []
let essentialsSwiftSettings: [SwiftSetting] = (useFoundationEssentials ? [.define("CROSS_SWIFTUI_ESSENTIALS")] : [])
  + (useZeroFoundation ? [.define("CROSS_SWIFTUI_ZERO_FOUNDATION")] : [])
let explicitNativeAPIPath = ProcessInfo.processInfo.environment["NATIVEAPI_SWIFT_PATH"]
let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let defaultNativeAPIManifest = packageDirectory
  .deletingLastPathComponent()
  .appendingPathComponent("nativeapi/bindings/swift/Package.swift")
  .path
let hasNativeAPI = buildForDesktop
  && (explicitNativeAPIPath != nil || FileManager.default.fileExists(atPath: defaultNativeAPIManifest))
#if os(macOS)
let buildDesktopNative = false
#else
let buildDesktopNative = hasNativeAPI
#endif

var packageDependencies: [Package.Dependency] = []
if buildForWeb {
  packageDependencies = [
    .package(url: "https://github.com/swiftwasm/JavaScriptKit.git", exact: "0.63.0")
  ]
}
if hasNativeAPI || buildWebWindows || buildAndroidNativeAPI {
  packageDependencies += [
    .package(
      name: "NativeAPI",
      path: explicitNativeAPIPath ?? "../nativeapi/bindings/swift")
  ]
}

var targets: [Target] = [
  // Zero-dependency core view, result-builder, and state/binding primitives shared by
  // CrossSwiftUIRuntime, CrossUIBridge, SwiftCompose, and SwiftArkUI.
  .target(name: "CrossUICore"),
  .macro(name: "CrossSwiftUIRuntimeMacros"),
  .target(
    name: "CrossSwiftUIRuntime",
    dependencies: ["CrossUICore", "CrossSwiftUIRuntimeMacros"],
    exclude: buildForWeb
      ? [
        "NativeEngine/NativeNodeModel.swift",
        "NativeEngine/NativeNodeCoalescer.swift",
        "NativeEngine/NativeTreeSession.swift",
        "NativeEngine/NativeRenderer.swift",
        "NativeEngine/NativeTreeDeltaEncoder.swift",
        "DesktopTextAdvances.swift",
        "DesktopCompositing.swift",
        "PDFVectorParser.swift",
      ]
      : [],
    swiftSettings: essentialsSwiftSettings,
    linkerSettings: [
      // Deep declarative view trees exceed Windows' 1 MiB default in debug builds.
      .unsafeFlags(["-Xlinker", "/STACK:16777216"], .when(platforms: [.windows]))
    ]),
  // Platform-independent UI bridge and native framework declarations
  // (specs/ui-bridge.md): available across desktop, Android, HarmonyOS, and Web.
  .target(name: "CrossUIBridge", dependencies: ["CrossUICore"]),
  .target(
    name: "SwiftCompose",
    dependencies: ["CrossUICore", "CrossUIBridge"],
    exclude: ["Android", "README.md"]
  ),
  .target(
    name: "SwiftArkUI",
    dependencies: ["CrossUICore", "CrossUIBridge"],
    exclude: ["Harmony", "README.md"]
  ),
]

var products: [Product] = [
  .library(name: "CrossUICore", targets: ["CrossUICore"]),
  .library(name: "CrossSwiftUIRuntime", targets: ["CrossSwiftUIRuntime"]),
  .library(name: "CrossUIBridge", targets: ["CrossUIBridge"]),
  .library(name: "SwiftCompose", targets: ["SwiftCompose"]),
  .library(name: "SwiftArkUI", targets: ["SwiftArkUI"]),
]

let buildCrossAppKit = hasNativeAPI
var crossAppKitDependencies: [Target.Dependency] = hasNativeAPI
  ? ["CrossSwiftUIRuntime", .product(name: "NativeAPI", package: "NativeAPI")]
  : []
#if os(macOS)
if hasNativeAPI {
  targets += [
    .target(
      name: "CrossSwiftUI",
      dependencies: [
        "CrossSwiftUIRuntime",
        .product(name: "NativeAPI", package: "NativeAPI"),
      ],
      exclude: ["Desktop", "Web", "Android", "Harmony"]
    ),
    .testTarget(
      name: "CrossSwiftUITests",
      dependencies: [
        "CrossSwiftUI",
        "CrossSwiftUIRuntime",
        .product(name: "NativeAPI", package: "NativeAPI"),
      ]
    ),
  ]
  products.append(.library(name: "CrossSwiftUI", targets: ["CrossSwiftUI"]))
}
#endif

if buildCrossAppKit {
  products.append(.library(name: "CrossAppKit", targets: ["CrossAppKit"]))
  products.append(.library(name: "CrossUIKit", targets: ["CrossUIKit"]))
}

#if os(Windows)
if buildDesktopNative {
  targets.append(
    .target(
      name: "SQLite3",
      path: "Sources/AppleShims/SQLite3",
      publicHeadersPath: "include",
      linkerSettings: [.linkedLibrary("winsqlite3")]
    )
  )
  products.append(.library(name: "SQLite3", targets: ["SQLite3"]))

  targets.append(
    .testTarget(
      name: "CrossSwiftUITests",
      dependencies: [
        "CrossAppKit",
        "CrossUIKit",
        "CrossSwiftUI",
        "CrossSwiftUIRuntime",
        .product(name: "NativeAPI", package: "NativeAPI"),
      ]))
}
#elseif !os(macOS)
#if os(Linux)
if buildDesktopNative {
  targets.append(
    .target(
      name: "SQLite3",
      path: "Sources/AppleShims/SQLite3",
      publicHeadersPath: "include",
      linkerSettings: [.linkedLibrary("sqlite3")]
    )
  )
  products.append(.library(name: "SQLite3", targets: ["SQLite3"]))
  targets.append(
    .testTarget(
      name: "CrossSwiftUITests",
      dependencies: [
        "CrossAppKit",
        "CrossUIKit",
        "CrossSwiftUI",
        "CrossSwiftUIRuntime",
        .product(name: "NativeAPI", package: "NativeAPI"),
      ]
    )
  )
}
#endif
#endif

var counterDependencies: [Target.Dependency] = []
if buildForAndroid {
  var androidCrossSwiftUIDeps: [Target.Dependency] = ["CrossSwiftUIRuntime", "CSwiftUIAndroid"]
  var androidCrossSwiftUISettings: [SwiftSetting] = []
  if buildAndroidNativeAPI {
    androidCrossSwiftUIDeps.append(.product(name: "NativeAPI", package: "NativeAPI"))
    androidCrossSwiftUISettings.append(.define("NATIVEAPI_ANDROID"))
  }
  targets += [
    .target(name: "Combine", dependencies: ["CrossSwiftUIRuntime"], path: "Sources/AppleShims/Combine"),
    .target(name: "CSwiftUIAndroid", path: "Sources/CrossSwiftUI/Android/JNI"),
    .target(
      name: "CrossSwiftUI",
      dependencies: androidCrossSwiftUIDeps,
      exclude: ["Apple", "Desktop", "Web", "Harmony", "Android/Kotlin", "Android/JNI"],
      swiftSettings: androidCrossSwiftUISettings
    ),
    .target(name: "SwiftUI", dependencies: ["CrossSwiftUIRuntime", "CrossSwiftUI", "Combine"], path: "Sources/Facades/SwiftUI"),
  ]
  products += [
    .library(name: "Combine", targets: ["Combine"]),
    .library(name: "CrossSwiftUI", targets: ["CrossSwiftUI"]),
    .library(name: "SwiftUI", targets: ["SwiftUI"]),
  ]
}
if buildForHarmony {
  targets += [
    .target(
      name: "CrossFoundation",
      dependencies: ["CrossSwiftUIRuntime"],
      path: "Sources/CrossFoundationEssentials",
      swiftSettings: [.define("CROSS_SWIFTUI_HARMONY")] + essentialsSwiftSettings
    ),
    .target(name: "Combine", dependencies: ["CrossSwiftUIRuntime"], path: "Sources/AppleShims/Combine"),
    .target(
      name: "CrossSwiftUI",
      dependencies: ["CrossSwiftUIRuntime"],
      exclude: ["Apple", "Desktop", "Web", "Android", "Harmony/ArkTS"],
      swiftSettings: [.define("CROSS_SWIFTUI_HARMONY")]
    ),
    .target(
      name: "SwiftUI",
      dependencies: ["CrossSwiftUIRuntime", "CrossSwiftUI", "Combine"],
      path: "Sources/Facades/SwiftUI",
      swiftSettings: [.define("CROSS_SWIFTUI_HARMONY")]
    ),
  ]
  products += [
    .library(name: "CrossFoundation", targets: ["CrossFoundation"]),
    .library(name: "Combine", targets: ["Combine"]),
    .library(name: "CrossSwiftUI", targets: ["CrossSwiftUI"]),
    .library(name: "SwiftUI", targets: ["SwiftUI"]),
  ]
}
if buildForWeb {
  targets += [
    .target(
      name: "CrossFoundation",
      dependencies: [
        "CrossSwiftUIRuntime",
        .product(name: "JavaScriptKit", package: "JavaScriptKit"),
        .product(name: "JavaScriptEventLoop", package: "JavaScriptKit"),
      ],
      path: "Sources/CrossFoundationEssentials",
      swiftSettings: essentialsSwiftSettings
    ),
    .target(
      name: "Combine",
      dependencies: ["CrossSwiftUIRuntime"],
      path: "Sources/AppleShims/Combine",
      swiftSettings: essentialsSwiftSettings
    ),
    .target(name: "OSLog", path: "Sources/AppleShims/OSLog"),
    .target(name: "os", dependencies: ["OSLog"], path: "Sources/AppleShims/os"),
    .target(
      name: "AppKit",
      dependencies: ["CrossSwiftUIRuntime"],
      path: "Sources/WebShims/AppKit",
      swiftSettings: essentialsSwiftSettings
    ),
    .target(
      name: "CoreText",
      dependencies: ["AppKit"],
      path: "Sources/WebShims/CoreText",
      swiftSettings: essentialsSwiftSettings
    ),
    .target(
      name: "CrossSwiftUI",
      dependencies: [
        "CrossSwiftUIRuntime",
        "AppKit",
        .product(name: "JavaScriptKit", package: "JavaScriptKit"),
        .product(name: "JavaScriptEventLoop", package: "JavaScriptKit"),
      ] + (buildWebWindows ? [.product(name: "NativeAPI", package: "NativeAPI")] : []),
      exclude: ["Apple", "Desktop", "Android", "Harmony"],
      swiftSettings: (buildWebWindows ? [.define("NATIVEAPI_WASI_WEB")] : [])
        + essentialsSwiftSettings
        + defaultAppearanceSwiftSettings
    ),
    .target(
      name: "SwiftUI",
      dependencies: ["CrossSwiftUIRuntime", "CrossSwiftUI", "Combine"],
      path: "Sources/Facades/SwiftUI",
      swiftSettings: essentialsSwiftSettings
    ),
  ]
  products += [
    .library(name: "CrossFoundation", targets: ["CrossFoundation"]),
    .library(name: "Combine", targets: ["Combine"]),
    .library(name: "OSLog", targets: ["OSLog"]),
    .library(name: "os", targets: ["os"]),
    .library(name: "AppKit", targets: ["AppKit"]),
    .library(name: "CoreText", targets: ["CoreText"]),
    .library(name: "SwiftUI", targets: ["SwiftUI"]),
  ]
  counterDependencies = ["SwiftUI"]
}

#if !os(macOS)
if buildDesktopNative {
  crossAppKitDependencies.append("CrossFoundation")
  crossAppKitDependencies.append("CoreGraphics")
  crossAppKitDependencies.append("UniformTypeIdentifiers")
  crossAppKitDependencies.append("Combine")
  crossAppKitDependencies.append("Carbon")

  let crossFoundationDeps: [Target.Dependency] = [
    "CrossSwiftUIRuntime", "CoreFoundation", "CoreServices", "ApplicationServices", "Darwin", "CoreGraphics", "Carbon",
  ]
  let darwinDeps: [Target.Dependency] = ["CoreFoundation", "CDarwinShims"]
  let appServicesDeps: [Target.Dependency] = ["CoreFoundation", "CoreGraphics"]
  let imageIODeps: [Target.Dependency] = ["CoreFoundation", "CoreGraphics", "CrossAppKit"]
  let qlThumbDeps: [Target.Dependency] = ["CrossAppKit", "CrossUIKit", "CoreGraphics"]
  let coreGraphicsDeps: [Target.Dependency] = ["CoreFoundation", "Carbon"]
  let crossSwiftUIDeps: [Target.Dependency] = useFoundationEssentials
    ? [
      "CrossSwiftUIRuntime",
      "Combine",
      .product(name: "NativeAPI", package: "NativeAPI"),
    ]
    : [
      "CrossSwiftUIRuntime",
      "Combine",
      .product(name: "NativeAPI", package: "NativeAPI"),
      "CrossAppKit",
      "CrossUIKit",
    ]

  let desktopTargets: [Target] = [
    useFoundationEssentials
      ? .target(
        name: "CrossFoundation",
        dependencies: ["CrossSwiftUIRuntime"],
        path: "Sources/CrossFoundationEssentials",
        swiftSettings: essentialsSwiftSettings
      )
      : .target(name: "CrossFoundation", dependencies: crossFoundationDeps),
    .target(name: "CoreFoundation", path: "Sources/AppleShims/CoreFoundation"),
    .target(name: "CDarwinShims", path: "Sources/AppleShims/CDarwinShims", publicHeadersPath: "include"),
    .target(
      name: "Darwin",
      dependencies: darwinDeps,
      path: "Sources/AppleShims/Darwin",
      linkerSettings: [.linkedLibrary("user32", .when(platforms: [.windows]))]
    ),
    .target(name: "ApplicationServices", dependencies: appServicesDeps, path: "Sources/AppleShims/ApplicationServices"),
    .target(name: "ServiceManagement", dependencies: [.product(name: "NativeAPI", package: "NativeAPI")], path: "Sources/AppleShims/ServiceManagement"),
    .target(
      name: "Security",
      dependencies: ["CoreFoundation", .product(name: "NativeAPI", package: "NativeAPI")],
      path: "Sources/AppleShims/Security"
    ),
    .target(name: "CloudKit", path: "Sources/AppleShims/CloudKit"),
    .target(name: "EventKit", dependencies: ["CoreGraphics"], path: "Sources/AppleShims/EventKit"),
    .target(name: "AVFoundation", dependencies: ["CoreGraphics", "CrossAppKit", "CoreMedia"], path: "Sources/AppleShims/AVFoundation"),
    .target(name: "AVKit", dependencies: ["CrossAppKit", "CrossUIKit", "AVFoundation"], path: "Sources/AppleShims/AVKit"),
    .target(name: "QuartzCore", dependencies: ["CrossAppKit", "CoreGraphics"], path: "Sources/AppleShims/QuartzCore"),
    .target(name: "CoreAudio", dependencies: ["CoreFoundation", "Carbon"], path: "Sources/AppleShims/CoreAudio"),
    .target(name: "AudioToolbox", dependencies: ["Carbon"], path: "Sources/AppleShims/AudioToolbox"),
    .target(name: "CoreMedia", dependencies: ["CoreFoundation", "AudioToolbox"], path: "Sources/AppleShims/CoreMedia"),
    .target(name: "CoreServices", dependencies: ["CoreFoundation", "Carbon"], path: "Sources/AppleShims/CoreServices"),
    .target(name: "CoreText", dependencies: ["CoreFoundation", "CoreGraphics", "CrossAppKit"], path: "Sources/AppleShims/CoreText"),
    .target(name: "ImageIO", dependencies: imageIODeps, path: "Sources/AppleShims/ImageIO"),
    .target(name: "ColorSync", path: "Sources/AppleShims/ColorSync"),
    .target(name: "PDFKit", dependencies: ["CrossAppKit", "CoreGraphics"], path: "Sources/AppleShims/PDFKit"),
    .target(name: "QuickLookUI", dependencies: ["CrossAppKit"], path: "Sources/AppleShims/QuickLookUI"),
    .target(
      name: "QuickLookThumbnailing",
      dependencies: qlThumbDeps,
      path: "Sources/AppleShims/QuickLookThumbnailing",
      linkerSettings: [
        .linkedLibrary("ole32", .when(platforms: [.windows])),
        .linkedLibrary("shell32", .when(platforms: [.windows])),
        .linkedLibrary("gdi32", .when(platforms: [.windows])),
        .linkedLibrary("user32", .when(platforms: [.windows])),
      ]
    ),
    .target(name: "Network", path: "Sources/AppleShims/Network"),
    .target(name: "SystemConfiguration", dependencies: ["CoreFoundation"], path: "Sources/AppleShims/SystemConfiguration"),
    .target(name: "AuthenticationServices", dependencies: ["CrossAppKit"], path: "Sources/AppleShims/AuthenticationServices"),
    .target(
      name: "CQuickJS",
      path: "Sources/CQuickJS",
      exclude: ["LICENSE"],
      publicHeadersPath: "include",
      cSettings: [
        .define("QUICKJS_NG_BUILD"),
        .define("_GNU_SOURCE"),
        .define("_CRT_SECURE_NO_WARNINGS", .when(platforms: [.windows])),
        .define("_CRT_NONSTDC_NO_DEPRECATE", .when(platforms: [.windows])),
        .define("WIN32_LEAN_AND_MEAN", .when(platforms: [.windows])),
        .define("_WIN32_WINNT", to: "0x0601", .when(platforms: [.windows])),
      ],
      linkerSettings: [
        .linkedLibrary("m", .when(platforms: [.linux])),
        .linkedLibrary("pthread", .when(platforms: [.linux])),
      ]
    ),
    .target(
      name: "JavaScriptCore",
      dependencies: ["CQuickJS"],
      path: "Sources/AppleShims/JavaScriptCore"
    ),
    .target(name: "IOKit", path: "Sources/AppleShims/IOKit", publicHeadersPath: "include"),
    .target(name: "Compression", path: "Sources/AppleShims/Compression"),
    .target(name: "System", path: "Sources/AppleShims/System"),
    .target(name: "AppleArchive", dependencies: ["System"], path: "Sources/AppleShims/AppleArchive"),
    .target(name: "Accelerate", path: "Sources/AppleShims/Accelerate"),
    .target(name: "notify", path: "Sources/AppleShims/notify"),
    .target(name: "CommonCrypto", dependencies: ["CryptoKit"], path: "Sources/AppleShims/CommonCrypto"),
    .target(name: "FoundationModels", path: "Sources/AppleShims/FoundationModels"),
    .target(name: "NaturalLanguage", path: "Sources/AppleShims/NaturalLanguage"),
    .target(name: "Translation", path: "Sources/AppleShims/Translation"),
    .target(name: "Cocoa", dependencies: ["CrossFoundation", "AppKit"], path: "Sources/Facades/Cocoa"),
    .target(name: "Vision", dependencies: ["CoreGraphics"], path: "Sources/AppleShims/Vision"),
    .target(name: "Carbon", path: "Sources/AppleShims/Carbon", publicHeadersPath: "include"),
    .target(
      name: "CoreGraphics",
      dependencies: coreGraphicsDeps,
      path: "Sources/AppleShims/CoreGraphics",
      linkerSettings: [.linkedLibrary("user32", .when(platforms: [.windows]))]
    ),
    .target(
      name: "UniformTypeIdentifiers", dependencies: ["CrossSwiftUIRuntime"],
      path: "Sources/AppleShims/UniformTypeIdentifiers", swiftSettings: essentialsSwiftSettings
    ),
    .target(name: "OSLog", path: "Sources/AppleShims/OSLog"),
    .target(
      name: "os", dependencies: useFoundationEssentials ? ["OSLog", "CrossSwiftUIRuntime"] : ["OSLog"],
      path: "Sources/AppleShims/os", swiftSettings: essentialsSwiftSettings
    ),
    .target(
      name: "Combine",
      dependencies: ["CrossSwiftUIRuntime"],
      path: "Sources/AppleShims/Combine",
      swiftSettings: essentialsSwiftSettings
    ),
    .target(name: "CryptoKit", path: "Sources/AppleShims/CryptoKit"),
    .target(name: "AppKit", dependencies: ["CrossAppKit", "CrossFoundation", "CoreFoundation", "CoreGraphics", "CoreText", "UniformTypeIdentifiers", "ApplicationServices"], path: "Sources/Facades/AppKit"),
    .target(name: "UIKit", dependencies: ["CrossUIKit", "CrossFoundation", "CoreFoundation", "CoreGraphics", "CoreText", "UniformTypeIdentifiers", "QuartzCore"], path: "Sources/Facades/UIKit"),
    .target(
      name: "CrossSwiftUI",
      dependencies: crossSwiftUIDeps,
      exclude: useFoundationEssentials
        ? ["Apple", "Web", "Android", "Harmony", "Desktop/AppKitHosting.swift", "Desktop/UIKitHosting.swift"]
        : ["Apple", "Web", "Android", "Harmony"],
      swiftSettings: essentialsSwiftSettings + defaultAppearanceSwiftSettings
    ),
    .target(
      name: "SwiftUI",
      dependencies: useFoundationEssentials
        ? [
          "CrossSwiftUIRuntime",
          "CrossSwiftUI",
          "Combine",
        ]
        : [
          "CrossSwiftUIRuntime",
          "CrossSwiftUI",
          "CrossAppKit",
          "CrossUIKit",
          "CrossFoundation",
          "CoreGraphics",
          "Combine",
          "UniformTypeIdentifiers",
        ],
      path: "Sources/Facades/SwiftUI",
      swiftSettings: essentialsSwiftSettings
    ),
    .testTarget(
      name: "CrossShimsTests",
      dependencies: [
        "Combine",
        "CommonCrypto",
        "CryptoKit",
        "CrossFoundation",
        "JavaScriptCore",
        "QuickLookThumbnailing",
        "Security",
        "ServiceManagement",
        "CrossSwiftUIRuntime",
        "CrossSwiftUI",
      ]
    ),
  ]
  targets.append(contentsOf: desktopTargets)

  let desktopProducts: [Product] = [
    .library(name: "CrossFoundation", targets: ["CrossFoundation"]),
    .library(name: "CoreFoundation", targets: ["CoreFoundation"]),
    .library(name: "Darwin", targets: ["Darwin"]),
    .library(name: "ApplicationServices", targets: ["ApplicationServices"]),
    .library(name: "ServiceManagement", targets: ["ServiceManagement"]),
    .library(name: "Security", targets: ["Security"]),
    .library(name: "CloudKit", targets: ["CloudKit"]),
    .library(name: "EventKit", targets: ["EventKit"]),
    .library(name: "AVFoundation", targets: ["AVFoundation"]),
    .library(name: "AVKit", targets: ["AVKit"]),
    .library(name: "QuartzCore", targets: ["QuartzCore"]),
    .library(name: "CoreAudio", targets: ["CoreAudio"]),
    .library(name: "AudioToolbox", targets: ["AudioToolbox"]),
    .library(name: "CoreMedia", targets: ["CoreMedia"]),
    .library(name: "CoreServices", targets: ["CoreServices"]),
    .library(name: "CoreText", targets: ["CoreText"]),
    .library(name: "ImageIO", targets: ["ImageIO"]),
    .library(name: "ColorSync", targets: ["ColorSync"]),
    .library(name: "PDFKit", targets: ["PDFKit"]),
    .library(name: "QuickLookUI", targets: ["QuickLookUI"]),
    .library(name: "QuickLookThumbnailing", targets: ["QuickLookThumbnailing"]),
    .library(name: "Network", targets: ["Network"]),
    .library(name: "SystemConfiguration", targets: ["SystemConfiguration"]),
    .library(name: "AuthenticationServices", targets: ["AuthenticationServices"]),
    .library(name: "JavaScriptCore", targets: ["JavaScriptCore"]),
    .library(name: "IOKit", targets: ["IOKit"]),
    .library(name: "Compression", targets: ["Compression"]),
    .library(name: "System", targets: ["System"]),
    .library(name: "AppleArchive", targets: ["AppleArchive"]),
    .library(name: "Accelerate", targets: ["Accelerate"]),
    .library(name: "notify", targets: ["notify"]),
    .library(name: "CommonCrypto", targets: ["CommonCrypto"]),
    .library(name: "FoundationModels", targets: ["FoundationModels"]),
    .library(name: "NaturalLanguage", targets: ["NaturalLanguage"]),
    .library(name: "Translation", targets: ["Translation"]),
    .library(name: "Cocoa", targets: ["Cocoa"]),
    .library(name: "Vision", targets: ["Vision"]),
    .library(name: "AppKit", targets: ["AppKit"]),
    .library(name: "UIKit", targets: ["UIKit"]),
    .library(name: "Carbon", targets: ["Carbon"]),
    .library(name: "CoreGraphics", targets: ["CoreGraphics"]),
    .library(name: "UniformTypeIdentifiers", targets: ["UniformTypeIdentifiers"]),
    .library(name: "OSLog", targets: ["OSLog"]),
    .library(name: "os", targets: ["os"]),
    .library(name: "Combine", targets: ["Combine"]),
    .library(name: "CryptoKit", targets: ["CryptoKit"]),
    .library(name: "CrossSwiftUI", targets: ["CrossSwiftUI"]),
    .library(name: "SwiftUI", targets: ["SwiftUI"]),
  ]
  products.append(contentsOf: desktopProducts)
  counterDependencies = ["SwiftUI"]
}
#endif

if buildCrossAppKit {
  targets += [
    .target(
      name: "CrossAppKit",
      dependencies: crossAppKitDependencies,
      linkerSettings: [
        .linkedLibrary("user32", .when(platforms: [.windows])),
        .linkedLibrary("shell32", .when(platforms: [.windows])),
        .linkedLibrary("gdi32", .when(platforms: [.windows])),
        .linkedLibrary("ole32", .when(platforms: [.windows])),
        .linkedLibrary("advapi32", .when(platforms: [.windows])),
      ]
    ),
    .target(
      name: "CrossUIKit",
      dependencies: ["CrossAppKit"] + crossAppKitDependencies
    ),
    .testTarget(
      name: "CrossAppKitTests",
      dependencies: ["CrossAppKit"]
    ),
    .testTarget(
      name: "CrossUIKitTests",
      dependencies: ["CrossUIKit"]
    ),
  ]
}

if buildForDesktop {
  targets += [
    .target(
      name: "CrossXcodeBuild",
      dependencies: ["CrossSwiftUIRuntime"],
      exclude: ["Android/GradleWrapper"]
    ),
    .executableTarget(
      name: "CrossXcodeBuildCLI",
      dependencies: ["CrossXcodeBuild"]
    ),
    .testTarget(
      name: "CrossXcodeBuildTests",
      dependencies: ["CrossXcodeBuild"]
    ),
  ]
  products += [
    .library(name: "CrossXcodeBuild", targets: ["CrossXcodeBuild"]),
    .executable(name: "crossxcodebuild", targets: ["CrossXcodeBuildCLI"]),
  ]
}

#if os(macOS)
let buildCounter = !buildForAndroid && !buildForHarmony
#else
let buildCounter = buildForWeb || buildDesktopNative
#endif
if buildCounter {
  targets.append(
    .executableTarget(
      name: "Counter",
      dependencies: counterDependencies,
      path: "Examples/Counter",
      exclude: ["Info.plist"],
      linkerSettings: [
        // SwiftPM builds Counter as a standalone executable without an app bundle.
        .unsafeFlags([
          "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
          "-Xlinker", packageDirectory.appendingPathComponent("Examples/Counter/Info.plist").path,
        ], .when(platforms: [.macOS])),
        // The WASI linker defaults to a 64 KiB stack. Debug view evaluation can
        // exceed it before the first frame has been mounted.
        .unsafeFlags(["-Xlinker", "-z", "-Xlinker", "stack-size=16777216"], .when(platforms: [.wasi]))
      ]
    )
  )
  products.append(.executable(name: "Counter", targets: ["Counter"]))
}
targets.append(
  .testTarget(
    name: "CrossUICoreTests",
    dependencies: ["CrossUICore"]
  )
)
targets.append(
  .testTarget(
    name: "CrossSwiftUIRuntimeTests",
    dependencies: ["CrossSwiftUIRuntime"]
  )
)
for module in ["CrossUIBridge", "SwiftCompose", "SwiftArkUI"] {
  targets.append(.testTarget(name: "\(module)Tests", dependencies: [.byName(name: module)]))
}
// Exercise the actual catalog factories without importing either mobile SDK.
for framework in ["SwiftCompose", "SwiftArkUI"] {
  targets.append(.target(
    name: "\(framework)Gallery", dependencies: [.byName(name: framework)],
    path: "Examples/\(framework)Gallery/Sources"))
}
targets.append(.testTarget(
  name: "NativeGalleryTests",
  dependencies: ["SwiftComposeGallery", "SwiftArkUIGallery", "SwiftCompose", "SwiftArkUI"]
))

let package = Package(
  name: "CrossSwift",
  platforms: [.macOS(.v14)],
  products: products,
  dependencies: packageDependencies,
  targets: targets,
  cxxLanguageStandard: .cxx17
)
