# SwiftUI Gallery (iOS)

Standalone, pure-SwiftUI iOS Human Interface Guidelines showcase built for iOS 18+ with zero `UIKit` imports.

## Structure

- `Sources/SwiftUIGalleryApp.swift` — App entry point and three-tab `TabView` shell.
- `Sources/GalleryTheme.swift` — Observable appearance/accent state, launch environment overrides, and shared badge chrome.
- `Sources/ControlsTabView.swift` — Inset-grouped `Controls` tab with live summary header, native button styles, segmented picker, toggle, slider, progress bar, stepper, and text input.
- `Sources/PresentationTabView.swift` — Searchable `Overlays` tab with Light/Dark appearance switcher, curated iOS accent presets, native `.sheet` (`.medium` and `.large` detents), `.alert`, and `.confirmationDialog`.
- `Sources/FlowsTabView.swift` — Interactive `Flows` checklist, inline add-item composer, note composer, and `NavigationLink` push detail editor.

## Generate & Build

```bash
cd Examples/Galleries/SwiftUI
xcodegen generate
xcodebuild -project SwiftUIGallery.xcodeproj \
  -scheme SwiftUIGallery \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGN_ALLOWED=NO \
  build
```

## Launch Environment Overrides

Optional environment variables allow deterministic simulator captures:

- `GALLERY_TAB` — `controls`, `overlays`, or `flows`
- `GALLERY_SCHEME` — `light` or `dark`
- `GALLERY_SHEET` — `1` to present the native inspector sheet on launch
