#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <spawn.h>
#include <string>
#include <sys/stat.h>
#include <napi/native_api.h>

extern "C" {

// Weak hidden symbols for Swift's musl static runtime archives when linked
// into an OpenHarmony NDK shared library.
static char g_swift_arkui_process_name[] = "swiftarkui";
__attribute__((weak, visibility("hidden"))) char* program_invocation_short_name =
    g_swift_arkui_process_name;

__attribute__((weak, visibility("hidden"))) int posix_spawn_file_actions_addchdir_np(
    posix_spawn_file_actions_t*, const char*) {
  return ENOTSUP;
}

using SwiftArkUIBatchCallback = void (*)(void* context, const char* batchJson);
using SwiftArkUIRefreshCallback = void (*)(void* context);

// Implemented by the SwiftArkUI application module to register its root view.
void swift_arkui_app_bootstrap(void);

// Implemented in HarmonyHost.swift.
char* swift_arkui_get_schema_json(void);
char* swift_arkui_mount(
    const char* hostSchemaJson,
    void* context,
    SwiftArkUIBatchCallback onBatch);
void swift_arkui_set_refresh_callback(
    void* context,
    SwiftArkUIRefreshCallback onRefresh);
void swift_arkui_set_dismiss_keyboard_callback(
    void* context,
    SwiftArkUIRefreshCallback onDismiss);
int32_t swift_arkui_on_keyboard_height_change(
    double heightVp,
    double viewportWidthVp,
    double viewportHeightVp);
int32_t swift_arkui_render_if_needed(void);
int32_t swift_arkui_dispatch_event(const char* eventJson);
int32_t swift_arkui_begin_new_epoch(void);
void swift_arkui_configure_resources(const char* directory, const char* language);
void swift_arkui_unmount(void);
void swift_arkui_free_string(char* ptr);

}  // extern "C"

namespace {

struct BatchSlot {
  napi_env env = nullptr;
  napi_ref callback = nullptr;
  napi_ref dismissKeyboardCallback = nullptr;
  napi_threadsafe_function refreshTsfn = nullptr;
  napi_threadsafe_function dismissTsfn = nullptr;
  std::atomic<bool> refreshPending{false};
};

BatchSlot* g_slot = nullptr;
bool g_bootstrapped = false;
bool g_cleanupRegistered = false;

void ClearPendingException(napi_env env) {
  bool pending = false;
  if (napi_is_exception_pending(env, &pending) == napi_ok && pending) {
    napi_value exc = nullptr;
    napi_get_and_clear_last_exception(env, &exc);
  }
}

void OnRefreshFinalize(napi_env, void* finalizeData, void*) {
  auto* slot = static_cast<BatchSlot*>(finalizeData);
  delete slot;
}

void OnRefreshOnJsThread(napi_env env, napi_value, void* context, void*) {
  auto* slot = static_cast<BatchSlot*>(context);
  if (slot == nullptr) return;
  slot->refreshPending.store(false, std::memory_order_release);
  if (env == nullptr || slot != g_slot) return;
  swift_arkui_render_if_needed();
}

void OnSwiftRefreshRequested(void* context) {
  auto* slot = static_cast<BatchSlot*>(context);
  if (slot == nullptr || slot->refreshTsfn == nullptr) return;
  bool expected = false;
  if (slot->refreshPending.compare_exchange_strong(expected, true, std::memory_order_acq_rel)) {
    if (napi_call_threadsafe_function(slot->refreshTsfn, nullptr, napi_tsfn_nonblocking) != napi_ok) {
      slot->refreshPending.store(false, std::memory_order_release);
    }
  }
}

void OnDismissKeyboardOnJsThread(napi_env env, napi_value, void* context, void*) {
  auto* slot = static_cast<BatchSlot*>(context);
  if (env == nullptr || slot == nullptr || slot != g_slot || slot->dismissKeyboardCallback == nullptr) {
    return;
  }
  napi_handle_scope scope = nullptr;
  if (napi_open_handle_scope(env, &scope) != napi_ok) {
    return;
  }
  napi_value fn = nullptr;
  napi_value receiver = nullptr;
  if (napi_get_reference_value(env, slot->dismissKeyboardCallback, &fn) == napi_ok &&
      napi_get_undefined(env, &receiver) == napi_ok) {
    napi_call_function(env, receiver, fn, 0, nullptr, nullptr);
    ClearPendingException(env);
  }
  napi_close_handle_scope(env, scope);
}

void OnSwiftDismissKeyboardRequested(void* context) {
  auto* slot = static_cast<BatchSlot*>(context);
  if (slot == nullptr || slot->dismissTsfn == nullptr) return;
  napi_call_threadsafe_function(slot->dismissTsfn, nullptr, napi_tsfn_nonblocking);
}

void ReleaseSlot() {
  BatchSlot* slot = g_slot;
  g_slot = nullptr;
  swift_arkui_set_refresh_callback(nullptr, nullptr);
  swift_arkui_set_dismiss_keyboard_callback(nullptr, nullptr);
  swift_arkui_unmount();
  if (slot != nullptr) {
    if (slot->env != nullptr && slot->callback != nullptr) {
      napi_delete_reference(slot->env, slot->callback);
      slot->callback = nullptr;
    }
    if (slot->env != nullptr && slot->dismissKeyboardCallback != nullptr) {
      napi_delete_reference(slot->env, slot->dismissKeyboardCallback);
      slot->dismissKeyboardCallback = nullptr;
    }
    if (slot->dismissTsfn != nullptr) {
      napi_threadsafe_function dismissTsfn = slot->dismissTsfn;
      slot->dismissTsfn = nullptr;
      napi_release_threadsafe_function(dismissTsfn, napi_tsfn_abort);
    }
    if (slot->refreshTsfn != nullptr) {
      napi_threadsafe_function tsfn = slot->refreshTsfn;
      slot->refreshTsfn = nullptr;
      napi_release_threadsafe_function(tsfn, napi_tsfn_abort);
    } else {
      delete slot;
    }
  }
}

void CleanupHook(void*) {
  ReleaseSlot();
  g_cleanupRegistered = false;
}

void EnsureCleanupHook(napi_env env) {
  if (g_cleanupRegistered) return;
  if (napi_add_env_cleanup_hook(env, CleanupHook, nullptr) == napi_ok) {
    g_cleanupRegistered = true;
  }
}

bool ReadUtf8String(napi_env env, napi_value value, std::string& out) {
  size_t length = 0;
  if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) {
    return false;
  }
  out.resize(length);
  size_t copied = 0;
  if (napi_get_value_string_utf8(env, value, out.data(), length + 1, &copied) != napi_ok) {
    return false;
  }
  out.resize(copied);
  return true;
}

void OnSwiftBatch(void* context, const char* batchJson) {
  auto* slot = static_cast<BatchSlot*>(context);
  if (slot == nullptr || slot->env == nullptr || slot->callback == nullptr || batchJson == nullptr) {
    return;
  }
  napi_handle_scope scope = nullptr;
  if (napi_open_handle_scope(slot->env, &scope) != napi_ok) {
    return;
  }
  napi_value fn = nullptr;
  napi_value receiver = nullptr;
  napi_value arg = nullptr;
  if (napi_get_reference_value(slot->env, slot->callback, &fn) == napi_ok &&
      napi_get_undefined(slot->env, &receiver) == napi_ok &&
      napi_create_string_utf8(slot->env, batchJson, NAPI_AUTO_LENGTH, &arg) == napi_ok) {
    napi_call_function(slot->env, receiver, fn, 1, &arg, nullptr);
    ClearPendingException(slot->env);
  }
  napi_close_handle_scope(slot->env, scope);
}

napi_value NapiGetSwiftSchemaJson(napi_env env, napi_callback_info) {
  char* raw = swift_arkui_get_schema_json();
  napi_value result = nullptr;
  if (raw != nullptr) {
    napi_create_string_utf8(env, raw, NAPI_AUTO_LENGTH, &result);
    swift_arkui_free_string(raw);
  } else {
    napi_create_string_utf8(env, "", 0, &result);
  }
  return result;
}

napi_value NapiMount(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value argv[2] = {nullptr, nullptr};
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) != napi_ok || argc < 2) {
    napi_value err = nullptr;
    napi_create_string_utf8(env, "mount expects (hostSchemaJson, onBatch)", NAPI_AUTO_LENGTH, &err);
    return err;
  }

  std::string hostSchemaJson;
  if (!ReadUtf8String(env, argv[0], hostSchemaJson)) {
    napi_value err = nullptr;
    napi_create_string_utf8(env, "mount: invalid hostSchemaJson", NAPI_AUTO_LENGTH, &err);
    return err;
  }

  napi_valuetype cbType = napi_undefined;
  if (napi_typeof(env, argv[1], &cbType) != napi_ok || cbType != napi_function) {
    napi_value err = nullptr;
    napi_create_string_utf8(env, "mount: second argument must be a function", NAPI_AUTO_LENGTH, &err);
    return err;
  }

  EnsureCleanupHook(env);
  ReleaseSlot();

  if (!g_bootstrapped) {
    swift_arkui_app_bootstrap();
    g_bootstrapped = true;
  }

  auto* slot = new BatchSlot();
  slot->env = env;
  if (napi_create_reference(env, argv[1], 1, &slot->callback) != napi_ok) {
    delete slot;
    napi_value err = nullptr;
    napi_create_string_utf8(env, "mount: failed to retain callback", NAPI_AUTO_LENGTH, &err);
    return err;
  }

  napi_value workName = nullptr;
  if (napi_create_string_utf8(env, "SwiftArkUIRefresh", NAPI_AUTO_LENGTH, &workName) == napi_ok) {
    napi_create_threadsafe_function(
        env,
        nullptr,
        nullptr,
        workName,
        0,
        1,
        slot,
        OnRefreshFinalize,
        slot,
        OnRefreshOnJsThread,
        &slot->refreshTsfn);
  }

  g_slot = slot;
  if (slot->refreshTsfn != nullptr) {
    swift_arkui_set_refresh_callback(slot, OnSwiftRefreshRequested);
  }

  char* error = swift_arkui_mount(hostSchemaJson.c_str(), g_slot, OnSwiftBatch);
  napi_value result = nullptr;
  if (error != nullptr) {
    napi_create_string_utf8(env, error, NAPI_AUTO_LENGTH, &result);
    swift_arkui_free_string(error);
    ReleaseSlot();
  } else {
    napi_create_string_utf8(env, "", 0, &result);
  }
  return result;
}

napi_value NapiDispatchEvent(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1] = {nullptr};
  int32_t status = -1;
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) == napi_ok && argc >= 1) {
    std::string eventJson;
    if (ReadUtf8String(env, argv[0], eventJson)) {
      status = swift_arkui_dispatch_event(eventJson.c_str());
    }
  }
  napi_value result = nullptr;
  napi_create_int32(env, status, &result);
  return result;
}

napi_value NapiBeginNewEpoch(napi_env env, napi_callback_info) {
  int32_t status = swift_arkui_begin_new_epoch();
  napi_value result = nullptr;
  napi_create_int32(env, status, &result);
  return result;
}

napi_value NapiConfigureResources(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value argv[2] = {nullptr, nullptr};
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) != napi_ok || argc < 2) {
    napi_throw_type_error(env, nullptr, "Expected resource directory and language strings");
    return nullptr;
  }
  std::string dir;
  std::string lang;
  if (!ReadUtf8String(env, argv[0], dir) || !ReadUtf8String(env, argv[1], lang)) {
    napi_throw_type_error(env, nullptr, "Expected UTF-8 strings for configureResources");
    return nullptr;
  }
  std::string resDir = dir;
  while (resDir.size() > 1 && resDir.back() == '/') resDir.pop_back();
  if (!resDir.empty() && resDir[0] == '/') {
    std::string contentsDir = resDir + "/Contents";
    mkdir(contentsDir.c_str(), 0755);
    std::string fakeExe = resDir + "/swiftarkui";
    struct stat st{};
    if (stat(fakeExe.c_str(), &st) != 0) {
      std::ofstream marker(fakeExe, std::ios::binary | std::ios::trunc);
    }
    std::string infoPlistDst = contentsDir + "/Info.plist";
    std::string infoPlistRes = contentsDir + "/Resources/Info.plist";
    std::string infoPlistRoot = resDir + "/Info.plist";
    if (stat(infoPlistDst.c_str(), &st) != 0) {
      std::string srcPath;
      if (stat(infoPlistRes.c_str(), &st) == 0) srcPath = infoPlistRes;
      else if (stat(infoPlistRoot.c_str(), &st) == 0) srcPath = infoPlistRoot;
      if (!srcPath.empty()) {
        std::ifstream src(srcPath, std::ios::binary);
        std::ofstream dst(infoPlistDst, std::ios::binary | std::ios::trunc);
        if (src && dst) dst << src.rdbuf();
      }
    }
    setenv("CFProcessPath", fakeExe.c_str(), 1);
    setenv("CROSS_SWIFTUI_RESOURCES_DIR", resDir.c_str(), 1);
  }
  if (!lang.empty()) {
    setenv("CROSSSWIFT_PREFERRED_LANGUAGE", lang.c_str(), 1);
  }
  swift_arkui_configure_resources(resDir.c_str(), lang.c_str());
  napi_value result = nullptr;
  napi_get_undefined(env, &result);
  return result;
}

napi_value NapiUnmount(napi_env env, napi_callback_info) {
  ReleaseSlot();
  napi_value result = nullptr;
  napi_get_undefined(env, &result);
  return result;
}

napi_value NapiOnKeyboardHeightChange(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value argv[3] = {nullptr, nullptr, nullptr};
  int32_t status = 0;
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) == napi_ok && argc >= 1) {
    double heightVp = 0.0;
    double viewportWidthVp = 0.0;
    double viewportHeightVp = 0.0;
    if (napi_get_value_double(env, argv[0], &heightVp) == napi_ok) {
      if (argc >= 2) napi_get_value_double(env, argv[1], &viewportWidthVp);
      if (argc >= 3) napi_get_value_double(env, argv[2], &viewportHeightVp);
      status = swift_arkui_on_keyboard_height_change(heightVp, viewportWidthVp, viewportHeightVp);
    }
  }
  napi_value result = nullptr;
  napi_create_int32(env, status, &result);
  return result;
}

napi_value NapiSetDismissKeyboardCallback(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr) == napi_ok && g_slot != nullptr) {
    if (g_slot->dismissKeyboardCallback != nullptr) {
      napi_delete_reference(env, g_slot->dismissKeyboardCallback);
      g_slot->dismissKeyboardCallback = nullptr;
    }
    if (g_slot->dismissTsfn != nullptr) {
      napi_release_threadsafe_function(g_slot->dismissTsfn, napi_tsfn_abort);
      g_slot->dismissTsfn = nullptr;
    }
    swift_arkui_set_dismiss_keyboard_callback(nullptr, nullptr);
    napi_valuetype cbType = napi_undefined;
    if (argc >= 1 && napi_typeof(env, argv[0], &cbType) == napi_ok && cbType == napi_function) {
      if (napi_create_reference(env, argv[0], 1, &g_slot->dismissKeyboardCallback) == napi_ok) {
        napi_value workName = nullptr;
        if (napi_create_string_utf8(env, "SwiftArkUIDismissKeyboard", NAPI_AUTO_LENGTH, &workName) == napi_ok) {
          if (napi_create_threadsafe_function(
                  env, nullptr, nullptr, workName, 0, 1,
                  nullptr, nullptr, g_slot, OnDismissKeyboardOnJsThread, &g_slot->dismissTsfn) == napi_ok) {
            swift_arkui_set_dismiss_keyboard_callback(g_slot, OnSwiftDismissKeyboardRequested);
          }
        }
      }
    }
  }
  napi_value result = nullptr;
  napi_get_undefined(env, &result);
  return result;
}

napi_value InitModule(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"configureResources", nullptr, NapiConfigureResources, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"getSwiftSchemaJson", nullptr, NapiGetSwiftSchemaJson, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"mount", nullptr, NapiMount, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"dispatchEvent", nullptr, NapiDispatchEvent, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"beginNewEpoch", nullptr, NapiBeginNewEpoch, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"unmount", nullptr, NapiUnmount, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"onKeyboardHeightChange", nullptr, NapiOnKeyboardHeightChange, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"setDismissKeyboardCallback", nullptr, NapiSetDismissKeyboardCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}

napi_module g_swiftArkUIModule = {
    1,
    0,
    nullptr,
    InitModule,
    "swiftarkui",
    nullptr,
    {0},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterSwiftArkUIModule(void) {
  napi_module_register(&g_swiftArkUIModule);
}
