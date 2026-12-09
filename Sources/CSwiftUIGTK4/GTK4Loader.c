#define _GNU_SOURCE
#include "SwiftUIGTK4.h"

#ifdef __linux__

#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef int32_t (*fn_gtk4_bootstrap)(void);
typedef void (*fn_gtk4_shutdown)(void);
typedef const char *(*fn_gtk4_last_error)(void);
typedef void *(*fn_gtk4_host_create)(
    void *, const char *, int32_t, int32_t, int32_t, const SuiGTK4Callbacks *, void *);
typedef void (*fn_gtk4_host_destroy)(void *);
typedef void (*fn_gtk4_host_set_title)(void *, const char *);
typedef void (*fn_gtk4_host_resize)(void *, int32_t, int32_t);
typedef void (*fn_gtk4_host_show)(void *);
typedef void (*fn_gtk4_host_hide)(void *);
typedef void (*fn_gtk4_host_set_root)(void *, uint32_t);
typedef void (*fn_gtk4_host_set_theme)(void *, int32_t);
typedef void (*fn_gtk4_host_set_background)(void *, int32_t, uint32_t);
typedef void (*fn_gtk4_host_set_frameless)(void *, int32_t);
typedef void (*fn_gtk4_host_set_min_size)(void *, int32_t, int32_t);
typedef void (*fn_gtk4_host_minimize)(void *);
typedef void (*fn_gtk4_host_set_maximized)(void *, int32_t);
typedef void (*fn_gtk4_host_close)(void *);
typedef void (*fn_gtk4_host_start_dragging)(void *);
typedef void (*fn_gtk4_node_create)(void *, uint32_t, uint8_t);
typedef void (*fn_gtk4_node_remove)(void *, uint32_t);
typedef void (*fn_gtk4_node_insert)(void *, uint32_t, uint32_t, int32_t);
typedef void (*fn_gtk4_node_move)(void *, uint32_t, uint32_t, int32_t);
typedef void (*fn_gtk4_node_apply_props)(void *, uint32_t, uint64_t, const SuiGTK4NodeProps *);
typedef void (*fn_gtk4_virtual_list_scroll_to)(void *, uint32_t, int32_t);
typedef void (*fn_gtk4_scroll_to_offset)(void *, uint32_t, double, double, int32_t);
typedef void (*fn_gtk4_host_commit)(void *);
typedef int32_t (*fn_gtk4_host_poll)(void *, int32_t);
typedef int32_t (*fn_gtk4_host_sync)(void *, int32_t, int32_t);

static void *g_lib = NULL;
static int g_probe_done = 0;
static char g_lib_path[PATH_MAX] = "";
static char g_loader_error[512] = "";

static fn_gtk4_bootstrap p_bootstrap = NULL;
static fn_gtk4_shutdown p_shutdown = NULL;
static fn_gtk4_last_error p_last_error = NULL;
static fn_gtk4_host_create p_host_create = NULL;
static fn_gtk4_host_destroy p_host_destroy = NULL;
static fn_gtk4_host_set_title p_host_set_title = NULL;
static fn_gtk4_host_resize p_host_resize = NULL;
static fn_gtk4_host_show p_host_show = NULL;
static fn_gtk4_host_hide p_host_hide = NULL;
static fn_gtk4_host_set_root p_host_set_root = NULL;
static fn_gtk4_host_set_theme p_host_set_theme = NULL;
static fn_gtk4_host_set_background p_host_set_background = NULL;
static fn_gtk4_host_set_frameless p_host_set_frameless = NULL;
static fn_gtk4_host_set_min_size p_host_set_min_size = NULL;
static fn_gtk4_host_minimize p_host_minimize = NULL;
static fn_gtk4_host_set_maximized p_host_set_maximized = NULL;
static fn_gtk4_host_close p_host_close = NULL;
static fn_gtk4_host_start_dragging p_host_start_dragging = NULL;
static fn_gtk4_node_create p_node_create = NULL;
static fn_gtk4_node_remove p_node_remove = NULL;
static fn_gtk4_node_insert p_node_insert = NULL;
static fn_gtk4_node_move p_node_move = NULL;
static fn_gtk4_node_apply_props p_node_apply_props = NULL;
static fn_gtk4_virtual_list_scroll_to p_virtual_list_scroll_to = NULL;
static fn_gtk4_scroll_to_offset p_scroll_to_offset = NULL;
static fn_gtk4_host_commit p_host_commit = NULL;
static fn_gtk4_host_poll p_host_poll = NULL;
static fn_gtk4_host_sync p_host_sync = NULL;

struct SuiGTK4Host {
  void *impl;
};

static int file_is_readable(const char *path) {
  struct stat st;
  return path && *path && stat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, R_OK) == 0;
}

static int find_library(char *out_path, size_t out_cap) {
  const char *env_val = getenv("CROSS_SWIFTUI_GTK4_LIB");
  if (env_val && *env_val && file_is_readable(env_val)) {
    snprintf(out_path, out_cap, "%s", env_val);
    return 1;
  }

  /* Search relative to executable directory, parent directories (for .build/debug/...) and cwd. */
  char exe_path[PATH_MAX];
  ssize_t n = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
  if (n > 0) {
    exe_path[n] = '\0';
    char dir[PATH_MAX];
    snprintf(dir, sizeof(dir), "%s", exe_path);
    for (int up = 0; up < 6; ++up) {
      char *slash = strrchr(dir, '/');
      if (!slash) break;
      *slash = '\0';
      const char *subpaths[] = {
          "",
          "/lib",
          "/build/gtk4-host",
          "/.build/gtk4-host",
          "/gtk4-host",
      };
      for (size_t i = 0; i < sizeof(subpaths) / sizeof(subpaths[0]); ++i) {
        char cand[PATH_MAX];
        snprintf(cand, sizeof(cand), "%s%s/libCrossSwiftUIGTK4.so", dir, subpaths[i]);
        if (file_is_readable(cand)) {
          snprintf(out_path, out_cap, "%s", cand);
          return 1;
        }
      }
    }
  }

  char cwd[PATH_MAX];
  if (getcwd(cwd, sizeof(cwd))) {
    const char *cwd_subpaths[] = {
        "/build/gtk4-host",
        "/.build/gtk4-host",
        "",
    };
    for (size_t i = 0; i < sizeof(cwd_subpaths) / sizeof(cwd_subpaths[0]); ++i) {
      char cand[PATH_MAX];
      snprintf(cand, sizeof(cand), "%s%s/libCrossSwiftUIGTK4.so", cwd, cwd_subpaths[i]);
      if (file_is_readable(cand)) {
        snprintf(out_path, out_cap, "%s", cand);
        return 1;
      }
    }
  }

  return 0;
}

static int load_library(const char *path) {
  g_lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (!g_lib) {
    snprintf(g_loader_error, sizeof(g_loader_error), "dlopen(%s) failed: %s", path, dlerror());
    return 0;
  }

  #define LOAD_SYM(var, sym, type)                                                           \
    var = (type)dlsym(g_lib, sym);                                                           \
    if (!var) {                                                                              \
      snprintf(g_loader_error, sizeof(g_loader_error), "Missing symbol %s in %s", sym, path); \
      dlclose(g_lib);                                                                        \
      g_lib = NULL;                                                                          \
      return 0;                                                                              \
    }

  LOAD_SYM(p_bootstrap, "gtk4_impl_bootstrap", fn_gtk4_bootstrap);
  LOAD_SYM(p_shutdown, "gtk4_impl_shutdown", fn_gtk4_shutdown);
  LOAD_SYM(p_last_error, "gtk4_impl_last_error", fn_gtk4_last_error);
  LOAD_SYM(p_host_create, "gtk4_impl_host_create", fn_gtk4_host_create);
  LOAD_SYM(p_host_destroy, "gtk4_impl_host_destroy", fn_gtk4_host_destroy);
  LOAD_SYM(p_host_set_title, "gtk4_impl_host_set_title", fn_gtk4_host_set_title);
  LOAD_SYM(p_host_resize, "gtk4_impl_host_resize", fn_gtk4_host_resize);
  LOAD_SYM(p_host_show, "gtk4_impl_host_show", fn_gtk4_host_show);
  LOAD_SYM(p_host_hide, "gtk4_impl_host_hide", fn_gtk4_host_hide);
  LOAD_SYM(p_host_set_root, "gtk4_impl_host_set_root", fn_gtk4_host_set_root);
  LOAD_SYM(p_host_set_theme, "gtk4_impl_host_set_theme", fn_gtk4_host_set_theme);
  LOAD_SYM(p_host_set_background, "gtk4_impl_host_set_background", fn_gtk4_host_set_background);
  LOAD_SYM(p_host_set_frameless, "gtk4_impl_host_set_frameless", fn_gtk4_host_set_frameless);
  LOAD_SYM(p_host_set_min_size, "gtk4_impl_host_set_min_size", fn_gtk4_host_set_min_size);
  LOAD_SYM(p_host_minimize, "gtk4_impl_host_minimize", fn_gtk4_host_minimize);
  LOAD_SYM(p_host_set_maximized, "gtk4_impl_host_set_maximized", fn_gtk4_host_set_maximized);
  LOAD_SYM(p_host_close, "gtk4_impl_host_close", fn_gtk4_host_close);
  LOAD_SYM(p_host_start_dragging, "gtk4_impl_host_start_dragging", fn_gtk4_host_start_dragging);
  LOAD_SYM(p_node_create, "gtk4_impl_node_create", fn_gtk4_node_create);
  LOAD_SYM(p_node_remove, "gtk4_impl_node_remove", fn_gtk4_node_remove);
  LOAD_SYM(p_node_insert, "gtk4_impl_node_insert", fn_gtk4_node_insert);
  LOAD_SYM(p_node_move, "gtk4_impl_node_move", fn_gtk4_node_move);
  LOAD_SYM(p_node_apply_props, "gtk4_impl_node_apply_props", fn_gtk4_node_apply_props);
  LOAD_SYM(p_virtual_list_scroll_to, "gtk4_impl_virtual_list_scroll_to", fn_gtk4_virtual_list_scroll_to);
  LOAD_SYM(p_scroll_to_offset, "gtk4_impl_scroll_to_offset", fn_gtk4_scroll_to_offset);
  LOAD_SYM(p_host_commit, "gtk4_impl_host_commit", fn_gtk4_host_commit);
  LOAD_SYM(p_host_poll, "gtk4_impl_host_poll", fn_gtk4_host_poll);
  LOAD_SYM(p_host_sync, "gtk4_impl_host_sync", fn_gtk4_host_sync);

  #undef LOAD_SYM
  g_loader_error[0] = '\0';
  return 1;
}

static int ensure_probed(void) {
  if (g_probe_done) {
    return g_lib != NULL;
  }
  g_probe_done = 1;

  if (find_library(g_lib_path, sizeof(g_lib_path))) {
    if (load_library(g_lib_path)) {
      return 1;
    }
    return 0;
  }

  snprintf(g_loader_error, sizeof(g_loader_error),
           "GTK 4 host library not found (libCrossSwiftUIGTK4.so). "
           "Run scripts/build-gtk4.sh or set CROSS_SWIFTUI_GTK4_LIB.");
  return 0;
}

/* ---------------- Public C ABI entrypoints ---------------- */

int32_t sui_gtk4_is_available(void) {
  return ensure_probed() ? 1 : 0;
}

int32_t sui_gtk4_bootstrap(void) {
  if (!ensure_probed()) return 0;
  return p_bootstrap();
}

void sui_gtk4_shutdown(void) {
  if (g_lib && p_shutdown) {
    p_shutdown();
  }
}

const char *sui_gtk4_last_error(void) {
  if (g_loader_error[0] != '\0') return g_loader_error;
  if (g_lib && p_last_error) return p_last_error();
  return "";
}

SuiGTK4Host *sui_gtk4_host_create(
    void *native_window_hint,
    const char *title,
    int32_t width,
    int32_t height,
    int32_t frameless,
    const SuiGTK4Callbacks *callbacks,
    void *context) {
  if (!ensure_probed()) return NULL;

  void *impl = p_host_create(native_window_hint, title, width, height, frameless, callbacks, context);
  if (!impl) return NULL;
  SuiGTK4Host *host = (SuiGTK4Host *)calloc(1, sizeof(SuiGTK4Host));
  if (!host) {
    p_host_destroy(impl);
    return NULL;
  }
  host->impl = impl;
  return host;
}

void sui_gtk4_host_destroy(SuiGTK4Host *host) {
  if (!host) return;
  if (host->impl && p_host_destroy) {
    p_host_destroy(host->impl);
  }
  free(host);
}

void sui_gtk4_host_set_title(SuiGTK4Host *host, const char *title) {
  if (!host || !host->impl) return;
  p_host_set_title(host->impl, title);
}

void sui_gtk4_host_resize(SuiGTK4Host *host, int32_t width_px, int32_t height_px) {
  if (!host || !host->impl) return;
  p_host_resize(host->impl, width_px, height_px);
}

void sui_gtk4_host_show(SuiGTK4Host *host) {
  if (!host || !host->impl) return;
  p_host_show(host->impl);
}

void sui_gtk4_host_hide(SuiGTK4Host *host) {
  if (!host || !host->impl) return;
  p_host_hide(host->impl);
}

void sui_gtk4_host_set_root(SuiGTK4Host *host, uint32_t root_node_id) {
  if (!host || !host->impl) return;
  p_host_set_root(host->impl, root_node_id);
}

void sui_gtk4_host_set_theme(SuiGTK4Host *host, int32_t is_dark) {
  if (!host || !host->impl) return;
  p_host_set_theme(host->impl, is_dark);
}

void sui_gtk4_host_set_background(SuiGTK4Host *host, int32_t has_bg, uint32_t argb) {
  if (!host || !host->impl) return;
  p_host_set_background(host->impl, has_bg, argb);
}

void sui_gtk4_host_set_frameless(SuiGTK4Host *host, int32_t frameless) {
  if (!host || !host->impl) return;
  p_host_set_frameless(host->impl, frameless);
}

void sui_gtk4_host_set_min_size(SuiGTK4Host *host, int32_t min_width, int32_t min_height) {
  if (!host || !host->impl) return;
  p_host_set_min_size(host->impl, min_width, min_height);
}

void sui_gtk4_host_minimize(SuiGTK4Host *host) {
  if (!host || !host->impl) return;
  p_host_minimize(host->impl);
}

void sui_gtk4_host_set_maximized(SuiGTK4Host *host, int32_t maximized) {
  if (!host || !host->impl) return;
  p_host_set_maximized(host->impl, maximized);
}

void sui_gtk4_host_close(SuiGTK4Host *host) {
  if (!host || !host->impl) return;
  p_host_close(host->impl);
}

void sui_gtk4_host_start_dragging(SuiGTK4Host *host) {
  if (!host || !host->impl) return;
  p_host_start_dragging(host->impl);
}

void sui_gtk4_node_create(SuiGTK4Host *host, uint32_t id, uint8_t kind) {
  if (!host || !host->impl) return;
  p_node_create(host->impl, id, kind);
}

void sui_gtk4_node_remove(SuiGTK4Host *host, uint32_t id) {
  if (!host || !host->impl) return;
  p_node_remove(host->impl, id);
}

void sui_gtk4_node_insert(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  if (!host || !host->impl) return;
  p_node_insert(host->impl, parent_id, child_id, index);
}

void sui_gtk4_node_move(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  if (!host || !host->impl) return;
  p_node_move(host->impl, parent_id, child_id, index);
}

void sui_gtk4_node_apply_props(
    SuiGTK4Host *host,
    uint32_t id,
    uint64_t changed_mask,
    const SuiGTK4NodeProps *props) {
  if (!host || !host->impl) return;
  p_node_apply_props(host->impl, id, changed_mask, props);
}

void sui_gtk4_virtual_list_scroll_to(SuiGTK4Host *host, uint32_t list_id, int32_t index) {
  if (!host || !host->impl) return;
  p_virtual_list_scroll_to(host->impl, list_id, index);
}

void sui_gtk4_scroll_to_offset(
    SuiGTK4Host *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated) {
  if (!host || !host->impl) return;
  p_scroll_to_offset(host->impl, scroll_id, offset_x, offset_y, animated);
}

void sui_gtk4_host_commit(SuiGTK4Host *host) {
  if (!host || !host->impl) return;
  p_host_commit(host->impl);
}

int32_t sui_gtk4_host_poll(SuiGTK4Host *host, int32_t timeout_ms) {
  if (!host || !host->impl) return 0;
  return p_host_poll(host->impl, timeout_ms);
}

int32_t sui_gtk4_host_sync(SuiGTK4Host *host, int32_t settle_frames, int32_t timeout_ms) {
  if (!host || !host->impl) return 0;
  return p_host_sync(host->impl, settle_frames, timeout_ms);
}

#else

int32_t sui_gtk4_is_available(void) { return 0; }
int32_t sui_gtk4_bootstrap(void) { return 0; }
void sui_gtk4_shutdown(void) {}
const char *sui_gtk4_last_error(void) { return "GTK 4 host is only supported on Linux"; }
SuiGTK4Host *sui_gtk4_host_create(
    void *h, const char *t, int32_t w, int32_t hi, int32_t f, const SuiGTK4Callbacks *c, void *ctx) {
  (void)h; (void)t; (void)w; (void)hi; (void)f; (void)c; (void)ctx;
  return NULL;
}
void sui_gtk4_host_destroy(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_set_title(SuiGTK4Host *host, const char *title) { (void)host; (void)title; }
void sui_gtk4_host_resize(SuiGTK4Host *host, int32_t w, int32_t h) { (void)host; (void)w; (void)h; }
void sui_gtk4_host_show(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_hide(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_set_root(SuiGTK4Host *host, uint32_t r) { (void)host; (void)r; }
void sui_gtk4_host_set_theme(SuiGTK4Host *host, int32_t d) { (void)host; (void)d; }
void sui_gtk4_host_set_background(SuiGTK4Host *host, int32_t h, uint32_t a) { (void)host; (void)h; (void)a; }
void sui_gtk4_host_set_frameless(SuiGTK4Host *host, int32_t f) { (void)host; (void)f; }
void sui_gtk4_host_set_min_size(SuiGTK4Host *host, int32_t w, int32_t h) { (void)host; (void)w; (void)h; }
void sui_gtk4_host_minimize(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_set_maximized(SuiGTK4Host *host, int32_t m) { (void)host; (void)m; }
void sui_gtk4_host_close(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_start_dragging(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_node_create(SuiGTK4Host *host, uint32_t id, uint8_t k) { (void)host; (void)id; (void)k; }
void sui_gtk4_node_remove(SuiGTK4Host *host, uint32_t id) { (void)host; (void)id; }
void sui_gtk4_node_insert(SuiGTK4Host *host, uint32_t p, uint32_t c, int32_t i) { (void)host; (void)p; (void)c; (void)i; }
void sui_gtk4_node_move(SuiGTK4Host *host, uint32_t p, uint32_t c, int32_t i) { (void)host; (void)p; (void)c; (void)i; }
void sui_gtk4_node_apply_props(SuiGTK4Host *host, uint32_t id, uint64_t m, const SuiGTK4NodeProps *p) { (void)host; (void)id; (void)m; (void)p; }
void sui_gtk4_virtual_list_scroll_to(SuiGTK4Host *host, uint32_t l, int32_t i) { (void)host; (void)l; (void)i; }
void sui_gtk4_scroll_to_offset(SuiGTK4Host *host, uint32_t s, double x, double y, int32_t a) { (void)host; (void)s; (void)x; (void)y; (void)a; }
void sui_gtk4_host_commit(SuiGTK4Host *host) { (void)host; }
int32_t sui_gtk4_host_poll(SuiGTK4Host *host, int32_t t) { (void)host; (void)t; return 0; }
int32_t sui_gtk4_host_sync(SuiGTK4Host *host, int32_t s, int32_t t) { (void)host; (void)s; (void)t; return 0; }

#endif
