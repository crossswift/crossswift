#if !os(macOS)
  import Combine
  import CrossFoundation
  import CrossSwiftUI
  import Foundation
  import Security
  import CrossSwiftUIRuntime
  import XCTest

  private enum ShimTestError: Error, Equatable {
    case boom
  }

  private final class PublishedCounterModel: ObservableObject {
    @Published var count: Int = 0
  }

  final class CrossShimsTests: XCTestCase {
    func testCombineCorePublishersAndOperators() {
      var mapped: [Int] = []
      let c1 = [1, 1, 2, 3, 4, 5].publisher
        .removeDuplicates()
        .filter { $0 % 2 == 1 }
        .map { $0 * 10 }
        .sink { mapped.append($0) }
      XCTAssertEqual(mapped, [10, 30, 50])
      c1.cancel()

      var scanned: [Int] = []
      let c2 = [1, 2, 3].publisher
        .scan(0, +)
        .sink { scanned.append($0) }
      XCTAssertEqual(scanned, [1, 3, 6])
      c2.cancel()

      var replaced: [String] = []
      let c3 = Fail<String, ShimTestError>(error: .boom)
        .replaceError(with: "fallback")
        .sink { replaced.append($0) }
      XCTAssertEqual(replaced, ["fallback"])
      c3.cancel()
    }

    func testCombineSubjectsCombineLatestMergeAndZip() {
      let left = PassthroughSubject<Int, Never>()
      let right = CurrentValueSubject<String, Never>("a")
      var pairs: [String] = []
      let c1 = left.combineLatest(right)
        .map { "\($0)-\($1)" }
        .sink { pairs.append($0) }

      left.send(1)
      right.send("b")
      left.send(2)
      XCTAssertEqual(pairs, ["1-a", "1-b", "2-b"])
      c1.cancel()

      let p1 = PassthroughSubject<Int, Never>()
      let p2 = PassthroughSubject<Int, Never>()
      var zipped: [Int] = []
      let c2 = p1.zip(p2).map(+).sink { zipped.append($0) }
      p1.send(10)
      p1.send(20)
      p2.send(1)
      p2.send(2)
      XCTAssertEqual(zipped, [11, 22])
      c2.cancel()

      var merged: [Int] = []
      let c3 = Just(7).merge(with: Just(9)).sink { merged.append($0) }
      XCTAssertEqual(merged, [7, 9])
      c3.cancel()
    }

    func testPublishedProjectedValueConformsToCombinePublisher() {
      let model = PublishedCounterModel()
      var observed: [Int] = []
      let cancellable = model.$count.map { $0 + 1 }.sink { observed.append($0) }
      model.count = 4
      model.count = 9
      XCTAssertEqual(observed, [1, 5, 10])
      cancellable.cancel()
      model.count = 15
      XCTAssertEqual(observed, [1, 5, 10])
    }

    func testSecurityKeychainCRUDAndRandomBytes() {
      let service = "dev.crossswift.tests.\(UUID().uuidString)"
      let account = "unit-test-account"
      let initialSecret = Data("secret-v1".utf8)
      let updatedSecret = Data("secret-v2".utf8)

      let addQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecValueData as String: initialSecret,
      ]
      XCTAssertEqual(SecItemAdd(addQuery as CFDictionary, nil), errSecSuccess)
      XCTAssertEqual(SecItemAdd(addQuery as CFDictionary, nil), errSecDuplicateItem)

      let copyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecReturnData as String: true,
      ]
      var copyResult: AnyObject?
      XCTAssertEqual(SecItemCopyMatching(copyQuery as CFDictionary, &copyResult), errSecSuccess)
      XCTAssertEqual(copyResult as? Data, initialSecret)

      let updateMatch: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
      ]
      let updateAttrs: [String: Any] = [
        kSecValueData as String: updatedSecret
      ]
      XCTAssertEqual(
        SecItemUpdate(updateMatch as CFDictionary, updateAttrs as CFDictionary),
        errSecSuccess
      )

      var updatedResult: AnyObject?
      XCTAssertEqual(SecItemCopyMatching(copyQuery as CFDictionary, &updatedResult), errSecSuccess)
      XCTAssertEqual(updatedResult as? Data, updatedSecret)

      XCTAssertEqual(SecItemDelete(updateMatch as CFDictionary), errSecSuccess)
      XCTAssertEqual(SecItemDelete(updateMatch as CFDictionary), errSecItemNotFound)

      var bytes = [UInt8](repeating: 0, count: 32)
      let randStatus = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
      XCTAssertEqual(randStatus, errSecSuccess)
      XCTAssertTrue(bytes.contains { $0 != 0 })
    }

    func testDisablingParentPipeInheritanceDeliversImmediateEOFWhileSiblingRuns() throws {
      final class Box: @unchecked Sendable { var ran = false }
      let box = Box()
      RunLoop.main.perform(inModes: [.common]) {
        box.ran = true
      }
      _ = RunLoop.main.limitDate(forMode: .default)
      XCTAssertTrue(box.ran)

      #if os(Windows)
        let child1 = Process()
        let stdio = try Pipe._makeChildStdioPipes()
        child1.executableURL = URL(fileURLWithPath: "C:\\Windows\\System32\\findstr.exe")
        child1.arguments = [".*"]
        child1.standardInput = stdio.childInput
        child1.standardOutput = stdio.childOutput
        try child1.run()
        try? stdio.childInput.close()
        try? stdio.childOutput.close()

        // Spawn a long-lived sibling process while parentWriting is still open.
        let sibling = Process()
        sibling.executableURL = URL(fileURLWithPath: "C:\\Windows\\System32\\ping.exe")
        sibling.arguments = ["-n", "6", "127.0.0.1"]
        try sibling.run()
        defer { sibling.terminate() }

        // Closing the parent's write handle must deliver immediate EOF to child1 without waiting for sibling.
        let closeTime = Date()
        try? stdio.parentWriting.close()
        defer { try? stdio.parentReading.close() }
        child1.waitUntilExit()
        let elapsed = Date().timeIntervalSince(closeTime)
        XCTAssertLessThan(
          elapsed, 0.5,
          "Expected child1 to receive pipe EOF immediately (<0.5s) while sibling runs, got \(elapsed)s")
      #endif
    }

    func testCombineLatestAndZipCompletionAllowsReentrantCancelWithoutDeadlock() {
      let left = PassthroughSubject<Int, ShimTestError>()
      let right = PassthroughSubject<Int, ShimTestError>()
      var combineSub: AnyCancellable?
      var combineCompleted = false
      combineSub = left.combineLatest(right).sink(
        receiveCompletion: { _ in
          combineCompleted = true
          // Re-entrant cancel inside completion must not deadlock on Combine's internal lock.
          combineSub?.cancel()
        },
        receiveValue: { _ in }
      )
      left.send(completion: .failure(.boom))
      XCTAssertTrue(combineCompleted)

      let z1 = PassthroughSubject<Int, ShimTestError>()
      let z2 = PassthroughSubject<Int, ShimTestError>()
      var zipSub: AnyCancellable?
      var zipCompleted = false
      zipSub = z1.zip(z2).sink(
        receiveCompletion: { _ in
          zipCompleted = true
          zipSub?.cancel()
        },
        receiveValue: { _ in }
      )
      z1.send(completion: .failure(.boom))
      XCTAssertTrue(zipCompleted)
    }

    func testCombineTryMapAndPrefixTerminateCleanlyOnThrowAndLimit() {
      let subject = PassthroughSubject<Int, Never>()
      var received: [Int] = []
      var failed = false
      let c1 = subject
        .tryMap { value -> Int in
          if value == 2 { throw ShimTestError.boom }
          return value * 10
        }
        .sink(
          receiveCompletion: { comp in
            if case .failure = comp { failed = true }
          },
          receiveValue: { received.append($0) }
        )
      subject.send(1)
      subject.send(2)
      subject.send(3)
      c1.cancel()
      XCTAssertEqual(received, [10])
      XCTAssertTrue(failed)

      let numbers = PassthroughSubject<Int, Never>()
      var prefixed: [Int] = []
      var finished = false
      let c2 = numbers.prefix(2).sink(
        receiveCompletion: { if case .finished = $0 { finished = true } },
        receiveValue: { prefixed.append($0) }
      )
      numbers.send(10)
      numbers.send(20)
      numbers.send(30)
      c2.cancel()
      XCTAssertEqual(prefixed, [10, 20])
      XCTAssertTrue(finished)
    }

    func testCombineLatest3InitialWaitUpdatesTransformCancelAndCompletion() {
      let a = PassthroughSubject<Int, Never>()
      let b = PassthroughSubject<String, Never>()
      let c = CurrentValueSubject<Bool, Never>(false)

      var tuples: [String] = []
      var completed = false
      var sub: AnyCancellable? = a.combineLatest(b, c).sink(
        receiveCompletion: { comp in
          if case .finished = comp { completed = true }
        },
        receiveValue: { tuples.append("\($0.0)-\($0.1)-\($0.2)") }
      )

      // Must wait until all 3 upstreams have emitted an initial value.
      a.send(1)
      XCTAssertEqual(tuples, [])
      b.send("x")
      XCTAssertEqual(tuples, ["1-x-false"])

      // Any upstream update triggers a new emission with latest values.
      c.send(true)
      a.send(2)
      b.send("y")
      XCTAssertEqual(tuples, ["1-x-false", "1-x-true", "2-x-true", "2-y-true"])

      // Finishing one upstream after emitting keeps the pipeline alive until all finish.
      a.send(completion: .finished)
      XCTAssertFalse(completed)
      b.send("z")
      XCTAssertEqual(tuples, ["1-x-false", "1-x-true", "2-x-true", "2-y-true", "2-z-true"])

      b.send(completion: .finished)
      XCTAssertFalse(completed)
      c.send(completion: .finished)
      XCTAssertTrue(completed)
      sub?.cancel()
      sub = nil

      // Transform overload and cancellation/deallocation release.
      final class Token {}
      weak var weakToken: Token?
      let t1 = PassthroughSubject<Token, Never>()
      let t2 = CurrentValueSubject<Int, Never>(10)
      let t3 = CurrentValueSubject<String, Never>("ok")
      var transformed: [String] = []
      var cancelCount = 0
      var transformSub: AnyCancellable? = t1
        .handleEvents(receiveCancel: { cancelCount += 1 })
        .combineLatest(t2, t3) { _, num, label in "\(num):\(label)" }
        .sink { transformed.append($0) }

      do {
        let token = Token()
        weakToken = token
        t1.send(token)
      }
      XCTAssertEqual(transformed, ["10:ok"])
      XCTAssertNotNil(weakToken, "CombineLatest3 retains latest value while active")
      transformSub = nil
      XCTAssertEqual(cancelCount, 1, "Deallocating AnyCancellable must cancel upstream")
      XCTAssertNil(weakToken, "Cancelling CombineLatest3 must release cached latest values")
      t2.send(20)
      XCTAssertEqual(transformed, ["10:ok"])
    }

    func testCombineLatest4InitialWaitUpdatesEarlyFinishAndFailurePropagation() {
      let p1 = PassthroughSubject<Int, ShimTestError>()
      let p2 = PassthroughSubject<String, ShimTestError>()
      let p3 = PassthroughSubject<Bool, ShimTestError>()
      let p4 = CurrentValueSubject<Double, ShimTestError>(1.5)

      var outputs: [String] = []
      var receivedFailure: ShimTestError?
      var p2Cancelled = false
      var sub: AnyCancellable?
      sub = Publishers.CombineLatest4(
        p1,
        p2.handleEvents(receiveCancel: { p2Cancelled = true }),
        p3,
        p4
      ).sink(
        receiveCompletion: { comp in
          if case .failure(let err) = comp {
            receivedFailure = err
            sub?.cancel()
          }
        },
        receiveValue: { outputs.append("\($0.0)|\($0.1)|\($0.2)|\($0.3)") }
      )

      p1.send(1)
      p2.send("a")
      XCTAssertEqual(outputs, [])
      p3.send(true)
      XCTAssertEqual(outputs, ["1|a|true|1.5"])

      p4.send(2.5)
      p2.send("b")
      XCTAssertEqual(outputs, ["1|a|true|1.5", "1|a|true|2.5", "1|b|true|2.5"])

      // Failure on any upstream propagates immediately, cancels siblings, and allows re-entrant cancel.
      p1.send(completion: .failure(.boom))
      XCTAssertEqual(receivedFailure, .boom)
      XCTAssertTrue(p2Cancelled)
      p4.send(3.5)
      XCTAssertEqual(outputs, ["1|a|true|1.5", "1|a|true|2.5", "1|b|true|2.5"])

      // 4-ary transform overload.
      let q1 = CurrentValueSubject<Int, Never>(1)
      let q2 = CurrentValueSubject<Int, Never>(2)
      let q3 = CurrentValueSubject<Int, Never>(3)
      let q4 = CurrentValueSubject<Int, Never>(4)
      var sums: [Int] = []
      let sumSub = q1.combineLatest(q2, q3, q4) { $0 + $1 + $2 + $3 }.sink { sums.append($0) }
      q3.send(30)
      XCTAssertEqual(sums, [10, 37])
      sumSub.cancel()

      // Early finish of an upstream that never produced a value finishes CombineLatest4 immediately.
      let e1 = Empty<Int, Never>(completeImmediately: true)
      let e2 = PassthroughSubject<Int, Never>()
      let e3 = PassthroughSubject<Int, Never>()
      let e4 = PassthroughSubject<Int, Never>()
      var earlyFinished = false
      var e2Cancelled = false
      let earlySub = e1.combineLatest(
        e2.handleEvents(receiveCancel: { e2Cancelled = true }),
        e3,
        e4
      ).sink(
        receiveCompletion: { if case .finished = $0 { earlyFinished = true } },
        receiveValue: { _ in XCTFail("Should not emit when an upstream finished empty") }
      )
      XCTAssertTrue(earlyFinished)
      XCTAssertTrue(e2Cancelled)
      earlySub.cancel()
    }

    func testApplicationSupportDirectoryUsesPlatformConvention() {
      let dir = URL.applicationSupportDirectory.path
      XCTAssertFalse(dir.isEmpty)
      #if os(Linux)
        XCTAssertFalse(dir.contains("AppData"), "Linux applicationSupportDirectory must not fall back to AppData/Roaming: \(dir)")
      #elseif os(Windows)
        XCTAssertFalse(dir.hasSuffix(".local/share"), "Windows applicationSupportDirectory must use APPDATA/Roaming: \(dir)")
      #endif
    }
  }
#endif
