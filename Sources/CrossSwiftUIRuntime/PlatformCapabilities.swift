// Platform identity and capability flags shared by every SwiftUI host.
//
// Controls, design systems and app shells branch on these values instead of
// scattering `#if os(...)` over their sources, so one source file can carry the
// behaviour of every platform and the capability table is declared once.

/// The platform a SwiftUI hierarchy runs on.
public enum Platform: Equatable, Hashable, Sendable, CaseIterable {
  case macOS
  case iOS
  case windows
  case linux
  case harmonyOS
  case web
  case android

  /// The platform this binary was compiled for.
  public static var current: Platform {
    #if os(WASI)
      return .web
    #elseif os(Windows)
      return .windows
    #elseif os(Android)
      return .android
    #elseif CROSS_SWIFTUI_HARMONY
      return .harmonyOS
    #elseif os(Linux)
      return .linux
    #elseif os(iOS)
      return .iOS
    #else
      return .macOS
    #endif
  }

  /// Desktop windowing platforms: Apple SwiftUI on macOS, CrossSwiftUI over
  /// NativeAPI on Windows and Linux.
  public var isDesktop: Bool {
    self == .macOS || self == .windows || self == .linux
  }

  /// Whether Apple's SwiftUI renders the hierarchy rather than a CrossSwiftUI host.
  public var usesAppleSwiftUI: Bool {
    self == .macOS || self == .iOS
  }

  /// Whether the hierarchy is hosted by CrossSwiftUI over NativeAPI, where the
  /// runtime helpers in `CrossSwiftUI.Runtime` are available.
  public var usesCrossSwiftUIDesktopHost: Bool {
    self == .windows || self == .linux
  }

  /// Whether shortcuts are written with Apple's modifier glyphs (`⌘`, `⌥`, `⇧`, `⌃`)
  /// rather than spelled-out names.
  public var usesAppleModifierSymbols: Bool {
    self == .macOS
  }

  /// The glyph for the primary shortcut modifier: `⌘` on macOS, `Ctrl` elsewhere.
  public var primaryModifierSymbol: String {
    usesAppleModifierSymbols ? "\u{2318}" : "Ctrl"
  }

  /// The spelled-out name of the primary shortcut modifier.
  public var primaryModifierLabel: String {
    usesAppleModifierSymbols ? "Command" : "Control"
  }

  /// The glyph for the secondary modifier used in chorded shortcuts.
  public var secondaryModifierSymbol: String {
    usesAppleModifierSymbols ? "\u{2305}" : "Alt"
  }

  /// The glyph for Shift in chorded shortcuts.
  public var shiftModifierSymbol: String {
    usesAppleModifierSymbols ? "\u{21E7}" : "Shift"
  }

  /// The glyph for Control when it is not the primary modifier (macOS only).
  public var controlModifierSymbol: String {
    usesAppleModifierSymbols ? "\u{2303}" : "Ctrl"
  }

  /// Joins modifier glyphs and a key name into one shortcut label:
  /// `⌘⇧K` on macOS, `Ctrl+Shift+K` elsewhere.
  public func shortcutLabel(modifiers: [String], key: String) -> String {
    let parts = modifiers.filter { !$0.isEmpty } + [key]
    return parts.joined(separator: usesAppleModifierSymbols ? "" : "+")
  }
}

/// Capabilities a platform host either provides or lacks. Each flag replaces a
/// per-control platform check: ask the flag, not the operating system.
public struct FeatureSupport: Equatable, Hashable, Sendable {
  public let platform: Platform

  public init(platform: Platform) {
    self.platform = platform
  }

  /// The capabilities of the platform this binary runs on.
  public static var current: FeatureSupport {
    FeatureSupport(platform: .current)
  }

  /// Apple's SwiftUI owns rendering and the responder chain.
  public var usesAppleSwiftUI: Bool { platform.usesAppleSwiftUI }

  /// Floating `NativeOverlay` panels can be presented, repositioned with their
  /// parent window and light-dismissed.
  public var supportsNativeOverlays: Bool { platform.isDesktop }

  /// Key events can be intercepted through the owning window's content view
  /// (`WindowShortcutRecorder`) without a global keyboard monitor.
  public var supportsWindowShortcutRecording: Bool { platform.isDesktop }

  /// Platform menus are available through `NativeAPI.Menu` with item actions
  /// and a tracking session.
  public var supportsNativeMenus: Bool { platform.isDesktop }

  /// Custom chrome can act as a window drag region with pointer-follow
  /// dragging and title-bar double-click behaviour.
  public var supportsWindowDragRegions: Bool { platform.isDesktop }

  /// Window focus can be saved, cleared and restored across a modal presentation.
  public var supportsModalFocusRestore: Bool { platform.isDesktop }

  /// Editor commands (Tab, Return, paste) can be intercepted from the window's
  /// content view while a text input has focus, respecting IME composition.
  public var supportsEditorCommands: Bool { platform.usesCrossSwiftUIDesktopHost || platform.usesAppleSwiftUI }

  /// A secondary-button press can be located inside a view without a platform
  /// context-menu gesture.
  public var supportsSecondaryClickCapture: Bool { platform.usesCrossSwiftUIDesktopHost }

  /// A window-level overlay can hang from a window's top or bottom edge and
  /// follow the window.
  public var supportsWindowOverlays: Bool { platform.usesCrossSwiftUIDesktopHost }

  /// Escape reaches views through `.onExitCommand`. Elsewhere the reliable
  /// route is a hidden button with `.keyboardShortcut(.cancelAction)`, or the
  /// window-level recorder.
  public var handlesEscapeThroughExitCommand: Bool { platform.usesAppleSwiftUI }

  /// Hosting views must report zero safe-area insets so custom title-bar chrome
  /// stays clickable. AppKit otherwise reports the title-bar band as an inset;
  /// the CrossSwiftUI desktop host mounts straight into a NativeAPI window and
  /// never reports a title-bar inset, so it is full-bleed by construction.
  public var needsFullBleedHosting: Bool { platform == .macOS }
}
