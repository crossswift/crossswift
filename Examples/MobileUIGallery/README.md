# Mobile UI Gallery (iOS)

Standalone, pure-SwiftUI iOS Human Interface Guidelines showcase built for iOS 18+ with Swift 6 strict concurrency and zero `UIKit` imports.

## Structure

- `Sources/App/MobileUIGalleryApp.swift` — App entry point, 4-tab `TabView` shell (`Catalog`, `Flows`, `Motion`, `Theme`), and global detent `.sheet` presentation.
- `Sources/Theme/GalleryTheme.swift` — `@Observable` theme state (`System / Light / Dark`, 4 iOS accents, row density) and deterministic launch environment parsing.
- `Sources/Theme/ThemeTabView.swift` — Appearance switcher, accent swatches, row density & typography preview, and semantic token inspection.
- `Sources/Shared/GallerySharedViews.swift` — Shared pure-SwiftUI HIG badges, semantic surface colors, and `NativeInspectorSheet` (`.medium` & `.large` detents).
- `Sources/Catalog/CatalogModels.swift` — 13 components grouped across 6 HIG categories (`Actions`, `Selection & Pickers`, `Inputs & Forms`, `Progress & Feedback`, `Layout & Grids`, `Overlays & Sheets`).
- `Sources/Catalog/CatalogTabView.swift` — Searchable `NavigationStack` catalog directory with quick jumps and detail push routing.
- `Sources/Catalog/ComponentDetailView.swift` — Component detail page with a live interactive stage, real-time Inspector (`Disabled`, `Loading`, `Compact`, `Show Icons`, `Tone`), and collapsible Swift API usage preview.
- `Sources/Flows/FlowsModels.swift` — Shared observable models for projects, releases, subtasks, and interactive workspace tasks.
- `Sources/Flows/FlowsTabView.swift` — Entry hub for multi-page navigation, validated form submission, and interactive list states.
- `Sources/Flows/ProjectNavigationFlowView.swift` — Real 3-level `NavigationStack` flow (`Projects → Release Detail → Subtask Inspector`).
- `Sources/Flows/ValidatedFormFlowView.swift` — Complete release form with inline field validation errors, `@FocusState` keyboard progression, `.submitLabel(.next/.done)`, and confirmation alert.
- `Sources/Flows/InteractiveListFlowView.swift` — Native `.refreshable`, leading/trailing `.swipeActions`, and `Loaded / Loading / Empty / Error` state machine with `ContentUnavailableView`.
- `Sources/Motion/MotionLayoutTabView.swift` — Collapsing large header, sticky section headers, `ViewThatFits` adaptive bar, `LazyVGrid(.adaptive(minimum: 155))` responsive grid, `matchedGeometryEffect` spring card, and drag/pinch gesture canvas.

## Icons

The Catalog badge uses the same bundled [Swift logo](https://github.com/swiftlang/swift-org-website/blob/main/assets/images/icon-swift.svg) on iOS, Android, and HarmonyOS. The SVG in `Sources/Assets.xcassets/SwiftLogo.imageset` has the original transform baked into its path. Swift and the Swift logo are trademarks of Apple Inc.

On iOS the other icons use native SF Symbols. CrossSwiftUI on Android and HarmonyOS uses matching [Framework7 Icons](https://github.com/framework7io/framework7-icons) paths first and keeps the built-in artwork when a variant has no equivalent. The app includes the [MIT notice](Sources/Framework7Icons-LICENSE.txt).

To regenerate the mobile table, run `python3 scripts/gallery/framework7_icons.py /path/to/framework7-icons` from the repository root with the unpacked npm package at version 5.0.5. The script lists the selected names and aliases explicitly.

## Generate & Build

```bash
cd Examples/MobileUIGallery
xcodegen generate
xcodebuild -project MobileUIGallery.xcodeproj \
  -scheme MobileUIGallery \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGN_ALLOWED=NO \
  build
```

## Launch Environment Overrides

Optional environment variables allow deterministic simulator captures:

- `GALLERY_TAB` — `catalog`, `flows`, `motion`, or `theme`
- `GALLERY_DETAIL` — component ID to push directly in `Catalog` (e.g. `buttons`, `pickers`, `toggles`, `sheets`)
- `GALLERY_FLOW_SUBPAGE` — `projects`, `release`, `subtask`, `form`, `form-error`, `list`, `list-loading`, `list-empty`, or `list-error`
- `GALLERY_SCHEME` — `system`, `light`, or `dark`
- `GALLERY_SHEET` — `1` to present the native `.sheet` inspector on launch

## Compare phone captures

Use the unscrolled Catalog tab with default density, an empty search, no
presentation and the same appearance on all phones. Capture the iOS 27
reference after installing the gallery on the simulator. For example, run
these commands from the repository root with one booted simulator.

```bash
SIMCTL_CHILD_GALLERY_SCHEME=light xcrun simctl launch --terminate-running-process booted dev.crossswift.examples.gallery.mobile
# Wait for the Catalog tab to settle before capturing.
xcrun simctl io booted screenshot ios27-light.png
adb exec-out screencap -p > pixel-light.png
hdc shell snapshot_display -f /data/local/tmp/catalog.jpeg
hdc file recv /data/local/tmp/catalog.jpeg harmony-light.jpeg
python3 scripts/gallery/compare_mobile.py ios27-light.png pixel-light.png harmony-light.jpeg --output light.png
```

Repeat with `GALLERY_SCHEME=dark` on iOS and Theme → Dark on both hosts.
Return to Catalog before capturing. The comparison uses Pillow and NumPy,
prints JSON per file, and exits nonzero on a mismatch. At a normalized width
of 390, it checks the appearance, centered title, title distance to the first
card (±12), section gap (±14), and overview and Actions heights (±20%).
Anchoring to the first card accommodates different status bars. Review the
board separately for glyphs, truncation and glass effects. Device captures
stay local. CI exercises the detector with synthetic fixtures.

Also check the following interactions on device.

- Open Inspector, change detents, rotate to landscape, and rotate back.
  Check status bar, cutout and home indicator clearance.
- In Flows → Release Form, use Next to focus the email field. Dismiss the
  keyboard, autofill, submit, then close the alert. The tab bar should return.
- Check wheel and menu selection, drag and pinch cancellation, and switching
  between System, Light and Dark without relaunching.
