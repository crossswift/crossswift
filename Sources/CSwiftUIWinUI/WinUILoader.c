#include "SwiftUIWinUI.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>

typedef int32_t (*fn_bootstrap)(void);
typedef void (*fn_shutdown)(void);
typedef const char *(*fn_last_error)(void);
typedef SuiWinUIHost *(*fn_host_create)(void *, const SuiWinUICallbacks *, void *);
typedef void (*fn_host_destroy)(SuiWinUIHost *);
typedef void (*fn_host_resize)(SuiWinUIHost *, int32_t, int32_t);
typedef void (*fn_host_set_root)(SuiWinUIHost *, uint32_t);
typedef void (*fn_host_set_theme)(SuiWinUIHost *, int32_t);
typedef void (*fn_host_set_background)(SuiWinUIHost *, int32_t, uint32_t);
typedef void (*fn_host_set_content_layout)(SuiWinUIHost *, double, double, double, double);
typedef void (*fn_host_focus_primary_input)(SuiWinUIHost *);
typedef void (*fn_node_create)(SuiWinUIHost *, uint32_t, uint8_t);
typedef void (*fn_node_remove)(SuiWinUIHost *, uint32_t);
typedef void (*fn_node_insert)(SuiWinUIHost *, uint32_t, uint32_t, int32_t);
typedef void (*fn_node_move)(SuiWinUIHost *, uint32_t, uint32_t, int32_t);
typedef void (*fn_node_apply_props)(SuiWinUIHost *, uint32_t, uint64_t, const SuiWinUINodeProps *);
typedef void (*fn_virtual_list_scroll_to)(SuiWinUIHost *, uint32_t, int32_t);
typedef void (*fn_scroll_to_offset)(SuiWinUIHost *, uint32_t, double, double, int32_t);
typedef void (*fn_host_commit)(SuiWinUIHost *);

static HMODULE g_module = NULL;
static int g_load_attempted = 0;
static char g_loader_error[512] = "";

static fn_bootstrap p_bootstrap = NULL;
static fn_shutdown p_shutdown = NULL;
static fn_last_error p_last_error = NULL;
static fn_host_create p_host_create = NULL;
static fn_host_destroy p_host_destroy = NULL;
static fn_host_resize p_host_resize = NULL;
static fn_host_set_root p_host_set_root = NULL;
static fn_host_set_theme p_host_set_theme = NULL;
static fn_host_set_background p_host_set_background = NULL;
static fn_host_set_content_layout p_host_set_content_layout = NULL;
static fn_host_focus_primary_input p_host_focus_primary_input = NULL;
static fn_node_create p_node_create = NULL;
static fn_node_remove p_node_remove = NULL;
static fn_node_insert p_node_insert = NULL;
static fn_node_move p_node_move = NULL;
static fn_node_apply_props p_node_apply_props = NULL;
static fn_virtual_list_scroll_to p_virtual_list_scroll_to = NULL;
static fn_scroll_to_offset p_scroll_to_offset = NULL;
static fn_host_commit p_host_commit = NULL;

static HMODULE try_load_dll_path(const wchar_t *path) {
  if (!path || !*path) return NULL;
  if (wcschr(path, L'\\') || wcschr(path, L'/')) {
    return LoadLibraryExW(path, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
  }
  return LoadLibraryW(path);
}

static HMODULE try_load_under_dir(const wchar_t *base_dir) {
  if (!base_dir || !*base_dir) return NULL;
  static const wchar_t *kSubpaths[] = {
      L"\\CrossSwiftUIWinUI.dll",
      L"\\build\\winui3-host\\Release\\CrossSwiftUIWinUI.dll",
      L"\\build\\winui3-host\\Debug\\CrossSwiftUIWinUI.dll",
      L"\\.build\\winui3-host\\Release\\CrossSwiftUIWinUI.dll",
  };
  wchar_t candidate[MAX_PATH * 2];
  for (size_t i = 0; i < sizeof(kSubpaths) / sizeof(kSubpaths[0]); ++i) {
    swprintf_s(candidate, MAX_PATH * 2, L"%s%s", base_dir, kSubpaths[i]);
    DWORD attr = GetFileAttributesW(candidate);
    if (attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY)) {
      HMODULE mod = try_load_dll_path(candidate);
      if (mod) return mod;
    }
  }
  return NULL;
}

static int ensure_loaded(void) {
  if (g_module) return 1;
  if (g_load_attempted) return 0;
  g_load_attempted = 1;

  wchar_t env_path[MAX_PATH * 2];
  DWORD env_len = GetEnvironmentVariableW(L"CROSS_SWIFTUI_WINUI_DLL", env_path, MAX_PATH * 2);
  if (env_len > 0 && env_len < MAX_PATH * 2) {
    g_module = try_load_dll_path(env_path);
  }

  if (!g_module) {
    wchar_t exe_dir[MAX_PATH * 2];
    DWORD len = GetModuleFileNameW(NULL, exe_dir, MAX_PATH * 2);
    if (len > 0 && len < MAX_PATH * 2) {
      for (int up = 0; up < 6 && !g_module; ++up) {
        wchar_t *slash = wcsrchr(exe_dir, L'\\');
        if (!slash) break;
        *slash = L'\0';
        g_module = try_load_under_dir(exe_dir);
      }
    }
  }

  if (!g_module) {
    wchar_t cwd[MAX_PATH * 2];
    DWORD cwd_len = GetCurrentDirectoryW(MAX_PATH * 2, cwd);
    if (cwd_len > 0 && cwd_len < MAX_PATH * 2) {
      g_module = try_load_under_dir(cwd);
    }
  }

  if (!g_module) {
    g_module = try_load_dll_path(L"CrossSwiftUIWinUI.dll");
  }

  if (!g_module) {
    snprintf(g_loader_error, sizeof(g_loader_error),
             "CrossSwiftUIWinUI.dll not found (err=%lu). Build Sources/WinUIHost or set CROSS_SWIFTUI_WINUI_DLL.",
             (unsigned long)GetLastError());
    return 0;
  }

  #define LOAD_SYM(var, name, type) \
    var = (type)GetProcAddress(g_module, name); \
    if (!var) { \
      snprintf(g_loader_error, sizeof(g_loader_error), "Missing export %s in CrossSwiftUIWinUI.dll", name); \
      FreeLibrary(g_module); \
      g_module = NULL; \
      return 0; \
    }

  LOAD_SYM(p_bootstrap, "winui_impl_bootstrap", fn_bootstrap);
  LOAD_SYM(p_shutdown, "winui_impl_shutdown", fn_shutdown);
  LOAD_SYM(p_last_error, "winui_impl_last_error", fn_last_error);
  LOAD_SYM(p_host_create, "winui_impl_host_create", fn_host_create);
  LOAD_SYM(p_host_destroy, "winui_impl_host_destroy", fn_host_destroy);
  LOAD_SYM(p_host_resize, "winui_impl_host_resize", fn_host_resize);
  LOAD_SYM(p_host_set_root, "winui_impl_host_set_root", fn_host_set_root);
  LOAD_SYM(p_host_set_theme, "winui_impl_host_set_theme", fn_host_set_theme);
  LOAD_SYM(p_host_set_background, "winui_impl_host_set_background", fn_host_set_background);
  LOAD_SYM(p_host_set_content_layout, "winui_impl_host_set_content_layout", fn_host_set_content_layout);
  LOAD_SYM(p_host_focus_primary_input, "winui_impl_host_focus_primary_input", fn_host_focus_primary_input);
  LOAD_SYM(p_node_create, "winui_impl_node_create", fn_node_create);
  LOAD_SYM(p_node_remove, "winui_impl_node_remove", fn_node_remove);
  LOAD_SYM(p_node_insert, "winui_impl_node_insert", fn_node_insert);
  LOAD_SYM(p_node_move, "winui_impl_node_move", fn_node_move);
  LOAD_SYM(p_node_apply_props, "winui_impl_node_apply_props", fn_node_apply_props);
  LOAD_SYM(p_virtual_list_scroll_to, "winui_impl_virtual_list_scroll_to", fn_virtual_list_scroll_to);
  LOAD_SYM(p_scroll_to_offset, "winui_impl_scroll_to_offset", fn_scroll_to_offset);
  LOAD_SYM(p_host_commit, "winui_impl_host_commit", fn_host_commit);

  #undef LOAD_SYM
  g_loader_error[0] = '\0';
  return 1;
}

int32_t sui_winui_is_available(void) {
  return ensure_loaded();
}

int32_t sui_winui_bootstrap(void) {
  if (!ensure_loaded()) return 0;
  return p_bootstrap();
}

void sui_winui_shutdown(void) {
  if (p_shutdown) p_shutdown();
}

const char *sui_winui_last_error(void) {
  if (p_last_error) {
    const char *err = p_last_error();
    if (err && *err) return err;
  }
  return g_loader_error;
}

SuiWinUIHost *sui_winui_host_create(
    void *hwnd,
    const SuiWinUICallbacks *callbacks,
    void *context) {
  if (!ensure_loaded()) return NULL;
  return p_host_create(hwnd, callbacks, context);
}

void sui_winui_host_destroy(SuiWinUIHost *host) {
  if (p_host_destroy && host) p_host_destroy(host);
}

void sui_winui_host_resize(SuiWinUIHost *host, int32_t width_px, int32_t height_px) {
  if (p_host_resize && host) p_host_resize(host, width_px, height_px);
}

void sui_winui_host_set_root(SuiWinUIHost *host, uint32_t root_node_id) {
  if (p_host_set_root && host) p_host_set_root(host, root_node_id);
}

void sui_winui_host_set_theme(SuiWinUIHost *host, int32_t is_dark) {
  if (p_host_set_theme && host) p_host_set_theme(host, is_dark);
}

void sui_winui_host_set_background(SuiWinUIHost *host, int32_t has_bg, uint32_t argb) {
  if (p_host_set_background && host) p_host_set_background(host, has_bg, argb);
}

void sui_winui_host_set_content_layout(
    SuiWinUIHost *host,
    double offset_x,
    double offset_y,
    double width,
    double height) {
  if (p_host_set_content_layout && host) {
    p_host_set_content_layout(host, offset_x, offset_y, width, height);
  }
}

void sui_winui_host_focus_primary_input(SuiWinUIHost *host) {
  if (p_host_focus_primary_input && host) {
    p_host_focus_primary_input(host);
  }
}

void sui_winui_node_create(SuiWinUIHost *host, uint32_t id, uint8_t kind) {
  if (p_node_create && host) p_node_create(host, id, kind);
}

void sui_winui_node_remove(SuiWinUIHost *host, uint32_t id) {
  if (p_node_remove && host) p_node_remove(host, id);
}

void sui_winui_node_insert(SuiWinUIHost *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  if (p_node_insert && host) p_node_insert(host, parent_id, child_id, index);
}

void sui_winui_node_move(SuiWinUIHost *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  if (p_node_move && host) p_node_move(host, parent_id, child_id, index);
}

void sui_winui_node_apply_props(
    SuiWinUIHost *host,
    uint32_t id,
    uint64_t changed_mask,
    const SuiWinUINodeProps *props) {
  if (p_node_apply_props && host && props) p_node_apply_props(host, id, changed_mask, props);
}

void sui_winui_virtual_list_scroll_to(SuiWinUIHost *host, uint32_t list_id, int32_t index) {
  if (p_virtual_list_scroll_to && host) p_virtual_list_scroll_to(host, list_id, index);
}

void sui_winui_scroll_to_offset(
    SuiWinUIHost *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated) {
  if (p_scroll_to_offset && host) p_scroll_to_offset(host, scroll_id, offset_x, offset_y, animated);
}

void sui_winui_host_commit(SuiWinUIHost *host) {
  if (p_host_commit && host) p_host_commit(host);
}

#else

int32_t sui_winui_is_available(void) { return 0; }
int32_t sui_winui_bootstrap(void) { return 0; }
void sui_winui_shutdown(void) {}
const char *sui_winui_last_error(void) { return "WinUI 3 host is Windows-only"; }
SuiWinUIHost *sui_winui_host_create(void *hwnd, const SuiWinUICallbacks *callbacks, void *context) {
  (void)hwnd; (void)callbacks; (void)context; return NULL;
}
void sui_winui_host_destroy(SuiWinUIHost *host) { (void)host; }
void sui_winui_host_resize(SuiWinUIHost *host, int32_t width_px, int32_t height_px) {
  (void)host; (void)width_px; (void)height_px;
}
void sui_winui_host_set_root(SuiWinUIHost *host, uint32_t root_node_id) { (void)host; (void)root_node_id; }
void sui_winui_host_set_theme(SuiWinUIHost *host, int32_t is_dark) { (void)host; (void)is_dark; }
void sui_winui_host_set_background(SuiWinUIHost *host, int32_t has_bg, uint32_t argb) {
  (void)host; (void)has_bg; (void)argb;
}
void sui_winui_host_set_content_layout(
    SuiWinUIHost *host,
    double offset_x,
    double offset_y,
    double width,
    double height) {
  (void)host; (void)offset_x; (void)offset_y; (void)width; (void)height;
}
void sui_winui_host_focus_primary_input(SuiWinUIHost *host) {
  (void)host;
}
void sui_winui_node_create(SuiWinUIHost *host, uint32_t id, uint8_t kind) { (void)host; (void)id; (void)kind; }
void sui_winui_node_remove(SuiWinUIHost *host, uint32_t id) { (void)host; (void)id; }
void sui_winui_node_insert(SuiWinUIHost *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  (void)host; (void)parent_id; (void)child_id; (void)index;
}
void sui_winui_node_move(SuiWinUIHost *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  (void)host; (void)parent_id; (void)child_id; (void)index;
}
void sui_winui_node_apply_props(SuiWinUIHost *host, uint32_t id, uint64_t changed_mask, const SuiWinUINodeProps *props) {
  (void)host; (void)id; (void)changed_mask; (void)props;
}
void sui_winui_virtual_list_scroll_to(SuiWinUIHost *host, uint32_t list_id, int32_t index) {
  (void)host; (void)list_id; (void)index;
}
void sui_winui_scroll_to_offset(
    SuiWinUIHost *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated) {
  (void)host; (void)scroll_id; (void)offset_x; (void)offset_y; (void)animated;
}
void sui_winui_host_commit(SuiWinUIHost *host) { (void)host; }

#endif
