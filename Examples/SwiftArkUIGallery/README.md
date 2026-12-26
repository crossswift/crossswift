# SwiftArkUI Gallery

This app uses SwiftArkUI on HarmonyOS. The catalog, flows, adaptive layout and theme demos live in `Sources/`.
The app owns its session factory in `Sources/App/SwiftArkUIGalleryApp.swift`.
CrossXcodeBuild stages the native project, host and dispatcher from the framework sources.

Build from the CrossSwift repository root.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftArkUIGallery/SwiftArkUIGallery.xcodeproj \
  -scheme SwiftArkUIGallery -configuration Debug \
  -destination generic/platform=HarmonyOS -derivedDataPath build build
```

The Xcode project describes the sources and application metadata. Its iOS target is a project
descriptor for CrossXcodeBuild. To change files, edit `project.yml` and run `xcodegen generate`
from this directory. See [the framework spec](../../specs/swiftarkui.md).
