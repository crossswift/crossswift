# SwiftCompose Material 3 Gallery

A flagship, platform-authentic Android Material 3 component catalog authored purely in Swift using `SwiftCompose` (zero `import SwiftUI`) and hosted on native Jetpack Compose Material 3 (`androidx.compose:compose-bom:2026.03.01`, AGP `9.0.1`, Kotlin `2.2.10`). Showcases all **37** generated `SwiftCompose` components across four depth dimensions: **Catalog + Interactive Inspector**, **Real Multi-Page Flows**, **Adaptive Layout & Motion**, and **Material 3 Theme Studio**.

## Structure

- `SwiftComposeGalleryApp.swift` — 4-tab Material 3 navigation shell (`Catalog`, `Flows`, `Adaptive`, `Theme`), reactive state, root `M3Scaffold` with native `SnackbarHost` & collapsing `M3TopAppBar`, and root-mounted `M3ModalBottomSheet` / `M3AlertDialog` / `M3ActionSheet`.
- `CatalogPages.swift` — Full 37-component categorized catalog (`Actions`, `Selection & Pickers`, `Inputs & Forms`, `Progress & Badges`, `Layout & Grids`, `Overlays & Feedback`) with `M3SearchBar`, quick-jump `M3FilterChip`s, multi-level detail push (`showBack`/`onBack`), Live Stage, Interactive Inspector (`Disabled`, `Loading`, `Show Icons`, `Tone`), and collapsible live SwiftCompose API Usage code snippets.
- `FlowsPages.swift` — Real multi-page user flows: 3-level `Projects › Releases › Subtasks` drill-down, Validated Release Form (`M3OutlinedTextField` inline `errorText`/`supportingText`/`imeAction`/`onSubmit`, `M3DropdownMenu`, `M3DatePicker`, `M3Switch`, native `SnackbarHost`), and Interactive Queue (`M3PullToRefreshBox`, `M3SwipeToDismissBox`, `Loaded`/`Loading`/`Empty`/`Error` state machine).
- `AdaptiveThemePages.swift` — Responsive `M3LazyVerticalGrid(minColumnWidth:)` density demo with expandable `animateContentSize` cards, plus the Material 3 Theme Studio (Light/Dark + 4 presets + live 29-role tonal matrix & synced system bar luminance).
- `MaterialThemes.swift` — 4 curated Material 3 tonal color scheme presets (`Indigo`, `Sage`, `Terracotta`, `Slate`) with complete Light & Dark 29-role palettes applied live through `M3Theme`.
- `PhosphorIcons.swift` — Regular-weight Phosphor SVG vector paths rendered via `M3VectorIcon`.
- `AndroidEntry.swift` — JNI entry point (`Java_dev_crossswift_compose_gallery_MainActivity_nativeCreate`).
- `AndroidApp/` — Standalone Jetpack Compose Material 3 Gradle host (`applicationId = "dev.crossswift.compose.gallery"`, `allWarningsAsErrors = true`).
- `build-android-gallery.sh` — Cross-compiles all `.swift` sources into `libSwiftComposeGallery.so` with the Swift 6.4.2 Android SDK (`aarch64-unknown-linux-android28`, `--static-swift-stdlib`, `-warnings-as-errors`), syncs `GeneratedComposeDispatcher.kt` + `SwiftComposeBridge.kt`, and assembles the APK in `/tmp/swift-compose-gallery-deep` so the git working tree stays clean.

## Requirements

- Swift 6.4.2 toolchain + `swift-6.4.2-RELEASE_android` Swift SDK
- Android SDK (API 36) & Android NDK (`ANDROID_HOME` / `ANDROID_NDK_HOME`)
- JDK 17 (`JAVA_HOME`)
- Connected `arm64-v8a` Android device or emulator (`adb`)

## Build & Run

```bash
# Build libSwiftComposeGallery.so and assemble the debug APK in /tmp/swift-compose-gallery-deep
./Examples/Galleries/SwiftCompose/build-android-gallery.sh

# Build, install, and launch on a connected Android device
./Examples/Galleries/SwiftCompose/build-android-gallery.sh --install --serial <device-serial>
```
