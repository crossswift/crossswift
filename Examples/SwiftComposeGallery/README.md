# SwiftCompose Gallery

This app uses SwiftCompose on Android. The catalog, flows, adaptive layout and theme demos live in `Sources/`.
The app owns its session factory in `Sources/App/SwiftComposeGalleryApp.swift`.
CrossXcodeBuild stages the native project, host and dispatcher from the framework sources.

Build from the CrossSwift repository root.

```sh
swift run crossxcodebuild \
  -project Examples/SwiftComposeGallery/SwiftComposeGallery.xcodeproj \
  -scheme SwiftComposeGallery -configuration Debug \
  -destination generic/platform=Android -derivedDataPath build build
```

The Xcode project describes the sources and application metadata. Its iOS target is a project
descriptor for CrossXcodeBuild. To change files, edit `project.yml` and run `xcodegen generate`
from this directory. See [the framework spec](../../specs/swiftcompose.md).

## Interaction checks

Run `swift test --filter NativeGalleryTests` from the repository root. The
tests drive both gallery factories through search, composing text, clearing
filters, navigating to a detail page, pressing a live button, and going back.
They replay the serialized commits without a mobile SDK. On device, repeat
the detail action and check the native sheet, keyboard and date picker.
