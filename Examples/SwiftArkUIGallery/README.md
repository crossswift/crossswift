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

## Interaction checks

Run `swift test --filter NativeGalleryTests` from the repository root. The
tests drive both gallery factories through search, composing text, clearing
filters, navigating to a detail page, pressing a live button, and going back.
They replay the serialized commits without a mobile SDK.

With the Gallery installed, run the device check from the repository root
on a dedicated test device with a software keyboard enabled. Supply its
`hdc` serial and optionally `--bridge /path/to/hdc`.

```sh
python3 scripts/gallery/native_mobile.py harmony --device "$SERIAL"
```

This restarts only the Gallery, checks its button counter across Home and
resume, uses system Back, types a search, dismisses the keyboard, resets the
filter and scrolls the catalog. The check reads control bounds and verifies
foreground ownership before injecting input. Check the native sheet, date
picker and IME candidate selection separately.
