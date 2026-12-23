#if os(Android)
/// A libc++ symbol the Swift static stdlib expects but older NDKs do not export.
///
/// `libswiftCore.a` and `libswift_Concurrency.a` reference
/// `std::__ndk1::__hash_memory(const void *, size_t)` — a `std::hash`
/// instantiation libc++ gained after the libc++ shipped with NDK r27. The
/// reference only survives the link when the app keeps the object that pulls
/// it in (an app that touches concurrency does; a smaller one may not), and
/// when it does survive, `dlopen` fails with
///
///     cannot locate symbol "_ZNSt6__ndk113__hash_memoryEPKvm"
///
/// before any Swift code runs. NDK r28 exports the symbol, so this is a
/// fallback rather than a permanent substitution: a definition in the app
/// image takes precedence over the shared library's, and every hash in the
/// process goes through the same function either way, so a map built with this
/// hash stays consistent with itself. No C++ code is part of a CrossSwift app,
/// so nothing else observes the value.
///
/// The body is FNV-1a. It does not need to match libc++'s algorithm, only to
/// be stable for the lifetime of the process.
@_silgen_name("_ZNSt6__ndk113__hash_memoryEPKvm")
public func crossSwiftLibCxxHashMemory(_ bytes: UnsafeRawPointer?, _ count: Int) -> Int {
  guard let bytes, count > 0 else { return 0 }
  let buffer = bytes.assumingMemoryBound(to: UInt8.self)
  var hash: UInt = 0xcbf2_9ce4_8422_2325
  for index in 0..<count {
    hash = (hash ^ UInt(buffer[index])) &* 0x0000_0100_0000_01b3
  }
  return Int(bitPattern: hash)
}
#endif
