import Foundation
import XCTest

@testable import CrossXcodeBuild

/// Local deterministic SplitMix64 PRNG for CrossXcodeBuild fuzz tests (respects `CROSSSWIFT_PROP_SEED`).
private struct BuildFuzzRNG {
  private var state: UInt64

  init(name: String) {
    let env = ProcessInfo.processInfo.environment
    let raw = env["CROSSSWIFT_PROP_SEED"] ?? env["crossswift_prop_seed"]
    var base: UInt64 = 0xB11D_F022_2026_0001
    if let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
      if raw.hasPrefix("0x") || raw.hasPrefix("0X"),
        let hex = UInt64(raw.dropFirst(2), radix: 16)
      {
        base = hex
      } else if let dec = UInt64(raw) {
        base = dec
      }
    }
    var h: UInt64 = 0xCBF2_9CE4_8422_2325
    for b in name.utf8 {
      h ^= UInt64(b)
      h &*= 0x0000_0100_0000_01B3
    }
    self.state = base ^ h
  }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  mutating func nextBool() -> Bool { (next() & 1) == 1 }

  mutating func nextInt(in range: ClosedRange<Int>) -> Int {
    let span = UInt64(range.upperBound - range.lowerBound)
    return range.lowerBound + Int(next() % (span + 1))
  }

  mutating func nextChoice<T>(_ items: [T]) -> T {
    items[nextInt(in: 0...(items.count - 1))]
  }

  mutating func nextBytes(count: Int) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: max(0, count))
    for i in out.indices {
      out[i] = UInt8(truncatingIfNeeded: next())
    }
    return out
  }

  mutating func flipBits(in bytes: [UInt8], flips: Int) -> [UInt8] {
    guard !bytes.isEmpty else { return bytes }
    var out = bytes
    for _ in 0..<flips {
      let idx = nextInt(in: 0...(out.count - 1))
      out[idx] ^= UInt8(1 << nextInt(in: 0...7))
    }
    return out
  }
}

/// Crafts a minimal valid PE32 (`is64Bit: false`) or PE32+ (`is64Bit: true`) binary importing `dllNames`.
private func craftMinimalPE(is64Bit: Bool, dllNames: [String]) -> Data {
  let peOffset = 0x80
  let optionalSize = is64Bit ? 240 : 224
  let sectionTableOffset = peOffset + 24 + optionalSize
  let rawSectionOffset = 0x400
  let sectionRVA: UInt32 = 0x2000

  // Build import descriptors + DLL name C-strings inside the section.
  let descriptorCount = dllNames.count + 1 // null terminator descriptor
  let namesBaseInSection = descriptorCount * 20
  var sectionData = [UInt8](repeating: 0, count: namesBaseInSection)
  var nameOffsets: [UInt32] = []
  for name in dllNames {
    nameOffsets.append(sectionRVA + UInt32(sectionData.count))
    sectionData.append(contentsOf: name.utf8)
    sectionData.append(0)
  }

  func writeU16(_ buf: inout [UInt8], at off: Int, _ val: UInt16) {
    buf[off] = UInt8(val & 0xFF)
    buf[off + 1] = UInt8((val >> 8) & 0xFF)
  }
  func writeU32(_ buf: inout [UInt8], at off: Int, _ val: UInt32) {
    buf[off] = UInt8(val & 0xFF)
    buf[off + 1] = UInt8((val >> 8) & 0xFF)
    buf[off + 2] = UInt8((val >> 16) & 0xFF)
    buf[off + 3] = UInt8((val >> 24) & 0xFF)
  }

  for (i, nameRVA) in nameOffsets.enumerated() {
    let dOff = i * 20
    writeU32(&sectionData, at: dOff + 0, 1) // OriginalFirstThunk non-zero
    writeU32(&sectionData, at: dOff + 12, nameRVA) // Name RVA
    writeU32(&sectionData, at: dOff + 16, 1) // FirstThunk non-zero
  }

  var file = [UInt8](repeating: 0, count: rawSectionOffset + max(0x200, sectionData.count))
  // DOS header
  writeU16(&file, at: 0, 0x5A4D) // "MZ"
  writeU32(&file, at: 0x3C, UInt32(peOffset))
  // PE signature
  writeU32(&file, at: peOffset, 0x0000_4550) // "PE\0\0"
  // COFF header
  let coffOffset = peOffset + 4
  writeU16(&file, at: coffOffset + 2, 1) // NumberOfSections = 1
  writeU16(&file, at: coffOffset + 16, UInt16(optionalSize))
  // Optional header
  let optOffset = coffOffset + 20
  writeU16(&file, at: optOffset, is64Bit ? 0x020B : 0x010B)
  let numRvaOff = optOffset + (is64Bit ? 108 : 92)
  let dataDirOff = optOffset + (is64Bit ? 112 : 96)
  writeU32(&file, at: numRvaOff, 16) // NumberOfRvaAndSizes
  // DataDirectory[1] = Import Table
  writeU32(&file, at: dataDirOff + 8, sectionRVA)
  writeU32(&file, at: dataDirOff + 12, UInt32(descriptorCount * 20))

  // Section header
  writeU32(&file, at: sectionTableOffset + 8, UInt32(sectionData.count)) // VirtualSize
  writeU32(&file, at: sectionTableOffset + 12, sectionRVA) // VirtualAddress
  writeU32(&file, at: sectionTableOffset + 16, UInt32(sectionData.count)) // SizeOfRawData
  writeU32(&file, at: sectionTableOffset + 20, UInt32(rawSectionOffset)) // PointerToRawData

  // Copy section payload
  for i in sectionData.indices {
    file[rawSectionOffset + i] = sectionData[i]
  }
  return Data(file)
}

final class ParserAndAdapterFuzzTests: XCTestCase {
  // MARK: - OpenStepPlistParser (X16 Surrogates + Trailing Garbage + Deep Nesting + Fuzz)

  func testX16OpenStepPlistSurrogatePairsTrailingGarbageAndDepthGuard() throws {
    // X16.1: UTF-16 surrogate pairs \UD83D\UDE00 (😀) and \UD83D\UDE80 (🚀) must decode, not vanish!
    let plist = #"{ emoji = "Hello \UD83D\UDE00 \UD83D\UDE80!"; bmp = "\U4E2D\U6587"; }"#
    let parsed = try XCTUnwrap(try OpenStepPlistParser.parse(data: Data(plist.utf8)) as? [String: Any])
    XCTAssertEqual(parsed["emoji"] as? String, "Hello 😀 🚀!", "X16: OpenStepPlistParser dropped UTF-16 surrogate pairs")
    XCTAssertEqual(parsed["bmp"] as? String, "中文")

    // X16.2: Trailing non-whitespace garbage after root dict must throw.
    let trailingGarbage = #"{ a = 1; } unexpected_trailing_token"#
    XCTAssertThrowsError(
      try OpenStepPlistParser.parse(data: Data(trailingGarbage.utf8)),
      "X16: OpenStepPlistParser accepted trailing garbage after root value"
    )

    // Deep nesting must throw cleanly without stack overflow.
    let deepOpen = String(repeating: "(", count: 600) + String(repeating: ")", count: 600)
    XCTAssertThrowsError(try OpenStepPlistParser.parse(data: Data(deepOpen.utf8)))
  }

  func testOpenStepPlistParserRandomGrammarAndBitFlipFuzz() {
    var rng = BuildFuzzRNG(name: "openstep-plist-fuzz")
    let tokens = ["{", "}", "(", ")", "=", ";", ",", "<DEADBEEF>", "\"hello\\n\\UD83D\\UDE00\"", "/* c */", "// c\n", "key1", "val2"]

    for _ in 0..<80 {
      var text = "{ "
      for i in 0..<rng.nextInt(in: 1...8) {
        let key = "k\(i)"
        let val = rng.nextChoice(["\"v\\n\(i)\"", "(a, b, c)", "{ sub = \"\\UD83D\\UDE00\"; }", "<01020304>"])
        text += "\(key) = \(val); "
      }
      text += "}"
      let validData = Data(text.utf8)
      XCTAssertNoThrow(try OpenStepPlistParser.parse(data: validData))

      // Bit-flip and random token soup must never crash.
      let flipped = Data(rng.flipBits(in: Array(validData), flips: rng.nextInt(in: 1...6)))
      _ = try? OpenStepPlistParser.parse(data: flipped)

      var soup = ""
      for _ in 0..<rng.nextInt(in: 1...24) {
        soup += rng.nextChoice(tokens) + " "
      }
      _ = try? OpenStepPlistParser.parse(data: Data(soup.utf8))
    }
  }

  // MARK: - PEImportScanner Fuzzing & Extreme RVAs

  func testPEImportScannerCraftedPE32PE32PlusAndExtremeRVAs() {
    // Valid PE32 and PE32+ binaries must parse exact DLL import names.
    for is64 in [false, true] {
      let pe = craftMinimalPE(is64Bit: is64, dllNames: ["KERNEL32.dll", "USER32.dll", "gdi32.dll"])
      let imports = PEImportScanner.parseImportedDLLNames(from: pe)
      XCTAssertEqual(imports, ["KERNEL32.dll", "USER32.dll", "gdi32.dll"], "Failed PE\(is64 ? "32+" : "32") import scan")
    }

    // Crafted hostile PE with virtualAddress + span wraparound (0xFFFF_F000 + 0x0001_0000).
    var hostile = Array(craftMinimalPE(is64Bit: true, dllNames: ["EVIL.dll"]))
    let peOffset = 0x80
    let sectionTableOffset = peOffset + 24 + 240
    // Set VirtualSize = 0x0002_0000, VirtualAddress = 0xFFFF_0000 (32-bit wraparound!).
    hostile[sectionTableOffset + 8] = 0x00
    hostile[sectionTableOffset + 9] = 0x00
    hostile[sectionTableOffset + 10] = 0x02
    hostile[sectionTableOffset + 11] = 0x00
    hostile[sectionTableOffset + 12] = 0x00
    hostile[sectionTableOffset + 13] = 0x00
    hostile[sectionTableOffset + 14] = 0xFF
    hostile[sectionTableOffset + 15] = 0xFF
    _ = PEImportScanner.parseImportedDLLNames(from: Data(hostile))

    // Bit-flipped crafted PE32/PE32+ + random bytes must never trap or crash.
    var rng = BuildFuzzRNG(name: "pe-import-scanner-fuzz")
    let base32 = Array(craftMinimalPE(is64Bit: false, dllNames: ["A.dll", "B.dll"]))
    let base64 = Array(craftMinimalPE(is64Bit: true, dllNames: ["C.dll", "D.dll"]))
    for _ in 0..<100 {
      let src = rng.nextBool() ? base64 : base32
      let mutated = rng.flipBits(in: src, flips: rng.nextInt(in: 1...12))
      _ = PEImportScanner.parseImportedDLLNames(from: Data(mutated))
      _ = PEImportScanner.parsePESubsystem(from: Data(mutated))

      let trunc = Array(src.prefix(rng.nextInt(in: 0...(src.count - 1))))
      _ = PEImportScanner.parseImportedDLLNames(from: Data(trunc))
      _ = PEImportScanner.parsePESubsystem(from: Data(trunc))

      let randomData = Data(rng.nextBytes(count: rng.nextInt(in: 0...512)))
      _ = PEImportScanner.parseImportedDLLNames(from: randomData)
      _ = PEImportScanner.parsePESubsystem(from: randomData)
    }
  }

  // MARK: - XCProjParser Fuzzing

  func testXCProjParserGrammarAndFuzz() throws {
    let validJSONC = """
    \u{FEFF}// Leading comment
    {
      /* block comment */
      "name": "Demo \\uD83D\\uDE00",
      "targets": [
        { "id": 1, "flags": [true, false, null,], },
      ],
    }
    """
    let parsed = try XCTUnwrap(try XCProjParser.parse(string: validJSONC) as? [String: Any])
    XCTAssertEqual(parsed["name"] as? String, "Demo 😀")

    // Deep nesting guard.
    let deep = String(repeating: "[", count: 500) + String(repeating: "]", count: 500)
    XCTAssertThrowsError(try XCProjParser.parse(string: deep))

    var rng = BuildFuzzRNG(name: "xcproj-parser-fuzz")
    let baseBytes = Array(validJSONC.utf8)
    for _ in 0..<100 {
      let mutated = Data(rng.flipBits(in: baseBytes, flips: rng.nextInt(in: 1...8)))
      _ = try? XCProjParser.parse(data: mutated)
      let raw = Data(rng.nextBytes(count: rng.nextInt(in: 0...256)))
      _ = try? XCProjParser.parse(data: raw)
    }
  }

  // MARK: - X16 .xcworkspace Nested <Group> & .xcconfig // Handling

  func testX16XCWorkspaceNestedGroupAndXCConfigCommentHandling() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossxcode-x16-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // 1. Nested <Group location="group:Apps"><Group location="group:Desktop"><FileRef location="group:Demo.xcodeproj"/>
    let nestedProj = tmp.appendingPathComponent("Apps/Desktop/Demo.xcodeproj")
    try fm.createDirectory(at: nestedProj, withIntermediateDirectories: true)
    try "// !$*UTF8*$!\n{ archiveVersion = 1; objects = {}; }\n".write(
      to: nestedProj.appendingPathComponent("project.pbxproj"),
      atomically: true,
      encoding: .utf8
    )

    let ws = tmp.appendingPathComponent("Main.xcworkspace")
    try fm.createDirectory(at: ws, withIntermediateDirectories: true)
    let wsXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Workspace version="1.0">
      <Group location="group:Apps" name="Apps">
        <Group location="group:Desktop" name="Desktop">
          <FileRef location="group:Demo.xcodeproj"/>
        </Group>
      </Group>
    </Workspace>
    """
    try wsXML.write(to: ws.appendingPathComponent("contents.xcworkspacedata"), atomically: true, encoding: .utf8)

    let discovered = try XcodeProjectLoader.discoverProjectURL(projectPath: nil, workspacePath: ws, in: tmp)
    XCTAssertEqual(
      discovered.standardizedFileURL.path,
      nestedProj.standardizedFileURL.path,
      "X16: .xcworkspace failed to accumulate nested <Group> location prefixes"
    )

    // 2. .xcconfig // handling: URL, UNC path, quoted //, and unspaced bar//comment.
    let xcconfigURL = tmp.appendingPathComponent("Config.xcconfig")
    let xcconfig = """
    // Full line comment
    API_URL = https://example.com/v1
    QUOTED_URL = "https://example.com/a//b" // trailing comment
    STRIP_ADJACENT = bar//inline comment without space
    STRIP_SPACED = baz // inline comment with space
    UNC_SHARE = //server/share/path
    """
    try xcconfig.write(to: xcconfigURL, atomically: true, encoding: .utf8)

    let settings = XcodeProjectLoader.parseXCConfigFile(at: xcconfigURL)
    XCTAssertEqual(settings["API_URL"], "https://example.com/v1")
    XCTAssertEqual(settings["QUOTED_URL"], "\"https://example.com/a//b\"")
    XCTAssertEqual(settings["STRIP_ADJACENT"], "bar", "X16: .xcconfig failed to strip unspaced bar//comment")
    XCTAssertEqual(settings["STRIP_SPACED"], "baz")
    XCTAssertEqual(settings["UNC_SHARE"], "//server/share/path", "X16: .xcconfig corrupted UNC //server/share path")
  }

  // MARK: - X16 CodegenEscaping Fuzzing (RC / Kotlin / Swift / Groovy / JSON)

  func testX16CodegenEscapingProperties() throws {
    // Targeted X16 counterexamples.
    XCTAssertEqual(CodegenEscaping.windowsRC("Say \"Hi\"\nLine2"), "Say \"\"Hi\"\"\\nLine2")
    XCTAssertFalse(CodegenEscaping.windowsRC("A\"B").contains("\\\""), "X16: Windows .rc must use \"\" not \\\"")

    let kt = CodegenEscaping.kotlinString("Cost: $price ${total}\n\"quoted\"\\end")
    XCTAssertTrue(kt.contains("\\$price"), "X16: Kotlin string must escape $")
    XCTAssertTrue(kt.contains("\\${total}"), "X16: Kotlin string must escape ${")
    XCTAssertFalse(kt.contains("\n"))

    let sw = CodegenEscaping.swiftString("Interp \\(x)\n\r\t\"q\"")
    XCTAssertTrue(sw.contains("\\\\(x)"), "X16: Swift string must neutralize \\( interpolation")
    XCTAssertFalse(sw.contains("\n") || sw.contains("\r"))

    let groovySingle = CodegenEscaping.groovySingleQuoted("it's\nline2\\end")
    XCTAssertTrue(groovySingle.contains("\\'"))
    XCTAssertFalse(groovySingle.contains("\n") || groovySingle.contains("\r"))

    let groovyDouble = CodegenEscaping.groovyDoubleQuoted("val=$foo\n\"q\"")
    XCTAssertTrue(groovyDouble.contains("\\$foo"))
    XCTAssertFalse(groovyDouble.contains("\n") || groovyDouble.contains("\r"))

    // Fuzz random strings containing quotes, slashes, $, control chars, and emoji.
    var rng = BuildFuzzRNG(name: "codegen-escaping-fuzz")
    let pool = ["a", "Z", "0", "\"", "'", "\\", "$", "${x}", "\\(y)", "\n", "\r", "\t", "\0", "\u{07}", "<", ">", "&", "🚀", "中文"]

    for _ in 0..<80 {
      var input = ""
      for _ in 0..<rng.nextInt(in: 0...25) {
        input.append(rng.nextChoice(pool))
      }

      let rc = CodegenEscaping.windowsRC(input)
      let k = CodegenEscaping.kotlinString(input)
      let s = CodegenEscaping.swiftString(input)
      let gs = CodegenEscaping.groovySingleQuoted(input)
      let gd = CodegenEscaping.groovyDoubleQuoted(input)
      let j = CodegenEscaping.json(input)

      for escaped in [rc, k, s, gs, gd, j] {
        XCTAssertFalse(escaped.contains("\n"), "Unescaped newline in escaped output")
        XCTAssertFalse(escaped.contains("\r"), "Unescaped CR in escaped output")
        XCTAssertFalse(escaped.contains("\0"), "Unescaped NUL in escaped output")
      }

      // JSON escaping must round-trip cleanly through JSONSerialization.
      let wrappedJSON = Data("[\"\(j)\"]".utf8)
      let decoded = try JSONSerialization.jsonObject(with: wrappedJSON) as? [String]
      XCTAssertEqual(decoded?.first, input, "CodegenEscaping.json failed round-trip")
    }
  }

  // MARK: - CRLF / UTF-16 PackageDependencyAdapter Equivalence

  func testPackageDependencyAdapterCRLFEquivalence() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossxcode-crlf-\(UUID().uuidString)")
    let lfDir = tmp.appendingPathComponent("PkgLF")
    let crlfDir = tmp.appendingPathComponent("PkgCRLF")
    try fm.createDirectory(at: lfDir.appendingPathComponent("Sources/SampleLib"), withIntermediateDirectories: true)
    try fm.createDirectory(at: crlfDir.appendingPathComponent("Sources/SampleLib"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let manifestLF = """
    // swift-tools-version:5.9
    import PackageDescription

    let package = Package(
      name: "SamplePkg",
      products: [
        .library(name: "SampleLib", targets: ["SampleLib"]),
      ],
      targets: [
        .target(name: "SampleLib"),
      ]
    )
    """
    let sourceLF = """
    import Foundation
    import SwiftUI

    public struct SampleBadge: View {
      public init() {}
      public var body: some View { Text("Hello") }
    }
    """

    let manifestCRLF = manifestLF.replacingOccurrences(of: "\n", with: "\r\n")
    let sourceCRLF = sourceLF.replacingOccurrences(of: "\n", with: "\r\n")

    try manifestLF.write(to: lfDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try sourceLF.write(to: lfDir.appendingPathComponent("Sources/SampleLib/Badge.swift"), atomically: true, encoding: .utf8)

    try manifestCRLF.write(to: crlfDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try sourceCRLF.write(to: crlfDir.appendingPathComponent("Sources/SampleLib/Badge.swift"), atomically: true, encoding: .utf8)

    let inspectLF = PackageDependencyAdapter.inspect(packageRoot: lfDir)
    let inspectCRLF = PackageDependencyAdapter.inspect(packageRoot: crlfDir)

    XCTAssertEqual(inspectLF.targets.count, inspectCRLF.targets.count)
    XCTAssertEqual(inspectLF.targets.map(\.name), inspectCRLF.targets.map(\.name))
    XCTAssertEqual(inspectLF.targets.map(\.importedCrossSwiftModules), inspectCRLF.targets.map(\.importedCrossSwiftModules))
    XCTAssertEqual(inspectLF.needsAdaptation, inspectCRLF.needsAdaptation)
    XCTAssertTrue(inspectCRLF.needsAdaptation, "CRLF SwiftPM checkout importing SwiftUI must be detected as needing adaptation")
  }
}
