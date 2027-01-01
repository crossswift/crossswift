import XCTest

#if CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION
  @testable import CrossSwiftUIRuntime

  /// `UserDefaults` persistence through a `UserDefaultsStore` (#41, N19): value coding shared
  /// with the `NativeAPI.Preferences` backend, and the late-binding of a provider installed
  /// after `UserDefaults.standard` was first touched.
  final class UserDefaultsStoreTests: XCTestCase {
    private final class RecordingStore: UserDefaultsStore, @unchecked Sendable {
      var values: [String: Any] = ["seeded": "from-store"]
      var persisted: [[String: Any?]] = []

      func load() -> [String: Any] { values }
      func persist(_ changes: [String: Any?]) -> Bool {
        persisted.append(changes)
        for (key, value) in changes { values[key] = value }
        return true
      }
    }

    override func tearDown() {
      UserDefaults.storeProvider = nil
      super.tearDown()
    }

    func testValueCodingRoundTripsTypedDefaults() {
      let values: [Any] = [
        "text", true, false, 42, -7, 1.5, Float(0.25), Int64(1) << 40,
        Data([1, 2, 3]), Date(timeIntervalSinceReferenceDate: 100), [1, "a", ["z": true]],
        ["k": 1, "nested": ["d": Data([9])]],
      ]
      for value in values {
        guard let encoded = UserDefaultsValueCoding.encode(value) else {
          return XCTFail("could not encode \(value)")
        }
        guard let decoded = UserDefaultsValueCoding.decode(encoded) else {
          return XCTFail("could not decode \(encoded)")
        }
        XCTAssertEqual(UserDefaultsValueCoding.encode(decoded), encoded, "round trip changed \(value)")
      }
      XCTAssertEqual(UserDefaultsValueCoding.decode("\"hello\"") as? String, "hello")
      XCTAssertEqual(UserDefaultsValueCoding.decode("true") as? Bool, true)
      XCTAssertEqual(UserDefaultsValueCoding.decode("42") as? Int, 42)
      XCTAssertEqual(UserDefaultsValueCoding.decode("1.5") as? Double, 1.5)
      XCTAssertNil(UserDefaultsValueCoding.decode("not json"))
    }

    func testSuiteLoadsFromStoreAndPersistsOnlyChangedKeys() {
      let store = RecordingStore()
      UserDefaults.storeProvider = { suite in suite == "suite-a" ? store : nil }

      let defaults = UserDefaults(suiteName: "suite-a")!
      XCTAssertEqual(defaults.string(forKey: "seeded"), "from-store")
      defaults.set(7, forKey: "count")
      defaults.set(nil, forKey: "seeded")
      XCTAssertTrue(defaults.synchronize())
      XCTAssertEqual(defaults.integer(forKey: "count"), 7)
      XCTAssertNil(defaults.object(forKey: "seeded"))
      XCTAssertEqual(store.persisted.count, 2)
      XCTAssertEqual(store.persisted[0]["count"] as? Int, 7)
      XCTAssertNil(store.persisted[1]["seeded"])

      // Suites the provider does not handle keep the runtime's own file store.
      let other = UserDefaults(suiteName: UUID().uuidString)
      other.set("kept", forKey: "k")
      XCTAssertEqual(other.string(forKey: "k"), "kept")
    }

    func testProviderInstalledAfterFirstAccessBindsAndWritesPendingValues() {
      let suite = "late-\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: suite)
      defaults.set("pending", forKey: "p")
      let store = RecordingStore()
      UserDefaults.storeProvider = { name in name == suite ? store : nil }

      XCTAssertEqual(defaults.string(forKey: "seeded"), "from-store")
      XCTAssertEqual(defaults.string(forKey: "p"), "pending")
      XCTAssertEqual(store.values["p"] as? String, "pending")
      XCTAssertEqual(defaults.dictionaryRepresentation()["seeded"] as? String, "from-store")
    }
  }
#endif
