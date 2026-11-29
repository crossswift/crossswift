import Foundation

/// Pure-Swift Portable Executable (PE32 / PE32+) header reader for discovering
/// direct/delay-loaded DLL imports and subsystem metadata during Windows staging.
public enum PEImportScanner {
  public static func directImportedDLLs(at url: URL) throws -> [String] {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    return parseImportedDLLNames(from: data)
  }

  public static func parseImportedDLLNames(from data: Data) -> [String] {
    guard data.count >= 0x40 else { return [] }
    guard readUInt16LE(data, at: 0) == 0x5A4D else { return [] } // "MZ"
    let peOffset = Int(readUInt32LE(data, at: 0x3C))
    guard peOffset >= 0, peOffset + 24 <= data.count else { return [] }
    guard readUInt32LE(data, at: peOffset) == 0x0000_4550 else { return [] } // "PE\0\0"

    let coffOffset = peOffset + 4
    let numberOfSections = Int(readUInt16LE(data, at: coffOffset + 2))
    let sizeOfOptionalHeader = Int(readUInt16LE(data, at: coffOffset + 16))
    let optionalOffset = coffOffset + 20
    guard optionalOffset + sizeOfOptionalHeader <= data.count else { return [] }

    let magic = readUInt16LE(data, at: optionalOffset)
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
    guard numberOfRvaAndSizesOffset + 4 <= data.count else { return [] }
    let dirCount = Int(readUInt32LE(data, at: numberOfRvaAndSizesOffset))

    struct Section {
      let virtualSize: UInt32
      let virtualAddress: UInt32
      let rawSize: UInt32
      let rawPointer: UInt32
    }

    let sectionTableOffset = optionalOffset + sizeOfOptionalHeader
    guard sectionTableOffset + numberOfSections * 40 <= data.count else { return [] }
    var sections: [Section] = []
    sections.reserveCapacity(numberOfSections)
    for i in 0..<numberOfSections {
      let sOff = sectionTableOffset + i * 40
      sections.append(
        Section(
          virtualSize: readUInt32LE(data, at: sOff + 8),
          virtualAddress: readUInt32LE(data, at: sOff + 12),
          rawSize: readUInt32LE(data, at: sOff + 16),
          rawPointer: readUInt32LE(data, at: sOff + 20)
        )
      )
    }

    func rvaToOffset(_ rva: UInt32) -> Int? {
      for sec in sections {
        let span = max(sec.virtualSize, sec.rawSize)
        if rva >= sec.virtualAddress && rva < sec.virtualAddress &+ span {
          let offset = Int(sec.rawPointer) + Int(rva - sec.virtualAddress)
          if offset >= 0 && offset < data.count { return offset }
        }
      }
      return nil
    }

    func readCString(at offset: Int) -> String? {
      guard offset >= 0 && offset < data.count else { return nil }
      var end = offset
      while end < data.count && data[end] != 0 {
        end += 1
      }
      return String(data: data[offset..<end], encoding: .ascii)
    }

    var results: [String] = []
    var seen = Set<String>()
    func appendName(_ name: String?) {
      guard let name, !name.isEmpty else { return }
      if seen.insert(name.lowercased()).inserted {
        results.append(name)
      }
    }

    // DataDirectory[1]: Import Table
    if dirCount > 1 && dataDirStartOffset + 16 <= data.count {
      let importRVA = readUInt32LE(data, at: dataDirStartOffset + 8)
      if importRVA != 0, var cursor = rvaToOffset(importRVA) {
        while cursor + 20 <= data.count {
          let originalFirstThunk = readUInt32LE(data, at: cursor)
          let nameRVA = readUInt32LE(data, at: cursor + 12)
          let firstThunk = readUInt32LE(data, at: cursor + 16)
          if originalFirstThunk == 0 && nameRVA == 0 && firstThunk == 0 { break }
          if nameRVA != 0, let nameOff = rvaToOffset(nameRVA) {
            appendName(readCString(at: nameOff))
          }
          cursor += 20
        }
      }
    }

    // DataDirectory[13]: Delay Import Descriptor
    if dirCount > 13 && dataDirStartOffset + 14 * 8 <= data.count {
      let delayRVA = readUInt32LE(data, at: dataDirStartOffset + 13 * 8)
      if delayRVA != 0, var cursor = rvaToOffset(delayRVA) {
        while cursor + 32 <= data.count {
          let attrs = readUInt32LE(data, at: cursor)
          let dllNameRVA = readUInt32LE(data, at: cursor + 4)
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
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
          data.count >= 0x40,
          readUInt16LE(data, at: 0) == 0x5A4D
    else {
      return nil
    }
    let peOffset = Int(readUInt32LE(data, at: 0x3C))
    guard peOffset >= 0, peOffset + 24 <= data.count,
          readUInt32LE(data, at: peOffset) == 0x0000_4550
    else {
      return nil
    }
    let optionalOffset = peOffset + 24
    let subsystemOffset = optionalOffset + 68
    guard subsystemOffset + 2 <= data.count else { return nil }
    return readUInt16LE(data, at: subsystemOffset)
  }

  private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
    UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
  }

  private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
    UInt32(data[offset])
      | (UInt32(data[offset + 1]) << 8)
      | (UInt32(data[offset + 2]) << 16)
      | (UInt32(data[offset + 3]) << 24)
  }
}
