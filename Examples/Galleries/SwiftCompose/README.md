# SwiftCompose Material 3 Gallery

A standalone, platform-authentic Android Material 3 component gallery authored purely in Swift using `SwiftCompose` (zero `import SwiftUI`) and hosted on native Jetpack Compose Material 3 (`androidx.compose:compose-bom:2026.03.01`, AGP `9.0.1`, Kotlin `2.2.10`).

## Structure

- `SwiftComposeGalleryApp.swift` — 3-tab Material 3 gallery (`Controls`, `Explore`, `Theme`) owning all reactive state in Swift.
- `MaterialThemes.swift` — 4 curated Material 3 tonal color scheme presets (`Indigo`, `Sage`, `Terracotta`, `Slate`) with complete Light & Dark 29-role palettes applied live through `M3Theme`.
- `PhosphorIcons.swift` — Regular-weight Phosphor SVG vector paths rendered via `M3VectorIcon`.
- `AndroidEntry.swift` — JNI entry point (`Java_dev_crossswift_compose_gallery_MainActivity_nativeCreate`).
- `AndroidApp/` — Standalone Jetpack Compose Material 3 Gradle host (`applicationId = "dev.crossswift.compose.gallery"`, `allWarningsAsErrors = true`).
- `build-android-gallery.sh` — Cross-compiles `libSwiftComposeGallery.so` with the Swift 6.4.2 Android SDK (`aarch64-unknown-linux-android28`) and builds the APK in `/tmp/swift-compose-gallery-android` so the git working tree stays clean.

## Requirements

- Swift 6.4.2 toolchain + `swift-6.4.2-RELEASE_android` Swift SDK
- Android SDK (API 36) & Android NDK (`ANDROID_HOME` / `ANDROID_NDK_HOME`)
- JDK 17 (`JAVA_HOME`)
- Connected `arm64-v8a` Android device or emulator (`adb`)

## Build & Run

```bash
# Build libSwiftComposeGallery.so and assemble the debug APK in /tmp/swift-compose-gallery-android
./Examples/Galleries/SwiftCompose/build-android-gallery.sh

# Build, install, and launch on a connected Android device
./Examples/Galleries/SwiftCompose/build-android-gallery.sh --install --serial <device-serial>
```
