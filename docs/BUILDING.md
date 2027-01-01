# Building with CrossSwift

[CrossSwift](../README.md) · English · [简体中文](BUILDING-ZH.md)

[Windows](#windows) · [Linux](#linux) · [WebAssembly](#webassembly) · [Android](#android) · [HarmonyOS](#harmonyos) · [Tests](#tests)

To try [XcodeDemo](../Examples/XcodeDemo/XcodeDemo.xcodeproj), jump to your platform. Run commands from the CrossSwift repository root. The first build needs network access.

## Use your own Xcode project

1. Set `-project` to your `.xcodeproj` or use `-workspace path/to/App.xcworkspace`.
2. Run `-list` to find the name for `-scheme`.
3. Check the platform and output paths with `-showBuildSettings`.

```bash
swift run crossxcodebuild -list -json -project Examples/XcodeDemo/XcodeDemo.xcodeproj
swift run crossxcodebuild -showBuildSettings -json \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj -scheme XcodeDemo \
  -configuration Release -destination generic/platform=Wasm -derivedDataPath build
```

`crossxcodebuild` supports a subset of `xcodebuild`. It adapts SwiftPM dependencies and compiles `.xcassets` and `.xcstrings`. Check [API coverage](COMPAT.md) and [platform differences](DIVERGENCES.md).

| Task | How |
| --- | --- |
| Rebuild from scratch | Append `clean build`. The default is `build`. |
| Override a setting | Append `KEY=VALUE`. |
| Find the product | With `-derivedDataPath build`, the default is `build/Build/Products/<Configuration>/<ProductName>/`. |
| Build outside the checkout | Add `crossxcodebuild` to `PATH`, omit `swift run`, and pass `--crossswift-path` with the repository path. |

### Application identifiers

CrossSwift uses the project's `PRODUCT_BUNDLE_IDENTIFIER` for the app, including the HarmonyOS `bundleName`. Android adapts it to a valid `applicationId`. Projects without an identifier default to `dev.crossswift.app.<name>`.

Examples use `dev.crossswift.examples.<name>`. The four galleries use `dev.crossswift.examples.gallery.<desktop|mobile|compose|arkui>`. Android runtime classes live in `dev.crossswift.swiftui` and `dev.crossswift.compose`, independently of the app ID.

## NativeAPI

Windows, Linux, and HarmonyOS require the [NativeAPI](https://github.com/libnativeapi/nativeapi) Swift binding. Clone it alongside CrossSwift.

```bash
git clone https://github.com/libnativeapi/nativeapi.git ../nativeapi
git -C ../nativeapi submodule update --init core
```

For an existing checkout, initialize `core`. For a custom location, point `NATIVEAPI_SWIFT_PATH` or `--nativeapi-path` to the absolute path of `bindings/swift`. See `NATIVEAPI_REF` in [CI](../.github/workflows/ci.yml) for a tested revision.

## Foundation on Windows and Linux

Apps with package dependencies default to full Foundation. To use FoundationEssentials, set `CROSS_SWIFTUI_DESKTOP_FOUNDATION = essentials` on the app target. Use matching CLI and package versions. Set `CROSS_SWIFTUI_FOUNDATION=full` to override.

- **Dependencies.** Check that packages work without AppKit or FoundationNetworking. Essentials uses a separate SwiftPM scratch directory and defines `CROSS_SWIFTUI_ESSENTIALS`.
- **Dates.** Install ICU on Linux for localized month and weekday names. Without ICU, dates use a limited Gregorian fallback.
- **Preferences.** `UserDefaults` reads the suite, bundle ID, or executable domain in that order. It stores property lists in local app data on Windows or `XDG_CONFIG_HOME` (default `~/.config`) on Linux. Legacy JSON is read only if the plist is absent. Unreadable plists stay intact.

Compare both modes on Linux with `bash Tests/DesktopEssentials/check-linux.sh`.

## Windows

**Install** Swift 6.4.2+, Visual Studio Build Tools with C++, Windows SDK, and [NativeAPI](#nativeapi).

Test in PowerShell. Adjust the first line for a custom checkout. The script repairs symlinks checked out as text.

```powershell
$env:NATIVEAPI_SWIFT_PATH = (Resolve-Path ../nativeapi/bindings/swift).Path
& "$env:NATIVEAPI_SWIFT_PATH/scripts/prepare-windows.ps1"
swift build --build-system native
swift test --build-system native
swift run --build-system native Counter --smoke
```

Build the Release executable.

```powershell
swift run --build-system native crossxcodebuild `
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj `
  -scheme XcodeDemo -configuration Release `
  -derivedDataPath build
```

**Output** · `XcodeDemo.exe`, runtime DLLs, `Resources/`, and the app icon.

If MSVC rejects the bundled Clang version, use the [Windows CI flags](../.github/workflows/ci.yml). Swift 6.3.1 has a known [Foundation linking issue](https://github.com/swiftlang/swift/issues/88132).

## Linux

**Install** Swift 6.0+ and [NativeAPI](#nativeapi). On Ubuntu, install the packages below and test in a desktop session. For headless tests, see [CI's Xvfb commands](../.github/workflows/ci.yml).

```bash
sudo apt-get install build-essential pkg-config libgtk-4-dev libsqlite3-dev libx11-dev libxi-dev
swift run Counter --smoke
```

Build the Release executable.

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -derivedDataPath build
```

**Output** · `XcodeDemo`, shared libraries in `lib/`, `Resources/`, a `.desktop` launcher, and `hicolor` icons.

## WebAssembly

**Install** Swift.org Swift 6.4.2, Node.js, and npm on macOS or Linux.

### Install the SDK

Check that `swift sdk list` includes `swift-6.4.2-RELEASE_wasm`.

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/wasm-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_wasm.artifactbundle.tar.gz \
  --checksum 83baca83553f8c443cda7b84800912e6e709c3acd2e7ebf277794ca5836c0da5
swift sdk list
```

### Develop locally

Start the [development server](../README.md#try-xcodedemo-in-a-browser). Add `--port 8080` if port 8000 is busy. To select a toolchain, point `SWIFT_TOOLCHAIN_BIN` to the directory containing Swift.org's `swift`.

### Publish a static site

Preview the release at [127.0.0.1:8000](http://127.0.0.1:8000). Only the preview server needs Python 3.

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Wasm \
  -derivedDataPath build
python3 -m http.server 8000 --bind 127.0.0.1 --directory build/Build/Products/Release/XcodeDemo
```

Deploy the entire `XcodeDemo/` directory, including `index.html`, `app/`, and `Resources/`.

For standalone SwiftPM apps, use the `SwiftUI` product and JavaScriptKit's `PackageToJS` plugin. Run `CROSS_SWIFTUI_WEB=1 swift package --swift-sdk <id> js` and adapt the [HTML template](../Web/index.html).

### Multiple windows in a browser

`crossxcodebuild` bundles the web window host if present in the sibling [NativeAPI](#nativeapi) checkout. For another location, pass `--nativeapi-path`. Without the host, apps open in single-window mode.

```bash
swift run crossxcodebuild \
  -project Examples/WindowScenes/WindowScenes.xcodeproj \
  -scheme WindowScenes -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

In [WindowScenes](../Examples/WindowScenes/WindowScenes/WindowScenesApp.swift), try these actions.

- Select **New document** twice. Each document keeps its own count.
- Select **Open inspector** twice. The second click activates the existing inspector.
- Call `dismissWindow()` to close the caller or `dismissWindow(id:)` to close the inspector from the workspace.

Resource updates refresh all windows on the page. Reloading the Wasm module restores only the main window.

### Embed an app

Keep `crossswift.js`, `app/`, and `Resources/` together. `crossxcodebuild` vendors the WASI shim as relative ES modules under `app/wasi-shim/`, so no bundler or `<script type="importmap">` is required. Initialize other dependencies first.

Mount one Swift app per page in an empty element with nonzero dimensions. Its windows share one Wasm instance.

```html
<div id="app" style="position:relative;height:480px;overflow:hidden"></div>
<script type="module">
  import { startApp } from "./crossswift.js"
  const app = await startApp({ root: document.getElementById("app"), embedded: true })
  // Call app.unmount() when removing the container.
</script>
```

`embedded: true` preserves the page title. Call `app.unmount()` before removing the container.

| Option | Use |
| --- | --- |
| `module` | Supply a Wasm URL or compiled `WebAssembly.Module`. Assets resolve relative to `crossswift.js`. |
| `windowMode` | Defaults to `"auto"`. Use `"desktop"` or `"single"` to require a matching build. |
| `initialWindow` | Choose the starting scene. Later, call `app.openWindow(id)` to open or activate a scene. |
| `onEmpty` | Run a callback when the last window closes. |

In `"desktop"` mode, the first window can float. Clicks outside windows reach the page. With `.windowStyle(.hiddenTitleBar)`, drag the empty toolbar to move, double-click to maximize or restore, and right-click for window actions.

**Repeated launches** · Import `prepareApp` from `crossswift.js`. Save `const prepared = await prepareApp({ module, windowMode, signal })`. Unmount the previous app before calling `await prepared.mount({ root, embedded: true, initialWindow, signal })`. Each launch reuses the compiled module and manifest with fresh WASI state and windows. Prepare again after build or resource changes.

**Compression** · Pass `--compress gzip` or `--compress zstd` (or `CROSS_SWIFTUI_WASM_COMPRESS=zstd`) to emit a content-hashed `.wasm.gz` / `.wasm.zst` artifact and update `app/instantiate.js` automatically. `crossswift.js` decompresses both streams on the fly, and `--compress zstd` bundles `app/fzstd.mjs` and its license alongside the app.

**Destination overrides** · Place a `crossswift.overrides.json` next to your `.xcodeproj` (or pass `--overrides <file>`, `--override-package <name>=<path>`, `--exclude-source <pattern>`, `--include-source <path>`, `--replace-entry <file>`) to remap SwiftPM packages, exclude native-only sources, or swap the `@main` entry file per destination without modifying `project.pbxproj`.

**Test** · With Playwright and Chrome installed, run `node Tests/WebBackend/embed.cjs <staged-WindowScenes>`.

## Android

**Install** Swift.org Swift 6.4.2, JDK 17, Android SDK, and NDK r30+ on macOS or Linux. Set `ANDROID_HOME` and `ANDROID_NDK_HOME` for custom paths.

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/android-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_android.artifactbundle.tar.gz \
  --checksum 4d6ad63ea74becd58e123ff58b1b48c3be5ec0db0dff0ea5abe37ac007dd3233
```

Build the Release APK.

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Android \
  -derivedDataPath build
```

**Output** · Gradle project and `XcodeDemo.apk`. If the APK is missing, check `java` on `PATH` and the Android SDK location.

Add `ANDROID_ABIS=arm64-v8a,x86_64` for both architectures. See [Android UI frameworks](ANDROID.md#android-ui-frameworks) to choose a UI.

## HarmonyOS

**Install** Swift.org Swift 6.4.2 and [NativeAPI](#nativeapi) on macOS or Linux.

Get the ARM64 Swift Static Linux SDK from the [HarmonyOS CI job](../.github/workflows/ci.yml). Set `SWIFT_STATIC_LINUX_SDK` to the extracted `.artifactbundle` directory.

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=HarmonyOS \
  -derivedDataPath build
```

**Output** · Swift objects and libraries in `runtime/` and an ArkUI Stage project in `AppScope/` and `entry/`.

With DevEco Studio, `ohpm` and `hvigorw` also produce an unsigned `XcodeDemo.hap`. Set `DEVECO_STUDIO_HOME` for installations outside `/Applications/DevEco-Studio.app/Contents`.

## Rust UniFFI

`crossxcodebuild uniffi` builds Rust UniFFI libraries across Apple, Linux, Windows, and Android targets, generates Swift bindings, and optionally stages, embeds, and signs artifacts. Pass `--json` (implies `--dry-run`) to preview the execution plan without running tools or writing files.

```bash
swift run crossxcodebuild uniffi \
  --manifest-path path/to/Cargo.toml \
  --crate-name demo_ffi \
  --target macos-arm64 \
  --json
```

- **Swift bindings** · Add `--generate-swift --swift-out <dir> --ffi-out <dir>` to emit `.swift` files, C headers, and `module.modulemap`. Use `--bindgen-bin <file>` or `--bindgen-cargo-bin <name>` with a `uniffi-bindgen` matching the crate's UniFFI version, and `--host-library <file>` to reuse an existing host `cdylib`.
- **Stage and embed** · Pass `--stage-dir <dir>` to collect built artifacts (required for `macos-universal` and `ios-sim-universal` `lipo` outputs). Pass `--embed-dir <dir>` to copy `cdylib` outputs into an app directory such as `Frameworks` or Android `jniLibs`.
- **Signing and limitations** · Codesigning is opt-in via `--sign-identity <id>` (use `-` for ad-hoc signing), with optional `--hardened-runtime` and `--strip`. Signing requires `--stage-dir` or `--embed-dir` and applies only to Apple `cdylib` outputs. iOS targets require `staticlib`, Android targets require `cdylib`, and `--embed-dir` does not accept static libraries.

## Tests

Run on macOS (Swift 6.0+) or Linux after setup. For Windows, use [PowerShell](#windows).

```bash
swift build
swift test
swift run Counter
```

- **macOS** · [Counter](../Examples/Counter) uses Apple's SwiftUI. A sibling [NativeAPI](#nativeapi) checkout enables AppKit and UIKit tests.
- **Windows and Linux** · `Counter --smoke` opens a window for three seconds. Omit `--smoke` for manual testing.

The [SwiftPM package](../Package.swift) is named `CrossSwift`. Its platform backend module is `CrossSwiftUI`. See [architecture](ARCHITECTURE.md) for rendering and headless tests.
