#include "CSwiftComposeAndroid.h"

#if defined(__ANDROID__)
// Swift 6.4.2 Android SDK static stdlib archives reference std::__ndk1::__hash_memory
// from NDK r27/r28 libc++; NDK r29+ removed the out-of-line symbol from libc++_shared.so.
// Provide a weak fallback so the library loads cleanly against both NDK r27/r28 and r29+.
__attribute__((weak, visibility("default")))
size_t _ZNSt6__ndk113__hash_memoryEPKvm(const void *ptr, size_t size) {
  const uint8_t *bytes = (const uint8_t *)ptr;
  uint64_t hash = 14695981039346656037ULL;
  for (size_t i = 0; i < size; i++) {
    hash ^= (uint64_t)bytes[i];
    hash *= 1099511628211ULL;
  }
  hash ^= hash >> 33;
  hash *= 0xff51afd7ed558ccdULL;
  hash ^= hash >> 33;
  return (size_t)hash;
}
#endif

// Anchor translation unit for SwiftPM C target CSwiftComposeAndroid.
int _sc_jni_bridge_anchor(void) {
  return 1;
}
