import Foundation

public struct CompiledAssets: Sendable {
  public let resourcesDirectory: URL
  public let infoPlistURL: URL
  public let windowsIconURL: URL?
  public let windowsResourceScriptURL: URL?
  public let windowsManifestURL: URL?
  public let linuxIconVariants: [(size: Int, url: URL)]
  public let generatedSymbolsSwiftURL: URL?
}

public struct ResolvedColorAsset: Sendable, Equatable {
  public struct RGBA: Sendable, Equatable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double) {
      self.r = r
      self.g = g
      self.b = b
      self.a = a
    }
  }

  public let name: String
  public let light: RGBA
  public let dark: RGBA

  public init(name: String, light: RGBA, dark: RGBA) {
    self.name = name
    self.light = light
    self.dark = dark
  }
}

public final class AssetAndIconCompiler {
  public init() {}

  public func compile(
    project: ResolvedXcodeProject,
    stagingRoot: URL,
    platform: TargetPlatform? = nil
  ) throws -> CompiledAssets {
    let fm = FileManager.default
    let resourcesDir = stagingRoot.appendingPathComponent("Resources")
    let winMetaDir = stagingRoot.appendingPathComponent("WindowsMeta")
    try fm.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: winMetaDir, withIntermediateDirectories: true)

    let target = project.mainTarget
    var expectedResourceTopNames = Set<String>(["Info.plist", "AppIcon.ico", "AppIcon.png"])

    // 1. Incrementally sync *.xcassets, *.xcstrings, and other resource files into Resources/
    for xcassets in target.assetCatalogs {
      let name = xcassets.lastPathComponent
      expectedResourceTopNames.insert(name)
      let dest = resourcesDir.appendingPathComponent(name)
      // Desktop icons are compiled below from the original catalogs. The runtime
      // reads AppIcon.png / AppIcon.ico, never the source sets for every variant.
      try IncrementalFileWriter.syncDirectory(
        from: xcassets, to: dest,
        omittingDirectoryExtensions: platform == .windows || platform == .linux ? ["appiconset"] : []
      )
    }
    for xcstrings in target.stringCatalogs {
      let name = xcstrings.lastPathComponent
      expectedResourceTopNames.insert(name)
      let dest = resourcesDir.appendingPathComponent(name)
      try IncrementalFileWriter.copyFileIfChanged(from: xcstrings, to: dest)
    }
    var expectedLprojFiles: [String: Set<String>] = [:]
    for res in target.otherResources {
      if res.pathExtension.lowercased() == "icon" {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: res.path, isDirectory: &isDir), isDir.boolValue {
          continue
        }
      }
      let components = res.pathComponents
      let dest: URL
      if let lprojIdx = components.lastIndex(where: { $0.lowercased().hasSuffix(".lproj") }) {
        let lprojName = components[lprojIdx]
        expectedResourceTopNames.insert(lprojName)
        var targetURL = resourcesDir
        var relParts: [String] = []
        for comp in components[lprojIdx...] {
          targetURL = targetURL.appendingPathComponent(comp)
          if comp != lprojName {
            relParts.append(comp)
          }
        }
        expectedLprojFiles[lprojName, default: []].insert(relParts.joined(separator: "/"))
        try fm.createDirectory(
          at: targetURL.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        dest = targetURL
      } else {
        let name = res.lastPathComponent
        expectedResourceTopNames.insert(name)
        dest = resourcesDir.appendingPathComponent(name)
      }
      var resIsDir: ObjCBool = false
      if fm.fileExists(atPath: res.path, isDirectory: &resIsDir), resIsDir.boolValue {
        try IncrementalFileWriter.syncDirectory(from: res, to: dest)
      } else {
        try IncrementalFileWriter.copyFileIfChanged(from: res, to: dest)
      }
    }
    if let existingRes = try? fm.contentsOfDirectory(atPath: resourcesDir.path) {
      for name in existingRes where !expectedResourceTopNames.contains(name) {
        try? fm.removeItem(at: resourcesDir.appendingPathComponent(name))
      }
    }
    for (lprojName, keptRelPaths) in expectedLprojFiles {
      IncrementalFileWriter.pruneStaleEntries(
        under: resourcesDir.appendingPathComponent(lprojName),
        keeping: keptRelPaths
      )
    }

    // 2. Synthesize Info.plist
    let infoPlistURL = resourcesDir.appendingPathComponent("Info.plist")
    let infoPlistDict = buildInfoPlistDictionary(target: target)
    let plistData = try PropertyListSerialization.data(
      fromPropertyList: infoPlistDict, format: .xml, options: 0)
    try IncrementalFileWriter.writeIfChanged(data: plistData, to: infoPlistURL)

    // 3. Compile AppIcon.appiconset / .icon -> Windows .ico & Linux PNG icons.
    // Skip desktop icon compilation completely on non-desktop targets (.wasm, .android, .harmonyos).
    let needsDesktopIcons = (platform == nil || platform == .windows || platform == .linux)
    var windowsIconURL: URL?
    var linuxIconVariants: [(size: Int, url: URL)] = []
    let linuxIconsDir = stagingRoot.appendingPathComponent("LinuxIcons")
    let iconStampURL = stagingRoot.appendingPathComponent(".crossswift-icons-stamp")

    if needsDesktopIcons {
      let iconStamp = computeDesktopIconsStamp(target: target, platform: platform)
      let resIco = resourcesDir.appendingPathComponent("AppIcon.ico")
      let metaIco = winMetaDir.appendingPathComponent("AppIcon.ico")
      let resPng = resourcesDir.appendingPathComponent("AppIcon.png")

      if let cachedStamp = try? String(contentsOf: iconStampURL, encoding: .utf8),
         cachedStamp == iconStamp,
         let restored = restoreCachedDesktopIcons(
           metaIco: metaIco,
           resIco: resIco,
           resPng: resPng,
           linuxIconsDir: linuxIconsDir,
           stampBody: iconStamp
         )
      {
        windowsIconURL = restored.windowsIconURL
        linuxIconVariants = restored.linuxIconVariants
      } else {
        let desktopIcons = collectDesktopAppIcons(target: target)
        if let icoData = ICOEncoder.encode(pngEntries: desktopIcons.windows) {
          try IncrementalFileWriter.writeIfChanged(data: icoData, to: resIco)
          try IncrementalFileWriter.writeIfChanged(data: icoData, to: metaIco)
          windowsIconURL = metaIco
        } else {
          try? fm.removeItem(at: resIco)
          try? fm.removeItem(at: metaIco)
        }

        if !desktopIcons.linux.isEmpty {
          var bySize: [Int: ICOEncoder.PNGEntry] = [:]
          for entry in desktopIcons.linux where entry.width == entry.height {
            bySize[entry.width] = entry
          }
          if bySize.isEmpty, let largest = desktopIcons.linux.max(by: { $0.width < $1.width }) {
            bySize[largest.width] = largest
          }
          try fm.createDirectory(at: linuxIconsDir, withIntermediateDirectories: true)
          var expectedLinuxNames = Set<String>()
          for size in bySize.keys.sorted() {
            if let entry = bySize[size] {
              let filename = "\(size).png"
              expectedLinuxNames.insert(filename)
              let pngURL = linuxIconsDir.appendingPathComponent(filename)
              try IncrementalFileWriter.writeIfChanged(data: entry.data, to: pngURL)
              linuxIconVariants.append((size: size, url: pngURL))
            }
          }
          IncrementalFileWriter.pruneStaleEntries(under: linuxIconsDir, keeping: expectedLinuxNames)
          let preferredAppPNG =
            bySize[256] ?? bySize[128] ?? bySize[512] ?? bySize[bySize.keys.max() ?? 0]
          if let preferredAppPNG {
            try IncrementalFileWriter.writeIfChanged(data: preferredAppPNG.data, to: resPng)
          }
        } else if !desktopIcons.windows.isEmpty {
          try? fm.removeItem(at: linuxIconsDir)
          let preferredAppPNG =
            desktopIcons.windows.first(where: { $0.width == 256 && $0.height == 256 })
            ?? desktopIcons.windows.max(by: { $0.width * $0.height < $1.width * $1.height })
          if let preferredAppPNG {
            try IncrementalFileWriter.writeIfChanged(data: preferredAppPNG.data, to: resPng)
          }
        } else {
          try? fm.removeItem(at: linuxIconsDir)
          try? fm.removeItem(at: resPng)
        }
        try IncrementalFileWriter.writeIfChanged(text: iconStamp, to: iconStampURL)
      }
    } else {
      try? fm.removeItem(at: resourcesDir.appendingPathComponent("AppIcon.ico"))
      try? fm.removeItem(at: resourcesDir.appendingPathComponent("AppIcon.png"))
      try? fm.removeItem(at: winMetaDir.appendingPathComponent("AppIcon.ico"))
      try? fm.removeItem(at: linuxIconsDir)
      try? fm.removeItem(at: iconStampURL)
    }

    // 4. Generate Windows manifest & resource script (.rc)
    let manifestURL = winMetaDir.appendingPathComponent("Application.manifest")
    try IncrementalFileWriter.writeIfChanged(
      text: generateWindowsManifest(target: target),
      to: manifestURL
    )

    let rcURL = winMetaDir.appendingPathComponent("AppResources.rc")
    try IncrementalFileWriter.writeIfChanged(
      text: generateWindowsRC(target: target, hasIcon: windowsIconURL != nil),
      to: rcURL
    )

    // 5. Synthesize GeneratedAssetSymbols.swift
    var generatedSymbolsURL: URL?
    if target.generateAssetSymbols {
      let (colors, images) = scanAssetSymbols(in: target.assetCatalogs, appIconName: target.appIconName)
      if !colors.isEmpty || !images.isEmpty {
        let swiftDir = stagingRoot.appendingPathComponent("GeneratedSwift")
        try fm.createDirectory(at: swiftDir, withIntermediateDirectories: true)
        let outURL = swiftDir.appendingPathComponent("GeneratedAssetSymbols.swift")
        let source = renderGeneratedAssetSymbolsSwift(colors: colors, imageNames: images)
        try IncrementalFileWriter.writeIfChanged(text: source, to: outURL)
        generatedSymbolsURL = outURL
      }
    }

    return CompiledAssets(
      resourcesDirectory: resourcesDir,
      infoPlistURL: infoPlistURL,
      windowsIconURL: windowsIconURL,
      windowsResourceScriptURL: rcURL,
      windowsManifestURL: manifestURL,
      linuxIconVariants: linuxIconVariants,
      generatedSymbolsSwiftURL: generatedSymbolsURL
    )
  }

  public func buildInfoPlistDictionary(target: ResolvedTarget) -> [String: Any] {
    var dict: [String: Any] = [:]
    if let infoURL = target.infoPlistFile,
       let raw = try? OpenStepPlistParser.parse(fileAt: infoURL) as? [String: Any]
    {
      dict = raw
    }

    for (key, value) in target.infoPlistKeys {
      if key == "LSUIElement" {
        let lower = value.lowercased()
        dict[key] = (lower == "yes" || lower == "true" || lower == "1")
      } else {
        dict[key] = value
      }
    }

    if dict["CFBundleIdentifier"] == nil { dict["CFBundleIdentifier"] = target.bundleIdentifier }
    if dict["CFBundleName"] == nil { dict["CFBundleName"] = target.productName }
    if dict["CFBundleDisplayName"] == nil {
      dict["CFBundleDisplayName"] = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
    }
    if dict["CFBundleExecutable"] == nil { dict["CFBundleExecutable"] = target.executableName }
    if dict["CFBundleShortVersionString"] == nil {
      dict["CFBundleShortVersionString"] = target.marketingVersion
    }
    if dict["CFBundleVersion"] == nil { dict["CFBundleVersion"] = target.buildVersion }
    if dict["CFBundlePackageType"] == nil { dict["CFBundlePackageType"] = "APPL" }

    var expansionMap = target.buildSettings
    expansionMap["EXECUTABLE_NAME"] = target.executableName
    expansionMap["PRODUCT_NAME"] = target.productName
    expansionMap["PRODUCT_BUNDLE_IDENTIFIER"] = target.bundleIdentifier
    expansionMap["MARKETING_VERSION"] = target.marketingVersion
    expansionMap["CURRENT_PROJECT_VERSION"] = target.buildVersion

    func expandAny(_ value: Any) -> Any {
      if let s = value as? String {
        return XcodeProjectLoader.expandVariables(in: expansionMap.merging(["__VALUE__": s]) { _, r in r })["__VALUE__"] ?? s
      }
      if let arr = value as? [Any] {
        return arr.map(expandAny)
      }
      if let sub = value as? [String: Any] {
        return sub.mapValues(expandAny)
      }
      return value
    }

    return dict.mapValues(expandAny)
  }

  private struct DesktopAppIcons {
    let windows: [ICOEncoder.PNGEntry]
    let linux: [ICOEncoder.PNGEntry]
  }

  private func computeDesktopIconsStamp(target: ResolvedTarget, platform: TargetPlatform?) -> String {
    let fm = FileManager.default
    var entries: [String] = ["v2|\(target.appIconName)|\(platform?.rawValue ?? "all")"]
    for catalogURL in target.assetCatalogs {
      DirectoryWalker.walk(at: catalogURL, skipsHiddenFiles: true) { url, _ in
        if url.pathExtension.lowercased() == "appiconset" {
          let files = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
          for file in files where file.pathExtension.lowercased() == "png" {
            if let stamp = IncrementalFileWriter.fileStamp(for: file) {
              entries.append("png|\(file.standardizedFileURL.path)|\(stamp)")
            }
          }
          return .skipDescendants
        }
        return .descend
      }
    }
    var iconBundles: [URL] = []
    for res in target.otherResources where res.pathExtension.lowercased() == "icon" {
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: res.path, isDirectory: &isDir), isDir.boolValue {
        iconBundles.append(res)
      }
    }
    if let plistDir = target.infoPlistFile?.deletingLastPathComponent() {
      let siblingIcon = plistDir.appendingPathComponent("\(target.appIconName).icon")
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: siblingIcon.path, isDirectory: &isDir), isDir.boolValue,
         !iconBundles.contains(where: { $0.standardizedFileURL.path == siblingIcon.standardizedFileURL.path })
      {
        iconBundles.append(siblingIcon)
      }
    }
    for bundle in iconBundles {
      DirectoryWalker.walk(at: bundle, skipsHiddenFiles: true) { url, isDir in
        if !isDir, let stamp = IncrementalFileWriter.fileStamp(for: url) {
          entries.append("icon|\(url.standardizedFileURL.path)|\(stamp)")
        }
        return .descend
      }
    }
    if entries.count == 1 {
      entries.append("EMPTY")
    }
    return entries.sorted().joined(separator: "\n")
  }

  private func restoreCachedDesktopIcons(
    metaIco: URL,
    resIco: URL,
    resPng: URL,
    linuxIconsDir: URL,
    stampBody: String
  ) -> (windowsIconURL: URL?, linuxIconVariants: [(size: Int, url: URL)])? {
    let fm = FileManager.default
    if stampBody.contains("\nEMPTY") || stampBody.hasPrefix("EMPTY") {
      return (nil, [])
    }
    let hasIco = fm.fileExists(atPath: metaIco.path) && fm.fileExists(atPath: resIco.path)
    var variants: [(size: Int, url: URL)] = []
    if let files = try? fm.contentsOfDirectory(at: linuxIconsDir, includingPropertiesForKeys: nil) {
      for file in files where file.pathExtension.lowercased() == "png" {
        if let size = Int(file.deletingPathExtension().lastPathComponent) {
          variants.append((size: size, url: file))
        }
      }
      variants.sort { $0.size < $1.size }
    }
    // If sources were non-empty, require at least one cached output artifact to trust the cache.
    guard hasIco || !variants.isEmpty || fm.fileExists(atPath: resPng.path) else {
      return nil
    }
    return (hasIco ? metaIco : nil, variants)
  }

  private func collectDesktopAppIcons(target: ResolvedTarget) -> DesktopAppIcons {
    let fm = FileManager.default
    var namedSets: [(name: String, entries: [ICOEncoder.PNGEntry])] = []

    for catalogURL in target.assetCatalogs {
      DirectoryWalker.walk(at: catalogURL, skipsHiddenFiles: true) { url, _ in
        if url.pathExtension.lowercased() == "appiconset" {
          let setName = url.deletingPathExtension().lastPathComponent
          let files = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
          var entries: [ICOEncoder.PNGEntry] = []
          for file in files where file.pathExtension.lowercased() == "png" {
            if let data = try? Data(contentsOf: file),
               let dims = ICOEncoder.readPNGDimensions(data: data)
            {
              entries.append(
                ICOEncoder.PNGEntry(width: dims.width, height: dims.height, data: data))
            }
          }
          if !entries.isEmpty {
            namedSets.append((name: setName, entries: entries))
          }
          return .skipDescendants
        }
        return .descend
      }
    }

    let windowsOverrideName = "\(target.appIconName)-Windows"
    let linuxOverrideName = "\(target.appIconName)-Linux"

    let windowsOverride = namedSets.first(where: {
      $0.name.caseInsensitiveCompare(windowsOverrideName) == .orderedSame
    })?.entries
    let linuxOverride = namedSets.first(where: {
      $0.name.caseInsensitiveCompare(linuxOverrideName) == .orderedSame
    })?.entries

    let sharedPNGs =
      namedSets.first(where: {
        $0.name.caseInsensitiveCompare(target.appIconName) == .orderedSame
      })?.entries
      ?? namedSets.first(where: {
        $0.name.caseInsensitiveCompare(windowsOverrideName) != .orderedSame
          && $0.name.caseInsensitiveCompare(linuxOverrideName) != .orderedSame
      })?.entries

    var chosenIconBundle: URL?
    if sharedPNGs == nil && (windowsOverride == nil || linuxOverride == nil) {
      var iconBundleCandidates: [URL] = []
      for res in target.otherResources where res.pathExtension.lowercased() == "icon" {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: res.path, isDirectory: &isDir), isDir.boolValue {
          iconBundleCandidates.append(res)
        }
      }
      if let plistDir = target.infoPlistFile?.deletingLastPathComponent() {
        let siblingIcon = plistDir.appendingPathComponent("\(target.appIconName).icon")
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: siblingIcon.path, isDirectory: &isDir), isDir.boolValue,
           !iconBundleCandidates.contains(where: { $0.standardizedFileURL.path == siblingIcon.standardizedFileURL.path })
        {
          iconBundleCandidates.append(siblingIcon)
        }
      }
      chosenIconBundle =
        iconBundleCandidates.first(where: {
          $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(target.appIconName) == .orderedSame
        }) ?? iconBundleCandidates.first
    }

    let windowsEntries: [ICOEncoder.PNGEntry]
    let linuxEntries: [ICOEncoder.PNGEntry]
    if windowsOverride == nil, linuxOverride == nil, let shared = sharedPNGs {
      let normalized = IconImageProcessor.normalizeSharedEntries(shared, trimPadding: true)
      windowsEntries = normalized.windows
      linuxEntries = normalized.linux
    } else {
      if let override = windowsOverride {
        windowsEntries = IconImageProcessor.normalizeEntries(
          override, profile: .windows, trimPadding: false)
      } else if let shared = sharedPNGs {
        windowsEntries = IconImageProcessor.normalizeEntries(
          shared, profile: .windows, trimPadding: true)
      } else if let bundle = chosenIconBundle {
        windowsEntries = IconComposerRenderer.renderIconBundle(at: bundle, profile: .windows)
      } else {
        windowsEntries = []
      }

      if let override = linuxOverride {
        linuxEntries = IconImageProcessor.normalizeEntries(
          override, profile: .linux, trimPadding: false)
      } else if let shared = sharedPNGs {
        linuxEntries = IconImageProcessor.normalizeEntries(
          shared, profile: .linux, trimPadding: true)
      } else if let bundle = chosenIconBundle {
        linuxEntries = IconComposerRenderer.renderIconBundle(at: bundle, profile: .linux)
      } else {
        linuxEntries = []
      }
    }

    return DesktopAppIcons(windows: windowsEntries, linux: linuxEntries)
  }

  private func generateWindowsManifest(target: ResolvedTarget) -> String {
    let appID = escapeXML(target.bundleIdentifier)
    let version = normalizedFourPartVersion(
      marketingVersion: target.marketingVersion, buildVersion: target.buildVersion)
    let description = escapeXML(target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName)
    return """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
      <assemblyIdentity version="\(version)" processorArchitecture="*" name="\(appID)" type="win32"/>
      <description>\(description)</description>
      <dependency>
        <dependentAssembly>
          <assemblyIdentity
            type="win32"
            name="Microsoft.Windows.Common-Controls"
            version="6.0.0.0"
            processorArchitecture="*"
            publicKeyToken="6595b64144ccf1df"
            language="*" />
        </dependentAssembly>
      </dependency>
      <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
        <application>
          <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" />
          <supportedOS Id="{1f676c76-80e1-4239-95bb-83d0f6d0da78}" />
          <supportedOS Id="{4a2f28e3-53b9-4441-ba9c-d69d4a4a6e38}" />
        </application>
      </compatibility>
      <application xmlns="urn:schemas-microsoft-com:asm.v3">
        <windowsSettings>
          <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
          <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2, PerMonitor</dpiAwareness>
          <activeCodePage xmlns="http://schemas.microsoft.com/SMI/2019/WindowsSettings">UTF-8</activeCodePage>
        </windowsSettings>
      </application>
    </assembly>
    """
  }

  private func generateWindowsRC(target: ResolvedTarget, hasIcon: Bool) -> String {
    let numericTuple = normalizedFourPartVersion(
      marketingVersion: target.marketingVersion, buildVersion: target.buildVersion
    ).replacingOccurrences(of: ".", with: ",")
    let displayName = escapeRC(target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName)
    let copyright = escapeRC(target.copyright ?? "")
    let versionStr = escapeRC(target.marketingVersion)
    let exeFile = escapeRC("\(target.executableName).exe")
    let internalName = escapeRC(target.executableName)

    var lines: [String] = ["#pragma code_page(65001)", ""]
    if hasIcon {
      lines.append("1 ICON \"AppIcon.ico\"")
    }
    lines.append("1 24 \"Application.manifest\"")
    lines.append("")
    lines.append("1 VERSIONINFO")
    lines.append("FILEVERSION \(numericTuple)")
    lines.append("PRODUCTVERSION \(numericTuple)")
    lines.append("FILEFLAGSMASK 0x3fL")
    lines.append("FILEFLAGS 0x0L")
    lines.append("FILEOS 0x40004L")
    lines.append("FILETYPE 0x1L")
    lines.append("FILESUBTYPE 0x0L")
    lines.append("BEGIN")
    lines.append("  BLOCK \"StringFileInfo\"")
    lines.append("  BEGIN")
    lines.append("    BLOCK \"040904B0\"")
    lines.append("    BEGIN")
    lines.append("      VALUE \"FileDescription\", \"\(displayName)\\0\"")
    lines.append("      VALUE \"FileVersion\", \"\(versionStr)\\0\"")
    lines.append("      VALUE \"InternalName\", \"\(internalName)\\0\"")
    lines.append("      VALUE \"LegalCopyright\", \"\(copyright)\\0\"")
    lines.append("      VALUE \"OriginalFilename\", \"\(exeFile)\\0\"")
    lines.append("      VALUE \"ProductName\", \"\(displayName)\\0\"")
    lines.append("      VALUE \"ProductVersion\", \"\(versionStr)\\0\"")
    lines.append("    END")
    lines.append("  END")
    lines.append("  BLOCK \"VarFileInfo\"")
    lines.append("  BEGIN")
    lines.append("    VALUE \"Translation\", 0x0409, 1200")
    lines.append("  END")
    lines.append("END")
    lines.append("")
    return lines.joined(separator: "\n")
  }

  private func scanAssetSymbols(
    in catalogs: [URL],
    appIconName: String
  ) -> (colors: [ResolvedColorAsset], images: [String]) {
    var colors: [ResolvedColorAsset] = []
    var images: [String] = []
    var seenColors = Set<String>()
    var seenImages = Set<String>()

    for catalogURL in catalogs {
      DirectoryWalker.walk(at: catalogURL, skipsHiddenFiles: true) { url, _ in
        let ext = url.pathExtension.lowercased()
        let name = url.deletingPathExtension().lastPathComponent
        if ext == "colorset" {
          if seenColors.insert(name).inserted {
            colors.append(parseColorSet(named: name, at: url))
          }
          return .skipDescendants
        } else if ext == "imageset" {
          if name != appIconName && seenImages.insert(name).inserted { images.append(name) }
          return .skipDescendants
        } else if ext == "appiconset" {
          return .skipDescendants
        }
        return .descend
      }
    }
    return (colors.sorted { $0.name < $1.name }, images.sorted())
  }

  private func parseColorSet(named name: String, at colorSetURL: URL) -> ResolvedColorAsset {
    let fallback = ResolvedColorAsset.RGBA(r: 0.0, g: 0.478, b: 1.0, a: 1.0)
    let contentsURL = colorSetURL.appendingPathComponent("Contents.json")
    guard let data = try? Data(contentsOf: contentsURL),
          let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let entries = root["colors"] as? [[String: Any]]
    else {
      return ResolvedColorAsset(name: name, light: fallback, dark: fallback)
    }

    func parseComponent(_ raw: Any?) -> Double? {
      if let d = raw as? Double {
        let normalized = d > 1.0 ? d / 255.0 : d
        return min(max(normalized, 0.0), 1.0)
      }
      if let n = raw as? NSNumber {
        let d = n.doubleValue
        let normalized = d > 1.0 ? d / 255.0 : d
        return min(max(normalized, 0.0), 1.0)
      }
      if let s = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
        let lower = s.lowercased()
        if lower.hasPrefix("0x"), let hexVal = UInt64(lower.dropFirst(2), radix: 16) {
          return min(max(Double(hexVal) / 255.0, 0.0), 1.0)
        }
        if s.contains("."), let d = Double(s) {
          return min(max(d, 0.0), 1.0)
        }
        if let d = Double(s) {
          let normalized = d > 1.0 ? d / 255.0 : d
          return min(max(normalized, 0.0), 1.0)
        }
      }
      return nil
    }

    var lightColor: ResolvedColorAsset.RGBA?
    var darkColor: ResolvedColorAsset.RGBA?

    for entry in entries {
      guard let colorObj = entry["color"] as? [String: Any],
            let comps = colorObj["components"] as? [String: Any],
            let r = parseComponent(comps["red"]),
            let g = parseComponent(comps["green"]),
            let b = parseComponent(comps["blue"])
      else {
        continue
      }
      let a = parseComponent(comps["alpha"]) ?? 1.0
      let rgba = ResolvedColorAsset.RGBA(r: r, g: g, b: b, a: a)

      let appearances = entry["appearances"] as? [[String: Any]] ?? []
      let isDark = appearances.contains { item in
        (item["value"] as? String)?.lowercased() == "dark"
      }
      let isLightExplicit = appearances.contains { item in
        (item["value"] as? String)?.lowercased() == "light"
      }
      if isDark {
        if darkColor == nil { darkColor = rgba }
      } else if isLightExplicit || appearances.isEmpty {
        if lightColor == nil { lightColor = rgba }
      }
    }

    let resolvedLight = lightColor ?? darkColor ?? fallback
    let resolvedDark = darkColor ?? resolvedLight
    return ResolvedColorAsset(name: name, light: resolvedLight, dark: resolvedDark)
  }

  public func renderGeneratedAssetSymbolsSwift(
    colors: [ResolvedColorAsset],
    imageNames: [String]
  ) -> String {
    var out: [String] = [
      "// AUTO-GENERATED BY CrossXcodeBuild. DO NOT EDIT.",
      "#if CROSS_SWIFTUI_ESSENTIALS || CROSS_SWIFTUI_ZERO_FOUNDATION",
      "#if canImport(SwiftUI)",
      "import SwiftUI",
      "#elseif canImport(CrossSwiftUIRuntime)",
      "import CrossSwiftUIRuntime",
      "#elseif canImport(CrossFoundation)",
      "import CrossFoundation",
      "#endif",
      "#else",
      "import Foundation",
      "#endif",
      "",
      "#if CROSS_SWIFTUI_HARMONY || os(Android)",
      "private let _crossSwiftAssetBundle: Bundle? = nil",
      "#else",
      "private let _crossSwiftAssetBundle: Bundle? = .main",
      "#endif",
      "",
    ]

    if !colors.isEmpty {
      out += [
        "struct ColorResource: Hashable, @unchecked Sendable {",
        "  let name: String",
        "  let bundle: Bundle?",
        "  let lightRed: Double",
        "  let lightGreen: Double",
        "  let lightBlue: Double",
        "  let lightAlpha: Double",
        "  let darkRed: Double",
        "  let darkGreen: Double",
        "  let darkBlue: Double",
        "  let darkAlpha: Double",
        "",
        "  init(",
        "    name: String,",
        "    bundle: Bundle? = nil,",
        "    lightRed: Double,",
        "    lightGreen: Double,",
        "    lightBlue: Double,",
        "    lightAlpha: Double,",
        "    darkRed: Double,",
        "    darkGreen: Double,",
        "    darkBlue: Double,",
        "    darkAlpha: Double",
        "  ) {",
        "    self.name = name",
        "    self.bundle = bundle",
        "    self.lightRed = lightRed",
        "    self.lightGreen = lightGreen",
        "    self.lightBlue = lightBlue",
        "    self.lightAlpha = lightAlpha",
        "    self.darkRed = darkRed",
        "    self.darkGreen = darkGreen",
        "    self.darkBlue = darkBlue",
        "    self.darkAlpha = darkAlpha",
        "  }",
        "}",
        "",
        "extension ColorResource {",
      ]
      for item in colors {
        let ident = Self.swiftIdentifier(from: item.name)
        out.append(
          "  static let \(ident) = ColorResource(name: \"\(escapeSwiftString(item.name))\", bundle: _crossSwiftAssetBundle, lightRed: \(item.light.r), lightGreen: \(item.light.g), lightBlue: \(item.light.b), lightAlpha: \(item.light.a), darkRed: \(item.dark.r), darkGreen: \(item.dark.g), darkBlue: \(item.dark.b), darkAlpha: \(item.dark.a))"
        )
      }
      out.append("}")
      out.append("")
    }

    if !imageNames.isEmpty {
      out += [
        "struct ImageResource: Hashable, @unchecked Sendable {",
        "  let name: String",
        "  let bundle: Bundle?",
        "",
        "  init(name: String, bundle: Bundle? = nil) {",
        "    self.name = name",
        "    self.bundle = bundle",
        "  }",
        "}",
        "",
        "extension ImageResource {",
      ]
      for raw in imageNames {
        let ident = Self.swiftIdentifier(from: raw)
        out.append("  static let \(ident) = ImageResource(name: \"\(escapeSwiftString(raw))\", bundle: _crossSwiftAssetBundle)")
      }
      out.append("}")
      out.append("")
    }

    out.append("#if canImport(SwiftUI)")
    out.append("#if !(CROSS_SWIFTUI_ESSENTIALS || CROSS_SWIFTUI_ZERO_FOUNDATION)")
    out.append("import SwiftUI")
    out.append("#endif")
    out.append("")

    if !colors.isEmpty {
      out += [
        "extension Color {",
        "  init(_ resource: ColorResource) {",
        "    self.init { scheme in",
        "      scheme == .dark",
        "        ? (resource.darkRed, resource.darkGreen, resource.darkBlue, resource.darkAlpha)",
        "        : (resource.lightRed, resource.lightGreen, resource.lightBlue, resource.lightAlpha)",
        "    }",
        "  }",
        "}",
        "",
        "extension ShapeStyle where Self == Color {",
      ]
      for item in colors {
        let ident = Self.swiftIdentifier(from: item.name)
        out.append("  static var \(ident): Color { Color(.\(ident)) }")
      }
      out.append("}")
      out.append("")
    }

    if !imageNames.isEmpty {
      out += [
        "extension Image {",
        "  init(_ resource: ImageResource) {",
        "    self.init(resource.name, bundle: resource.bundle)",
        "  }",
        "",
      ]
      for raw in imageNames {
        let ident = Self.swiftIdentifier(from: raw)
        out.append("  static var \(ident): Image { Image(.\(ident)) }")
      }
      out.append("}")
      out.append("")
    }

    out.append("#endif")
    out.append("")

    if !colors.isEmpty || !imageNames.isEmpty {
      out.append("#if canImport(AppKit)")
      out.append("import AppKit")
      out.append("")
      if !colors.isEmpty {
        out += [
          "extension NSColor {",
          "  convenience init(resource: ColorResource) {",
          "    self.init(name: resource.name) { appearance in",
          "      let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua",
          "      return NSColor(",
          "        srgbRed: isDark ? resource.darkRed : resource.lightRed,",
          "        green: isDark ? resource.darkGreen : resource.lightGreen,",
          "        blue: isDark ? resource.darkBlue : resource.lightBlue,",
          "        alpha: isDark ? resource.darkAlpha : resource.lightAlpha",
          "      )",
          "    }",
          "  }",
          "}",
          "",
        ]
      }
      if !imageNames.isEmpty {
        out += [
          "extension NSImage {",
          "  convenience init(resource: ImageResource) {",
          "    if let resolved = Self.resolveAssetPath(named: resource.name),",
          "       FileManager.default.fileExists(atPath: resolved),",
          "       NSImage(contentsOfFile: resolved) != nil",
          "    {",
          "      self.init(contentsOfFile: resolved)!",
          "    } else {",
          "      self.init(size: .zero)",
          "    }",
          "  }",
          "}",
          "",
        ]
      }
      out.append("#endif")
      out.append("")

      out.append("#if canImport(UIKit)")
      out.append("import UIKit")
      out.append("#if !os(macOS) && canImport(CrossSwiftUI)")
      out.append("import CrossSwiftUI")
      out.append("#endif")
      out.append("")
      if !colors.isEmpty {
        out += [
          "extension UIColor {",
          "  convenience init(resource: ColorResource) {",
          "    #if !os(macOS) && canImport(CrossSwiftUI)",
          "      _installCrossSwiftUIBootstrap()",
          "    #endif",
          "    self.init { traits in",
          "      let isDark = traits.userInterfaceStyle == .dark",
          "      return UIColor(",
          "        red: isDark ? resource.darkRed : resource.lightRed,",
          "        green: isDark ? resource.darkGreen : resource.lightGreen,",
          "        blue: isDark ? resource.darkBlue : resource.lightBlue,",
          "        alpha: isDark ? resource.darkAlpha : resource.lightAlpha",
          "      )",
          "    }",
          "  }",
          "}",
          "",
        ]
      }
      if !imageNames.isEmpty {
        out += [
          "extension UIImage {",
          "  convenience init(resource: ImageResource) {",
          "    #if !os(macOS) && canImport(CrossSwiftUI)",
          "      _installCrossSwiftUIBootstrap()",
          "    #endif",
          "    #if !os(macOS) && canImport(CrossUIKit)",
          "      if let resolved = Self.resolveAssetPath(named: resource.name, in: resource.bundle),",
          "         FileManager.default.fileExists(atPath: resolved),",
          "         UIImage(contentsOfFile: resolved) != nil",
          "      {",
          "        self.init(contentsOfFile: resolved)!",
          "      } else {",
          "        self.init()",
          "      }",
          "    #else",
          "      self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!",
          "    #endif",
          "  }",
          "}",
          "",
        ]
      }
      out.append("#endif")
      out.append("")
    }

    return out.joined(separator: "\n")
  }

  public static func swiftIdentifier(from assetName: String) -> String {
    let tokens = assetName.split { ch in
      !(ch.isLetter || ch.isNumber)
    }.map(String.init)
    guard !tokens.isEmpty else { return "_asset" }

    var parts: [String] = []
    for (idx, token) in tokens.enumerated() {
      if idx == 0 {
        let chars = Array(token)
        var prefixCount = 0
        while prefixCount < chars.count && chars[prefixCount].isUppercase {
          prefixCount += 1
        }
        if prefixCount == 0 {
          parts.append(token)
        } else if prefixCount == 1 {
          parts.append(chars[0].lowercased() + String(chars.dropFirst()))
        } else if prefixCount == chars.count {
          parts.append(token.lowercased())
        } else {
          let lowered = String(chars[0..<(prefixCount - 1)]).lowercased()
          parts.append(lowered + String(chars[(prefixCount - 1)...]))
        }
      } else {
        parts.append(token.prefix(1).uppercased() + token.dropFirst())
      }
    }

    var ident = parts.joined()
    if let first = ident.first, first.isNumber {
      ident = "_" + ident
    }
    let keywords: Set<String> = [
      "class", "struct", "enum", "protocol", "extension", "func", "var", "let", "default",
      "switch", "case", "import", "return", "true", "false", "nil", "self", "Self", "in",
      "for", "while", "if", "else", "as", "is", "try", "catch", "throw", "public", "private",
      "internal", "static", "init", "deinit", "typealias", "associatedtype", "operator",
    ]
    if keywords.contains(ident) {
      return "`\(ident)`"
    }
    return ident
  }

  private func normalizedFourPartVersion(marketingVersion: String, buildVersion: String) -> String {
    let rawParts = marketingVersion
      .split(separator: ".")
      .map { $0.prefix(while: { $0.isNumber }) }
      .compactMap { Int($0) }
    let major = rawParts.count > 0 ? rawParts[0] : 1
    let minor = rawParts.count > 1 ? rawParts[1] : 0
    let patch = rawParts.count > 2 ? rawParts[2] : 0
    let buildNum = Int(buildVersion.prefix(while: { $0.isNumber })) ?? (rawParts.count > 3 ? rawParts[3] : 0)
    return "\(major).\(minor).\(patch).\(buildNum)"
  }

  private func escapeXML(_ value: String) -> String { CodegenEscaping.xml(value) }
  private func escapeRC(_ value: String) -> String { CodegenEscaping.windowsRC(value) }
  private func escapeSwiftString(_ value: String) -> String { CodegenEscaping.swiftString(value) }
}
