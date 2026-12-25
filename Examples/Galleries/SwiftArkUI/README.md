# SwiftArkUI Gallery

Standalone HarmonyOS Design component gallery authored purely in Swift via `SwiftArkUI` (zero `SwiftUI` and zero `Foundation` imports) and hosted by a minimal HarmonyOS Stage-model ArkTS shell (`dev.crossswift.arkui.gallery`).

## What's Included

- **Controls Tab** (`ArkNavigation` + `ArkTabs`):
  - Rounded 16vp hero status card with Phosphor vector icon (`ArkVectorIcon`) and live pill badge counter.
  - Capsule `ArkButton` variants (`Emphasized`, `Normal`, `Outlined`, `Text`, and `Destructive Reset`).
  - `ArkToggle` switches, `ArkCheckbox`, `ArkSlider` paired with `ArkProgress`, and `ArkTextInput`.
- **Explore Tab**:
  - `ArkSearch`, `ArkSegmentButton` (`All`, `Active`, `Saved`), interactive `ArkChip` filter pills, and grouped `ArkListItem` rows.
  - Native HarmonyOS overlay triggers: `.bindSheet` (`ArkSheet`), `AlertDialog` (`ArkAlertDialog`), and `ActionSheet` (`ArkActionSheet`).
- **Theme Tab**:
  - Live `Light` / `Dark` `ArkSegmentButton` backed by ArkUI `WithTheme` (`ThemeColorMode.LIGHT` / `ThemeColorMode.DARK`).
  - Four curated HarmonyOS color schemes (`Harmony Blue`, `Jade Teal`, `Amber Coral`, `Neutral Slate`) with paired Light and Dark `CustomColors` palettes.

## Project Structure

```text
Examples/Galleries/SwiftArkUI/
├── SwiftArkUIGalleryApp.swift   # Pure-Swift gallery tabs, state, and overlays
├── PhosphorIcons.swift          # Embedded Phosphor 256x256 SVG paths via ArkVectorIcon
├── ArkUIThemes.swift            # Light/Dark CustomColors palettes for 4 presets
├── HarmonyApp/                  # Standalone HarmonyOS Stage Hvigor host project
├── build-harmony-gallery.sh     # Out-of-tree cross-compile + Hvigor HAP build script
└── README.md
```

`GeneratedArkUIDispatcher.ets` and `SwiftArkUINapiShim.cpp` are pulled from `Sources/SwiftArkUIHarmony/` into the temporary build directory (`/tmp/swift-arkui-gallery-build`) during builds so the repository stays free of build outputs.

## Requirements

- Swift 6.4.2 toolchain with the ARM64 Static Linux SDK (`aarch64-swift-linux-musl`)
- DevEco Studio with HarmonyOS SDK 26.0.0 (`ohpm`, `hvigorw`, OHOS NDK, and `hdc`)
- A running HarmonyOS emulator or connected device (e.g. `127.0.0.1:5555`)

## Build & Run

Build the unsigned HAP out-of-tree:

```bash
./Examples/Galleries/SwiftArkUI/build-harmony-gallery.sh
```

Install and launch on a HarmonyOS emulator via `hdc`:

```bash
HDC="/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc"
TARGET="127.0.0.1:5555"
HAP="/tmp/swift-arkui-gallery-build/hap/entry/build/default/outputs/default/entry-default-unsigned.hap"

"$HDC" -t "$TARGET" install -r "$HAP"
"$HDC" -t "$TARGET" shell aa start -b dev.crossswift.arkui.gallery -a EntryAbility
```
