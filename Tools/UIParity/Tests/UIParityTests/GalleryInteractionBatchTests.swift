import Foundation
import UIParity
import XCTest

final class GalleryInteractionBatchTests: XCTestCase {
  private func makeDir(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uiparity-interbatch-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(value).write(to: url)
  }

  private func btnExp(_ id: String, _ app: ParityAppearance = .light, enabled: Bool = true) -> GalleryInteractionExpectation {
    GalleryInteractionExpectation(specimenID: id, appearance: app, controlKind: "button", enabled: enabled, initialStatus: enabled ? "Activations: 0" : "Disabled", expectedChanges: enabled ? [.init(status: "Activations: 1")] : [])
  }

  private func noChangeExp(_ id: String, _ app: ParityAppearance = .light) -> GalleryInteractionExpectation {
    GalleryInteractionExpectation(specimenID: id, appearance: app, controlKind: "toggle", enabled: true, initialStatus: "Value: Off", initialToggleValue: false, expectedChanges: [], expectsNoChange: true)
  }

  private func btnEvents(_ id: String, _ app: ParityAppearance = .light, enabled: Bool = true, pid: Int = 1001) -> [GalleryInteractionEvent] {
    var list = [GalleryInteractionEvent(specimenID: id, appearance: app.rawValue, controlKind: "button", enabled: enabled, sequence: 1, event: .initial, status: enabled ? "Activations: 0" : "Disabled", activationCount: 0, callbackCount: 0, resetCount: 0, pid: pid)]
    if enabled { list.append(GalleryInteractionEvent(specimenID: id, appearance: app.rawValue, controlKind: "button", enabled: true, sequence: 2, event: .change, status: "Activations: 1", activationCount: 1, callbackCount: 1, resetCount: 0, pid: pid)) }
    list.append(GalleryInteractionEvent(specimenID: id, appearance: app.rawValue, controlKind: "button", enabled: enabled, sequence: list.count + 1, event: .reset, status: enabled ? "Activations: 0" : "Disabled", activationCount: 0, callbackCount: enabled ? 1 : 0, resetCount: 1, pid: pid))
    return list
  }

  private func toggleEvents(_ id: String, _ app: ParityAppearance = .light, changed: Bool, pid: Int = 1002) -> [GalleryInteractionEvent] {
    var list = [GalleryInteractionEvent(specimenID: id, appearance: app.rawValue, controlKind: "toggle", enabled: true, sequence: 1, event: .initial, status: "Value: Off", activationCount: 0, callbackCount: 0, resetCount: 0, toggleValue: false, pid: pid)]
    if changed { list.append(GalleryInteractionEvent(specimenID: id, appearance: app.rawValue, controlKind: "toggle", enabled: true, sequence: 2, event: .change, status: "Value: On", activationCount: 0, callbackCount: 1, resetCount: 0, toggleValue: true, pid: pid)) }
    list.append(GalleryInteractionEvent(specimenID: id, appearance: app.rawValue, controlKind: "toggle", enabled: true, sequence: list.count + 1, event: .reset, status: "Value: Off", activationCount: 0, callbackCount: changed ? 1 : 0, resetCount: 1, toggleValue: false, pid: pid))
    return list
  }

  func testPassNoChangeDisabledUnrelatedFilesAndStableOrder() throws {
    let root = try makeDir("pass"); defer { try? FileManager.default.removeItem(at: root) }
    let eventsDir = root.appendingPathComponent("events", isDirectory: true)
    try FileManager.default.createDirectory(at: eventsDir, withIntermediateDirectories: true)

    let expA = btnExp("mobile.buttons.bordered.enabled"), expB = noChangeExp("desktop.toggles.switch.off"), expC = btnExp("desktop.buttons.bordered.disabled", .dark, enabled: false)
    let expURL = root.appendingPathComponent("expectations.json")
    try writeJSON([expA, expB, expC], to: expURL)
    try writeJSON(btnEvents(expA.specimenID), to: eventsDir.appendingPathComponent("mobile.buttons.bordered.enabled-light-events.json"))
    try writeJSON(toggleEvents(expB.specimenID, changed: false), to: eventsDir.appendingPathComponent("desktop.toggles.switch.off-light-events.json"))
    try writeJSON(btnEvents(expC.specimenID, .dark, enabled: false), to: eventsDir.appendingPathComponent("desktop.buttons.bordered.disabled-dark-events.json"))
    try Data("ignore".utf8).write(to: eventsDir.appendingPathComponent("notes.txt"))
    try writeJSON(btnEvents("unrelated.item"), to: eventsDir.appendingPathComponent("unrelated.item-light-events.json"))

    let report = try GalleryInteractionBatch.verify(expectationsPath: expURL.path, eventsDirectoryPath: eventsDir.path)
    XCTAssertTrue(report.passed)
    XCTAssertFalse(report.fullGalleryBehaviorVerified || report.pixelVerified || report.planVerified)
    XCTAssertEqual(report.summary.totalExpectations, 3); XCTAssertEqual(report.summary.passedCount, 3)
    XCTAssertEqual(report.items.map(\.specimenID), ["desktop.buttons.bordered.disabled", "desktop.toggles.switch.off", "mobile.buttons.bordered.enabled"])
    XCTAssertEqual(report.items[1].eventsFile, "desktop.toggles.switch.off-light-events.json")
    XCTAssertEqual(report.items[1].expectedEventCount, 2); XCTAssertEqual(report.items[1].observedEventCount, 2)
    XCTAssertEqual(report.items[1].issueCodes, [])

    let revURL = root.appendingPathComponent("expectations-rev.json")
    try writeJSON([expC, expB, expA], to: revURL)
    let revReport = try GalleryInteractionBatch.verify(expectationsURL: revURL, eventsDirectoryURL: eventsDir)
    XCTAssertEqual(try revReport.jsonData(), try report.jsonData())
    XCTAssertEqual(try GalleryInteractionBatchReport.decode(from: try report.jsonData()), report)
  }

  func testMissingFailedNoChangeViolationAndEventErrors() throws {
    let root = try makeDir("failures"); defer { try? FileManager.default.removeItem(at: root) }
    let eventsDir = root.appendingPathComponent("events", isDirectory: true)
    try FileManager.default.createDirectory(at: eventsDir, withIntermediateDirectories: true)

    let expURL = root.appendingPathComponent("expectations.json")
    try writeJSON([btnExp("a.pass"), btnExp("b.missing"), noChangeExp("c.nochange.fail"), btnExp("d.corrupt"), btnExp("e.empty")], to: expURL)
    try writeJSON(btnEvents("a.pass"), to: eventsDir.appendingPathComponent("a.pass-light-events.json"))
    try writeJSON(toggleEvents("c.nochange.fail", changed: true), to: eventsDir.appendingPathComponent("c.nochange.fail-light-events.json"))
    try Data("{bad".utf8).write(to: eventsDir.appendingPathComponent("d.corrupt-light-events.json"))
    try Data("[]".utf8).write(to: eventsDir.appendingPathComponent("e.empty-light-events.json"))

    let report = try GalleryInteractionBatch.verify(expectationsPath: expURL.path, eventsDirectoryPath: eventsDir.path)
    XCTAssertFalse(report.passed)
    XCTAssertEqual(report.summary.totalExpectations, 5); XCTAssertEqual(report.summary.passedCount, 1)
    XCTAssertEqual(report.summary.missingCount, 1); XCTAssertEqual(report.summary.failedCount, 1); XCTAssertEqual(report.summary.errorCount, 2)
    XCTAssertEqual(report.items[1].status, .missing); XCTAssertEqual(report.items[1].issueCodes, ["missing-events-file"])
    XCTAssertEqual(report.items[2].status, .failed); XCTAssertTrue(report.items[2].issueCodes.contains("change-count-mismatch"))
    XCTAssertEqual(report.items[3].status, .error); XCTAssertEqual(report.items[3].issueCodes, ["invalid-events-json"])
    XCTAssertEqual(report.items[4].issueCodes, ["empty-events"])
  }

  func testRejectsEmptyDuplicateInvalidManifestUnsafePathsAndSymlinks() throws {
    let root = try makeDir("rejections"); defer { try? FileManager.default.removeItem(at: root) }
    let eventsDir = root.appendingPathComponent("events", isDirectory: true)
    try FileManager.default.createDirectory(at: eventsDir, withIntermediateDirectories: true)

    let emptyURL = root.appendingPathComponent("empty.json"); try Data("[]".utf8).write(to: emptyURL)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: emptyURL.path, eventsDirectoryPath: eventsDir.path)) { XCTAssertEqual($0 as? GalleryInteractionBatchError, .emptyExpectations) }

    let badJSONURL = root.appendingPathComponent("bad.json"); try Data("{}".utf8).write(to: badJSONURL)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: badJSONURL.path, eventsDirectoryPath: eventsDir.path)) {
      guard case GalleryInteractionBatchError.invalidExpectationsJSON = $0 else { return XCTFail("Expected invalidExpectationsJSON, got \($0)") }
    }

    let dupURL = root.appendingPathComponent("dup.json"); try writeJSON([btnExp("x.btn"), btnExp("x.btn")], to: dupURL)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: dupURL.path, eventsDirectoryPath: eventsDir.path)) { XCTAssertEqual($0 as? GalleryInteractionBatchError, .duplicateExpectation(specimenID: "x.btn", appearance: .light)) }

    try writeJSON(btnEvents("../escape"), to: root.appendingPathComponent("escape-light-events.json"))
    let badIDURL = root.appendingPathComponent("bad-id.json"); try writeJSON([btnExp("../escape")], to: badIDURL)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: badIDURL.path, eventsDirectoryPath: eventsDir.path)) { XCTAssertEqual($0 as? GalleryInteractionBatchError, .invalidSpecimenID("../escape")) }

    let validURL = root.appendingPathComponent("valid.json"); try writeJSON([btnExp("safe.btn")], to: validURL)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: validURL.path, eventsDirectoryPath: eventsDir.path + "/../events")) {
      guard case GalleryInteractionBatchError.pathTraversalRejected = $0 else { return XCTFail("Expected pathTraversalRejected, got \($0)") }
    }

    let outsideSafe = root.appendingPathComponent("outside-safe.json"); try writeJSON(btnEvents("safe.btn"), to: outsideSafe)
    try FileManager.default.createSymbolicLink(atPath: eventsDir.appendingPathComponent("safe.btn-light-events.json").path, withDestinationPath: outsideSafe.path)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: validURL.path, eventsDirectoryPath: eventsDir.path)) {
      guard case GalleryInteractionBatchError.symlinkRejected = $0 else { return XCTFail("Expected symlinkRejected, got \($0)") }
    }

    let symExp = root.appendingPathComponent("sym-exp.json")
    try FileManager.default.createSymbolicLink(atPath: symExp.path, withDestinationPath: validURL.path)
    XCTAssertThrowsError(try GalleryInteractionBatch.verify(expectationsPath: symExp.path, eventsDirectoryPath: eventsDir.path)) {
      guard case GalleryInteractionBatchError.symlinkRejected = $0 else { return XCTFail("Expected symlinkRejected, got \($0)") }
    }
  }
}
