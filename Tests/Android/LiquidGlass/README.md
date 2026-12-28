# AndroidLiquidGlass acceptance

Run from the repository root after [Android setup](../../../docs/ANDROID.md). Use a dedicated arm64 emulator for interaction tests. The two builds below share a derived data directory to exercise incremental opt-out. Both use the same application ID, so each installation replaces the previous variant.

```bash
swift test --filter 'GlassEffectsTests|Android|IOS27ModifiersAndPresentationsTests|SwiftComposeBuilderTests|SwiftComposeTests'

out=$(mktemp -d)
project="$out/Build/Products/Debug/MobileUIGallery"
app=dev.crossswift.gallery.mobile.optional
build_gallery() {
  swift run crossxcodebuild \
    -project Examples/MobileUIGallery/MobileUIGallery.xcodeproj \
    -scheme MobileUIGallery -configuration Debug -destination generic/platform=Android \
    -derivedDataPath "$out" PRODUCT_BUNDLE_IDENTIFIER="$app" "$@" build
}

build_gallery ANDROID_LIQUID_GLASS=YES
cp "$project/MobileUIGallery.apk" "$out/on.apk"
"$project/gradlew" -p "$project" -I "$PWD/Tests/Android/LiquidGlass/test.gradle" \
  :AndroidLiquidGlass:testDebugUnitTest
"$project/gradlew" -p "$project" :app:dependencies --configuration debugRuntimeClasspath > "$out/on.txt"

build_gallery
cp "$project/MobileUIGallery.apk" "$out/off.apk"
"$project/gradlew" -p "$project" :app:dependencies --configuration debugRuntimeClasspath > "$out/off.txt"
grep -E 'AndroidLiquidGlass|glasmio-' "$out"/{on,off}.txt
```

Only `on.txt` should list AndroidLiquidGlass, glasmio-core and glasmio-glass. The disabled APK must contain none of their classes. API 31 and 32 and software-rendered hosts use the existing renderer. The Kotlin tests exercise that decision and the grouping algorithm. The Gradle init script adds the test sources and JUnit only to this invocation.

## Interaction check

Set `serial` to the dedicated emulator. Run once per APK, starting from a fresh Gallery launch. The script reads the accessibility tree and verifies focus, idle state and touch ownership before each gesture. It refuses physical devices. Keep English labels and the default control sizes.

```bash
serial=emulator-5554
for variant in on off; do
  adb -s "$serial" install -r "$out/$variant.apk"
  adb -s "$serial" shell am start -W -n "$app/.MainActivity"
  sleep 8
  python3 Tests/Android/LiquidGlass/gallery.py "$serial" "$app" || break
done
```

## Visual and interaction checklist

Open **Catalog → Buttons & Styles → Liquid Glass** in [MobileUIGallery](../../../Examples/MobileUIGallery/Sources/Catalog/ComponentDetailView.swift). The left circle uses clear glass, the central capsule uses tinted glass and the heart uses materialize. Join moves the first two lenses by ID and fuses them into one outline. Separate restores the heart. On the fallback renderer, verify the labels, count and actions without expecting fusion.

| Area | Expected result |
| --- | --- |
| Buttons | Add shows a badge. A long press opens the menu. Add one updates both the badge and label. The floating plus and bottom ControlGroup update the Reset count. |
| Menus, switches and steppers | Selecting a role updates the label. Pin Banner and the checkbox share state. The stepper changes its value once per tap. |
| Pickers | Switch segments, select a channel from the menu, then swipe the wheel. The menu must remain tappable above the wheel. Open the date and time panels separately. |
| Text and search | Focus the first text field, tap Clear on the keyboard toolbar and dismiss the keyboard. The tab bar returns. Scroll the catalog under the search drawer. |
| Progress and disclosure | Drag the slider and compare the percentage, bar and gauge. Collapse Release Notes Preview. |
| Presentations | Open the alert, confirmation dialog, popover and Inspector sheet. Dismiss each and check that the underlying content remains interactive. |
| Appearance | Repeat with the system in dark mode. Inspect small button text, glass edges, tab selection, search and popup contrast. |

Glass grouping uses a common layout coordinate space. Put lenses inside the same container and avoid separating them across scroll, clip or popup roots. Independent windows sample the host page. An inline effect without an overlapping painted sibling uses the theme surface.

## Recorded run · 2026-12-28

Debug arm64-v8a, Gallery Glass, application ID `dev.crossswift.gallery.mobile.optional`. The working tree also contained the existing sheet and scroll background changes.

| Check | Observation |
| --- | --- |
| Swift | 65 selected tests passed. This includes material metadata, nested scopes, search placements, module staging and removal, and the SwiftCompose build path. |
| Android library | 4 JVM tests passed. Fallback was tested with simulated API and hardware flags. No physical API 31–32 or software-only host was used. |
| Enabled | Signed APK, minimum API 31, 105,819,115 bytes. The only Glasmio dependencies were core and glass. The DEX class list included the material and grouping implementations. |
| Default | Signed APK, minimum API 23, 85,297,830 bytes. No AndroidLiquidGlass, Glasmio, Haze or Backdrop classes were defined. No Glasmio native libraries were packaged. |
| Final emulator runs | All 8 accessibility assertions passed on each APK. The two runs produced identical action and state logs. Join produced one contour when enabled and two separate fallback shapes when disabled. |
| API 36 emulator | Light and dark visual checks, including separate and joined contours. Verified the keyboard toolbar clearing the text and the tab bar returning after dismissal. Checked menus, picker selections, date and time panels, checkbox, stepper, slider and progress updates, disclosure, alert, confirmation, popover and sheet during development. |
| Pixel 10 · API 37 | Installed the enabled APK, matched its SHA-256 on device, verified the foreground activity, Skia Vulkan renderer and Catalog screenshot. Automated gestures ran on the emulator. No sustained performance measurement was taken. |

The enabled APK SHA-256 was `ff46a3674c5b45baaf38267086d1c57254b2fb66ba8120c11fc689d4a877e798`. The default APK SHA-256 was `32cb3a98d0e8a8effe50c9ef288c034b6fc221a0a9ef3a8fa614bb5fc14f8aa1`. These identify the local debug artifacts. New builds may have different signatures and hashes.
