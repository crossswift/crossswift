@testable import CrossSwiftUIRuntime
import XCTest

/// Guards the built-in SF Symbol catalog against regressions.
///
/// Cross platform hosts (Android/Windows/Linux) do not have Apple's SF Symbols
/// font. They resolve `Image(systemName:)` through `VectorImage`, whose catalog
/// is a hand-maintained allowlist. A symbol missing from that allowlist silently
/// falls back to a plain `circle`, so an entire tool rail can render as empty
/// rings with no compile-time error. The names below are the symbols used by
/// PhotoCraft and MobileUIGallery.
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

  // MobileUIGallery requests these variants explicitly. Looking up the base
  // name (as hasSymbol does) would silently substitute an outline.
  private let galleryFillVariants = [
    "archivebox.fill", "arrow.left.and.right.square.fill", "capsule.inset.filled",
    "checkmark.bubble.fill", "ellipsis.circle.fill", "hand.point.up.left.and.text.fill",
    "hand.tap.fill", "list.bullet.rectangle.portrait.fill", "moon.stars.fill", "paperplane.fill",
    "rectangle.grid.2x2.fill", "rectangle.portrait.and.arrow.right.fill",
    "rectangle.split.2x1.fill", "rectangle.split.3x1.fill", "shippingbox.fill",
    "sparkles.rectangle.stack.fill", "square.grid.3x2.fill",
    "square.stack.3d.forward.dottedline.fill", "square.stack.3d.up.fill", "square.stack.fill",
    "sun.max.fill", "tag.fill",
  ]

  func testMobileGallerySymbolsHaveExactGeometry() throws {
    let symbols = [
      "arrow.counterclockwise", "arrow.triangle.2.circlepath", "arrow.triangle.branch",
      "arrow.up.left.and.arrow.down.right", "arrow.up.right", "arrow.uturn.backward",
      "bell.badge.fill", "bolt.fill", "calendar", "calendar.badge.clock", "camera.viewfinder",
      "character.cursor.ibeam", "chart.bar.fill", "checkmark", "checkmark.circle.fill",
      "checkmark.seal", "checkmark.seal.fill", "checkmark.shield.fill", "chevron.down",
      "chevron.left.forwardslash.chevron.right", "chevron.right", "chevron.up",
      "chevron.up.chevron.down", "circle", "circle.dashed", "circle.lefthalf.filled",
      "clock.arrow.circlepath", "doc.on.doc", "doc.questionmark", "ellipsis.circle",
      "exclamationmark.circle.fill", "exclamationmark.triangle", "exclamationmark.triangle.fill",
      "eye", "eye.slash", "gauge.with.dots.needle.67percent", "hand.draw.fill",
      "list.bullet.below.rectangle", "list.bullet.indent", "lock.fill", "paintpalette.fill",
      "pencil", "person.badge.minus", "person.crop.circle.badge.checkmark", "pin", "pin.fill",
      "pin.slash.fill", "plus.square.on.square", "point.topleft.down.curvedto.point.bottomright.up",
      "rectangle.arrowtriangle.2.outward", "rectangle.bottomhalf.inset.filled", "shippingbox",
      "slider.horizontal.3", "slider.horizontal.below.rectangle",
      "slider.horizontal.below.square.and.square.filled", "sparkles", "speaker.fill",
      "speaker.wave.3.fill", "square.grid.2x2.fill", "swift", "switch.2", "textformat.abc", "trash",
      "trash.fill", "tray", "wand.and.sparkles", "wand.and.stars", "waveform", "waveform.path",
      "waveform.path.ecg", "wifi.exclamationmark",
    ] + galleryFillVariants
    let circle = try XCTUnwrap(VectorImage.loadSymbol("circle"))
    for name in symbols {
      guard let definition = lookupBuiltinSFSymbol(name) else {
        XCTFail("Missing exact symbol definition for \(name)")
        continue
      }
      let image = try XCTUnwrap(VectorImage.loadSymbol(name), name)
      XCTAssertFalse(image.paths.isEmpty, name)
      XCTAssertTrue(image.paths.allSatisfy { !$0.commands.isEmpty }, name)
      if name != "circle" {
        XCTAssertNotEqual(image.paths, circle.paths, name)
      }
      if galleryFillVariants.contains(name) {
        XCTAssertEqual(definition.strokeWidth, 0, name)
        XCTAssertTrue(image.layers.allSatisfy { $0.fill != nil && $0.stroke == nil }, name)
      }
    }
  }

  func testFramework7GlyphsAndAliases() throws {
    for name in [
      "square.grid.2x2.fill", "shippingbox", "shippingbox.fill", "speaker.wave.3.fill",
      "checkmark.circle.fill", "chevron.left", "wand.and.stars", "arrow.triangle.branch",
    ] {
      let path = VectorImage.parse(try XCTUnwrap(framework7IconPath(name), name))
      XCTAssertGreaterThan(path.commands.count, 3, name)
      XCTAssertTrue(path.commands.allSatisfy { $0.isFinite }, name)
    }
    XCTAssertEqual(framework7IconPath("chevron.backward"), framework7IconPath("chevron.left"))
    XCTAssertEqual(framework7IconPath("wand.and.sparkles"), framework7IconPath("wand.and.stars"))
    XCTAssertNotEqual(framework7IconPath("shippingbox"), framework7IconPath("shippingbox.fill"))
  }

  func testMissingFramework7VariantsKeepTheirOwnArtwork() throws {
    for name in [
      "calendar.badge.clock", "bell.badge.fill", "paintpalette.fill", "switch.2",
      "point.topleft.down.curvedto.point.bottomright.up", "rectangle.bottomhalf.inset.filled",
    ] {
      XCTAssertNil(framework7IconPath(name), name)
      let definition = try XCTUnwrap(lookupBuiltinSFSymbol(name), name)
      XCTAssertEqual(definition.viewBox.width, 24, name)
      XCTAssertFalse(definition.paths.isEmpty, name)
    }
  }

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
