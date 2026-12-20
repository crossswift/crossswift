# Building with CrossSwift

[CrossSwift](../README.md) · English · [简体中文](BUILDING-ZH.md)

[Windows](#windows) · [Linux](#linux) · [WebAssembly](#webassembly) · [Android](#android) · [HarmonyOS](#harmonyos) · [Tests](#tests)

Run the commands from the CrossSwift repository root. The examples use
[XcodeDemo](../Examples/XcodeDemo/XcodeDemo.xcodeproj), a macOS project
that also builds with Apple's `xcodebuild`. Start with your target's prerequisites.
The first build needs network access to fetch dependencies.

## Use your own Xcode project

Replace the path below with your `.xcodeproj`, or use `-workspace path/to/App.xcworkspace`.
Run `-list` to find your scheme, then substitute it for `XcodeDemo` in the build command
for your target. Use `-showBuildSettings` to check the selected platform and output paths.

```bash
swift run crossxcodebuild -list -json -project Examples/XcodeDemo/XcodeDemo.xcodeproj
swift run crossxcodebuild -showBuildSettings -json \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj -scheme XcodeDemo \
  -configuration Release -destination generic/platform=Wasm -derivedDataPath build
```

`crossxcodebuild` implements a subset of `xcodebuild`. It reads `project.pbxproj`,
`.xcconfig`, `Package.resolved`, and `Info.plist`, adapts SwiftPM dependencies,
and compiles asset and localization catalogs (`.xcassets` and `.xcstrings`).
Check [API coverage](COMPAT.md) and [platform differences](DIVERGENCES.md)
for features your project uses.

- The default action is `build`. Append `clean build` for a fresh build or `KEY=VALUE` to override a setting.
- With `-derivedDataPath build`, look in `build/Build/Products/<Configuration>/<ProductName>/` unless the project overrides the output directory.
- If `crossxcodebuild` is on your `PATH`, omit `swift run`. Pass `--crossswift-path` with the repository path when running outside the checkout.

## NativeAPI

Windows, Linux, and HarmonyOS require the [nativeapi](https://github.com/libnativeapi/nativeapi)
Swift binding. For a new sibling checkout, run the following commands.

```bash
git clone https://github.com/libnativeapi/nativeapi.git ../nativeapi
git -C ../nativeapi submodule update --init core
```

If you already have a checkout, initialize its `core` submodule and set
`NATIVEAPI_SWIFT_PATH` to the absolute path of its `bindings/swift` directory.
The CLI also accepts `--nativeapi-path`. See `NATIVEAPI_REF` in
[CI](../.github/workflows/ci.yml) for a tested revision. SwiftPM compiles
the native sources directly on desktop.

## Foundation on Windows and Linux

Applications with package dependencies default to full Foundation. Set
`CROSS_SWIFTUI_DESKTOP_FOUNDATION = essentials` on the Xcode application
target to opt into FoundationEssentials on both desktops. The CLI and
CrossSwift package must support the same mode. Use
`CROSS_SWIFTUI_FOUNDATION=full` in the environment to override the setting.
Desktop builds in essentials mode use a separate SwiftPM scratch directory
and define `CROSS_SWIFTUI_ESSENTIALS` for application sources.

Check that dependencies work without AppKit and FoundationNetworking.
CrossFoundation preserves requested locale identifiers and formats dates
with the operating system's ICU library. Install the distribution's ICU
runtime on Linux for localized month and weekday names. Without system ICU
the formatter has a limited Gregorian fallback. The build tool stages adapted
asset catalogs next to the executable for lightweight resource lookup.

UserDefaults shares the current user's Foundation property lists. The domain
is the requested suite, the bundle identifier, or the executable name in that
order. Linux uses `XDG_CONFIG_HOME` or `~/.config`. Windows uses local
application data. An existing lightweight JSON store is read only when
the property list is absent. Unreadable property lists are left intact.

Run `bash Tests/DesktopEssentials/check-linux.sh` on Linux to compare the
two implementations in separate processes, including local dates across
three time zones, typed preferences, deletions and corrupt files.

## Windows

Install Swift 6.4.2 or newer, Visual Studio Build Tools with C++ support, and
the Windows SDK. Set up [NativeAPI](#nativeapi), then run these commands in
PowerShell. The preparation script repairs source links that Git checked out
as text files. Adjust the first line for a custom checkout.

```powershell
$env:NATIVEAPI_SWIFT_PATH = (Resolve-Path ../nativeapi/bindings/swift).Path
& "$env:NATIVEAPI_SWIFT_PATH/scripts/prepare-windows.ps1"
swift build --build-system native
swift test --build-system native
swift run --build-system native Counter --smoke
```

```powershell
swift run --build-system native crossxcodebuild `
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj `
  -scheme XcodeDemo -configuration Release `
  -derivedDataPath build
```

The output includes `XcodeDemo.exe`, runtime DLLs, `Resources/`, and the app icon.
If the MSVC standard library rejects the bundled Clang version, see the
[Windows CI flags](../.github/workflows/ci.yml). Swift 6.3.1 has a known
[Foundation linking issue](https://github.com/swiftlang/swift/issues/88132).

## Linux

Install Swift 6.0 or newer and set up [NativeAPI](#nativeapi). On Ubuntu,
install the GTK 4 development packages and run the smoke test in a desktop session.

```bash
sudo apt-get install build-essential pkg-config libgtk-4-dev libsqlite3-dev libx11-dev libxi-dev
swift run Counter --smoke
```

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -derivedDataPath build
```

The output includes `XcodeDemo`, shared libraries in `lib/`, `Resources/`,
a `.desktop` launcher, and `hicolor` icons. For a headless session, see the
Xvfb commands in [CI](../.github/workflows/ci.yml).

## WebAssembly

On macOS or Linux, use the Swift.org 6.4.2 toolchain, Node.js, and npm.
Install the matching SDK once. Check for `swift-6.4.2-RELEASE_wasm` in the list.

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/wasm-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_wasm.artifactbundle.tar.gz \
  --checksum 83baca83553f8c443cda7b84800912e6e709c3acd2e7ebf277794ca5836c0da5
swift sdk list
```

Follow the [README quick start](../README.md#try-xcodedemo-in-a-browser)
to run the development server. Add `--port 8080` if port 8000 is busy.
If multiple toolchains are installed, set `SWIFT_TOOLCHAIN_BIN` to the
directory containing the matching Swift.org `swift` executable.

For a release build, run the following commands and open [127.0.0.1:8000](http://127.0.0.1:8000).
Python 3 is only needed for the local HTTP server.

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Wasm \
  -derivedDataPath build
python3 -m http.server 8000 --bind 127.0.0.1 --directory build/Build/Products/Release/XcodeDemo
```

Deploy the whole `XcodeDemo/` directory, including `index.html`, `app/`, and
`Resources/`. For a standalone SwiftPM project, use the `SwiftUI` product,
JavaScriptKit's `PackageToJS` plugin, and `CROSS_SWIFTUI_WEB=1 swift package --swift-sdk <id> js`.
See the [HTML host template](../Web/index.html).

### Multiple windows in a browser

When the sibling `../nativeapi/bindings/swift` checkout includes the core Web
window host, `crossxcodebuild` stages it automatically. Use `--nativeapi-path` to
select a different Swift binding directory. Web builds without the host keep
the single-window layout.

```bash
swift run crossxcodebuild \
  -project Examples/WindowScenes/WindowScenes.xcodeproj \
  -scheme WindowScenes -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

In [WindowScenes](../Examples/WindowScenes/WindowScenes/WindowScenesApp.swift),
click **New document** twice. Each document has its own count. Clicking
**Open inspector** again activates the existing window. `dismissWindow()`
closes its caller, while `dismissWindow(id:)` lets the workspace close the
inspector. All windows share one page. Resource updates refresh every window.
A full WASM reload restores only the main window.

### Embed an app

Deploy the entire product directory, including `crossswift.js`, `app/node_modules`
and `Resources`. Mount one Swift app per document in an empty, sized element.
All its windows share the same Wasm instance and stay inside that element.
Set the import map and module paths relative to the deployment directory.

```html
<div id="app" style="position:relative;height:480px;overflow:hidden"></div>
<script type="importmap">
  {"imports":{"@bjorn3/browser_wasi_shim":"./app/node_modules/@bjorn3/browser_wasi_shim/dist/index.js"}}
</script>
<script type="module">
  import { startApp } from "./crossswift.js"
  const app = await startApp({ root: document.getElementById("app"), embedded: true })
  // Call app.unmount() when removing the container.
</script>
```

The loader resolves assets relative to `crossswift.js` and detects NativeAPI
imports automatically. Pass `module` to override the Wasm URL (including a
`.wasm.gz` file) or supply a compiled `WebAssembly.Module`. Use `windowMode`
to require a specific build (`"desktop"` or `"single"`). The default is `"auto"`.
Run other runtime initialization before calling `startApp`.

Use `windowMode: "desktop"` to float even the first window and let clicks
outside the windows reach the host page. Set `initialWindow` to the starting
scene ID. Call `app.openWindow(id)` to show or activate a named scene. Use
`onEmpty` to unmount the app when its last window closes.

For repeated launches, import `prepareApp` from `crossswift.js` and retain the
result of `await prepareApp({ module, windowMode, signal })`. Call
`await prepared.mount({ root, embedded: true, initialWindow, signal })` on each
launch and unmount the previous app first. This reuses the compiled module and
manifest. Each mount creates new WASI state and windows. Prepare again after
changing the build or resources.

For a static `.wasm.zst` file, ship the `fzstd` ES module at `app/fzstd.mjs`
along with its license. Serve the file as opaque bytes. The loader streams
decoded blocks to the Wasm compiler. Gzip needs no extra decoder.

Apply `.windowStyle(.hiddenTitleBar)` to a `Window` or `WindowGroup` to use
your own toolbar. Drag its empty background to move the window, double-click
to toggle maximization, or right-click for window actions. Buttons, links and
text inputs keep their normal interactions.

To test a custom mount, run `node Tests/WebBackend/embed.cjs <staged-WindowScenes>`
with Playwright and Chrome installed.

## Android

On macOS or Linux, install Swift.org Swift 6.4.2, JDK 17, the Android SDK and
NDK, and the matching Swift SDK for Android. Set `ANDROID_HOME` and
`ANDROID_NDK_HOME` if the tools are outside their standard locations.

```bash
swift sdk install https://download.swift.org/swift-6.4.2-release/android-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_android.artifactbundle.tar.gz \
  --checksum 4d6ad63ea74becd58e123ff58b1b48c3be5ec0db0dff0ea5abe37ac007dd3233
```

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=Android \
  -derivedDataPath build
```

Look for the Gradle project and `XcodeDemo.apk`. If only the project appears,
check that `java` is on `PATH` and that the Android SDK was detected. Add
`ANDROID_ABIS=arm64-v8a,x86_64` to build both architectures. See the
[Android guide](ANDROID.md) for Material 3 and iOS Liquid Glass styling.

## HarmonyOS

On macOS or Linux, set up [NativeAPI](#nativeapi) and Swift.org Swift 6.4.2.
Use the ARM64 Swift Static Linux SDK from the [HarmonyOS CI job](../.github/workflows/ci.yml).
Set `SWIFT_STATIC_LINUX_SDK` to the extracted `.artifactbundle` directory.

```bash
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -configuration Release \
  -destination generic/platform=HarmonyOS \
  -derivedDataPath build
```

The output contains Swift objects and libraries in `runtime/` and an ArkUI
Stage project in `AppScope/` and `entry/`. With DevEco Studio available,
the builder runs `ohpm` and `hvigorw` to assemble an unsigned `XcodeDemo.hap`.
Set `DEVECO_STUDIO_HOME` if the installation is outside
`/Applications/DevEco-Studio.app/Contents`.

## Tests

Run these commands on macOS (Swift 6.0+) or Linux after setup. On Windows,
use the [PowerShell commands](#windows) above.

```bash
swift build
swift test
swift run Counter
```

On macOS, [Counter](../Examples/Counter) uses Apple's SwiftUI. A sibling
[NativeAPI](#nativeapi) checkout enables additional AppKit and UIKit tests.
On Windows and Linux, `Counter --smoke` opens a CrossSwift window and exits
after three seconds. Omit `--smoke` to interact with the app.

The [package manifest](../Package.swift) retains the name `CrossSwiftUI` for
SwiftPM compatibility. See [architecture](ARCHITECTURE.md) for module boundaries,
the rendering pipeline, and headless tests.
