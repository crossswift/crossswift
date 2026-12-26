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
