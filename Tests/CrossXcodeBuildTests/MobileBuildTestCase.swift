import Foundation
import XCTest

@testable import CrossXcodeBuild

class MobileBuildTestCase: XCTestCase {
  var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  func makeProject(
    root: URL,
    name: String = "DemoApp",
    productName: String? = nil,
    bundleID: String = "dev.example.demo.mobile.example",
    swiftSources: [URL] = [],
    importedModules: [String] = [],
    localPackages: [LocalPackageDependency] = [],
    buildSettings: [String: String] = [:]
  ) -> ResolvedXcodeProject {
    let resolvedProduct = productName ?? name
    var mergedSettings = ["PRODUCT_NAME": resolvedProduct]
    for (k, v) in buildSettings {
      mergedSettings[k] = v
    }
    let target = ResolvedTarget(
      name: name,
      productName: resolvedProduct,
      executableName: resolvedProduct,
      bundleIdentifier: bundleID,
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "5.9",
      defaultActorIsolation: nil,
      activeCompilationConditions: ["DEBUG"],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: ["CFBundleDisplayName": resolvedProduct],
      copyright: nil,
      categoryType: nil,
      isAccessoryApp: false,
      generateAssetSymbols: false,
      appIconName: "AppIcon",
      swiftSources: swiftSources,
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: mergedSettings,
      importedModules: importedModules
    )
    return ResolvedXcodeProject(
      projectURL: root.appendingPathComponent("\(name).xcodeproj"),
      projectRootURL: root,
      projectName: name,
      configuration: .debug,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: localPackages,
      productDependencies: [],
      inferredCrossSwiftModules: [],
      skippedDarwinOnlyProducts: []
    )
  }
}
