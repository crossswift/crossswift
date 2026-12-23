// Minimal real-pixel XComponent canvas for the Harmony native-surface slice.
//
// The SwiftUI tree owns a `nativeSurface` semantic node. ArkTS renders that
// node as an XComponent with `libraryname: 'swiftprobe'`, so this module
// receives the OHNativeWindow through the standard XComponent callback. The
// SwiftUI button increments `revision`; ArkTS forwards it to
// `swiftProbe.canvasPaint(revision)`, which fills real RGBA pixels into the
// native window buffer. This proves the full chain:
//   SwiftUI state -> HarmonyBackend tree -> ArkTS XComponent -> native pixels.
//
// This deliberately does NOT pull in a private engine module. The engine's
// attach/present path is already proven separately (PhotoCraft S3); the only
// unproven link was whether a CrossSwift-hosted SwiftUI tree can own and
// drive a real XComponent. Keep this module self-contained and dependency-free.

#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <chrono>

#include <ace/xcomponent/native_interface_xcomponent.h>
#include <native_buffer/native_buffer.h>
#include <native_window/external_window.h>
#include <napi/native_api.h>

#ifdef CROSS_PROBE_ENGINE
#include "photocraft_mobile.h"
#endif

// SwiftUI owns this callback; the ArkTS adapter pushes real engine history
// lines back into the migrated panel. Weak so the non-probe build still links.
extern "C" __attribute__((weak)) void swift_update_history(const char* text);

// Filter panel bridge: ArkTS pushes the catalog/status through this symbol;
// SwiftUI only renders it and asks for an apply through the C ABI below.
extern "C" __attribute__((weak)) void swift_update_filters(const char* text);

namespace {

struct CanvasState {
  std::mutex mutex;
  OHNativeWindow* window = nullptr;
  int revision = 0;
  uint32_t width = 0;
  uint32_t height = 0;
};

CanvasState g_canvas;

// Platform-service bridge. SwiftUI owns a button, but only ArkTS can invoke
// the Harmony photo picker. The Swift view calls the C ABI below, which calls
// the handler ArkTS registered with `setOpenPhotoHandler`. The handler opens a
// fd and hands it back with `engineImportFd`; fd ownership stays in ArkTS.
napi_env g_napiEnv = nullptr;
napi_ref g_openPhotoHandler = nullptr;
napi_ref g_openFileHandler = nullptr;
napi_ref g_refreshHistoryHandler = nullptr;
napi_ref g_jumpHistoryHandler = nullptr;
napi_ref g_loadFiltersHandler = nullptr;
napi_ref g_applyFilterHandler = nullptr;

napi_value Int(napi_env env, int32_t value) {
  napi_value result = nullptr;
  napi_create_int32(env, value, &result);
  return result;
}

bool ReadString(napi_env env, napi_value value, std::string& text) {
  size_t length = 0;
  if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) return false;
  text.resize(length + 1);
  if (napi_get_value_string_utf8(env, value, text.data(), text.size(), &length) != napi_ok) return false;
  text.resize(length);
  return text.find('\0') == std::string::npos;
}

napi_value Reply(napi_env env, char* json) {
  const char* text = json ? json : R"({"ok":false,"error":"Engine did not reply"})";
  napi_value result = nullptr;
  napi_create_string_utf8(env, text, NAPI_AUTO_LENGTH, &result);
#ifdef CROSS_PROBE_ENGINE
  if (json) pc_engine_string_free(json);
#endif
  return result;
}

bool CallVoidHandler(napi_env env, napi_ref ref) {
  if (!env || !ref) return false;
  napi_value handler = nullptr;
  if (napi_get_reference_value(env, ref, &handler) != napi_ok || !handler) return false;
  napi_value result = nullptr;
  return napi_call_function(env, nullptr, handler, 0, nullptr, &result) == napi_ok;
}

bool CallStringHandler(napi_env env, napi_ref ref, const char* text) {
  if (!env || !ref || !text) return false;
  napi_value handler = nullptr;
  if (napi_get_reference_value(env, ref, &handler) != napi_ok || !handler) return false;
  napi_value arg = nullptr;
  if (napi_create_string_utf8(env, text, NAPI_AUTO_LENGTH, &arg) != napi_ok) return false;
  napi_value result = nullptr;
  return napi_call_function(env, nullptr, handler, 1, &arg, &result) == napi_ok;
}

napi_value RegisterOpenPhotoHandler(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok) return nullptr;
  if (g_openPhotoHandler) {
    napi_delete_reference(env, g_openPhotoHandler);
    g_openPhotoHandler = nullptr;
  }
  napi_valuetype type = napi_undefined;
  if (argc > 0 && napi_typeof(env, args[0], &type) == napi_ok && type == napi_function) {
    napi_create_reference(env, args[0], 1, &g_openPhotoHandler);
  }
  return nullptr;
}

napi_value RegisterOpenFileHandler(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok) return nullptr;
  if (g_openFileHandler) {
    napi_delete_reference(env, g_openFileHandler);
    g_openFileHandler = nullptr;
  }
  napi_valuetype type = napi_undefined;
  if (argc > 0 && napi_typeof(env, args[0], &type) == napi_ok && type == napi_function) {
    napi_create_reference(env, args[0], 1, &g_openFileHandler);
  }
  return nullptr;
}

napi_value RegisterHistoryHandlers(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr, nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok) return nullptr;
  napi_ref* slots[] = {&g_refreshHistoryHandler, &g_jumpHistoryHandler};
  for (size_t i = 0; i < 2; ++i) {
    if (slots[i]) {
      napi_delete_reference(env, *slots[i]);
      *slots[i] = nullptr;
    }
    if (i < argc) {
      napi_valuetype type = napi_undefined;
      if (napi_typeof(env, args[i], &type) == napi_ok && type == napi_function) {
        napi_create_reference(env, args[i], 1, slots[i]);
      }
    }
  }
  return nullptr;
}

napi_value RegisterFilterHandlers(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr, nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok) return nullptr;
  napi_ref* slots[] = {&g_loadFiltersHandler, &g_applyFilterHandler};
  for (size_t i = 0; i < 2; ++i) {
    if (*slots[i]) {
      napi_delete_reference(env, *slots[i]);
      *slots[i] = nullptr;
    }
    if (i < argc) {
      napi_valuetype type = napi_undefined;
      if (napi_typeof(env, args[i], &type) == napi_ok && type == napi_function) {
        napi_create_reference(env, args[i], 1, slots[i]);
      }
    }
  }
  return nullptr;
}

#ifdef CROSS_PROBE_ENGINE
// The real engine session. Its document is a process-wide singleton, which is
// fine for the single-canvas slice. All calls stay on the ArkUI UI thread,
// matching editor_surface.cpp's contract.
bool g_engineAttached = false;
bool g_engineSession = false;
uint64_t g_engineW = 0;
uint64_t g_engineH = 0;
int32_t g_attachResult = 99;
int32_t g_createResult = 99;
int32_t g_clearResult = 99;
int32_t g_presentResult = 99;
uint32_t g_lastClearMicros = 0;   // engine clear+present wall time
uint32_t g_paintCalls = 0;
#endif

// Palette mirrors the ArkTS probe colors so the screenshot is comparable with
// the earlier "background color" slice. Each entry is packed 0xAARRGGBB.
constexpr uint32_t kPalette[] = {
    0xff1a73e8,  // blue
    0xff34a853,  // green
    0xfffbbc05,  // yellow
    0xffea4335,  // red
};
constexpr size_t kPaletteCount = sizeof(kPalette) / sizeof(kPalette[0]);

void OnSurfaceCreated(OH_NativeXComponent* component, void* window) {
  uint64_t width = 0;
  uint64_t height = 0;
  OH_NativeXComponent_GetXComponentSize(component, window, &width, &height);
  std::lock_guard<std::mutex> lock(g_canvas.mutex);
  g_canvas.window = static_cast<OHNativeWindow*>(window);
  g_canvas.width = static_cast<uint32_t>(width);
  g_canvas.height = static_cast<uint32_t>(height);
#ifdef CROSS_PROBE_ENGINE
  if (width == 0 || height == 0 ||
      (g_engineAttached && width == g_engineW && height == g_engineH)) return;
  g_attachResult = pc_engine_attach(window, static_cast<uint32_t>(width),
                                    static_cast<uint32_t>(height));
  g_engineAttached = g_attachResult == 0;
  g_engineW = width;
  g_engineH = height;
  if (!g_engineAttached) return;
  if (!g_engineSession) {
    g_createResult = pc_engine_create(1024, 768);
    g_engineSession = g_createResult == 0;
  }
  if (g_engineSession) g_presentResult = pc_engine_present();
#endif
}

void OnSurfaceChanged(OH_NativeXComponent* component, void* window) {
  OnSurfaceCreated(component, window);
}

void OnSurfaceDestroyed(OH_NativeXComponent*, void*) {
  std::lock_guard<std::mutex> lock(g_canvas.mutex);
#ifdef CROSS_PROBE_ENGINE
  if (g_engineAttached) pc_engine_detach();
  g_engineAttached = false;
#endif
  g_canvas.window = nullptr;
  g_canvas.width = 0;
  g_canvas.height = 0;
}

void OnTouch(OH_NativeXComponent*, void*) {}

// Fill the native window with real pixels. `revision` selects a palette color;
// a diagonal band drawn in a lighter tint makes it unmistakable that these are
// buffer pixels and not an ArkUI backgroundColor shortcut.
int32_t PaintPixels(int revision) {
  std::lock_guard<std::mutex> lock(g_canvas.mutex);
  if (!g_canvas.window) return -1;

#ifdef CROSS_PROBE_ENGINE
  // Drive the REAL engine: clear() paints the surface through the engine's
  // wgpu/GLES path, then present() publishes it. This is the same code path
  // PhotoCraft's native ArkUI host uses; CrossSwift only owns the UI tree and
  // the XComponent placement, it does not touch pixels.
  {
    if (!g_engineSession) return -5;
    // Strong, unmistakable colors: rev%3 = 0 red, 1 green, 2 blue.
    const int phase = ((revision % 3) + 3) % 3;
    const float er = phase == 0 ? 0.9f : 0.1f;
    const float eg = phase == 1 ? 0.9f : 0.1f;
    const float eb = phase == 2 ? 0.9f : 0.1f;
    // pc_engine_clear already submits and presents one frame. A second
    // pc_engine_present() requires an active document, which this engine-only
    // slice has not created, so avoid it here.
    const auto start = std::chrono::steady_clock::now();
    g_clearResult = pc_engine_clear(er, eg, eb);
    const auto end = std::chrono::steady_clock::now();
    g_lastClearMicros = static_cast<uint32_t>(
        std::chrono::duration_cast<std::chrono::microseconds>(end - start).count());
    ++g_paintCalls;
    return g_clearResult == 0 ? 0 : -6;
  }
#endif

  OHNativeWindowBuffer* buffer = nullptr;
  int fenceFd = -1;
  if (OH_NativeWindow_NativeWindowRequestBuffer(g_canvas.window, &buffer, &fenceFd) != 0) {
    return -2;
  }
  OH_NativeBuffer* nativeBuffer = nullptr;
  if (OH_NativeBuffer_FromNativeWindowBuffer(buffer, &nativeBuffer) != 0 || !nativeBuffer) {
    OH_NativeWindow_NativeWindowFlushBuffer(g_canvas.window, buffer, fenceFd, Region{nullptr, 0});
    return -3;
  }
  void* addr = nullptr;
  OH_NativeBuffer_Config config{};
  if (OH_NativeBuffer_MapAndGetConfig(nativeBuffer, &addr, &config) != 0 || !addr) {
    OH_NativeBuffer_Unmap(nativeBuffer);
    OH_NativeWindow_NativeWindowFlushBuffer(g_canvas.window, buffer, fenceFd, Region{nullptr, 0});
    return -4;
  }

  const uint32_t base = kPalette[static_cast<size_t>(revision) % kPaletteCount];
  const uint8_t b = static_cast<uint8_t>(base & 0xff);
  const uint8_t g = static_cast<uint8_t>((base >> 8) & 0xff);
  const uint8_t r = static_cast<uint8_t>((base >> 16) & 0xff);
  const uint8_t a = static_cast<uint8_t>((base >> 24) & 0xff);

  const int32_t w = config.width;
  const int32_t h = config.height;
  const int32_t stride = config.stride;
  for (int32_t y = 0; y < h; ++y) {
    auto* row = reinterpret_cast<uint8_t*>(static_cast<char*>(addr) + static_cast<long>(y) * stride);
    for (int32_t x = 0; x < w; ++x) {
      // A diagonal stripe: byte-distance from x-y modulo the width.
      const bool stripe = ((x - y + w * 2) % (w / 4 + 1)) < 6;
      const uint8_t boost = stripe ? 60 : 0;
      // The OHOS surface is RGBA8888 in memory (low byte = R), so pack R,G,B,A.
      const uint32_t index = static_cast<uint32_t>(x) * 4;
      row[index + 0] = static_cast<uint8_t>(r > 195 ? 255 : r + boost);  // R
      row[index + 1] = static_cast<uint8_t>(g > 195 ? 255 : g + boost);  // G
      row[index + 2] = static_cast<uint8_t>(b > 195 ? 255 : b + boost);  // B
      row[index + 3] = a;                                                // A
    }
  }

  OH_NativeBuffer_Unmap(nativeBuffer);
  OH_NativeWindow_NativeWindowFlushBuffer(g_canvas.window, buffer, fenceFd, Region{nullptr, 0});
  g_canvas.revision = revision;
  return 0;
}

napi_value Paint(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 1) {
    return nullptr;
  }
  int32_t revision = 0;
  napi_get_value_int32(env, args[0], &revision);
  const int32_t status = PaintPixels(revision);
  napi_value result;
  napi_create_int32(env, status, &result);
  return result;
}

#ifdef CROSS_PROBE_ENGINE
napi_value EngineImport(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 1) {
    return nullptr;
  }
  size_t length = 0;
  if (napi_get_value_string_utf8(env, args[0], nullptr, 0, &length) != napi_ok || length == 0) {
    napi_value rc;
    napi_create_int32(env, -1, &rc);
    return rc;
  }
  std::string path(length + 1, '\0');
  napi_get_value_string_utf8(env, args[0], path.data(), path.size(), &length);
  path.resize(length);
  const int32_t result = pc_engine_import_path(path.c_str()) == 0
                             ? (pc_engine_present() == 0 ? 0 : -3)
                             : -2;
  napi_value rc;
  napi_create_int32(env, result, &rc);
  return rc;
}

napi_value EngineImportFd(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 1) {
    return Int(env, -1);
  }
  int32_t fd = -1;
  if (napi_get_value_int32(env, args[0], &fd) != napi_ok || fd < 0) return Int(env, -1);
  // The engine duplicates the fd; ArkTS keeps ownership and closes it after
  // this call. Import activates a document, so present is safe here (unlike
  // the document-less clear slice, which must not call present again).
  if (pc_engine_import_fd(fd) != 0) return Int(env, -2);
  return Int(env, pc_engine_present() == 0 ? 0 : -3);
}

napi_value EngineHistory(napi_env env, napi_callback_info) {
  return Reply(env, pc_engine_history());
}

napi_value EngineExecute(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr, nullptr};
  std::string command;
  std::string params;
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 2 ||
      !ReadString(env, args[0], command) || !ReadString(env, args[1], params)) {
    return Reply(env, nullptr);
  }
  return Reply(env, pc_engine_execute(command.c_str(), params.c_str()));
}

napi_value EnginePresent(napi_env env, napi_callback_info) {
  return Int(env, pc_engine_present());
}

// Packs the four engine call results into one int for diagnosis:
//   byte3 = attach, byte2 = create, byte1 = clear, byte0 = present.
// A byte of 0 means success; nonzero is the raw negative/positive result.
napi_value EngineDiag(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_canvas.mutex);
  const int32_t code = ((g_attachResult & 0xff) << 24) |
                       ((g_createResult & 0xff) << 16) |
                       ((g_clearResult & 0xff) << 8) |
                       (g_presentResult & 0xff);
  napi_value rc;
  napi_create_int32(env, code, &rc);
  return rc;
}
#else
// Stubs so the ArkTS slice compiles identically in the plain (engine-free)
// build. -9 means "engine not linked into this probe build".
napi_value EngineImport(napi_env env, napi_callback_info) {
  napi_value rc;
  napi_create_int32(env, -9, &rc);
  return rc;
}
napi_value EngineImportFd(napi_env env, napi_callback_info) {
  napi_value rc;
  napi_create_int32(env, -9, &rc);
  return rc;
}
napi_value EngineDiag(napi_env env, napi_callback_info) {
  napi_value rc;
  napi_create_int32(env, 0, &rc);
  return rc;
}
napi_value EngineHistory(napi_env env, napi_callback_info) {
  return Reply(env, nullptr);
}
napi_value EngineExecute(napi_env env, napi_callback_info) {
  return Reply(env, nullptr);
}
napi_value EnginePresent(napi_env env, napi_callback_info) { return Int(env, -9); }
#endif

napi_value UpdateHistory(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  std::string text;
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 1 ||
      !ReadString(env, args[0], text)) {
    return nullptr;
  }
  if (swift_update_history) swift_update_history(text.c_str());
  return nullptr;
}

napi_value UpdateFilters(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  std::string text;
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 1 ||
      !ReadString(env, args[0], text)) {
    return nullptr;
  }
  if (swift_update_filters) swift_update_filters(text.c_str());
  return nullptr;
}

napi_value EnginePerf(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_canvas.mutex);
#ifdef CROSS_PROBE_ENGINE
  // Encodes last clear+present time (microseconds, capped) in the low 24 bits
  // and the paint-call count in the high byte.
  const uint32_t micros = g_lastClearMicros > 0x00ffffffu ? 0x00ffffffu : g_lastClearMicros;
  const int32_t code = static_cast<int32_t>(micros | (g_paintCalls << 24));
  napi_value rc;
  napi_create_int32(env, code, &rc);
  return rc;
#else
  napi_value rc;
  napi_create_int32(env, -1, &rc);
  return rc;
#endif
}

napi_value CanvasReady(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_canvas.mutex);
#ifdef CROSS_PROBE_ENGINE
  const bool ready = g_canvas.window != nullptr && g_engineSession;
#else
  const bool ready = g_canvas.window != nullptr;
#endif
  napi_value result;
  napi_get_boolean(env, ready, &result);
  return result;
}

void RegisterCanvasCallbacks(napi_env env, napi_value exports) {
  napi_value instance = nullptr;
  OH_NativeXComponent* component = nullptr;
  if (napi_get_named_property(env, exports, OH_NATIVE_XCOMPONENT_OBJ, &instance) == napi_ok &&
      napi_unwrap(env, instance, reinterpret_cast<void**>(&component)) == napi_ok && component) {
    static OH_NativeXComponent_Callback callbacks = {
        OnSurfaceCreated, OnSurfaceChanged, OnSurfaceDestroyed, OnTouch};
    OH_NativeXComponent_RegisterCallback(component, &callbacks);
  }
}

}  // namespace

// Called from the SwiftUI view (via @_silgen_name). Keep it outside the
// anonymous namespace so Probe.o can resolve the symbol at link time.
extern "C" void arkts_platform_open_photo() {
  if (!g_napiEnv || !g_openPhotoHandler) return;
  napi_value handler = nullptr;
  if (napi_get_reference_value(g_napiEnv, g_openPhotoHandler, &handler) != napi_ok || !handler) return;
  napi_value result = nullptr;
  napi_call_function(g_napiEnv, nullptr, handler, 0, nullptr, &result);
}

extern "C" void arkts_platform_open_file() {
  if (!g_napiEnv || !g_openFileHandler) return;
  napi_value handler = nullptr;
  if (napi_get_reference_value(g_napiEnv, g_openFileHandler, &handler) != napi_ok || !handler) return;
  napi_value result = nullptr;
  napi_call_function(g_napiEnv, nullptr, handler, 0, nullptr, &result);
}

extern "C" void arkts_platform_refresh_history() {
  if (!g_napiEnv || !g_refreshHistoryHandler) return;
  napi_value handler = nullptr;
  if (napi_get_reference_value(g_napiEnv, g_refreshHistoryHandler, &handler) != napi_ok || !handler) return;
  napi_value result = nullptr;
  napi_call_function(g_napiEnv, nullptr, handler, 0, nullptr, &result);
}

extern "C" void arkts_platform_jump_history(int32_t index) {
  if (!g_napiEnv || !g_jumpHistoryHandler) return;
  napi_value handler = nullptr;
  if (napi_get_reference_value(g_napiEnv, g_jumpHistoryHandler, &handler) != napi_ok || !handler) return;
  napi_value arg = nullptr;
  napi_create_int32(g_napiEnv, index, &arg);
  napi_value result = nullptr;
  napi_call_function(g_napiEnv, nullptr, handler, 1, &arg, &result);
}

extern "C" void arkts_platform_load_filters() {
  CallVoidHandler(g_napiEnv, g_loadFiltersHandler);
}

extern "C" void arkts_platform_apply_filter(const char* id) {
  CallStringHandler(g_napiEnv, g_applyFilterHandler, id);
}

void RegisterCanvasSliceApi(napi_env env, napi_value exports) {
  g_napiEnv = env;
  napi_property_descriptor methods[] = {
      {"canvasPaint", nullptr, Paint, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"canvasReady", nullptr, CanvasReady, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"setOpenPhotoHandler", nullptr, RegisterOpenPhotoHandler, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"setOpenFileHandler", nullptr, RegisterOpenFileHandler, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"setHistoryHandlers", nullptr, RegisterHistoryHandlers, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"swiftUpdateHistory", nullptr, UpdateHistory, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"setFilterHandlers", nullptr, RegisterFilterHandlers, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"swiftUpdateFilters", nullptr, UpdateFilters, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"engineImport", nullptr, EngineImport, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"engineImportFd", nullptr, EngineImportFd, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"engineHistory", nullptr, EngineHistory, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"engineExecute", nullptr, EngineExecute, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"enginePresent", nullptr, EnginePresent, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"engineDiag", nullptr, EngineDiag, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"enginePerf", nullptr, EnginePerf, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods);
#ifdef CROSS_PROBE_ENGINE
  // Fail loudly on an ABI mismatch instead of presenting garbage.
  if (pc_engine_abi_version() != 2u) {
    napi_throw_error(env, nullptr, "PhotoCraft engine ABI version mismatch (expected 2)");
    return;
  }
#endif
  RegisterCanvasCallbacks(env, exports);
}
