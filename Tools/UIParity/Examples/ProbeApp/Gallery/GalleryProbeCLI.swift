import Foundation

enum GalleryProbeArgumentError: Error, Equatable, CustomStringConvertible, Sendable {
  case missingCommand
  case unknownCommand(String)
  case unknownOption(String)
  case missingOptionValue(String)
  case duplicateOption(String)
  case unexpectedArguments([String])
  case missingGalleryPage
  case unknownGalleryPage(String)
  case missingSpecimenID
  case unknownSpecimen(String)
  case invalidAppearance(String)
  case invalidWindowActivity(String)

  var description: String {
    switch self {
    case .missingCommand:
      "Missing command. Expected paint, corners, gallery <page-id>, specimen <specimen-id> [light|dark], gallery-list, gallery-manifest [page-id], specimen-list, or specimen-manifest <specimen-id> [light|dark]."
    case .unknownCommand(let token):
      "Unknown command '\(token)'."
    case .unknownOption(let flag):
      "Unknown option '\(flag)'."
    case .missingOptionValue(let flag):
      "Missing value for option '\(flag)'."
    case .duplicateOption(let flag):
      "Duplicate option '\(flag)'."
    case .unexpectedArguments(let extras):
      "Unexpected arguments: \(extras.joined(separator: " "))."
    case .missingGalleryPage:
      "Missing gallery page ID (pass <page-id> or set PARITY_GALLERY_PAGE)."
    case .unknownGalleryPage(let id):
      "Unknown gallery page '\(id)'."
    case .missingSpecimenID:
      "Missing specimen ID (pass <specimen-id> or set PARITY_GALLERY_DEMO / PARITY_GALLERY_ID)."
    case .unknownSpecimen(let id):
      "Unknown gallery specimen '\(id)'."
    case .invalidAppearance(let raw):
      "Invalid appearance '\(raw)'. Expected light or dark."
    case .invalidWindowActivity(let raw):
      "Invalid window activity '\(raw)'. Expected active or inactive."
    }
  }
}

enum GalleryProbeCommand: Equatable, Sendable {
  case shape(String)
  case gallery(GalleryPage, windowActivity: GalleryWindowActivity?)
  case specimen(GallerySpecimen, appearance: GalleryAppearance, windowActivity: GalleryWindowActivity?)
  case galleryList
  case galleryManifest(GalleryPage?)
  case specimenList
  case specimenManifest(GallerySpecimen, appearance: GalleryAppearance)
}

extension GalleryWindowActivity {
  static func parse(_ raw: String?) throws -> GalleryWindowActivity? {
    guard let raw else { return nil }
    let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !normalized.isEmpty else { return nil }
    guard let value = GalleryWindowActivity(rawValue: normalized) else {
      throw GalleryProbeArgumentError.invalidWindowActivity(raw)
    }
    return value
  }
}

extension GalleryAppearance {
  static func parse(_ raw: String?) throws -> GalleryAppearance? {
    guard let raw else { return nil }
    let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !normalized.isEmpty else { return nil }
    guard let value = GalleryAppearance(rawValue: normalized) else {
      throw GalleryProbeArgumentError.invalidAppearance(raw)
    }
    return value
  }
}

/// Shared, pure-Foundation CLI parser for DesktopShapeProbe so argument validation can be unit-tested
/// across platforms without launching a desktop window.
enum GalleryProbeCLI {
  static let supportedShapePages: Set<String> = ["paint", "corners"]

  static func parse(
    _ args: [String],
    environment: [String: String] = [:]
  ) throws -> GalleryProbeCommand {
    guard let first = args.first else {
      throw GalleryProbeArgumentError.missingCommand
    }
    let tail = Array(args.dropFirst())

    if supportedShapePages.contains(first) {
      guard tail.isEmpty else {
        throw GalleryProbeArgumentError.unexpectedArguments(tail)
      }
      return .shape(first)
    }

    switch first {
    case "gallery", "--gallery":
      return try parseGallery(tail, environment: environment)
    case "specimen", "--specimen":
      return try parseSpecimen(tail, environment: environment, allowWindowActivity: true)
    case "gallery-list", "--gallery-list":
      guard tail.isEmpty else {
        throw GalleryProbeArgumentError.unexpectedArguments(tail)
      }
      return .galleryList
    case "gallery-manifest", "--gallery-manifest":
      return try parseGalleryManifest(tail)
    case "specimen-list", "--specimen-list":
      guard tail.isEmpty else {
        throw GalleryProbeArgumentError.unexpectedArguments(tail)
      }
      return .specimenList
    case "specimen-manifest", "--specimen-manifest":
      return try parseSpecimen(tail, environment: environment, allowWindowActivity: false)
    default:
      throw GalleryProbeArgumentError.unknownCommand(first)
    }
  }

  private static func parseGallery(
    _ args: [String],
    environment: [String: String]
  ) throws -> GalleryProbeCommand {
    var positionals: [String] = []
    var explicitActivity: GalleryWindowActivity?
    var index = 0

    while index < args.count {
      let token = args[index]
      if token.hasPrefix("-") {
        switch token {
        case "--window-activity":
          guard explicitActivity == nil else {
            throw GalleryProbeArgumentError.duplicateOption(token)
          }
          guard index + 1 < args.count else {
            throw GalleryProbeArgumentError.missingOptionValue(token)
          }
          let raw = args[index + 1]
          guard let parsed = try GalleryWindowActivity.parse(raw) else {
            throw GalleryProbeArgumentError.invalidWindowActivity(raw)
          }
          explicitActivity = parsed
          index += 2
        default:
          throw GalleryProbeArgumentError.unknownOption(token)
        }
      } else {
        positionals.append(token)
        index += 1
      }
    }

    guard positionals.count <= 1 else {
      throw GalleryProbeArgumentError.unexpectedArguments(Array(positionals.dropFirst()))
    }

    let rawPageID = positionals.first ?? environment["PARITY_GALLERY_PAGE"]
    guard let trimmed = rawPageID?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else {
      throw GalleryProbeArgumentError.missingGalleryPage
    }
    guard let page = GalleryCatalog.page(id: trimmed) else {
      throw GalleryProbeArgumentError.unknownGalleryPage(trimmed)
    }

    let envActivity = try GalleryWindowActivity.parse(environment["PARITY_WINDOW_ACTIVITY"])
    return .gallery(page, windowActivity: explicitActivity ?? envActivity)
  }

  private static func parseGalleryManifest(_ args: [String]) throws -> GalleryProbeCommand {
    if let option = args.first(where: { $0.hasPrefix("-") }) {
      throw GalleryProbeArgumentError.unknownOption(option)
    }
    if args.isEmpty {
      return .galleryManifest(nil)
    }
    guard args.count == 1 else {
      throw GalleryProbeArgumentError.unexpectedArguments(Array(args.dropFirst()))
    }
    guard let page = GalleryCatalog.page(id: args[0]) else {
      throw GalleryProbeArgumentError.unknownGalleryPage(args[0])
    }
    return .galleryManifest(page)
  }

  private static func parseSpecimen(
    _ args: [String],
    environment: [String: String],
    allowWindowActivity: Bool
  ) throws -> GalleryProbeCommand {
    var positionals: [String] = []
    var explicitAppearance: GalleryAppearance?
    var explicitActivity: GalleryWindowActivity?
    var index = 0

    while index < args.count {
      let token = args[index]
      if token.hasPrefix("-") {
        switch token {
        case "--appearance":
          guard explicitAppearance == nil else {
            throw GalleryProbeArgumentError.duplicateOption(token)
          }
          guard index + 1 < args.count else {
            throw GalleryProbeArgumentError.missingOptionValue(token)
          }
          let raw = args[index + 1]
          guard let parsed = try GalleryAppearance.parse(raw) else {
            throw GalleryProbeArgumentError.invalidAppearance(raw)
          }
          explicitAppearance = parsed
          index += 2
        case "--window-activity":
          guard allowWindowActivity else {
            throw GalleryProbeArgumentError.unknownOption(token)
          }
          guard explicitActivity == nil else {
            throw GalleryProbeArgumentError.duplicateOption(token)
          }
          guard index + 1 < args.count else {
            throw GalleryProbeArgumentError.missingOptionValue(token)
          }
          let raw = args[index + 1]
          guard let parsed = try GalleryWindowActivity.parse(raw) else {
            throw GalleryProbeArgumentError.invalidWindowActivity(raw)
          }
          explicitActivity = parsed
          index += 2
        default:
          throw GalleryProbeArgumentError.unknownOption(token)
        }
      } else {
        positionals.append(token)
        index += 1
      }
    }

    guard positionals.count <= 2 else {
      throw GalleryProbeArgumentError.unexpectedArguments(Array(positionals.dropFirst(2)))
    }

    let rawSpecimenID = positionals.first
      ?? environment["PARITY_GALLERY_DEMO"]
      ?? environment["PARITY_GALLERY_ID"]
    guard let trimmedID = rawSpecimenID?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmedID.isEmpty
    else {
      throw GalleryProbeArgumentError.missingSpecimenID
    }
    guard let specimen = GalleryCatalog.specimen(id: trimmedID) else {
      throw GalleryProbeArgumentError.unknownSpecimen(trimmedID)
    }

    var resolvedAppearance = explicitAppearance
    if positionals.count == 2 {
      guard resolvedAppearance == nil else {
        throw GalleryProbeArgumentError.duplicateOption("--appearance")
      }
      let raw = positionals[1]
      guard let parsed = try GalleryAppearance.parse(raw) else {
        throw GalleryProbeArgumentError.invalidAppearance(raw)
      }
      resolvedAppearance = parsed
    }

    let envAppearance = try GalleryAppearance.parse(environment["PARITY_GALLERY_APPEARANCE"])
    let finalAppearance = resolvedAppearance ?? envAppearance ?? .light

    if allowWindowActivity {
      let envActivity = try GalleryWindowActivity.parse(environment["PARITY_WINDOW_ACTIVITY"])
      return .specimen(
        specimen,
        appearance: finalAppearance,
        windowActivity: explicitActivity ?? envActivity
      )
    }
    return .specimenManifest(specimen, appearance: finalAppearance)
  }
}
