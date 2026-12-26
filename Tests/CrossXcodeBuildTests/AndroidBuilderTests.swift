import Foundation
import XCTest

@testable import CrossXcodeBuild

final class AndroidBuilderTests: MobileBuildTestCase {
  func testPlatformEntriesDetermineDependencies() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let android = tmp.appendingPathComponent("App.Android.swift")
    let harmony = tmp.appendingPathComponent("App.Harmony.swift")
    try "import SwiftCompose\n// import SwiftArkUI".write(to: android, atomically: true, encoding: .utf8)
    try "import SwiftArkUI".write(to: harmony, atomically: true, encoding: .utf8)
    let project = makeProject(root: tmp, swiftSources: [android, harmony], importedModules: ["SwiftCompose", "SwiftArkUI"])
    XCTAssertEqual(SwiftSourceUtilities.nativeImports(in: project, for: .android), ["SwiftCompose"])
    XCTAssertEqual(SwiftSourceUtilities.nativeImports(in: project, for: .harmonyos), ["SwiftArkUI"])
    XCTAssertTrue(SwiftSourceUtilities.nativeImports(in: project, for: .linux).isEmpty)
    XCTAssertThrowsError(try SwiftSourceUtilities.validateNativeImports(["SwiftCompose"], for: .harmonyos))
    XCTAssertThrowsError(try SwiftSourceUtilities.validateNativeImports(["SwiftArkUI"], for: .android))
  }

  func testPureSwiftSourceFilteringHandlesConditionalAppleImports() throws {
    XCTAssertTrue(SwiftSourceUtilities.hasUnconditionalAppleUIImport(in: "import SwiftUI\nstruct A: View {}\n", platform: .android))
    XCTAssertTrue(SwiftSourceUtilities.hasUnconditionalAppleUIImport(in: "import UIKit\nclass C {}\n", platform: .android))
    XCTAssertFalse(
      SwiftSourceUtilities.hasUnconditionalAppleUIImport(
        in: """
        #if canImport(SwiftUI)
        import SwiftUI
        #endif
        public enum ThemeFamily { case lime }
        """, platform: .android
      )
    )
    XCTAssertFalse(
      SwiftSourceUtilities.hasUnconditionalAppleUIImport(
        in: """
        #if !canImport(SwiftUI)
        public let pureSwift = true
        #else
        import SwiftUI
        #endif
        """, platform: .android
      )
    )
    XCTAssertFalse(
      SwiftSourceUtilities.hasUnconditionalAppleUIImport(
        in: """
        // import SwiftUI
        import SampleLibrary
        public func buildUnifiedGallery() {}
        """, platform: .android
      )
    )

    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-srcfilter-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let appSwift = tmp.appendingPathComponent("ExampleApp.swift")
    let unifiedSwift = tmp.appendingPathComponent("UnifiedGallery.swift")
    try "import SwiftUI\n@main struct ExampleApp: App { var body: some Scene { WindowGroup {} } }\n"
      .write(to: appSwift, atomically: true, encoding: .utf8)
    try "import SampleLibrary\npublic final class UnifiedGalleryModel {}\n"
      .write(to: unifiedSwift, atomically: true, encoding: .utf8)

    let project = makeProject(root: tmp, swiftSources: [appSwift, unifiedSwift])
    let autoSelected = try SwiftSourceUtilities.selectAppSources(
      for: project.mainTarget,
      platform: .android
    )
    XCTAssertEqual(autoSelected.map(\.lastPathComponent), ["UnifiedGallery.swift"])

  }

  func testImportsRespectConditionalDependenciesAndIgnoreExamples() {
    let source = #"""
    let example = """
    import SwiftCompose
    """
    #if os(iOS) || os(macOS)
      import SwiftUI
    #elseif os(Android) && canImport(SwiftCompose)
      public import SwiftCompose
    #elseif canImport(SwiftArkUI)
      import SwiftArkUI
    #else
      import Foundation
    #endif
    """#
    XCTAssertEqual(SwiftSourceUtilities.mobileImports(in: source, for: .android), ["SwiftCompose"])
    XCTAssertEqual(SwiftSourceUtilities.mobileImports(in: source, for: .harmonyos), ["SwiftArkUI"])
    XCTAssertEqual(SwiftSourceUtilities.mobileImports(in: source, for: .linux), ["Foundation"])
  }
  func testSwiftRuntimeNeedsNDKWithCurrentLibCxx() {
    XCTAssertFalse(AndroidBuilder.supportsSwiftRuntime(ndkProperties: "Pkg.Revision = 29.0.14206865"))
    XCTAssertTrue(AndroidBuilder.supportsSwiftRuntime(ndkProperties: "Pkg.Desc = Android NDK\nPkg.Revision = 30.0.16248370"))
    XCTAssertFalse(AndroidBuilder.supportsSwiftRuntime(ndkProperties: "Pkg.Desc = Android NDK"))
  }
}
