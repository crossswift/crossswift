# CrossSwift

English · [简体中文](README-ZH.md)

**Build SwiftUI apps for Windows, Linux, the web, Android, and HarmonyOS.**

CrossSwift pairs an Apple framework compatibility layer with `crossxcodebuild`,
a command-line tool that reads existing `.xcodeproj` and `.xcworkspace` files.
It compiles your Swift sources and packages assets and localizations. You can
keep `import SwiftUI` and use Apple's SDKs for macOS and iOS builds.

## UI frameworks

[SwiftUI](specs/swiftui.md) targets iOS 27 on mobile and macOS 27 on desktop. Import [SwiftCompose](Sources/SwiftCompose/README.md) for native Android Material 3 or [SwiftArkUI](Sources/SwiftArkUI/README.md) for native HarmonyOS. CrossXcodeBuild uses the destination and source imports to build the host.

## Choose a target

| Target | Build on | What you get |
| --- | --- | --- |
| [Windows](docs/BUILDING.md#windows) | Windows | A native `.exe` with runtime DLLs and resources |
| [Linux](docs/BUILDING.md#linux) | Linux | A GTK 4 app with a desktop launcher and icons |
| [WebAssembly](docs/BUILDING.md#webassembly) | macOS or Linux | A static site with HTML controls |
| [Android](docs/BUILDING.md#android) | macOS or Linux | A Jetpack Compose project and APK |
| [HarmonyOS](docs/BUILDING.md#harmonyos) | macOS or Linux | An ArkUI project, plus a HAP with DevEco Studio |

Windows and Linux also support a subset of AppKit and programmatic UIKit.
Storyboards and XIBs are unsupported. Check [API coverage](docs/COMPAT.md)
and [known differences](docs/DIVERGENCES.md) before porting your app.

## Try XcodeDemo in a browser

On macOS or Linux, use Swift.org Swift 6.4.2, the [matching WebAssembly SDK](docs/BUILDING.md#webassembly),
Node.js, and npm. This path works without a `nativeapi` checkout.

```bash
git clone https://github.com/crossswift/crossswift.git
cd crossswift
swift run crossxcodebuild \
  -project Examples/XcodeDemo/XcodeDemo.xcodeproj \
  -scheme XcodeDemo -destination generic/platform=Wasm \
  -derivedDataPath build dev
```

Once the server starts, open [127.0.0.1:8000](http://127.0.0.1:8000).
Click the last checklist item. The number of remaining steps should drop
from 1 to 0. Edit
[ContentView.swift](Examples/XcodeDemo/XcodeDemo/ContentView.swift)
to try hot reload. Press Ctrl+C to stop the server.

## Next steps

- [Build your own Xcode project](docs/BUILDING.md#use-your-own-xcode-project) or [run the SwiftPM counter](docs/BUILDING.md#tests).
- Browse the [desktop](Examples/DesktopUIGallery) and mobile galleries ([SwiftUI](Examples/MobileUIGallery), [SwiftCompose](Examples/SwiftComposeGallery), and [SwiftArkUI](Examples/SwiftArkUIGallery)), or see how [UIKitDemo](Examples/UIKitDemo) embeds SwiftUI in UIKit.
- Explore the [runtime and platform backends](docs/ARCHITECTURE.md), [Android integration](docs/ANDROID.md), and [CLI skill for coding agents](skills/README.md).

CrossSwift is an independent project unaffiliated with Apple. [MIT license](LICENSE).
