# Platform & Localization Facilities

`CrossSwiftUIRuntime` provides shared, Foundation-backed platform and localization utilities so applications do not need to duplicate platform enums, `.strings`/`.xcstrings` parsers, or language-override stores.

## `Platform` (C12)

`Platform` identifies the compiled runtime platform (`macOS`, `iOS`, `windows`, `linux`, `android`, `harmony`, `browser`) and formats platform-appropriate keyboard shortcut labels.

```swift
import CrossSwiftUIRuntime

let current = Platform.current
let isDesktop = Platform.isCurrentDesktop // also true for CROSS_SWIFTUI_HARMONY_DESKTOP

let cmd = Platform.primaryModifierSymbol // "⌘" on Apple, "Ctrl+" elsewhere
let findShortcut = Platform.shortcutLabel("k") // "⌘K" or "Ctrl+K"
let paletteShortcut = Platform.shortcutLabel("p", shift: true) // "⇧⌘P" or "Ctrl+Shift+P"
```

## `AppLocale` (C13)

`AppLocale` manages runtime language overrides persisted in `UserDefaults` (default key `crossswift.appearance.language`, with optional `legacyDefaultsKeys` migration) and resolves strings through `XCStringsCatalog`, `BundleLocalizationResolver`, and Foundation `Bundle` without custom parsers.

```swift
import CrossSwiftUIRuntime

// Persist and apply a runtime language override (or nil / "system" to follow OS settings).
AppLocale.shared.overrideLanguage = "zh-Hans"

// Resolve from loaded .xcstrings catalogs or bundle .lproj/.strings tables.
let title = AppLocale.shared.localizedString(forKey: "common.save", defaultValue: "Save")
let count = AppLocale.shared.localizedString(
  forKey: "items.count",
  arguments: [.int(3)]
)
```

For migrating an existing app key:

```swift
let appLocale = AppLocale(
  legacyDefaultsKeys: ["macSettings.appearance.language", "dazzdrop.desktop.appearance.language"]
)
```

## `AppLanguage`, `LocalizationStore`, `AppLocalizationBridge`, and `L10n` (C14)

- `AppLanguage`: canonical user-selectable language enum (`.system`, `.english`, `.simplifiedChinese`, `.traditionalChinese`, `.japanese`, `.korean`, `.french`, `.german`, `.spanish`) with `nativeDisplayName` and `AppLanguage.resolve(identifier:)`.
- `LocalizationStore`: `ObservableObject` wrapping `AppLocale` so SwiftUI views react immediately when `language` changes.
- `AppLocalizationBridge`: non-SwiftUI bridge with observer callbacks (`addObserver` / `removeObserver`) for menu bars, controllers, and background services.
- `L10n`: concise static facade backed by `AppLocalizationBridge.shared`.

```swift
import CrossSwiftUIRuntime

// Reactive store for SwiftUI settings/views
let store = LocalizationStore.shared
store.setLanguage(.simplifiedChinese)

// Non-SwiftUI observer
let token = AppLocalizationBridge.shared.addObserver { newLanguage in
  // Rebuild menu bar titles, etc.
}

// Concise lookup
let saveLabel = L10n.tr("common.save", defaultValue: "Save")
```
