import Foundation

/// Native HarmonyOS ArkUI builder.
///
/// Compiles `CrossUIBridge`, `SwiftArkUI`, `SwiftArkUIHarmony`, pure-Swift
/// local SwiftPM dependencies, and the app's pure-Swift
/// sources to `aarch64-swift-linux-musl` object files; stages a self-contained
/// Stage-model HarmonyOS Hvigor project copying `GeneratedDispatcher.ets` and
/// `ArkUINAPI.cpp` from `Sources/SwiftArkUI/Harmony/` using the generic
/// `libswiftarkui` / `swiftarkui` N-API module name; and invokes `hvigorw assembleHap`.
public enum SwiftArkUIBuilder {
  public static let nativeModuleName = "swiftarkui"
  public static let nativeLibraryName = "libswiftarkui.so"

  static let entrySwift = """
  import SwiftArkUIHarmony

  @_cdecl("swift_arkui_app_bootstrap")
  public func registerArkUIApp() {
    SwiftArkUIHarmonyHost.registerSession(makeArkUISession)
  }
  """

  /// Cross-compiles the native `SwiftArkUI` modules and app target for `aarch64-swift-linux-musl`.
  public static func build(
    project: ResolvedXcodeProject,
    configuration: BuildConfiguration,
    buildRoot: URL,
    compiledAssets: CompiledAssets,
    crossSwiftRoot: URL,
    quiet: Bool = false
  ) throws -> HarmonyBuildArtifacts {
    let fm = FileManager.default
    let sdkURL = try HarmonyBuilder.resolveStaticLinuxSDK(crossSwiftRoot: crossSwiftRoot)
    let resourcesURL = sdkURL.appendingPathComponent("usr/lib/swift_static")
    let librariesURL = resourcesURL.appendingPathComponent("linux-static")
    let runtimeDir = buildRoot.appendingPathComponent("runtime")
    try fm.createDirectory(at: runtimeDir, withIntermediateDirectories: true)

    let swiftcTool = try HarmonyBuilder.locateHarmonySwiftc()
    let home = fm.homeDirectoryForCurrentUser
    var pathParts = [
      home.appendingPathComponent(".swiftly/bin").path,
      home.appendingPathComponent(".local/share/swiftly/bin").path,
    ]
    if let existing = ProcessRunner.environmentValue("PATH"), !existing.isEmpty {
      pathParts.append(existing)
    }
    let envOverrides = ["PATH": pathParts.joined(separator: ":")]

    // 1. Stage Swift Static Linux runtime archives and strip local-exec TLS object from libc++abi.a
    let staticArchiveNames = [
      "libswiftCore.a",
      "libswift_Concurrency.a",
      "libswift_StringProcessing.a",
      "libswift_RegexParser.a",
      "libswiftMusl.a",
      "libswiftSynchronization.a",
      "libswiftDispatch.a",
      "libdispatch.a",
      "libBlocksRuntime.a",
    ]
    for archive in staticArchiveNames {
      let src = librariesURL.appendingPathComponent(archive)
      let dst = runtimeDir.appendingPathComponent(archive)
      if fm.fileExists(atPath: src.path) {
        try IncrementalFileWriter.copyFileIfChanged(from: src, to: dst)
      }
    }
    let optionalArchives = configuration == .debug
      ? ["libswiftSwiftOnoneSupport.a", "libswiftObservation.a"]
      : ["libswiftObservation.a"]
    for archive in optionalArchives {
      let src = librariesURL.appendingPathComponent(archive)
      let dst = runtimeDir.appendingPathComponent(archive)
      if fm.fileExists(atPath: src.path) {
        try IncrementalFileWriter.copyFileIfChanged(from: src, to: dst)
      }
    }
    let swiftRT = librariesURL.appendingPathComponent("aarch64/swiftrt.o")
    if fm.fileExists(atPath: swiftRT.path) {
      try IncrementalFileWriter.copyFileIfChanged(
        from: swiftRT,
        to: runtimeDir.appendingPathComponent("swiftrt.o")
      )
    }
    let usrLibs = sdkURL.appendingPathComponent("usr/lib")
    let libcxxSrc = usrLibs.appendingPathComponent("libc++.a")
    if fm.fileExists(atPath: libcxxSrc.path) {
      try IncrementalFileWriter.copyFileIfChanged(
        from: libcxxSrc,
        to: runtimeDir.appendingPathComponent("libc++.a")
      )
    }
    let libcxxabiSrc = usrLibs.appendingPathComponent("libc++abi.a")
    let libcxxabiDst = runtimeDir.appendingPathComponent("libc++abi.a")
    let libcxxabiStamp = runtimeDir.appendingPathComponent(".libc++abi.stripped.stamp")
    if fm.fileExists(atPath: libcxxabiSrc.path) {
      let srcStamp = IncrementalFileWriter.fileStamp(for: libcxxabiSrc)
      let alreadyStripped = srcStamp != nil
        && fm.fileExists(atPath: libcxxabiDst.path)
        && (try? String(contentsOf: libcxxabiStamp, encoding: .utf8)) == srcStamp
      if !alreadyStripped {
        try IncrementalFileWriter.copyFileIfChanged(from: libcxxabiSrc, to: libcxxabiDst)
        if let llvmAr = locateLLVMAr(near: swiftcTool.executable) {
          _ = try? ProcessRunner.run(
            executable: llvmAr,
            arguments: ["d", libcxxabiDst.path, "cxa_exception_storage.cpp.o"],
            workingDirectory: runtimeDir,
            environmentOverrides: envOverrides
          )
        }
        if let srcStamp {
          _ = try? IncrementalFileWriter.writeIfChanged(text: srcStamp, to: libcxxabiStamp)
        }
      }
    }

    let optFlags: [String] = configuration == .release
      ? ["-Osize", "-Xllvm", "-function-sections", "-Xllvm", "-data-sections"]
      : ["-Onone"]

    func compileSwiftModule(
      moduleName: String,
      outputStem: String,
      sources: [URL],
      extraFlags: [String] = [],
      dependencyOutputs: [URL] = [],
      allowCache: Bool = false
    ) throws -> URL {
      let objURL = runtimeDir.appendingPathComponent("\(outputStem).o")
      let modURL = runtimeDir.appendingPathComponent("\(moduleName).swiftmodule")
      if allowCache && HarmonyBuilder.isUpToDate(outputs: [objURL, modURL], inputs: sources + dependencyOutputs) {
        return objURL
      }
      let args = swiftcTool.prefixArgs + [
        "-target", "aarch64-swift-linux-musl",
        "-sdk", sdkURL.path,
        "-resource-dir", resourcesURL.path,
        "-static-stdlib",
        "-swift-version", "5",
        "-parse-as-library",
        "-whole-module-optimization",
        "-emit-object",
        "-emit-module",
      ] + optFlags + [
        "-I", runtimeDir.path,
        "-module-name", moduleName,
        "-emit-module-path", modURL.path,
        "-o", objURL.path,
      ] + extraFlags + sources.map(\.path) + swiftcTool.suffixArgs

      let logURL = buildRoot.appendingPathComponent("harmony-arkui-\(moduleName).log")
      if !quiet {
        ProcessRunner.writeStdoutLine(
          "Compiling HarmonyOS SwiftArkUI module \(moduleName) (\(sources.count) file(s)) — log: \(logURL.path)"
        )
      }
      let res = try ProcessRunner.run(
        executable: swiftcTool.executable,
        arguments: args,
        workingDirectory: buildRoot,
        environmentOverrides: envOverrides,
        logFile: logURL,
        echoOutput: !quiet
      )
      if res.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "\(swiftcTool.executable.path) \(args.joined(separator: " "))",
          exitCode: res.exitCode,
          output: res.stdout
        )
      }
      return objURL
    }

    // 2. Compile CrossUICore, CrossUIBridge, SwiftArkUI, SwiftArkUIHarmony
    let uiCoreSources = HarmonyBuilder.collectSwiftFiles(
      in: crossSwiftRoot.appendingPathComponent("Sources/CrossUICore")
    )
    guard !uiCoreSources.isEmpty else {
      throw BuildBackendError.toolMissing("Missing CrossUICore sources.")
    }
    _ = try compileSwiftModule(
      moduleName: "CrossUICore",
      outputStem: "CrossUICore",
      sources: uiCoreSources,
      extraFlags: ["-package-name", "CrossSwift"],
      allowCache: true
    )
    let uiCoreModURL = runtimeDir.appendingPathComponent("CrossUICore.swiftmodule")

    let coreSources = HarmonyBuilder.collectSwiftFiles(
      in: crossSwiftRoot.appendingPathComponent("Sources/CrossUIBridge")
    )
    guard !coreSources.isEmpty else {
      throw BuildBackendError.toolMissing("Missing CrossUIBridge sources.")
    }
    _ = try compileSwiftModule(
      moduleName: "CrossUIBridge",
      outputStem: "CrossUIBridge",
      sources: coreSources,
      extraFlags: ["-package-name", "CrossSwift"],
      dependencyOutputs: [uiCoreModURL],
      allowCache: true
    )
    let coreModURL = runtimeDir.appendingPathComponent("CrossUIBridge.swiftmodule")

    let arkUISources = ["Runtime", "Generated"].flatMap {
      HarmonyBuilder.collectSwiftFiles(in: crossSwiftRoot.appendingPathComponent("Sources/SwiftArkUI/\($0)"))
    }
    guard !arkUISources.isEmpty else {
      throw BuildBackendError.toolMissing("Missing SwiftArkUI sources.")
    }
    _ = try compileSwiftModule(
      moduleName: "SwiftArkUI",
      outputStem: "SwiftArkUI",
      sources: arkUISources,
      extraFlags: ["-package-name", "CrossSwift"],
      dependencyOutputs: [uiCoreModURL, coreModURL],
      allowCache: true
    )
    let arkUIModURL = runtimeDir.appendingPathComponent("SwiftArkUI.swiftmodule")

    let harmonyHostFile = crossSwiftRoot.appendingPathComponent(
      "Sources/SwiftArkUI/Harmony/HarmonyHost.swift"
    )
    guard fm.fileExists(atPath: harmonyHostFile.path) else {
      throw BuildBackendError.toolMissing(
        "Missing HarmonyHost.swift at '\(harmonyHostFile.path)'."
      )
    }
    _ = try compileSwiftModule(
      moduleName: "SwiftArkUIHarmony",
      outputStem: "SwiftArkUIHarmony",
      sources: [harmonyHostFile],
      extraFlags: ["-package-name", "CrossSwift"],
      dependencyOutputs: [uiCoreModURL, coreModURL, arkUIModURL],
      allowCache: true
    )
    let harmonyModURL = runtimeDir.appendingPathComponent("SwiftArkUIHarmony.swiftmodule")

    var internalObjectNames: [String] = []
    var dependencyModURLs: [URL] = [uiCoreModURL, coreModURL, arkUIModURL, harmonyModURL]

    // 3. Compile pure-Swift local SwiftPM package targets (e.g. DazzUIMobile)
    let localTargets = SwiftSourceUtilities.collectLocalPackageTargets(from: project, platform: .harmonyos)
    for local in localTargets {
      _ = try compileSwiftModule(
        moduleName: local.targetName,
        outputStem: local.targetName,
        sources: local.swiftSources,
        dependencyOutputs: dependencyModURLs,
        allowCache: true
      )
      dependencyModURLs.append(runtimeDir.appendingPathComponent("\(local.targetName).swiftmodule"))
      internalObjectNames.append("\(local.targetName).o")
    }

    // 4. Compile internal Xcode targets (pure-Swift sources only)
    for internalTarget in project.internalTargets {
      let pureSources = SwiftSourceUtilities.filterPureSwiftSources(
        internalTarget.swiftSources,
        platform: .harmonyos
      )
      guard !pureSources.isEmpty else { continue }
      _ = try compileSwiftModule(
        moduleName: internalTarget.name,
        outputStem: internalTarget.name,
        sources: pureSources,
        dependencyOutputs: dependencyModURLs,
        allowCache: true
      )
      dependencyModURLs.append(runtimeDir.appendingPathComponent("\(internalTarget.name).swiftmodule"))
      internalObjectNames.append("\(internalTarget.name).o")
    }

    // 5. Select pure-Swift app sources, auto-generate HarmonyEntry.swift if needed, and compile main target
    let mainTarget = project.mainTarget
    var mainSources = try SwiftSourceUtilities.selectAppSources(
      for: mainTarget,
      platform: .harmonyos
    )
    let bridgeDir = buildRoot.appendingPathComponent("HarmonyArkUIBridge")
    try fm.createDirectory(at: bridgeDir, withIntermediateDirectories: true)
    let entryURL = bridgeDir.appendingPathComponent("CrossSwiftEntry.swift")
    try IncrementalFileWriter.writeIfChanged(text: entrySwift, to: entryURL)
    mainSources.append(entryURL)

    var mainFlags: [String] = []
    for cond in mainTarget.activeCompilationConditions {
      if cond == "DEBUG" && configuration != .debug { continue }
      mainFlags += ["-D", cond]
    }

    let appObjectURL = try compileSwiftModule(
      moduleName: mainTarget.executableName,
      outputStem: mainTarget.executableName,
      sources: mainSources,
      extraFlags: mainFlags,
      dependencyOutputs: dependencyModURLs
    )

    _ = compiledAssets
    return HarmonyBuildArtifacts(
      runtimeDirectory: runtimeDir,
      appObjectURL: appObjectURL,
      internalObjectNames: internalObjectNames,
      staticLinuxSDKURL: sdkURL,
      nativeAPISwiftRoot: nil,
      usesDesktopShims: false,
      usesSwiftArkUI: true
    )
  }

  /// Stages a complete Stage-model HarmonyOS Hvigor project wired to `libswiftarkui`
  /// and assembles the HAP automatically when DevEco Studio is installed.
  public static func stageProject(
    project: ResolvedXcodeProject,
    harmonyArtifacts: HarmonyBuildArtifacts,
    compiledAssets: CompiledAssets,
    crossSwiftRoot: URL,
    destinationDir: URL,
    quiet: Bool = false,
    assembleHAP: Bool = true
  ) throws -> URL? {
    let fm = FileManager.default
    let target = project.mainTarget
    let displayName = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
    let versionCode = Int(target.buildVersion.prefix(while: { $0.isNumber })) ?? 1
    let pkgSlug = ProcessRunner.sanitizedSlug(target.executableName)
      .lowercased()
      .replacingOccurrences(of: "-", with: "")
    let ohPackageName = pkgSlug.isEmpty ? nativeModuleName : pkgSlug

    // Sync compiled ARM64 runtime objects and archives into <destinationDir>/runtime
    let runtimeDest = destinationDir.appendingPathComponent("runtime")
    try IncrementalFileWriter.syncDirectory(from: harmonyArtifacts.runtimeDirectory, to: runtimeDest)

    let appScopeElemDir = destinationDir.appendingPathComponent("AppScope/resources/base/element")
    let appScopeMediaDir = destinationDir.appendingPathComponent("AppScope/resources/base/media")
    let hvigorDir = destinationDir.appendingPathComponent("hvigor")
    let cppDir = destinationDir.appendingPathComponent("entry/src/main/cpp")
    let typesDir = cppDir.appendingPathComponent("types/lib\(nativeModuleName)")
    let etsAbilityDir = destinationDir.appendingPathComponent("entry/src/main/ets/entryability")
    let etsPagesDir = destinationDir.appendingPathComponent("entry/src/main/ets/pages")
    let entryElemDir = destinationDir.appendingPathComponent("entry/src/main/resources/base/element")
    let entryMediaDir = destinationDir.appendingPathComponent("entry/src/main/resources/base/media")
    let entryProfileDir = destinationDir.appendingPathComponent("entry/src/main/resources/base/profile")
    let rawfileResDir = destinationDir.appendingPathComponent("entry/src/main/resources/rawfile/Resources")

    for dir in [
      appScopeElemDir, appScopeMediaDir, hvigorDir, cppDir, typesDir,
      etsAbilityDir, etsPagesDir, entryElemDir, entryMediaDir, entryProfileDir,
      rawfileResDir.deletingLastPathComponent(),
    ] {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try IncrementalFileWriter.syncDirectory(from: compiledAssets.resourcesDirectory, to: rawfileResDir)

    try HarmonyBuilder.stageAppIcon(
      from: compiledAssets.resourcesDirectory, in: [appScopeMediaDir, entryMediaDir]
    )

    let targetSdkVersion = target.buildSettings["HARMONY_SDK_VERSION"]
      ?? ProcessRunner.environmentValue("HARMONY_SDK_VERSION")
      ?? "26.0.0"
    let compatibleSdkVersion = target.buildSettings["HARMONY_COMPATIBLE_SDK_VERSION"]
      ?? ProcessRunner.environmentValue("HARMONY_COMPATIBLE_SDK_VERSION")
      ?? targetSdkVersion
    let rawAbis = target.buildSettings["HARMONY_ABIS"]
      ?? ProcessRunner.environmentValue("HARMONY_ABIS")
      ?? "arm64-v8a"
    let abiList = ToolchainDiscovery.parseDelimitedList(rawAbis, defaultValue: ["arm64-v8a"])
    let abiJSON = abiList
      .map { "\"\(CodegenEscaping.json($0))\"" }
      .joined(separator: ", ")

    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "app": {
          "bundleName": "\(CodegenEscaping.json(target.bundleIdentifier))",
          "vendor": "CrossSwift",
          "versionCode": \(versionCode),
          "versionName": "\(CodegenEscaping.json(target.marketingVersion))",
          "icon": "$media:icon",
          "label": "$string:app_name"
        }
      }
      """,
      to: destinationDir.appendingPathComponent("AppScope/app.json5")
    )

    try HarmonyBuilder.stageLabel(displayName, key: "app_name", in: appScopeElemDir)
    try HarmonyBuilder.stageLabel(displayName, key: "entry_name", in: entryElemDir)
    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "color": [
          { "name": "background", "value": "#FFFFFF" }
        ]
      }
      """,
      to: entryElemDir.appendingPathComponent("color.json")
    )
    try IncrementalFileWriter.writeIfChanged(
      text: "{ \"src\": [\"pages/Index\"] }\n",
      to: entryProfileDir.appendingPathComponent("main_pages.json")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "app": {
          "signingConfigs": [],
          "products": [
            {
              "name": "default",
              "targetSdkVersion": "\(CodegenEscaping.json(targetSdkVersion))",
              "compatibleSdkVersion": "\(CodegenEscaping.json(compatibleSdkVersion))",
              "runtimeOS": "HarmonyOS",
              "buildOption": {
                "strictMode": {
                  "caseSensitiveCheck": true,
                  "useNormalizedOHMUrl": true
                }
              }
            }
          ],
          "buildModeSet": [
            { "name": "debug" },
            { "name": "release" }
          ]
        },
        "modules": [
          {
            "name": "entry",
            "srcPath": "./entry",
            "targets": [
              { "name": "default", "applyToProducts": ["default"] }
            ]
          }
        ]
      }
      """,
      to: destinationDir.appendingPathComponent("build-profile.json5")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "modelVersion": "\(CodegenEscaping.json(targetSdkVersion))",
        "name": "\(CodegenEscaping.json(ohPackageName))",
        "version": "\(HarmonyBuilder.packageVersion(target.marketingVersion))",
        "dependencies": {}
      }
      """,
      to: destinationDir.appendingPathComponent("oh-package.json5")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: "import { appTasks } from '@ohos/hvigor-ohos-plugin';\nexport default { system: appTasks };\n",
      to: destinationDir.appendingPathComponent("hvigorfile.ts")
    )
    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "modelVersion": "\(CodegenEscaping.json(targetSdkVersion))",
        "dependencies": {},
        "execution": { "daemon": false, "parallel": false },
        "nodeOptions": { "maxOldSpaceSize": 2048 }
      }
      """,
      to: hvigorDir.appendingPathComponent("hvigor-config.json5")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "apiType": "stageMode",
        "buildOption": {
          "externalNativeOptions": {
            "path": "./src/main/cpp/CMakeLists.txt",
            "abiFilters": [\(abiJSON)]
          }
        },
        "targets": [{ "name": "default" }]
      }
      """,
      to: destinationDir.appendingPathComponent("entry/build-profile.json5")
    )
    try IncrementalFileWriter.writeIfChanged(
      text: "import { hapTasks } from '@ohos/hvigor-ohos-plugin';\nexport default { system: hapTasks };\n",
      to: destinationDir.appendingPathComponent("entry/hvigorfile.ts")
    )
    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "name": "entry",
        "version": "\(HarmonyBuilder.packageVersion(target.marketingVersion))",
        "dependencies": {
          "\(nativeLibraryName)": "file:./src/main/cpp/types/lib\(nativeModuleName)"
        }
      }
      """,
      to: destinationDir.appendingPathComponent("entry/oh-package.json5")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "module": {
          "name": "entry",
          "type": "entry",
          "mainElement": "EntryAbility",
          "deviceTypes": ["phone", "tablet", "2in1"],
          "deliveryWithInstall": true,
          "installationFree": false,
          "pages": "$profile:main_pages",
          "abilities": [
            {
              "name": "EntryAbility",
              "srcEntry": "./ets/entryability/EntryAbility.ets",
              "icon": "$media:icon",
              "label": "$string:entry_name",
              "startWindowIcon": "$media:icon",
              "startWindowBackground": "$color:background",
              "exported": true,
              "skills": [{ "entities": ["entity.system.home"], "actions": ["ohos.want.action.home"] }]
            }
          ]
        }
      }
      """,
      to: destinationDir.appendingPathComponent("entry/src/main/module.json5")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      {
        "name": "\(nativeLibraryName)",
        "types": "./Index.d.ts",
        "version": "1.0.0",
        "description": "SwiftArkUI HarmonyOS native module"
      }
      """,
      to: typesDir.appendingPathComponent("oh-package.json5")
    )
    try IncrementalFileWriter.writeIfChanged(
      text: """
      export const configureResources: (directory: string, language: string) => void;
      export const getSwiftSchemaJson: () => string;
      export const mount: (hostSchemaJson: string, onBatch: (batchJson: string) => void) => string;
      export const dispatchEvent: (eventJson: string) => number;
      export const beginNewEpoch: () => number;
      export const unmount: () => void;
      """,
      to: typesDir.appendingPathComponent("Index.d.ts")
    )

    // Copy GeneratedDispatcher.ets and ArkUINAPI.cpp from Sources/SwiftArkUI/Harmony/
    let dispatcherSrc = crossSwiftRoot.appendingPathComponent(
      "Sources/SwiftArkUI/Harmony/ArkTS/GeneratedDispatcher.ets"
    )
    guard fm.fileExists(atPath: dispatcherSrc.path) else {
      throw BuildBackendError.toolMissing(
        "Missing GeneratedDispatcher.ets at '\(dispatcherSrc.path)'."
      )
    }
    try IncrementalFileWriter.copyFileIfChanged(
      from: dispatcherSrc,
      to: etsPagesDir.appendingPathComponent("GeneratedDispatcher.ets")
    )

    let shimSrc = crossSwiftRoot.appendingPathComponent(
      "Sources/SwiftArkUI/Harmony/NAPI/ArkUINAPI.cpp"
    )
    guard fm.fileExists(atPath: shimSrc.path) else {
      throw BuildBackendError.toolMissing(
        "Missing ArkUINAPI.cpp at '\(shimSrc.path)'."
      )
    }
    try IncrementalFileWriter.copyFileIfChanged(
      from: shimSrc,
      to: cppDir.appendingPathComponent("ArkUINAPI.cpp")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: renderCMakeLists(
        executableName: target.executableName,
        internalObjectNames: harmonyArtifacts.internalObjectNames,
        configuration: project.configuration
      ),
      to: cppDir.appendingPathComponent("CMakeLists.txt")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: renderEntryAbilityETS(logTag: target.productName),
      to: etsAbilityDir.appendingPathComponent("EntryAbility.ets")
    )
    try IncrementalFileWriter.writeIfChanged(
      text: renderIndexETS(logTag: target.productName),
      to: etsPagesDir.appendingPathComponent("Index.ets")
    )

    // If DevEco Studio is installed, run ohpm install + hvigorw assembleHap automatically.
    if assembleHAP, let devEcoHome = HarmonyBuilder.locateDevEcoStudioHome() {
      let hvigorScript = devEcoHome.appendingPathComponent("tools/hvigor/bin/hvigorw.js")
      let nodeBin = devEcoHome.appendingPathComponent("tools/node/bin/node")
      let ohpmBin = devEcoHome.appendingPathComponent("tools/ohpm/bin/ohpm")
      let javaHome = devEcoHome.appendingPathComponent("jbr/Contents/Home")
      var pathEntries = [
        devEcoHome.appendingPathComponent("tools/node/bin").path,
        devEcoHome.appendingPathComponent("tools/ohpm/bin").path,
        javaHome.appendingPathComponent("bin").path,
      ]
      if let existing = ProcessRunner.environmentValue("PATH"), !existing.isEmpty {
        pathEntries.append(existing)
      }
      let env = [
        "DEVECO_SDK_HOME": devEcoHome.appendingPathComponent("sdk").path,
        "JAVA_HOME": javaHome.path,
        "PATH": pathEntries.joined(separator: ":"),
      ]
      if fm.isExecutableFile(atPath: ohpmBin.path) {
        if !quiet {
          ProcessRunner.writeStdoutLine("Installing HarmonyOS SwiftArkUI packages (ohpm)...")
        }
        let ohpmRes = try ProcessRunner.run(
          executable: ohpmBin,
          arguments: ["install", "--all"],
          workingDirectory: destinationDir,
          environmentOverrides: env,
          echoOutput: !quiet
        )
        if ohpmRes.exitCode != 0 {
          throw ProcessRunnerError.commandFailed(
            command: "\(ohpmBin.path) install --all",
            exitCode: ohpmRes.exitCode,
            output: ohpmRes.stdout + "\n" + ohpmRes.stderr
          )
        }
      }
      if fm.isExecutableFile(atPath: nodeBin.path) && fm.fileExists(atPath: hvigorScript.path) {
        if !quiet {
          ProcessRunner.writeStdoutLine("Assembling HarmonyOS SwiftArkUI HAP (hvigorw)...")
        }
        let hvRes = try ProcessRunner.run(
          executable: nodeBin,
          arguments: [
            hvigorScript.path, "--mode", "module", "-p", "product=default", "assembleHap", "--no-daemon",
          ],
          workingDirectory: destinationDir,
          environmentOverrides: env,
          echoOutput: !quiet
        )
        if hvRes.exitCode != 0 {
          throw ProcessRunnerError.commandFailed(
            command: "\(nodeBin.path) \(hvigorScript.path) assembleHap",
            exitCode: hvRes.exitCode,
            output: hvRes.stdout + "\n" + hvRes.stderr
          )
        }
        let hapSrc = destinationDir.appendingPathComponent(
          "entry/build/default/outputs/default/entry-default-unsigned.hap"
        )
        if fm.fileExists(atPath: hapSrc.path) {
          let hapDest = destinationDir.appendingPathComponent("\(target.productName).hap")
          try IncrementalFileWriter.copyFileIfChanged(from: hapSrc, to: hapDest)
          return hapDest
        }
      }
    }

    return nil
  }

  public static func renderCMakeLists(
    executableName: String,
    internalObjectNames: [String],
    configuration: BuildConfiguration
  ) -> String {
    let swiftObjects = (
      ["CrossUICore.o", "CrossUIBridge.o", "SwiftArkUI.o", "SwiftArkUIHarmony.o"]
      + internalObjectNames
      + ["\(executableName).o", "swiftrt.o"]
    ).map { "  \"${SWIFT_INPUTS}/\($0)\"" }.joined(separator: "\n")

    let gcSections = configuration == .release ? "\n  -Wl,--gc-sections" : ""

    return """
    cmake_minimum_required(VERSION 3.16)
    project(\(nativeModuleName) LANGUAGES C CXX)

    set(SWIFT_INPUTS "${CMAKE_CURRENT_SOURCE_DIR}/../../../../runtime")

    add_library(\(nativeModuleName) SHARED
      ArkUINAPI.cpp
    \(swiftObjects)
    )

    target_compile_features(\(nativeModuleName) PRIVATE cxx_std_17)
    target_link_options(\(nativeModuleName) PRIVATE
      -Wl,--no-undefined
      -Wl,--exclude-libs,ALL\(gcSections)
    )

    set(SWIFT_OPTIONAL_ARCHIVES)
    foreach(archive_name
      libswiftSwiftOnoneSupport.a
      libswiftObservation.a
    )
      if(EXISTS "${SWIFT_INPUTS}/${archive_name}")
        list(APPEND SWIFT_OPTIONAL_ARCHIVES "${SWIFT_INPUTS}/${archive_name}")
      endif()
    endforeach()

    target_link_libraries(\(nativeModuleName) PRIVATE
      -Wl,--start-group
      ${SWIFT_OPTIONAL_ARCHIVES}
      "${SWIFT_INPUTS}/libswiftCore.a"
      "${SWIFT_INPUTS}/libswift_Concurrency.a"
      "${SWIFT_INPUTS}/libswift_StringProcessing.a"
      "${SWIFT_INPUTS}/libswift_RegexParser.a"
      "${SWIFT_INPUTS}/libswiftMusl.a"
      "${SWIFT_INPUTS}/libswiftSynchronization.a"
      "${SWIFT_INPUTS}/libswiftDispatch.a"
      "${SWIFT_INPUTS}/libdispatch.a"
      "${SWIFT_INPUTS}/libBlocksRuntime.a"
      "${SWIFT_INPUTS}/libc++.a"
      "${SWIFT_INPUTS}/libc++abi.a"
      -Wl,--end-group
      libace_napi.z.so
      c++_shared
      dl
      m
    )
    """
  }

  public static func renderEntryAbilityETS(logTag: String) -> String {
    let escapedTag = CodegenEscaping.singleQuoted(logTag)
    return """
    import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
    import { BusinessError } from '@kit.BasicServicesKit';
    import { fileIo as fs } from '@kit.CoreFileKit';
    import { i18n } from '@kit.LocalizationKit';
    import { hilog } from '@kit.PerformanceAnalysisKit';
    import { window } from '@kit.ArkUI';
    import nativeArkUI from '\(nativeLibraryName)';

    export default class EntryAbility extends UIAbility {
      private extractRawResources(): string {
        const destRoot = `${this.context.filesDir}/CrossSwiftResources`;
        try {
          if (!fs.accessSync(destRoot)) {
            fs.mkdirSync(destRoot, true);
          }
          const rm = this.context.resourceManager;
          const copyTree = (rawRel: string, dstDir: string) => {
            let entries: string[] = [];
            try {
              entries = rm.getRawFileListSync(rawRel);
            } catch {
              return;
            }
            if (!fs.accessSync(dstDir)) {
              fs.mkdirSync(dstDir, true);
            }
            for (const name of entries) {
              const childRaw = rawRel.length > 0 ? `${rawRel}/${name}` : name;
              const childDst = `${dstDir}/${name}`;
              try {
                const data = rm.getRawFileContentSync(childRaw);
                const file = fs.openSync(childDst, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
                fs.writeSync(file.fd, data.buffer);
                fs.closeSync(file.fd);
              } catch {
                copyTree(childRaw, childDst);
              }
            }
          };
          const contentsDir = `${destRoot}/Contents`;
          const resourcesDir = `${contentsDir}/Resources`;
          copyTree('Resources', resourcesDir);
          try {
            const infoData = rm.getRawFileContentSync('Resources/Info.plist');
            const infoFile = fs.openSync(`${contentsDir}/Info.plist`, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
            fs.writeSync(infoFile.fd, infoData.buffer);
            fs.closeSync(infoFile.fd);
          } catch {}
        } catch (error) {
          hilog.warn(0x0000, '\(escapedTag)', 'Resource staging note: %{public}s', String(error));
        }
        return destRoot;
      }

      onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
        hilog.info(0x0000, '\(escapedTag)', 'EntryAbility onCreate');
        const resourcesDir = this.extractRawResources();
        let language = 'en';
        try {
          language = i18n.System.getSystemLocale();
        } catch {
          language = 'en';
        }
        nativeArkUI.configureResources(resourcesDir, language);
      }

      onWindowStageCreate(windowStage: window.WindowStage): void {
        windowStage.loadContent('pages/Index', (err: BusinessError) => {
          if (err.code !== 0) {
            hilog.error(0x0000, '\(escapedTag)', 'Failed to load pages/Index: %{public}s', err.message);
            return;
          }
          hilog.info(0x0000, '\(escapedTag)', 'Loaded pages/Index');
        });
      }
    }
    """
  }

  public static func renderIndexETS(logTag: String) -> String {
    let escapedTag = CodegenEscaping.singleQuoted(logTag)
    return """
    import { common } from '@kit.AbilityKit';
    import { window } from '@kit.ArkUI';
    import { hilog } from '@kit.PerformanceAnalysisKit';
    import nativeArkUI from '\(nativeLibraryName)';
    import {
      ArkUIRoot,
      ArkUIWireStore,
      KIND_THEME,
      PROP_BACKGROUND_PRIMARY,
      PROP_DARK_MODE,
      WireNode,
      argbToHex,
      getArkUIHostSchemaJson
    } from './GeneratedDispatcher';

    @Entry
    @Component
    struct Index {
      private readonly store: ArkUIWireStore = new ArkUIWireStore();
      @State private revision: number = 0;
      @State private mountError: string = '';
      @State private pageBgColor: string = '#FFF2F4F8';
      @State private pageContentColor: string = '#FF182431';
      private lastBarKey: string = '';

      private mounted: boolean = false;
      private generation: number = 0;

      onPageHide(): void {
        this.store.active = false;
      }

      onPageShow(): void {
        this.store.active = true;
      }

      onBackPress(): boolean {
        return this.mounted && this.store.dispatchBack((json: string) => this.handleEvent(json));
      }

      aboutToAppear(): void {
        if (this.mounted) return;
        this.generation += 1;
        const generation: number = this.generation;
        this.store.resetForMount();
        this.mountError = '';
        this.lastBarKey = '';
        const hostSchemaJson: string = getArkUIHostSchemaJson();
        const swiftSchemaJson: string = nativeArkUI.getSwiftSchemaJson();
        if (!this.store.validateHandshake(swiftSchemaJson)) {
          this.mountError = this.store.terminationError;
          this.revision += 1;
          hilog.error(0x0000, '\(escapedTag)', 'Handshake failed: %{public}s', this.mountError);
          return;
        }

        this.mounted = true;
        const err: string = nativeArkUI.mount(hostSchemaJson, (batchJson: string) => {
          if (this.mounted && generation === this.generation) this.applyIncomingBatch(batchJson);
        });
        if (err.length > 0) {
          this.mounted = false;
          this.mountError = err;
          hilog.error(0x0000, '\(escapedTag)', 'Mount error: %{public}s', err);
        }
      }

      aboutToDisappear(): void {
        if (!this.mounted) return;
        this.mounted = false;
        nativeArkUI.unmount();
        this.store.resetForMount();
        this.store.active = false;
      }

      private syncThemeChrome(): void {
        const root: WireNode | null = this.store.root;
        if (root === null || root.kindId !== KIND_THEME) {
          return;
        }
        let dark: boolean = false;
        let bgHex: string = '#FFF2F4F8';
        for (let i: number = 0; i < root.props.length; i++) {
          const p = root.props[i];
          if (p.propId === PROP_DARK_MODE && p.value.t === 'bool') {
            dark = p.value.b;
          } else if (p.propId === PROP_BACKGROUND_PRIMARY && p.value.t === 'color') {
            bgHex = argbToHex(p.value.c);
          }
        }
        this.pageBgColor = bgHex;
        this.pageContentColor = dark ? '#FFF2F5FA' : '#FF182431';
        const barKey: string = (dark ? '1:' : '0:') + bgHex;
        if (barKey === this.lastBarKey) {
          return;
        }
        this.lastBarKey = barKey;
        try {
          if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
            const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
            if (hostCtx !== undefined) {
              const generation: number = this.generation;
              window.getLastWindow(hostCtx).then((win: window.Window) => {
                if (!this.mounted || generation !== this.generation || barKey !== this.lastBarKey) return;
                const contentHex: string = dark ? '#FFFFFFFF' : '#FF000000';
                win.setWindowBackgroundColor(bgHex);
                win.setWindowSystemBarProperties({
                  statusBarColor: bgHex,
                  navigationBarColor: bgHex,
                  statusBarContentColor: contentHex,
                  navigationBarContentColor: contentHex
                }).catch(() => {});
              }).catch(() => {});
            }
          }
        } catch (_err) {
          // Best-effort system chrome synchronization.
        }
      }

      private applyIncomingBatch(batchJson: string): void {
        const applied: boolean = this.store.applyBatchJson(batchJson);
        if (!applied && this.store.terminationError.length > 0) {
          this.mountError = this.store.terminationError;
          hilog.error(0x0000, '\(escapedTag)', 'Batch rejected: %{public}s', this.mountError);
        }
        this.syncThemeChrome();
        this.revision += 1;
      }

      private handleEvent(eventJson: string): void {
        if (!this.mounted || this.store.terminated) return;
        const status: number = nativeArkUI.dispatchEvent(eventJson);
        if (status < 0) {
          hilog.warn(0x0000, '\(escapedTag)', 'Event dispatch failed (status=%{public}d)', status);
        }
      }

      build() {
        Column() {
          if (this.mountError.length > 0) {
            Text(this.mountError)
              .fontColor('#FFB3261E')
              .fontSize(14)
              .padding(16)
          } else {
            ArkUIRoot({
              store: this.store,
              revision: this.revision,
              isRTL: false,
              contentColor: this.pageContentColor,
              onEventJson: (eventJson: string) => {
                this.handleEvent(eventJson);
              }
            })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.pageBgColor)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      }
    }
    """
  }

  private static func locateLLVMAr(near swiftcExecutable: URL) -> URL? {
    let fm = FileManager.default
    if let envAr = ProcessRunner.environmentValue("LLVM_AR"), !envAr.isEmpty {
      let url = URL(fileURLWithPath: envAr)
      if fm.isExecutableFile(atPath: url.path) { return url }
    }
    let sibling = swiftcExecutable.deletingLastPathComponent().appendingPathComponent("llvm-ar")
    if fm.isExecutableFile(atPath: sibling.path) {
      return sibling
    }
    let extraDirs = ToolchainDiscovery.swiftlySearchDirectories() + [
      fm.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Developer/Toolchains/swift-\(CrossSwiftCatalog.defaultSwiftToolchainVersion)-RELEASE.xctoolchain/usr/bin"
      ),
    ]
    return ProcessRunner.findExecutable(named: ["llvm-ar", "ar"], extraDirectories: extraDirs)
  }
}
