import Foundation

/// Pure-Swift Portable Executable (PE32 / PE32+) header reader for discovering
/// direct/delay-loaded DLL imports and subsystem metadata during Windows staging.
public enum PEImportScanner {
  public static func directImportedDLLs(at url: URL) throws -> [String] {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    return parseImportedDLLNames(from: data)
  }

  public static func parseImportedDLLNames(from data: Data) -> [String] {
    let count = data.count
    let base = data.startIndex
    guard count >= 0x40 else { return [] }
    guard readUInt16LE(data, base: base, at: 0) == 0x5A4D else { return [] } // "MZ"
    let peOffsetU32 = readUInt32LE(data, base: base, at: 0x3C)
    guard peOffsetU32 <= UInt32(count - 24) else { return [] }
    let peOffset = Int(peOffsetU32)
    guard readUInt32LE(data, base: base, at: peOffset) == 0x0000_4550 else { return [] } // "PE\0\0"

    let coffOffset = peOffset + 4
    let numberOfSections = Int(readUInt16LE(data, base: base, at: coffOffset + 2))
    let sizeOfOptionalHeader = Int(readUInt16LE(data, base: base, at: coffOffset + 16))
    let optionalOffset = coffOffset + 20
    guard sizeOfOptionalHeader >= 2, sizeOfOptionalHeader <= count - optionalOffset else { return [] }
    let optionalEnd = optionalOffset + sizeOfOptionalHeader

    let magic = readUInt16LE(data, base: base, at: optionalOffset)
    let dataDirStartOffset: Int
    let numberOfRvaAndSizesOffset: Int
    if magic == 0x020B { // PE32+
      numberOfRvaAndSizesOffset = optionalOffset + 108
      dataDirStartOffset = optionalOffset + 112
    } else if magic == 0x010B { // PE32
      numberOfRvaAndSizesOffset = optionalOffset + 92
      dataDirStartOffset = optionalOffset + 96
    } else {
      return []
    }
    guard numberOfRvaAndSizesOffset <= optionalEnd - 4 else { return [] }
    let rawDirCount = readUInt32LE(data, base: base, at: numberOfRvaAndSizesOffset)
    let maxPossibleDirs = max(0, (optionalEnd - dataDirStartOffset) / 8)
    let dirCount = Int(min(UInt64(rawDirCount), UInt64(maxPossibleDirs)))

    struct Section {
      let virtualSize: UInt32
      let virtualAddress: UInt32
      let rawSize: UInt32
      let rawPointer: UInt32
    }

    let sectionTableOffset = optionalEnd
    guard numberOfSections <= (count - sectionTableOffset) / 40 else { return [] }
    var sections: [Section] = []
    sections.reserveCapacity(numberOfSections)
    for i in 0..<numberOfSections {
      let sOff = sectionTableOffset + i * 40
      sections.append(
        Section(
          virtualSize: readUInt32LE(data, base: base, at: sOff + 8),
          virtualAddress: readUInt32LE(data, base: base, at: sOff + 12),
          rawSize: readUInt32LE(data, base: base, at: sOff + 16),
          rawPointer: readUInt32LE(data, base: base, at: sOff + 20)
        )
      )
    }

    func rvaToOffset(_ rva: UInt32) -> Int? {
      for sec in sections {
        guard rva >= sec.virtualAddress else { continue }
        let delta = rva - sec.virtualAddress
        let span = max(sec.virtualSize, sec.rawSize)
        guard span > 0, delta < span else { continue }
        let fileOffset64 = UInt64(sec.rawPointer) + UInt64(delta)
        guard fileOffset64 < UInt64(count) else { continue }
        return Int(fileOffset64)
      }
      return nil
    }

    func readCString(at offset: Int) -> String? {
      guard offset >= 0 && offset < count else { return nil }
      let maxEnd = min(count, offset + 4096)
      var end = offset
      while end < maxEnd && data[base + end] != 0 {
        end += 1
      }
      guard end > offset else { return nil }
      return String(data: data[(base + offset)..<(base + end)], encoding: .ascii)
    }

    var results: [String] = []
    var seen = Set<String>()
    func appendName(_ name: String?) {
      guard let name, !name.isEmpty else { return }
      if seen.insert(name.lowercased()).inserted {
        results.append(name)
      }
    }

    let maxDescriptors = 4096

    // DataDirectory[1]: Import Table
    if dirCount > 1 && dataDirStartOffset <= count - 16 {
      let importRVA = readUInt32LE(data, base: base, at: dataDirStartOffset + 8)
      if importRVA != 0, var cursor = rvaToOffset(importRVA) {
        var scanned = 0
        while cursor <= count - 20 && scanned < maxDescriptors {
          scanned += 1
          let originalFirstThunk = readUInt32LE(data, base: base, at: cursor)
          let nameRVA = readUInt32LE(data, base: base, at: cursor + 12)
          let firstThunk = readUInt32LE(data, base: base, at: cursor + 16)
          if originalFirstThunk == 0 && nameRVA == 0 && firstThunk == 0 { break }
          if nameRVA != 0, let nameOff = rvaToOffset(nameRVA) {
            appendName(readCString(at: nameOff))
          }
          cursor += 20
        }
      }
    }

    // DataDirectory[13]: Delay Import Descriptor
    if dirCount > 13 && dataDirStartOffset <= count - 14 * 8 {
      let delayRVA = readUInt32LE(data, base: base, at: dataDirStartOffset + 13 * 8)
      if delayRVA != 0, var cursor = rvaToOffset(delayRVA) {
        var scanned = 0
        while cursor <= count - 32 && scanned < maxDescriptors {
          scanned += 1
          let attrs = readUInt32LE(data, base: base, at: cursor)
          let dllNameRVA = readUInt32LE(data, base: base, at: cursor + 4)
          if attrs == 0 && dllNameRVA == 0 { break }
          if dllNameRVA != 0, let nameOff = rvaToOffset(dllNameRVA) {
            appendName(readCString(at: nameOff))
          }
          cursor += 32
        }
      }
    }

    return results
  }

  public static func readPESubsystem(at url: URL) -> UInt16? {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
    return parsePESubsystem(from: data)
  }

  public static func parsePESubsystem(from data: Data) -> UInt16? {
    let count = data.count
    let base = data.startIndex
    guard count >= 0x40, readUInt16LE(data, base: base, at: 0) == 0x5A4D else {
      return nil
    }
    let peOffsetU32 = readUInt32LE(data, base: base, at: 0x3C)
    guard peOffsetU32 <= UInt32(count - 24) else { return nil }
    let peOffset = Int(peOffsetU32)
    guard readUInt32LE(data, base: base, at: peOffset) == 0x0000_4550 else {
      return nil
    }
    let sizeOfOptionalHeader = Int(readUInt16LE(data, base: base, at: peOffset + 20))
    let optionalOffset = peOffset + 24
    guard sizeOfOptionalHeader >= 70, optionalOffset <= count - 70 else { return nil }
    let magic = readUInt16LE(data, base: base, at: optionalOffset)
    guard magic == 0x010B || magic == 0x020B else { return nil }
    return readUInt16LE(data, base: base, at: optionalOffset + 68)
  }

  private static func readUInt16LE(_ data: Data, base: Data.Index, at offset: Int) -> UInt16 {
    UInt16(data[base + offset]) | (UInt16(data[base + offset + 1]) << 8)
  }

  private static func readUInt32LE(_ data: Data, base: Data.Index, at offset: Int) -> UInt32 {
    UInt32(data[base + offset])
      | (UInt32(data[base + offset + 1]) << 8)
      | (UInt32(data[base + offset + 2]) << 16)
      | (UInt32(data[base + offset + 3]) << 24)
  }
}
