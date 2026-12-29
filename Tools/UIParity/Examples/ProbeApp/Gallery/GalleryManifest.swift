import Foundation

struct GalleryCellManifest: Codable, Equatable, Sendable {
  let id: String
  let row: Int
  let column: Int
  let xPt: Double
  let yPt: Double
  let widthPt: Double
  let heightPt: Double
  let platform: String
  let category: String
  let controlKind: String
  let style: String
  let variant: String
  let state: String
  let title: String
  let summary: String
  let controlSize: String
  let role: String?
  let tint: String?
  let isEnabled: Bool
  let initialIsOn: Bool?
  let labelsHidden: Bool?
  let planIDs: [String]?
}

struct GalleryPageManifest: Codable, Equatable, Sendable {
  let schemaVersion: Int
  let pageID: String
  let templateID: String
  let title: String
  let platform: String
  let category: String
  let appearance: String
  let backgroundHex: String
  let canvasWidthPt: Double
  let canvasHeightPt: Double
  let columns: Int
  let rows: Int
  let cellWidthPt: Double
  let cellHeightPt: Double
  let displayScale: Double?
  let windowActivity: GalleryWindowActivityInfo?
  let cells: [GalleryCellManifest]
}

struct GallerySpecimenManifest: Codable, Equatable, Sendable {
  let schemaVersion: Int
  let specimenID: String
  let appearance: String
  let backgroundHex: String
  let canvasWidthPt: Double
  let canvasHeightPt: Double
  let displayScale: Double?
  let windowActivity: GalleryWindowActivityInfo?
  let cell: GalleryCellManifest
}

struct GalleryCatalogManifest: Codable, Equatable, Sendable {
  let schemaVersion: Int
  let canvasWidthPt: Double
  let canvasHeightPt: Double
  let columns: Int
  let rows: Int
  let cellWidthPt: Double
  let cellHeightPt: Double
  let pages: [GalleryPageManifest]
}

extension GalleryPlacedCell {
  func manifest() -> GalleryCellManifest {
    GalleryCellManifest(
      id: specimen.id,
      row: row,
      column: column,
      xPt: Double(column) * GalleryLayout.cellWidthPt,
      yPt: Double(row) * GalleryLayout.cellHeightPt,
      widthPt: GalleryLayout.cellWidthPt,
      heightPt: GalleryLayout.cellHeightPt,
      platform: specimen.platform.rawValue,
      category: specimen.category.rawValue,
      controlKind: specimen.control.controlKind,
      style: specimen.control.styleName,
      variant: specimen.variant,
      state: specimen.state,
      title: specimen.title,
      summary: specimen.summary,
      controlSize: specimen.controlSize.rawValue,
      role: specimen.control.roleName,
      tint: specimen.tint?.rawValue,
      isEnabled: specimen.isEnabled,
      initialIsOn: specimen.control.initialIsOn,
      labelsHidden: specimen.control.labelsHidden,
      planIDs: specimen.planIDs.isEmpty ? nil : specimen.planIDs
    )
  }
}

extension GallerySpecimen {
  func manifest(
    appearance: GalleryAppearance,
    displayScale: Double? = nil,
    windowActivity: GalleryWindowActivityInfo? = nil
  ) -> GallerySpecimenManifest {
    let placed = GalleryPlacedCell(row: 0, column: 0, specimen: self)
    return GallerySpecimenManifest(
      schemaVersion: 1,
      specimenID: id,
      appearance: appearance.rawValue,
      backgroundHex: appearance.backgroundHex,
      canvasWidthPt: GalleryLayout.cellWidthPt,
      canvasHeightPt: GalleryLayout.cellHeightPt,
      displayScale: displayScale,
      windowActivity: windowActivity,
      cell: placed.manifest()
    )
  }

  func manifestJSONData(
    appearance: GalleryAppearance,
    displayScale: Double? = nil,
    windowActivity: GalleryWindowActivityInfo? = nil
  ) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(
      manifest(appearance: appearance, displayScale: displayScale, windowActivity: windowActivity)
    )
  }
}

extension GalleryPage {
  func manifest(
    displayScale: Double? = nil,
    windowActivity: GalleryWindowActivityInfo? = nil
  ) -> GalleryPageManifest {
    GalleryPageManifest(
      schemaVersion: 1,
      pageID: id,
      templateID: template.id,
      title: title,
      platform: platform.rawValue,
      category: category.rawValue,
      appearance: appearance.rawValue,
      backgroundHex: appearance.backgroundHex,
      canvasWidthPt: GalleryLayout.canvasWidthPt,
      canvasHeightPt: GalleryLayout.canvasHeightPt,
      columns: GalleryLayout.columns,
      rows: GalleryLayout.rows,
      cellWidthPt: GalleryLayout.cellWidthPt,
      cellHeightPt: GalleryLayout.cellHeightPt,
      displayScale: displayScale,
      windowActivity: windowActivity,
      cells: cells.map { $0.manifest() }
    )
  }

  func manifestJSONData(
    displayScale: Double? = nil,
    windowActivity: GalleryWindowActivityInfo? = nil
  ) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(manifest(displayScale: displayScale, windowActivity: windowActivity))
  }
}

extension GalleryCatalog {
  static func manifest() -> GalleryCatalogManifest {
    GalleryCatalogManifest(
      schemaVersion: 1,
      canvasWidthPt: GalleryLayout.canvasWidthPt,
      canvasHeightPt: GalleryLayout.canvasHeightPt,
      columns: GalleryLayout.columns,
      rows: GalleryLayout.rows,
      cellWidthPt: GalleryLayout.cellWidthPt,
      cellHeightPt: GalleryLayout.cellHeightPt,
      pages: pages.map { $0.manifest() }
    )
  }

  static func manifestJSONData() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(manifest())
  }
}
