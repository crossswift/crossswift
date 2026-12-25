# SwiftArkUI Gallery

Standalone HarmonyOS Design Catalog authored purely in Swift via `SwiftArkUI` (zero `SwiftUI` and zero `Foundation` imports) and hosted by a minimal HarmonyOS Stage-model ArkTS shell (`dev.crossswift.arkui.gallery`), showcasing all 37 generated `SwiftArkUI` components across four tabs.

## What's Included

- **Catalog Tab** (`ArkNavigation(titleMode: .free)` + `ArkSearch` + quick-jump `ArkChip`s):
  - Categorized directory across `Actions`, `Selection & Pickers`, `Inputs & Forms`, `Progress & Badges`, `Layout & Grids`, and `Overlays & Sheets` covering all 37 generated `SwiftArkUI` APIs.
  - Multi-level push into dedicated **Component Detail Pages** (`ArkNavigation(showBack: true, onBack: ...)`) with a **Live Stage**, an **Interactive Inspector** (`Tone/Style`, `Disabled`, `Loading`, `Show Icons`), and a collapsible **SwiftArkUI API Usage** code preview reflecting active switches.
- **Flows Tab** (Real Multi-Page Scenarios):
  - **Release Projects Stack**: 3-level navigation (`Projects -> Release Detail -> Subtask`) via `ArkNavigation(showBack: true)` with live completion toggles and native toasts.
  - **Validated Release Form**: `ArkTextInput` with inline `errorText` / `supportingText` / `enterKeyType` (`.next` / `.done`) / `onSubmit`, `ArkSelect` priority picker, `ArkDatePicker` wheel, compliance `ArkToggle`, and native `ArkNavigation` `showToast` submission feedback.
  - **Interactive Queue & State Machine**: `ArkRefresh` pull-to-refresh + `ArkSwipeRow` swipe actions (`Pin`/`Unpin` and `Archive`) + `Loaded / Loading / Empty / Error` segment switcher.
- **Adaptive Tab** (Responsive Layout & Motion):
  - Responsive `ArkGrid(minColumnWidth:)` computed via `.onAreaChange` with live density breakpoints (`110vp`, `160vp`, `240vp`), expandable disclosure cards, and progress / loading / badge / overlay showcases.
- **Theme Tab** (HarmonyOS Theme Studio):
  - Live `Light` / `Dark` `ArkSegmentButton` backed by ArkUI `WithTheme` (`ThemeColorMode.LIGHT` / `ThemeColorMode.DARK`) and synchronized system bars in `Index.ets`.
  - Four curated HarmonyOS presets (`Harmony Blue`, `Jade Teal`, `Amber Coral`, `Neutral Slate`), a live `WithTheme` Token Matrix with hex values, and a native `.bindSheet` preview trigger.

## Project Structure

```text
Examples/Galleries/SwiftArkUI/
├── SwiftArkUIGalleryApp.swift   # Root coordinator (ArkTheme, ArkSheet, 4-tab ArkTabs, modals)
├── GalleryState.swift           # Pure-Swift reactive state, catalog entries & validation helpers
├── CatalogPages.swift           # Catalog home, 37-component directory & Inspector Detail pages
├── FlowsPages.swift             # Multi-level Projects stack, Validated Form & Interactive Queue
├── AdaptiveThemePages.swift     # Adaptive ArkGrid tab, Theme Studio & native .bindSheet body
├── ArkUIThemes.swift            # Light/Dark CustomColors palettes for 4 HarmonyOS presets
├── PhosphorIcons.swift          # Embedded Phosphor 256x256 SVG paths via ArkVectorIcon
├── HarmonyApp/                  # Standalone HarmonyOS Stage Hvigor host project
├── build-harmony-gallery.sh     # Out-of-tree cross-compile + Hvigor HAP build script
└── README.md
```

`GeneratedArkUIDispatcher.ets` and `SwiftArkUINapiShim.cpp` are pulled from `Sources/SwiftArkUIHarmony/` into the temporary out-of-tree build directory (`/tmp/swift-arkui-gallery-deep`) during builds so the repository stays free of build artifacts.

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
HAP="/tmp/swift-arkui-gallery-deep/hap/entry/build/default/outputs/default/entry-default-unsigned.hap"

"$HDC" -t "$TARGET" install -r "$HAP"
"$HDC" -t "$TARGET" shell aa start -b dev.crossswift.arkui.gallery -a EntryAbility
```
