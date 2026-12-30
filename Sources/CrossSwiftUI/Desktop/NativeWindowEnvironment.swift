#if CROSS_SWIFTUI_ESSENTIALS
  private func _crossNormalizeDialogFileExtensions(
    _ rawExtensions: [String],
    allowWildcard: Bool = false
  ) -> [String] {
    var seen = Set<String>()
    var result: [String] = []
    for raw in rawExtensions {
      let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
      guard !trimmed.isEmpty else { continue }
      let normalized = (allowWildcard && trimmed == "*") ? "*" : ".\(trimmed.lowercased())"
      if seen.insert(normalized).inserted {
        result.append(normalized)
      }
    }
    return result
  }
#else
  import CrossAppKit
  import Foundation
#endif
import NativeAPI
import CrossSwiftUIRuntime

private struct NativeWindowKey: EnvironmentKey {
  static let defaultValue: NativeAPI.Window? = nil
}

private struct NativeSystemAppearanceKey: EnvironmentKey {
  static let defaultValue: DesktopSystemAppearanceSnapshot? = nil
}

extension EnvironmentValues {
  /// The window whose content coordinates are returned by GeometryProxy.global.
  /// Supplied by the backend, including when a Renderer is embedded manually.
  public var nativeWindow: NativeAPI.Window? {
    get { self[NativeWindowKey.self] }
    set { self[NativeWindowKey.self] = newValue }
  }

  /// Latest `NativeAPI.SystemColors` appearance snapshot for the hosted desktop
  /// window, or `nil` when system color queries are unsupported.
  public var nativeSystemAppearance: DesktopSystemAppearanceSnapshot? {
    get { self[NativeSystemAppearanceKey.self] }
    set { self[NativeSystemAppearanceKey.self] = newValue }
  }

  /// Applies a `NativeAPI.SystemColors` snapshot to this environment's system
  /// appearance metadata, contrast, and window activation state while strictly
  /// preserving explicit `macOS27` emulation palette and `.colorScheme`
  /// overrides.
  ///
  /// Returns `true` when any environment field changed.
  @discardableResult
  internal mutating func applySystemAppearanceSnapshot(
    _ snapshot: DesktopSystemAppearanceSnapshot?,
    fallbackWindow: (any DesktopSystemAppearanceWindowTarget)? = nil,
    preservesColorSchemeOverride: Bool = true
  ) -> Bool {
    var changed = false

    let validSnapshot = (snapshot?.valid == true) ? snapshot : nil
    if nativeSystemAppearance != validSnapshot {
      nativeSystemAppearance = validSnapshot
      changed = true
    }

    if validSnapshot != nil || fallbackWindow != nil {
      let nextActive = NativeAPISystemAppearance.resolvedWindowActive(
        snapshot: validSnapshot,
        fallbackWindow: fallbackWindow
      )
      if desktopWindowActive != nextActive {
        desktopWindowActive = nextActive
        changed = true
      }
    }

    if let validSnapshot {
      let nextContrast = validSnapshot.colorSchemeContrast
      if colorSchemeContrast != nextContrast {
        colorSchemeContrast = nextContrast
        changed = true
      }
      // Preserve explicit macOS27 emulation palette and explicit colorScheme
      // overrides; only follow OS light/dark changes when unconfigured for
      // desktop macOS27 emulation and no explicit override is active.
      if !drawsDesktopControls && !preservesColorSchemeOverride,
        let nextScheme = validSnapshot.effectiveColorScheme,
        colorScheme != nextScheme
      {
        colorScheme = nextScheme
        changed = true
      }
    }

    return changed
  }

  static func hosting(
    _ window: NativeAPI.Window,
    backend: NativeAPI.SystemColorBackend? = nil
  ) -> EnvironmentValues {
    var values = EnvironmentValues()
    values.nativeWindow = window
    let snapshot = NativeAPISystemAppearance.snapshot(for: window, backend: backend)
    values.applySystemAppearanceSnapshot(
      snapshot,
      fallbackWindow: window,
      preservesColorSchemeOverride: true
    )
    values.openURL = OpenURLAction { url in
      #if CROSS_SWIFTUI_ESSENTIALS
        NativeAPI.UrlOpener.shared.open(url.absoluteString).success ? .handled : .discarded
      #else
        NSWorkspace.shared.open(url) ? .handled : .discarded
      #endif
    }
    values._fileDialogService = _FileDialogService(
      presentOpen: { [weak window] allowedExtensions, allowsMultiple, completion in
        let mode: NativeAPI.FileDialogMode = allowsMultiple ? .openFiles : .openFile
        guard let dialog = NativeAPI.FileDialog.create(mode) else {
          completion(.failure(FileDialogUnavailableError()))
          return
        }
        dialog.setModality(.window)
        if let window {
          _ = dialog.setParentWindow(window)
        }
        let dotted = _crossNormalizeDialogFileExtensions(allowedExtensions, allowWildcard: true)
        if !dotted.isEmpty {
          _ = dialog.setFileTypes(dotted)
        }
        if dialog.open(), dialog.result == .accepted {
          completion(.success(dialog.paths.map { URL(filePath: $0) }))
        } else {
          completion(.success([]))
        }
      },
      presentSave: { [weak window] suggestedName, payload, completion in
        guard let dialog = NativeAPI.FileDialog.create(.saveFile) else {
          completion(.failure(FileDialogUnavailableError()))
          return
        }
        dialog.setModality(.window)
        if let window {
          _ = dialog.setParentWindow(window)
        }
        if let suggestedName, !suggestedName.isEmpty {
          _ = dialog.setSuggestedFileName(suggestedName)
        }
        if dialog.open(), dialog.result == .accepted, let path = dialog.paths.first {
          let destURL = URL(filePath: path)
          if let payload {
            do {
              try payload.write(to: destURL, options: .atomic)
            } catch {
              completion(.failure(error))
              return
            }
          }
          completion(.success(destURL))
        } else {
          completion(.failure(FileDialogUnavailableError()))
        }
      }
    )
    return values
  }
}
