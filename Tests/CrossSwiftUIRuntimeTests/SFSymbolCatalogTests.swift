@testable import CrossSwiftUIRuntime
import XCTest

/// Guards the built-in SF Symbol catalog against regressions.
///
/// Cross platform hosts (Android/Windows/Linux) do not have Apple's SF Symbols
/// font. They resolve `Image(systemName:)` through `VectorImage`, whose catalog
/// is a hand-maintained allowlist. A symbol missing from that allowlist silently
/// falls back to a plain `circle`, so an entire tool rail can render as empty
/// rings with no compile-time error. The names below are the symbols used by
/// the shared PhotoCraft mobile SwiftUI; keep them resolvable.
final class SFSymbolCatalogTests: XCTestCase {
  /// Symbols on the primary editor tool rail. These are the most visible: a
  /// missing one turns into an empty circle next to valid glyphs.
  private let toolRailSymbols = [
    "camera.filters", "crop.rotate", "rectangle.dashed", "paintpalette",
    "eraser", "textformat", "face.smiling", "rectangle.on.rectangle",
    "scribble", "square.grid.3x3.fill",
  ]

  /// Adjust-category and light-effect glyphs.
  private let adjustSymbols = [
    "sun.max", "circle.lefthalf.filled", "camera.aperture", "lightbulb",
    "drop", "circle.righthalf.filled", "sparkles", "thermometer",
    "eyedropper.halffull", "chart.xyaxis.line",
  ]

  /// Filter-family and miscellaneous panel glyphs.
  private let panelSymbols = [
    "random", "rotate.left", "rotate.right", "square.fill", "square.dashed",
    "snowflake", "wind", "rectangle.badge.xmark", "waveform.path",
    "sharp.points", "sharp.points.fill", "squeeze", "tornado", "ripple.wave",
    "circle.circle", "circle.circle.fill", "circle.grid.cross", "dot.square",
    "square.max", "square.min", "square.on.circle", "circle.lefthalf.filled.stripe",
  ]

  func testToolRailSymbolsAreAllRegistered() {
    assertResolvable(toolRailSymbols, label: "tool rail")
  }

  func testAdjustSymbolsAreAllRegistered() {
    assertResolvable(adjustSymbols, label: "adjust category")
  }

  func testPanelSymbolsAreAllRegistered() {
    assertResolvable(panelSymbols, label: "panel")
  }

  /// Every symbol must resolve to real, non-empty geometry — not the `circle`
  /// fallback. hasSymbol() is false for the fallback, so this is a strict check.
  private func assertResolvable(_ names: [String], label: String) {
    for name in names {
      XCTAssertTrue(
        VectorImage.hasSymbol(name),
        "SF Symbol '\(name)' (\(label)) is missing from the built-in catalog; it will render as an empty circle"
      )
      let image = VectorImage.loadSymbol(name)
      XCTAssertNotNil(image, "SF Symbol '\(name)' failed to load")
      XCTAssertGreaterThan(image?.bounds.width ?? 0, 0, "SF Symbol '\(name)' has no geometry")
      XCTAssertFalse(image?.paths.isEmpty ?? true, "SF Symbol '\(name)' has no paths")
    }
  }
}
