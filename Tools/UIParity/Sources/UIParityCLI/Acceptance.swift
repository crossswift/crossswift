import CryptoKit
import Foundation
import ImageIO
import UIParity

enum AcceptanceCommand {
  struct Report: Encodable {
    let schemaVersion = 1
    let pageID: String
    let policy: GalleryAcceptancePolicy
    let host: GalleryHostEvidenceReport
    var buildStatus = "unknown"
    var hashes: [String: String] = [:]
    var blockers: [String] = []
    var simulatedReference: Bool?
    var strictPixelStatus: GalleryPixelComparisonStatus?
    var strictChangedPixels: Int?
    var cells: [GalleryCellAcceptance]?
    var counts: [String: Int]?
    var passed = false
  }

  private struct Envelope: Decodable {
    struct Activity: Decodable {
      let isSimulated: Bool
      let effective: String
    }
    let windowActivity: Activity?
  }

  private struct Inputs {
    private(set) var hashes: [String: String] = [:]

    mutating func read(_ path: String, as key: String) throws -> Data {
      let file = URL(fileURLWithPath: path)
      let attributes = try FileManager.default.attributesOfItem(atPath: path)
      guard attributes[.type] as? FileAttributeType == .typeRegular else {
        throw GalleryHostEvidenceError.invalidPagePrefix(path)
      }
      let data = try Data(contentsOf: file)
      hashes[key] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      return data
    }

    mutating func frames(_ prefix: String, side: String, manifest: GalleryPageManifest,
                         blockers: inout [String]) throws -> CGImage {
      func load(_ data: Data) throws -> CGImage {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw GalleryMeasurementError.invalidImage }
        return image
      }
      let first = try load(read(prefix + "-screen-0.png", as: side + ".frame0"))
      let scale = manifest.displayScale ?? 0
      if scale <= 0 || abs(manifest.canvasWidthPt * scale - Double(first.width)) > 0.5
        || abs(manifest.canvasHeightPt * scale - Double(first.height)) > 0.5 {
        blockers.append(side + ".image-scale-mismatch")
      }
      for i in 1...2 {
        let key = side + ".frame\(i)"
        let data = try read(prefix + "-screen-\(i).png", as: key)
        if hashes[key] != hashes[side + ".frame0"] {
          let other = try load(data)
          let stable = try PixelMeasurements.difference(reference: first, actual: other).isIdentical
          if !stable { blockers.append(side + ".unstable-frame-\(i)") }
        }
      }
      return first
    }
  }

  static func run(reference: String?, target: String, policyPath: String) throws -> Report {
    var inputs = Inputs()
    let decoder = JSONDecoder()
    let policy = try decoder.decode(GalleryAcceptancePolicy.self, from: inputs.read(policyPath, as: "policy"))
    let host = try GalleryHostEvidence.evaluate(pagePrefix: target)
    let manifest = try GalleryPageManifest.decode(from: inputs.read(target + "-manifest.json", as: "target.manifest"))
    try manifest.validate()
    var report = Report(pageID: manifest.pageID, policy: policy, host: host)
    report.blockers = policy.blockers(host: host, manifest: manifest)
    if !host.consistency.buildMetadataConsistent || !host.consistency.sourceRevisionConsistent {
      report.buildStatus = "mixed"
    } else if let build = host.build, let revision = host.sourceRevision,
      build.binarySHA256 != nil, build.sourceSHA256 != nil,
      build.nativeAPIRevision != nil, build.coreRevision != nil {
      report.buildStatus = build == policy.build && revision == policy.sourceRevision
        ? "matched" : "different-build"
    }
    for i in 0...2 {
      _ = try inputs.read(target + "-screen-\(i)-host.json", as: "target.host\(i)")
    }
    let diagnostics = try ControlDiagnosticsReport.decode(
      from: inputs.read(target + "-diagnostics.json", as: "target.diagnostics"))
    let image = try inputs.frames(target, side: "target", manifest: manifest, blockers: &report.blockers)
    var labels: GalleryLabelEvidence?
    if FileManager.default.fileExists(atPath: target + "-text.json") {
      let sidecar = try decoder.decode(GalleryLabelEvidence.self, from: inputs.read(target + "-text.json", as: "target.text"))
      if sidecar.pid == host.frames.first?.pid { labels = sidecar }
      else { report.blockers.append("text-pid-mismatch") }
    }
    if let reference {
      let data = try inputs.read(reference + "-manifest.json", as: "reference.manifest")
      let baseline = try GalleryPageManifest.decode(from: data)
      try baseline.validate()
      guard manifest.pageID == baseline.pageID, manifest.templateID == baseline.templateID,
        manifest.platform == baseline.platform, manifest.appearance == baseline.appearance,
        manifest.backgroundHex == baseline.backgroundHex, manifest.cells == baseline.cells,
        manifest.canvasWidthPt == baseline.canvasWidthPt, manifest.canvasHeightPt == baseline.canvasHeightPt
      else { throw GalleryHostEvidenceError.malformedManifest(reason: "reference-target-layout-mismatch") }
      let state = try decoder.decode(Envelope.self, from: data).windowActivity
      report.simulatedReference = state?.isSimulated
      if state?.effective != policy.activity { report.blockers.append("reference-activity-mismatch") }
      if state?.isSimulated == true && !policy.allowSimulatedReference {
        report.blockers.append("reference-activity-simulated")
      }
      let ref = try inputs.frames(reference, side: "reference", manifest: baseline, blockers: &report.blockers)
      let (comparison, lines) = try GalleryMeasurements.compareWithLines(
        manifest: manifest, reference: ref, target: image)
      report.strictPixelStatus = comparison.pixelComparisonStatus
      report.strictChangedPixels = comparison.pixelDifference?.changedPixels
      let cells = GalleryAcceptance.evaluate(comparison: comparison, lines: lines, policy: policy,
                                              diagnostics: diagnostics, labels: labels)
      report.cells = cells
      report.counts = Dictionary(grouping: cells, by: { $0.verdict.rawValue }).mapValues(\.count)
    }
    if let pins = policy.referenceHashes, reference != nil {
      for key in ["manifest", "frame0", "frame1", "frame2"] {
        if pins[key] != inputs.hashes["reference." + key] {
          report.blockers.append("reference-hash-mismatch." + key)
        }
      }
    }
    report.hashes = inputs.hashes
    report.passed = report.blockers.isEmpty && (report.cells?.allSatisfy { $0.verdict == .passed } ?? true)
    return report
  }
}
