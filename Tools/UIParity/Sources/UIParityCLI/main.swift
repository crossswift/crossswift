import Foundation
import ImageIO
import UIParity

private let usage = """
  Usage: crossuiparity diff <reference.json> <actual.json> [--tolerance-pt N]
         crossuiparity pixels <reference.png> <actual.png>
         crossuiparity pixels histogram <reference.png> <actual.png>
         crossuiparity gallery plan
         crossuiparity gallery coverage <manifest.json> [<manifest.json> ...]
         crossuiparity gallery measure <manifest.json> <screen-0.png>
         crossuiparity gallery compare <manifest.json> <reference.png> <target.png>
         crossuiparity gallery batch <referenceDir> <targetDir> <reportDir>
         crossuiparity gallery matrix <referenceDir> <batch.json> <reportDir>
         crossuiparity gallery locate <screen.png>
         crossuiparity gallery extract <screen.png> <out.png>
         crossuiparity gallery interaction <events.json> <expectation.json>
         crossuiparity gallery interactions <expectations.json> <eventsDir>
         crossuiparity gallery interaction-coverage <coverage.json> <target> <batch.json>
         crossuiparity gallery preflight <target-prefix> <policy.json>
         crossuiparity gallery accept <reference-prefix> <target-prefix> <policy.json>
         crossuiparity gallery host-evidence <page-prefix>

  gallery interaction-coverage:
    Joins <coverage.json> (GalleryCoverageReport) and <batch.json> (GalleryInteractionBatchReport)
    by exact (specimenID, appearance) for one caller-declared target: Windows, Linux,
    "HarmonyOS PC", or HarmonyOS (batch.json does not record runtime host platform).
    Lists all active requiresInteractionVerification planIDs, aggregates per view, and separates
    passing, missing, failed, platform-mismatch, appearance-mismatch, and unbound diagnostics.
    Passing actions never claim fullGalleryBehaviorVerified/planVerified; static demos never count.
    Exits 0 on valid reports (including partial coverage); exits 2 on invalid args, schema, target, or duplicates.

  Examples:
    crossuiparity gallery interaction-coverage coverage.json Linux batch.json
    crossuiparity gallery interaction-coverage coverage.json "HarmonyOS PC" batch.json
  """

private func fail(_ message: String, code: Int32 = 2) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(code)
}

private func load(_ path: String) -> ParityReport {
  do {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    return try JSONDecoder().decode(ParityReport.self, from: data)
  } catch {
    fail("\(path): \(error)")
  }
}

private func loadManifest(_ path: String) -> GalleryPageManifest {
  do {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    return try GalleryPageManifest.decode(from: data)
  } catch {
    fail("\(path): \(error)")
  }
}

private func image(_ path: String) -> CGImage {
  guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
  else { fail("Unreadable image \(path)") }
  return image
}

private func isHelpRequest(_ arguments: [String]) -> Bool {
  arguments == ["--help"]
    || arguments == ["-h"]
    || arguments == ["help"]
    || arguments == ["diff", "--help"]
    || arguments == ["pixels", "--help"]
    || arguments == ["pixels", "histogram", "--help"]
    || arguments == ["pixels", "histogram", "-h"]
    || arguments == ["gallery", "--help"]
    || arguments == ["gallery", "plan", "--help"]
    || arguments == ["gallery", "coverage", "--help"]
    || arguments == ["gallery", "measure", "--help"]
    || arguments == ["gallery", "compare", "--help"]
    || arguments == ["gallery", "batch", "--help"]
    || arguments == ["gallery", "matrix", "--help"]
    || arguments == ["gallery", "locate", "--help"]
    || arguments == ["gallery", "extract", "--help"]
    || arguments == ["gallery", "interaction", "--help"]
    || arguments == ["gallery", "interactions", "--help"]
    || arguments == ["gallery", "interaction-coverage", "--help"]
    || arguments == ["gallery", "interaction-coverage", "-h"]
    || (arguments.count == 3 && arguments[0] == "gallery" && ["preflight","accept"].contains(arguments[1]) && ["-h","--help"].contains(arguments[2]))
    || arguments == ["gallery", "host-evidence", "--help"]
    || arguments == ["gallery", "host-evidence", "-h"]
}

let arguments = Array(CommandLine.arguments.dropFirst())
if isHelpRequest(arguments) {
  print(usage)
  exit(0)
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
if arguments.first == "gallery" {
  guard arguments.count >= 2 else { fail(usage) }
  switch arguments[1] {
  case "plan":
    guard arguments.count == 2 else { fail(usage) }
    do {
      let plan = GalleryPlan.standard
      FileHandle.standardOutput.write(try plan.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(0)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "coverage":
    guard arguments.count >= 3 else { fail(usage) }
    let manifestURLs = arguments.dropFirst(2).map { URL(fileURLWithPath: $0) }
    do {
      let report = try GalleryCoverage.evaluate(manifestURLs: manifestURLs)
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(0)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "measure":
    guard arguments.count == 4 else { fail(usage) }
    do {
      let report = try GalleryMeasurements.measure(
        manifest: loadManifest(arguments[2]), image: image(arguments[3]))
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(0)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "compare":
    guard arguments.count == 5 else { fail(usage) }
    do {
      let comparison = try GalleryMeasurements.compare(
        manifest: loadManifest(arguments[2]),
        reference: image(arguments[3]),
        target: image(arguments[4]))
      FileHandle.standardOutput.write(try comparison.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(comparison.passed ? 0 : 1)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "batch":
    guard arguments.count == 5 else { fail(usage) }
    do {
      let report = try GalleryBatch.run(
        referenceDirectoryPath: arguments[2],
        targetDirectoryPath: arguments[3],
        reportDirectoryPath: arguments[4]
      )
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(report.passed ? 0 : 1)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "matrix":
    guard arguments.count == 5 else { fail(usage) }
    do {
      let csv = try GalleryMatrix.csvData(
        referenceDirectoryPath: arguments[2],
        batchReportPath: arguments[3],
        reportDirectoryPath: arguments[4]
      )
      FileHandle.standardOutput.write(csv)
      exit(0)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "locate":
    guard arguments.count == 3 else { fail(usage) }
    do {
      let report = PortableChartLocator.inspect(in: image(arguments[2]))
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(report.located ? 0 : 1)
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "extract":
    guard arguments.count == 4 else { fail(usage) }
    let outputURL = URL(fileURLWithPath: arguments[3])
    if FileManager.default.fileExists(atPath: outputURL.path) {
      fail("crossuiparity: \(PortableChartLocatorError.outputFileAlreadyExists(outputURL.path))")
    }
    do {
      let location = try PortableChartLocator.extractCanvas(
        from: image(arguments[2]), to: outputURL)
      FileHandle.standardOutput.write(try location.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(0)
    } catch let error as PortableChartLocatorError {
      switch error {
      case .invalidOptions, .invalidImage, .cropFailed, .outputFileAlreadyExists, .pngEncodingFailed:
        fail("crossuiparity: \(error)", code: 2)
      default:
        fail("crossuiparity: \(error)", code: 1)
      }
    } catch {
      fail("crossuiparity: \(error)")
    }
  case "interaction":
    guard arguments.count == 4 else { fail(usage) }
    do {
      let report = try GalleryInteractionVerifier.verify(
        eventsURL: URL(fileURLWithPath: arguments[2]),
        expectationURL: URL(fileURLWithPath: arguments[3])
      )
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(report.passed ? 0 : 1)
    } catch let error as GalleryInteractionError {
      fail("crossuiparity: \(error)", code: 2)
    } catch {
      fail("crossuiparity: interaction verification failed with invalid input", code: 2)
    }
  case "interactions":
    guard arguments.count == 4 else { fail(usage) }
    do {
      let report = try GalleryInteractionBatch.verify(
        expectationsPath: arguments[2],
        eventsDirectoryPath: arguments[3]
      )
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(report.passed ? 0 : 1)
    } catch let error as GalleryInteractionBatchError {
      fail("crossuiparity: \(error)", code: 2)
    } catch {
      fail("crossuiparity: interaction batch verification failed with invalid input", code: 2)
    }
  case "interaction-coverage":
    guard arguments.count == 5 else { fail(usage) }
    do {
      let target = try GalleryInteractionCoverage.parseTargetPlatform(arguments[3])
      let report = try GalleryInteractionCoverage.evaluate(
        coverageURL: URL(fileURLWithPath: arguments[2]),
        targetPlatform: target,
        batchURL: URL(fileURLWithPath: arguments[4])
      )
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(0)
    } catch {
      fail("crossuiparity: \(error)", code: 2)
    }
  case "preflight", "accept":
    let accept = arguments[1] == "accept"
    guard arguments.count == (accept ? 5 : 4) else { fail(usage, code: 2) }
    do {
      let report = try AcceptanceCommand.run(
        reference: accept ? arguments[2] : nil, target: arguments[arguments.count - 2],
        policyPath: arguments[arguments.count - 1])
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      FileHandle.standardOutput.write(try encoder.encode(report) + Data([0x0A]))
      exit(report.passed ? 0 : 1)
    } catch {
      fail("crossuiparity: \(error)", code: 2)
    }
  case "host-evidence":
    guard arguments.count == 3 else { fail(usage) }
    do {
      let report = try GalleryHostEvidence.evaluate(pagePrefix: arguments[2])
      FileHandle.standardOutput.write(try report.jsonData(prettyPrinted: true) + Data([0x0A]))
      exit(report.passed ? 0 : 1)
    } catch let error as GalleryHostEvidenceError {
      fail("crossuiparity: \(error)", code: 2)
    } catch {
      fail("crossuiparity: \(error)", code: 2)
    }
  default:
    fail(usage)
  }
}
if arguments.first == "pixels" {
  if arguments.count >= 2, arguments[1] == "histogram" {
    guard arguments.count == 4 else { fail(usage) }
    do {
      let result = try PixelMeasurements.differenceHistogram(
        reference: image(arguments[2]), actual: image(arguments[3]))
      FileHandle.standardOutput.write(try encoder.encode(result) + Data([0x0A]))
      exit(result.isIdentical ? 0 : 1)
    } catch {
      fail("crossuiparity: \(error)")
    }
  }
  guard arguments.count == 3 else { fail(usage) }
  do {
    let result = try PixelMeasurements.difference(
      reference: image(arguments[1]), actual: image(arguments[2]))
    FileHandle.standardOutput.write(try encoder.encode(result) + Data([0x0A]))
    exit(result.isIdentical ? 0 : 1)
  } catch {
    fail("crossuiparity: \(error)")
  }
}
guard arguments.first == "diff", arguments.count == 3 || arguments.count == 5 else {
  fail(usage)
}
var tolerance = 0.0
if arguments.count == 5 {
  guard arguments[3] == "--tolerance-pt", let n = Double(arguments[4]), n.isFinite, n >= 0 else {
    fail(usage)
  }
  tolerance = n
}

do {
  let comparison = try ParityComparison(
    reference: load(arguments[1]), actual: load(arguments[2]), tolerancePoints: tolerance)
  FileHandle.standardOutput.write(try encoder.encode(comparison) + Data([0x0A]))
  exit(comparison.passed ? 0 : 1)
} catch {
  fail("crossuiparity: \(error)")
}
