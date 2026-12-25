#include <cerrno>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <spawn.h>
#include <string>
#include <napi/native_api.h>

extern "C" {

// Weak hidden symbols for Swift's musl static runtime archives when linked
// into an OpenHarmony NDK shared library.
static char g_swift_arkui_process_name[] = "swiftarkui.mvp";
__attribute__((weak, visibility("hidden"))) char* program_invocation_short_name =
    g_swift_arkui_process_name;

__attribute__((weak, visibility("hidden"))) int posix_spawn_file_actions_addchdir_np(
    posix_spawn_file_actions_t*, const char*) {
  return ENOTSUP;
}

using SwiftArkUIBatchCallback = void (*)(void* context, const char* batchJson);

// Implemented by the SwiftArkUI application module to register its root view.
void swift_arkui_app_bootstrap(void);

// Implemented in SwiftArkUIHarmonyHost.swift.
char* swift_arkui_get_schema_json(void);
char* swift_arkui_mount(
    const char* hostSchemaJson,
    void* context,
    SwiftArkUIBatchCallback onBatch);
int32_t swift_arkui_dispatch_event(const char* eventJson);
int32_t swift_arkui_begin_new_epoch(void);
void swift_arkui_unmount(void);
void swift_arkui_free_string(char* ptr);

}  // extern "C"

namespace {

struct BatchSlot {
  napi_env env = nullptr;
  napi_ref callback = nullptr;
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

void ReleaseSlot() {
  swift_arkui_unmount();
  if (g_slot != nullptr) {
    if (g_slot->env != nullptr && g_slot->callback != nullptr) {
      napi_delete_reference(g_slot->env, g_slot->callback);
    }
    delete g_slot;
    g_slot = nullptr;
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
  g_slot = slot;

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

napi_value NapiUnmount(napi_env env, napi_callback_info) {
  ReleaseSlot();
  napi_value result = nullptr;
  napi_get_undefined(env, &result);
  return result;
}

napi_value InitModule(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"getSwiftSchemaJson", nullptr, NapiGetSwiftSchemaJson, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"mount", nullptr, NapiMount, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"dispatchEvent", nullptr, NapiDispatchEvent, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"beginNewEpoch", nullptr, NapiBeginNewEpoch, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"unmount", nullptr, NapiUnmount, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}

napi_module g_swiftArkUIMVPModule = {
    1,
    0,
    nullptr,
    InitModule,
    "swiftarkuimvp",
    nullptr,
    {0},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterSwiftArkUIMVPModule(void) {
  napi_module_register(&g_swiftArkUIMVPModule);
}
