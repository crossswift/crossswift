# CrossSwift

English · [简体中文](README-ZH.md)

**Build SwiftUI apps for Windows, Linux, the web, Android, and HarmonyOS.**

Build an existing `.xcodeproj` or `.xcworkspace` with `crossxcodebuild`. Keep `import SwiftUI` and use Apple's SDKs for macOS and iOS.

## UI frameworks

- **Reuse your UI.** [SwiftUI](specs/swiftui.md) targets iOS 27 on mobile and macOS 27 on desktop.
- **Use native controls.** Choose [SwiftCompose](Sources/SwiftCompose/README.md) for Android Material 3 or [SwiftArkUI](Sources/SwiftArkUI/README.md) for HarmonyOS.

## Choose a target

| Target | Build on | Output |
| --- | --- | --- |
| [Windows](docs/BUILDING.md#windows) | Windows | Native `.exe`, runtime DLLs, and resources |
| [Linux](docs/BUILDING.md#linux) | Linux | GTK 4 app, launcher, and icons |
| [WebAssembly](docs/BUILDING.md#webassembly) | macOS or Linux | Static site with HTML controls |
| [Android](docs/BUILDING.md#android) | macOS or Linux | Jetpack Compose project and APK |
| [HarmonyOS](docs/BUILDING.md#harmonyos) | macOS or Linux | ArkUI project, plus a HAP with DevEco Studio |

Windows and Linux support parts of AppKit and programmatic UIKit. Storyboards and XIBs are unsupported. Check [API coverage](docs/COMPAT.md) and [known differences](docs/DIVERGENCES.md) before porting.

## Try XcodeDemo in a browser

On macOS or Linux, install Swift.org Swift 6.4.2, the [WebAssembly SDK](docs/BUILDING.md#webassembly), Node.js, and npm. This demo runs without `nativeapi`.

```bash
git clone https://github.com/crossswift/crossswift.git
cd crossswift
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

1. Open [127.0.0.1:8000](http://127.0.0.1:8000). Check the last item. The remaining count should drop from 1 to 0.
2. Edit [ContentView.swift](Examples/XcodeDemo/XcodeDemo/ContentView.swift) to see hot reload.
3. Press Ctrl+C to stop the server.

## Next steps

- **Build** · [Your Xcode project](docs/BUILDING.md#use-your-own-xcode-project) · [SwiftPM counter](docs/BUILDING.md#tests) · [Agent skills](skills/README.md)
- **Desktop** · [Gallery](Examples/DesktopUIGallery) · [SwiftUI in UIKit](Examples/UIKitDemo)
- **Mobile** · [SwiftUI](Examples/MobileUIGallery) · [SwiftCompose](Examples/SwiftComposeGallery) · [SwiftArkUI](Examples/SwiftArkUIGallery)
- **Internals** · [Architecture](docs/ARCHITECTURE.md) · [Android backend](docs/ANDROID.md)

CrossSwift is an independent project unaffiliated with Apple. [MIT license](LICENSE).
