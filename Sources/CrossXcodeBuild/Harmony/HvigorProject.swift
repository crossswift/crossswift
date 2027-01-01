import Foundation

extension HarmonyBuilder {
  static func packageVersion(_ version: String) -> String {
    let components = version.split(separator: ".")
    if components.count < 3, components.allSatisfy({ Int($0) != nil }) {
      return (components.map(String.init) + Array(repeating: "0", count: 3 - components.count)).joined(separator: ".")
    }
    return CodegenEscaping.json(version)
  }

  static func stageLabel(_ name: String, key: String, in directory: URL) throws {
    try writeText(
      """
      { "string": [{ "name": "\(key)", "value": "\(escapeJSON(name))" }] }
      """,
      to: directory.appendingPathComponent("string.json")
    )
  }

  /// A project without an asset catalog still needs a launcher icon on HarmonyOS.
  static func stageAppIcon(from resources: URL, in directories: [URL]) throws {
    let png = resources.appendingPathComponent("AppIcon.png")
    let hasPNG = FileManager.default.fileExists(atPath: png.path)
    for directory in directories {
      let stale = directory.appendingPathComponent(hasPNG ? "icon.svg" : "icon.png")
      if FileManager.default.fileExists(atPath: stale.path) {
        try FileManager.default.removeItem(at: stale)
      }
      if hasPNG {
        try IncrementalFileWriter.copyFileIfChanged(from: png, to: directory.appendingPathComponent("icon.png"))
      } else {
        try writeText(
          """
          <svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
            <rect width="256" height="256" fill="#2154CE"/>
            <path fill="#A3D8FF" d="M46 150l82 45 82-45v22l-82 45-82-45z"/>
            <path fill="#D4EEFF" d="M46 111l82 45 82-45v22l-82 45-82-45z"/>
            <path fill="#FFFFFF" d="M46 92l82-45 82 45-82 45z"/>
          </svg>
          """,
          to: directory.appendingPathComponent("icon.svg")
        )
      }
    }
  }

  public static func stageProject(
    project: ResolvedXcodeProject,
    harmonyArtifacts: HarmonyBuildArtifacts,
    compiledAssets: CompiledAssets,
    crossSwiftRoot: URL,
    destinationDir: URL,
    quiet: Bool = false,
    assembleHAP: Bool = true
  ) throws -> URL? {
    if harmonyArtifacts.usesSwiftArkUI {
      return try SwiftArkUIBuilder.stageProject(
        project: project,
        harmonyArtifacts: harmonyArtifacts,
        compiledAssets: compiledAssets,
        crossSwiftRoot: crossSwiftRoot,
        destinationDir: destinationDir,
        quiet: quiet,
        assembleHAP: assembleHAP
      )
    }
    let fm = FileManager.default
    let target = project.mainTarget
    let displayName = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
    let libStem = ProcessRunner.sanitizedSlug(target.executableName)
      .lowercased()
      .replacingOccurrences(of: "-", with: "")
    let nativeLibName = libStem.isEmpty ? "crossswiftapp" : libStem
    let versionCode = Int(target.buildVersion.prefix(while: { $0.isNumber })) ?? 1

    // Incrementally sync compiled ARM64 runtime objects and archives into <appDir>/runtime
    let runtimeDest = destinationDir.appendingPathComponent("runtime")
    try IncrementalFileWriter.syncDirectory(from: harmonyArtifacts.runtimeDirectory, to: runtimeDest)

    // Create Stage-model HarmonyOS directories
    let appScopeElemDir = destinationDir.appendingPathComponent("AppScope/resources/base/element")
    let appScopeMediaDir = destinationDir.appendingPathComponent("AppScope/resources/base/media")
    let hvigorDir = destinationDir.appendingPathComponent("hvigor")
    let cppDir = destinationDir.appendingPathComponent("entry/src/main/cpp")
    let typesDir = cppDir.appendingPathComponent("types/lib\(nativeLibName)")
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

    try writeText(
      """
      {
        "app": {
          "bundleName": "\(escapeJSON(target.bundleIdentifier))",
          "vendor": "CrossSwift",
          "versionCode": \(versionCode),
          "versionName": "\(escapeJSON(target.marketingVersion))",
          "icon": "$media:icon",
          "label": "$string:app_name"
        }
      }
      """,
      to: destinationDir.appendingPathComponent("AppScope/app.json5")
    )

    try HarmonyBuilder.stageLabel(displayName, key: "app_name", in: appScopeElemDir)
    try HarmonyBuilder.stageLabel(displayName, key: "entry_name", in: entryElemDir)
    try writeText(
      """
      {
        "color": [
          { "name": "background", "value": "#FFFFFF" }
        ]
      }
      """,
      to: entryElemDir.appendingPathComponent("color.json")
    )
    let isDesktopApp = harmonyArtifacts.isDesktopApp
      ?? Self.isDesktopApp(project: project, usesDesktopShims: harmonyArtifacts.usesDesktopShims)
    let usesFloatingHost = isDesktopApp && target.isAccessoryApp
    let mainPagesJSON = usesFloatingHost
      ? "{ \"src\": [\"pages/Index\", \"pages/HostAnchor\"] }"
      : "{ \"src\": [\"pages/Index\"] }"
    try writeText(
      mainPagesJSON + "\n",
      to: entryProfileDir.appendingPathComponent("main_pages.json")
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
    let abiList = rawAbis
      .split(whereSeparator: { $0 == "," || $0 == " " })
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let abiJSON = (abiList.isEmpty ? ["arm64-v8a"] : abiList)
      .map { "\"\(escapeJSON($0))\"" }
      .joined(separator: ", ")

    try writeText(
      """
      {
        "app": {
          "products": [
            {
              "name": "default",
              "targetSdkVersion": "\(escapeJSON(targetSdkVersion))",
              "compatibleSdkVersion": "\(escapeJSON(compatibleSdkVersion))",
              "runtimeOS": "HarmonyOS",
              "buildOption": {
                "strictMode": { "caseSensitiveCheck": true, "useNormalizedOHMUrl": true }
              }
            }
          ],
          "buildModeSet": [
            { "name": "debug" },
            { "name": "release" }
          ]
        },
        "modules": [
          { "name": "entry", "srcPath": "./entry", "targets": [
            { "name": "default", "applyToProducts": ["default"] }
          ] }
        ]
      }
      """,
      to: destinationDir.appendingPathComponent("build-profile.json5")
    )

    try writeText(
      """
      {
        "modelVersion": "\(escapeJSON(targetSdkVersion))",
        "name": "\(escapeJSON(nativeLibName))",
        "version": "\(HarmonyBuilder.packageVersion(target.marketingVersion))",
        "dependencies": {}
      }
      """,
      to: destinationDir.appendingPathComponent("oh-package.json5")
    )

    try writeText(
      "import { appTasks } from '@ohos/hvigor-ohos-plugin';\nexport default { system: appTasks };\n",
      to: destinationDir.appendingPathComponent("hvigorfile.ts")
    )
    try writeText(
      """
      {
        "modelVersion": "\(escapeJSON(targetSdkVersion))",
        "dependencies": {},
        "execution": { "daemon": false, "parallel": false },
        "nodeOptions": { "maxOldSpaceSize": 2048 }
      }
      """,
      to: hvigorDir.appendingPathComponent("hvigor-config.json5")
    )

    try writeText(
      """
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
    try writeText(
      "import { hapTasks } from '@ohos/hvigor-ohos-plugin';\nexport default { system: hapTasks };\n",
      to: destinationDir.appendingPathComponent("entry/hvigorfile.ts")
    )
    try writeText(
      """
      {
        "name": "entry",
        "version": "\(HarmonyBuilder.packageVersion(target.marketingVersion))",
        "dependencies": {
          "lib\(nativeLibName).so": "file:./src/main/cpp/types/lib\(nativeLibName)"
        }
      }
      """,
      to: destinationDir.appendingPathComponent("entry/oh-package.json5")
    )

    let deviceTypesJSON = isDesktopApp ? "\"2in1\"" : "\"phone\", \"tablet\", \"2in1\""
    let launchTypeLine = isDesktopApp ? "\n              \"launchType\": \"singleton\"," : ""
    var permissionItems = ["{ \"name\": \"ohos.permission.INTERNET\" }"]
    if isDesktopApp {
      permissionItems.append("{ \"name\": \"ohos.permission.SET_WINDOW_TRANSPARENT\" }")
    }
    let permissionsBlock = ",\n          \"requestPermissions\": [\(permissionItems.joined(separator: ", "))]"

    try writeText(
      """
      {
        "module": {
          "name": "entry",
          "type": "entry",
          "mainElement": "EntryAbility",
          "deviceTypes": [\(deviceTypesJSON)],
          "deliveryWithInstall": true,
          "installationFree": false,
          "pages": "$profile:main_pages",
          "abilities": [
            {
              "name": "EntryAbility",\(launchTypeLine)
              "srcEntry": "./ets/entryability/EntryAbility.ets",
              "icon": "$media:icon",
              "label": "$string:entry_name",
              "startWindowIcon": "$media:icon",
              "startWindowBackground": "$color:background",
              "exported": true,
              "skills": [{ "entities": ["entity.system.home"], "actions": ["ohos.want.action.home"] }]
            }
          ]\(permissionsBlock)
        }
      }
      """,
      to: destinationDir.appendingPathComponent("entry/src/main/module.json5")
    )

    try writeText(
      """
      {
        "name": "lib\(nativeLibName).so",
        "types": "./Index.d.ts",
        "version": "1.0.0",
        "description": "CrossSwiftUI HarmonyOS native module"
      }
      """,
      to: typesDir.appendingPathComponent("oh-package.json5")
    )
    try writeText(
      """
      export const attachNativeAPI: (context: Object) => boolean;
      export const detachNativeAPI: (context: Object) => boolean;
      export const notifyLifecycle: (context: Object, state: number) => boolean;
      export const attachWindowStage: (stage: Object) => boolean;
      export const attachFloatingWindow: (win: Object) => boolean;
      export const attachSurfaceWindow: (surfaceId: number, win: Object) => boolean;
      export const registerWindowHost: (host: Object) => void;
      export const registerHttpHost: (host: Object) => void;
      export const configureResources: (directory: string, language: string) => void;
      export const mountApp: (onTree: (json: string) => void, width: number, height: number, scale: number) => void;
      export const resizeApp: (width: number, height: number) => void;
      export const setColorScheme: (isDark: boolean) => void;
      export const setSafeAreaInsets: (top: number, leading: number, bottom: number, trailing: number) => void;
      export const appEvent: (id: number, event: number, text: string) => void;
      export const imageBytes: (path: string) => ArrayBuffer | undefined;
      export const imageBytesAsync: (path: string) => Promise<ArrayBuffer | undefined>;
      export const unmountApp: () => void;
      export const mountSurface: (surfaceId: number, onTree: (json: string) => void, width: number, height: number, scale: number) => void;
      export const resizeSurface: (surfaceId: number, width: number, height: number) => void;
      export const surfaceEvent: (surfaceId: number, id: number, event: number, text: string) => void;
      export const unmountSurface: (surfaceId: number) => void;
      export const reopenApp: () => void;
      """,
      to: typesDir.appendingPathComponent("Index.d.ts")
    )

    var cShimSources: [String] = []
    var cShimIncludeDirs: [String] = []
    if harmonyArtifacts.usesDesktopShims {
      let cShimsDestRoot = cppDir.appendingPathComponent("cshims")
      for spec in CrossSwiftCatalog.harmonyDesktopCShims {
        let srcDir = crossSwiftRoot.appendingPathComponent(spec.relativeDirectory)
        let srcC = srcDir.appendingPathComponent(spec.cFile)
        guard fm.fileExists(atPath: srcC.path) else { continue }
        let dstDir = cShimsDestRoot.appendingPathComponent(spec.name)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        try IncrementalFileWriter.copyFileIfChanged(from: srcC, to: dstDir.appendingPathComponent(spec.cFile))
        let srcInc = srcDir.appendingPathComponent("include")
        if fm.fileExists(atPath: srcInc.path) {
          try IncrementalFileWriter.syncDirectory(from: srcInc, to: dstDir.appendingPathComponent("include"))
          cShimIncludeDirs.append("\"${CMAKE_CURRENT_SOURCE_DIR}/cshims/\(spec.name)/include\"")
        }
        cShimSources.append("cshims/\(spec.name)/\(spec.cFile)")
      }
    }

    let baseRuntimeObjects = harmonyArtifacts.internalObjectNames.contains("CrossSwiftUI.o")
      ? ["CrossUICore.o", "CrossSwiftUIRuntime.o", "SwiftUI.o"]
      : ["CrossUICore.o", "CrossSwiftUIRuntime.o", "CrossSwiftUI.o", "SwiftUI.o"]
    let objectList = (
      baseRuntimeObjects
      + harmonyArtifacts.internalObjectNames
      + ["\(target.executableName).o"]
    ).map { "\"${SWIFT_INPUTS}/\($0)\"" }.joined(separator: " ")
    let cShimSourceList = cShimSources.isEmpty ? "" : " " + cShimSources.joined(separator: " ")
    let cShimIncludeBlock = cShimIncludeDirs.isEmpty
      ? ""
      : "target_include_directories(\(nativeLibName) PRIVATE \(cShimIncludeDirs.joined(separator: " ")))\n"

      let releaseCompileOpts = project.configuration == .release
        ? "target_compile_options(\(nativeLibName) PRIVATE -Os -ffunction-sections -fdata-sections)\n"
        : ""
      let releaseLinkOpts = project.configuration == .release ? " -Wl,--gc-sections" : ""
      try writeText(
      """
      cmake_minimum_required(VERSION 3.16)
      project(\(nativeLibName) LANGUAGES C CXX)

      set(SWIFT_INPUTS "${CMAKE_CURRENT_SOURCE_DIR}/../../../../runtime")
      set(NATIVEAPI_SWIFT_PATH "$ENV{NATIVEAPI_SWIFT_PATH}")
      if(NOT NATIVEAPI_SWIFT_PATH)
        set(NATIVEAPI_SWIFT_PATH "\(harmonyArtifacts.nativeAPISwiftRoot?.path ?? "")")
      endif()
      add_subdirectory("${NATIVEAPI_SWIFT_PATH}/ohos" nativeapi-swift-ohos)

      add_library(\(nativeLibName) SHARED app_host.cpp\(cShimSourceList) \(objectList))
      \(cShimIncludeBlock)\(releaseCompileOpts)target_compile_features(\(nativeLibName) PRIVATE cxx_std_17)
      target_link_options(\(nativeLibName) PRIVATE -Wl,--no-undefined -Wl,--exclude-libs,ALL -Wl,--wrap=_CFProcessPath -Wl,--wrap=__CFgetenv\(releaseLinkOpts))
      set(CROSSSWIFT_OPTIONAL_ARCHIVES)
      foreach(archive_name
        libswiftObservation.a
        libswiftSwiftOnoneSupport.a
        libswiftRegexBuilder.a
        libFoundationNetworking.a
        lib_CFURLSessionInterface.a
        libFoundationXML.a
        lib_CFXMLInterface.a
        libcurl.a
        libssl.a
        libcrypto.a
        libxml2.a
      )
        if(EXISTS "${SWIFT_INPUTS}/${archive_name}")
          list(APPEND CROSSSWIFT_OPTIONAL_ARCHIVES "${SWIFT_INPUTS}/${archive_name}")
        endif()
      endforeach()
      if(CROSSSWIFT_OPTIONAL_ARCHIVES)
        target_link_libraries(\(nativeLibName) PRIVATE -Wl,--start-group ${CROSSSWIFT_OPTIONAL_ARCHIVES} -Wl,--end-group)
      endif()
      nativeapi_target_link_swift_ohos(\(nativeLibName) "${SWIFT_INPUTS}")
      if(CROSSSWIFT_OPTIONAL_ARCHIVES)
        target_link_libraries(\(nativeLibName) PRIVATE -Wl,--start-group ${CROSSSWIFT_OPTIONAL_ARCHIVES} -Wl,--end-group)
      endif()
      target_link_libraries(\(nativeLibName) PRIVATE
        libace_napi.z.so
        ace_ndk.z
        native_drawing
        c++_shared
        uv
        z
        dl
        m
      )
      """,
      to: cppDir.appendingPathComponent("CMakeLists.txt")
    )

    try writeText(
      renderAppHostCpp(nativeLibName: nativeLibName),
      to: cppDir.appendingPathComponent("app_host.cpp")
    )

    let harmonyWindowHostClass: String = isDesktopApp
      ? """
      interface WindowSpec {
        surfaceId: number;
        title: string;
        x: number;
        y: number;
        width: number;
        height: number;
        isTransparent: boolean;
        isTitled: boolean;
        isResizable: boolean;
        isFloating: boolean;
        focus: boolean;
      }

      class HarmonyWindowHost {
        private stage: window.WindowStage;
        private anchor: window.Window | undefined;
        private defaultTitle: string;
        private windows: Map<number, window.Window> = new Map<number, window.Window>();
        private transparentIds: Set<number> = new Set<number>();
        private visibleIds: Set<number> = new Set<number>();
        private creatingIds: Set<number> = new Set<number>();
        private pendingSpecs: Map<number, WindowSpec> = new Map<number, WindowSpec>();
        private pendingDestroy: Set<number> = new Set<number>();

        constructor(stage: window.WindowStage, anchor: window.Window | undefined, defaultTitle: string) {
          this.stage = stage;
          this.anchor = anchor;
          this.defaultTitle = defaultTitle;
        }

        registerExisting(surfaceId: number, win: window.Window, isTransparent: boolean): void {
          this.windows.set(surfaceId, win);
          if (isTransparent) {
            this.transparentIds.add(surfaceId);
          } else {
            this.transparentIds.delete(surfaceId);
          }
          this.visibleIds.add(surfaceId);
          win.on('windowRectChange', (data: window.RectChangeOptions) => {
            if (this.visibleIds.has(surfaceId) && (surfaceId === 0 || !this.visibleIds.has(0))) {
              this.syncAnchorToRect(surfaceId, data.rect);
            }
          });
        }

        private syncAnchorToRect(surfaceId: number, rect: window.Rect): void {
          if (!this.anchor) return;
          const win = this.windows.get(surfaceId);
          if (!win) return;
          try {
            const scale = win.getWindowDensityInfo().systemDensity || 1;
            const side = Math.max(76, Math.ceil(40 * scale));
            if (rect.width < side || rect.height < side) return;
            const isTrans = this.transparentIds.has(surfaceId);
            const bleedPx = isTrans ? Math.round(24 * scale) : 0;
            const contentLeft = rect.left + bleedPx;
            const contentTop = rect.top + bleedPx + (isTrans ? Math.round(8 * scale) : Math.round(48 * scale));
            const contentW = Math.max(side, rect.width - bleedPx * 2);
            const ax = contentLeft + Math.min(Math.round(80 * scale), Math.max(0, Math.floor((contentW - side) / 2)));
            this.anchor.moveWindowTo(ax, contentTop).catch(() => {});
          } catch {}
        }

        syncAnchorToAnyVisible(): void {
          if (!this.anchor) return;
          let targetId: number | undefined = undefined;
          if (this.visibleIds.has(0) && this.windows.has(0)) {
            targetId = 0;
          } else {
            this.visibleIds.forEach((id: number) => {
              if (targetId === undefined && this.windows.has(id)) {
                targetId = id;
              }
            });
          }
          if (targetId === undefined) {
            this.anchor.minimize().catch(() => {});
            return;
          }
          const win = this.windows.get(targetId);
          if (!win) return;
          try {
            this.syncAnchorToRect(targetId, win.getWindowProperties().windowRect);
          } catch {}
        }

        reconcileVisibility(): void {
          if (this.visibleIds.size === 0) {
            nativeApp.reopenApp();
            return;
          }
          if (!this.visibleIds.has(0) && this.visibleIds.size > 0) {
            const w0 = this.windows.get(0);
            if (w0) {
              w0.minimize().catch(() => {});
            }
          }
          this.syncAnchorToAnyVisible();
        }

        private async applyBounds(
          win: window.Window,
          x: number,
          y: number,
          width: number,
          height: number,
          isTitled: boolean
        ): Promise<void> {
          try {
            const scale = win.getWindowDensityInfo().systemDensity || 1;
            const px = Math.max(0, Math.round(x * scale));
            const py = Math.max(0, Math.round(y * scale));
            const pw = Math.max(48, Math.round(width * scale));
            const ph = Math.max(48, Math.round(height * scale));
            await win.moveWindowTo(px, py);
            await win.resize(pw, ph);
          } catch (error) {
            hilog.warn(0x0000, 'CrossSwiftUI', 'applyBounds note: %{public}s', String(error));
          }
        }

        openWindow(
          surfaceId: number,
          title: string,
          x: number,
          y: number,
          width: number,
          height: number,
          isTransparent: boolean,
          isTitled: boolean,
          isResizable: boolean,
          isFloating: boolean,
          focus: boolean
        ): void {
          const spec: WindowSpec = {
            surfaceId,
            title,
            x,
            y,
            width,
            height,
            isTransparent,
            isTitled,
            isResizable,
            isFloating,
            focus
          };
          this.pendingDestroy.delete(surfaceId);
          this.visibleIds.add(surfaceId);
          if (isTransparent) {
            this.transparentIds.add(surfaceId);
          } else {
            this.transparentIds.delete(surfaceId);
          }

          const existing = this.windows.get(surfaceId);
          if (existing) {
            this.applyBounds(existing, x, y, width, height, isTitled).then(() => {
              existing.showWindow().then(() => {
                this.syncAnchorToAnyVisible();
              }).catch(() => {});
            }).catch(() => {});
            return;
          }

          if (this.creatingIds.has(surfaceId)) {
            this.pendingSpecs.set(surfaceId, spec);
            return;
          }

          this.creatingIds.add(surfaceId);
          this.createSecondaryWindow(spec);
        }

        private async createSecondaryWindow(spec: WindowSpec): Promise<void> {
          try {
            const winName = spec.surfaceId === 0 ? 'CrossSwiftFloating' : `CrossSwiftWin_${spec.surfaceId}`;
            const options: window.SubWindowOptions = {
              title: spec.title.length > 0 ? spec.title : this.defaultTitle,
              decorEnabled: spec.isTitled,
              maximizeSupported: spec.isTitled && spec.isResizable
            };
            if (!spec.isTitled && spec.isFloating) {
              options.zLevel = 100;
            }
            const sub = await this.stage.createSubWindowWithOptions(winName, options);
            if (this.pendingDestroy.has(spec.surfaceId)) {
              this.pendingDestroy.delete(spec.surfaceId);
              try { await sub.destroyWindow(); } catch {}
              return;
            }
            const latest = this.pendingSpecs.get(spec.surfaceId) ?? spec;
            this.pendingSpecs.delete(spec.surfaceId);

            if (latest.isTransparent) {
              try { await sub.setWindowLimits({ minWidth: 1, minHeight: 1, pixelUnit: window.PixelUnit.PX }, true); } catch {}
              try { sub.setWindowDecorVisible(false); } catch {}
              try { sub.setWindowBackgroundColor('#00000000'); } catch {}
              try { sub.setWindowShadowRadius(0); } catch {}
              try { await sub.setWindowCornerRadius(0); } catch {}
              try { await sub.setWindowShadowEnabled(false); } catch {}
            } else {
              const isDark = AppStorage.get<boolean>('crossSwiftIsDark') ?? false;
              try { sub.setWindowBackgroundColor(isDark ? '#ff1b1b1f' : '#fff6f6f8'); } catch {}
              try { sub.setResizeByDragEnabled(latest.isResizable); } catch {}
            }

            await this.applyBounds(sub, latest.x, latest.y, latest.width, latest.height, latest.isTitled);

            const storage = new LocalStorage();
            storage.setOrCreate('crossSwiftSurfaceId', latest.surfaceId);
            nativeApp.attachSurfaceWindow(latest.surfaceId, sub);
            await sub.loadContent('pages/Index', storage);

            if (latest.isTransparent) {
              try { sub.setWindowBackgroundColor('#00000000'); } catch {}
              try { sub.setWindowShadowRadius(0); } catch {}
              try { await sub.setWindowCornerRadius(0); } catch {}
              try { await sub.setWindowShadowEnabled(false); } catch {}
            }

            if (this.pendingDestroy.has(latest.surfaceId)) {
              this.pendingDestroy.delete(latest.surfaceId);
              try { await sub.destroyWindow(); } catch {}
              return;
            }

            this.windows.set(latest.surfaceId, sub);
            sub.on('windowRectChange', (data: window.RectChangeOptions) => {
              if (this.visibleIds.has(latest.surfaceId) && (!this.visibleIds.has(0) || latest.surfaceId === 0)) {
                this.syncAnchorToRect(latest.surfaceId, data.rect);
              }
            });
            sub.on('windowEvent', (ev: window.WindowEventType) => {
              if (ev === window.WindowEventType.WINDOW_DESTROYED || ev === window.WindowEventType.WINDOW_HIDDEN) {
                this.visibleIds.delete(latest.surfaceId);
                if (ev === window.WindowEventType.WINDOW_DESTROYED) {
                  this.windows.delete(latest.surfaceId);
                  this.transparentIds.delete(latest.surfaceId);
                }
                this.syncAnchorToAnyVisible();
              }
            });
            await sub.showWindow();

            const afterSpec = this.pendingSpecs.get(latest.surfaceId);
            if (afterSpec) {
              this.pendingSpecs.delete(latest.surfaceId);
              await this.applyBounds(sub, afterSpec.x, afterSpec.y, afterSpec.width, afterSpec.height, afterSpec.isTitled);
            }
            this.syncAnchorToAnyVisible();

            if (latest.surfaceId !== 0 && !this.visibleIds.has(0)) {
              const w0 = this.windows.get(0);
              if (w0) {
                w0.minimize().catch(() => {});
              }
            }
          } catch (error) {
            hilog.error(0x0000, 'CrossSwiftUI', 'openWindow(%{public}d) failed: %{public}s', spec.surfaceId, String(error));
          } finally {
            this.creatingIds.delete(spec.surfaceId);
          }
        }

        updateBounds(surfaceId: number, x: number, y: number, width: number, height: number): void {
          if (this.creatingIds.has(surfaceId)) {
            const pending = this.pendingSpecs.get(surfaceId);
            if (pending) {
              pending.x = x;
              pending.y = y;
              pending.width = width;
              pending.height = height;
            }
            return;
          }
          const win = this.windows.get(surfaceId);
          if (!win) return;
          const isTitled = !this.transparentIds.has(surfaceId);
          this.applyBounds(win, x, y, width, height, isTitled);
        }

        focusWindow(surfaceId: number): void {
          const win = this.windows.get(surfaceId);
          if (!win || !this.visibleIds.has(surfaceId)) return;
          win.showWindow().catch(() => {});
        }

        hideWindow(surfaceId: number): void {
          this.visibleIds.delete(surfaceId);
          if (surfaceId !== 0) {
            this.destroyWindow(surfaceId);
            return;
          }
          const win = this.windows.get(0);
          if (win) {
            win.minimize().catch(() => {});
          }
          this.syncAnchorToAnyVisible();
        }

        destroyWindow(surfaceId: number): void {
          this.visibleIds.delete(surfaceId);
          this.pendingSpecs.delete(surfaceId);
          if (surfaceId === 0) {
            const win = this.windows.get(0);
            if (win) {
              win.minimize().catch(() => {});
            }
            return;
          }
          this.transparentIds.delete(surfaceId);
          if (this.creatingIds.has(surfaceId)) {
            this.pendingDestroy.add(surfaceId);
            return;
          }
          const win = this.windows.get(surfaceId);
          if (!win) return;
          this.windows.delete(surfaceId);
          win.destroyWindow().then(() => {
            this.syncAnchorToAnyVisible();
          }).catch(() => {
            this.syncAnchorToAnyVisible();
          });
        }
      }


      """
      : ""

    let entryAbilityFields: String
    let entryAbilityConfigHook: String
    let entryAbilityForegroundHook: String
    let entryAbilityWindowStageBody: String
    if usesFloatingHost {
      try writeText(
        """
        @Entry
        @Component
        struct HostAnchor {
          @StorageProp('crossSwiftIsDark') isDark: boolean = false;

          build() {
            Stack()
              .width('100%')
              .height('100%')
              .backgroundColor(this.isDark ? '#ff26262b' : '#fff5f5fa')
          }
        }
        """,
        to: etsPagesDir.appendingPathComponent("HostAnchor.ets")
      )
      entryAbilityFields = """
        private anchorWindow: window.Window | undefined = undefined;
        private windowHost: HarmonyWindowHost | undefined = undefined;

        private applyAnchorColor(isDark: boolean): void {
          if (!this.anchorWindow) return;
          const hex = isDark ? '#26262B' : '#F5F5FA';
          const argb = isDark ? '#FF26262B' : '#FFF5F5FA';
          try { this.anchorWindow.setWindowContainerColor(hex, hex); } catch {}
          try { this.anchorWindow.setWindowBackgroundColor(argb); } catch {}
        }

      """
      entryAbilityConfigHook = "\n          this.applyAnchorColor(isDark);"
      entryAbilityForegroundHook = "\n          this.windowHost?.reconcileVisibility();"
      entryAbilityWindowStageBody = """
          stage.loadContent('pages/HostAnchor').then(async () => {
            try {
              const mainWin = stage.getMainWindowSync();
              this.anchorWindow = mainWin;
              const isDark = AppStorage.get<boolean>('crossSwiftIsDark') ?? false;
              try { mainWin.setWindowDecorVisible(false); } catch {}
              this.applyAnchorColor(isDark);
              try { await mainWin.setWindowShadowEnabled(false); } catch {}
              try { await mainWin.setWindowLimits({ minWidth: 1, minHeight: 1, pixelUnit: window.PixelUnit.PX }, true); } catch {}
              const d = mainWin.getWindowDensityInfo().systemDensity || 1;
              const anchorSide = Math.max(76, Math.ceil(40 * d));
              try { await mainWin.resize(anchorSide, anchorSide); } catch {}
              try { await mainWin.setWindowTouchable(false); } catch {}
              try { await mainWin.setWindowFocusable(false); } catch {}

              const host = new HarmonyWindowHost(stage, mainWin, '\(escapeJSON(displayName))');
              this.windowHost = host;
              nativeApp.registerWindowHost(host);

              const sub = await stage.createSubWindowWithOptions('CrossSwiftFloating', {
                title: '\(escapeJSON(displayName))',
                decorEnabled: false,
                isModal: false
              });
              host.registerExisting(0, sub, true);
              nativeApp.attachFloatingWindow(sub);
              const storage = new LocalStorage();
              storage.setOrCreate('crossSwiftSurfaceId', 0);
              await sub.loadContent('pages/Index', storage);
              try { sub.setWindowBackgroundColor('#00000000'); } catch {}
              try { sub.setWindowShadowRadius(0); } catch {}
              try { await sub.setWindowCornerRadius(0); } catch {}
              try { await sub.setWindowShadowEnabled(false); } catch {}
              await sub.showWindow();
              host.syncAnchorToAnyVisible();
            } catch (error) {
              hilog.error(0x0000, 'CrossSwiftUI', 'Could not launch floating host: %{public}s', String(error));
            }
          }).catch((error: Error) => {
            hilog.error(0x0000, 'CrossSwiftUI', 'Could not load HostAnchor page: %{public}s', error.message);
          });
      """
    } else if isDesktopApp {
      entryAbilityFields = """
        private windowHost: HarmonyWindowHost | undefined = undefined;

      """
      entryAbilityConfigHook = ""
      entryAbilityForegroundHook = "\n          this.windowHost?.reconcileVisibility();"
      entryAbilityWindowStageBody = """
          const host = new HarmonyWindowHost(stage, undefined, '\(escapeJSON(displayName))');
          this.windowHost = host;
          nativeApp.registerWindowHost(host);
          const storage = new LocalStorage();
          storage.setOrCreate('crossSwiftSurfaceId', 0);
          stage.loadContent('pages/Index', storage).then(() => {
            try {
              const mainWin = stage.getMainWindowSync();
              host.registerExisting(0, mainWin, false);
            } catch {}
          }).catch((error: Error) => {
            hilog.error(0x0000, 'CrossSwiftUI', 'Could not load Index page: %{public}s', error.message);
          });
      """
    } else {
      entryAbilityFields = """
        private mainWindow: window.Window | undefined = undefined;

        private syncAvoidArea(win: window.Window): void {
          try {
            const sys = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
            const nav = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
            const cutout = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
            const topPx = Math.max(sys.topRect.height, cutout.topRect.height);
            const bottomPx = Math.max(sys.bottomRect.height, nav.bottomRect.height, cutout.bottomRect.height);
            const leftPx = Math.max(sys.leftRect.width, cutout.leftRect.width);
            const rightPx = Math.max(sys.rightRect.width, cutout.rightRect.width);
            AppStorage.setOrCreate('crossSwiftSafeTopPx', topPx);
            AppStorage.setOrCreate('crossSwiftSafeBottomPx', bottomPx);
            AppStorage.setOrCreate('crossSwiftSafeLeftPx', leftPx);
            AppStorage.setOrCreate('crossSwiftSafeRightPx', rightPx);
          } catch (error) {
            hilog.warn(0x0000, 'CrossSwiftUI', 'syncAvoidArea note: %{public}s', String(error));
          }
        }

        private applySystemBarStyle(isDark: boolean): void {
          if (!this.mainWindow) return;
          const contentColor = isDark ? '#FFFFFFFF' : '#FF000000';
          try {
            this.mainWindow.setWindowSystemBarProperties({
              statusBarColor: '#00000000',
              navigationBarColor: '#00000000',
              statusBarContentColor: contentColor,
              navigationBarContentColor: contentColor,
              isStatusBarLightIcon: isDark,
              isNavigationBarLightIcon: isDark
            }).catch(() => {});
          } catch {}
          try {
            this.mainWindow.setWindowBackgroundColor(isDark ? '#FF09090B' : '#FFF1F3F5');
          } catch {}
        }

      """
      entryAbilityConfigHook = "\n          this.applySystemBarStyle(isDark);"
      entryAbilityForegroundHook = ""
      entryAbilityWindowStageBody = """
          try {
            const mainWin = stage.getMainWindowSync();
            this.mainWindow = mainWin;
            AppStorage.setOrCreate('crossSwiftMainWindow', mainWin);
            mainWin.setWindowLayoutFullScreen(true).then(() => {
              this.syncAvoidArea(mainWin);
            }).catch(() => {});
            this.syncAvoidArea(mainWin);
            mainWin.on('avoidAreaChange', () => {
              this.syncAvoidArea(mainWin);
            });
            const isDark = AppStorage.get<boolean>('crossSwiftIsDark') ?? false;
            this.applySystemBarStyle(isDark);
          } catch (error) {
            hilog.warn(0x0000, 'CrossSwiftUI', 'Window full-screen pre-setup note: %{public}s', String(error));
          }
          stage.loadContent('pages/Index').then(() => {
            try {
              const mainWin = this.mainWindow ?? stage.getMainWindowSync();
              this.mainWindow = mainWin;
              AppStorage.setOrCreate('crossSwiftMainWindow', mainWin);
              mainWin.setWindowLayoutFullScreen(true).then(() => {
                this.syncAvoidArea(mainWin);
              }).catch(() => {});
              this.syncAvoidArea(mainWin);
              const isDark = AppStorage.get<boolean>('crossSwiftIsDark') ?? false;
              this.applySystemBarStyle(isDark);
            } catch (error) {
              hilog.warn(0x0000, 'CrossSwiftUI', 'Window full-screen setup note: %{public}s', String(error));
            }
          }).catch((error: Error) => {
            hilog.error(0x0000, 'CrossSwiftUI', 'Could not load Index page: %{public}s', error.message);
          });
      """
    }

    try writeText(
      """
      import { Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
      import { fileIo as fs } from '@kit.CoreFileKit';
      import { i18n } from '@kit.LocalizationKit';
      import { hilog } from '@kit.PerformanceAnalysisKit';
      import { window } from '@kit.ArkUI';
      import http from '@ohos.net.http';
      import nativeApp from 'lib\(nativeLibName).so';

      class HarmonyHttpHost {
        private parseMethod(raw: string): http.RequestMethod {
          switch (raw.toUpperCase()) {
            case 'POST': return http.RequestMethod.POST;
            case 'PUT': return http.RequestMethod.PUT;
            case 'DELETE': return http.RequestMethod.DELETE;
            case 'HEAD': return http.RequestMethod.HEAD;
            case 'OPTIONS': return http.RequestMethod.OPTIONS;
            case 'TRACE': return http.RequestMethod.TRACE;
            case 'CONNECT': return http.RequestMethod.CONNECT;
            default: return http.RequestMethod.GET;
          }
        }

        request(
          method: string,
          url: string,
          headersJson: string,
          body: ArrayBuffer | undefined,
          timeoutMs: number,
          onResolve: (statusCode: number, headersJson: string, body: ArrayBuffer) => void,
          onReject: (code: number, message: string) => void
        ): void {
          const client = http.createHttp();
          let header: Object = {};
          try {
            if (headersJson && headersJson.length > 0) {
              header = JSON.parse(headersJson) as Object;
            }
          } catch {
            header = {};
          }
          const options: http.HttpRequestOptions = {
            method: this.parseMethod(method),
            header: header,
            expectDataType: http.HttpDataType.ARRAY_BUFFER,
            connectTimeout: Math.max(1000, timeoutMs),
            readTimeout: Math.max(1000, timeoutMs)
          };
          if (body !== undefined && body.byteLength > 0 && method.toUpperCase() !== 'GET' && method.toUpperCase() !== 'HEAD') {
            options.extraData = body;
          }
          client.request(url, options).then((res: http.HttpResponse) => {
            let resHeaders = '{}';
            try {
              resHeaders = JSON.stringify(res.header ?? {});
            } catch {
              resHeaders = '{}';
            }
            let resBody: ArrayBuffer;
            if (res.result instanceof ArrayBuffer) {
              resBody = res.result;
            } else if (typeof res.result === 'string') {
              const str = res.result as string;
              const arr = new Uint8Array(str.length);
              for (let i = 0; i < str.length; i++) {
                arr[i] = str.charCodeAt(i) & 0xff;
              }
              resBody = arr.buffer;
            } else {
              resBody = new ArrayBuffer(0);
            }
            const status = typeof res.responseCode === 'number' ? res.responseCode : 200;
            client.destroy();
            onResolve(status, resHeaders, resBody);
          }).catch((err: Object) => {
            client.destroy();
            const errRecord = err as Record<string, Object>;
            const code = typeof errRecord['code'] === 'number' ? (errRecord['code'] as number) : 2300999;
            const message = typeof errRecord['message'] === 'string' ? (errRecord['message'] as string) : String(err);
            onReject(code, message);
          });
        }
      }

      \(harmonyWindowHostClass)export default class EntryAbility extends UIAbility {
      \(entryAbilityFields)  private extractRawResources(): string {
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
            hilog.warn(0x0000, 'CrossSwiftUI', 'Resource staging note: %{public}s', String(error));
          }
          return destRoot;
        }

        onCreate(_want: Want): void {
          if (!nativeApp.attachNativeAPI(this.context)) {
            throw new Error('Could not attach the UIAbility context to NativeAPI');
          }
          nativeApp.registerHttpHost(new HarmonyHttpHost());
          const isDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
          AppStorage.setOrCreate('crossSwiftIsDark', isDark);
          const resourcesDir = this.extractRawResources();
          let language = 'en';
          try {
            language = i18n.System.getSystemLocale();
          } catch {
            language = 'en';
          }
          nativeApp.configureResources(resourcesDir, language);
        }

        onNewWant(_want: Want): void {\(entryAbilityForegroundHook)
        }

        onConfigurationUpdate(newConfig: Configuration): void {
          const isDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
          AppStorage.setOrCreate('crossSwiftIsDark', isDark);\(entryAbilityConfigHook)
        }

        onForeground(): void {
          nativeApp.notifyLifecycle(this.context, 1);\(entryAbilityForegroundHook)
        }

        onBackground(): void {
          nativeApp.notifyLifecycle(this.context, 2);
        }

        onDestroy(): void {
          nativeApp.detachNativeAPI(this.context);
        }

        onWindowStageCreate(stage: window.WindowStage): void {
          nativeApp.attachWindowStage(stage);
      \(entryAbilityWindowStageBody)
        }
      }
      """,
      to: etsAbilityDir.appendingPathComponent("EntryAbility.ets")
    )

    // A native surface hosts an XComponent whose library registers the surface
    // with the app's engine. Empty keeps a plain, module-less surface.
    let nativeSurfaceLibrary = target.buildSettings["HARMONY_SURFACE_LIBRARY"]
      ?? ProcessRunner.environmentValue("HARMONY_SURFACE_LIBRARY")
      ?? ""

    let hostTemplate = crossSwiftRoot.appendingPathComponent(
      "Sources/CrossSwiftUI/Harmony/ArkTS/CrossSwiftUIHost.ets"
    )
    guard let rawEts = try? String(contentsOf: hostTemplate, encoding: .utf8) else {
      throw BuildBackendError.toolMissing(
        "Missing HarmonyOS ArkTS host template at '\(hostTemplate.path)'."
      )
    }
    let adapted = rawEts
      .replacingOccurrences(of: "{{NATIVE_LIB_NAME}}", with: nativeLibName)
      .replacingOccurrences(of: "{{NATIVE_SURFACE_LIB_NAME}}", with: nativeSurfaceLibrary)
      .replacingOccurrences(of: "{{IS_DESKTOP}}", with: isDesktopApp ? "true" : "false")
    try writeText(adapted, to: etsPagesDir.appendingPathComponent("Index.ets"))

    // If DevEco Studio is installed, assemble the HAP automatically.
    if assembleHAP, let devEcoHome = locateDevEcoStudioHome() {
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
      var env = [
        "DEVECO_SDK_HOME": devEcoHome.appendingPathComponent("sdk").path,
        "JAVA_HOME": javaHome.path,
        "PATH": pathEntries.joined(separator: ":"),
      ]
      if let nativeAPIRoot = harmonyArtifacts.nativeAPISwiftRoot {
        env["NATIVEAPI_SWIFT_PATH"] = nativeAPIRoot.path
      }
      if fm.isExecutableFile(atPath: ohpmBin.path) {
        if !quiet {
          ProcessRunner.writeStdoutLine("Installing HarmonyOS packages (ohpm)...")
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
          ProcessRunner.writeStdoutLine("Assembling HarmonyOS HAP (hvigorw)...")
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
          if fm.fileExists(atPath: hapDest.path) { try? fm.removeItem(at: hapDest) }
          try fm.copyItem(at: hapSrc, to: hapDest)
          return hapDest
        }
      }
    }

    return nil
  }
}
