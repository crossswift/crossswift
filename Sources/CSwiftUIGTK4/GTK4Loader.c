#define _GNU_SOURCE
#include "SwiftUIGTK4.h"
#include "GTK4Protocol.h"

#ifdef __linux__

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

/* ---------------- In-process dynamic library function pointers ---------------- */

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
static int g_use_ipc = 0;
static char g_host_exe_path[PATH_MAX] = "";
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

/* ---------------- Host handle (in-process OR isolated GTK 4 process) ---------------- */

typedef struct ByteBuf {
  uint8_t *data;
  size_t len;
  size_t cap;
} ByteBuf;

struct SuiGTK4Host {
  int in_process;
  void *impl; /* in-process impl handle when in_process == 1 */

  /* IPC transport state when in_process == 0 */
  int fd;
  pid_t child_pid;
  SuiGTK4Callbacks callbacks;
  void *context;
  ByteBuf outbuf;
  uint32_t next_sync_seq;
  int closed;
  int in_dispatch;
};

static int has_gtk23_in_process(void) {
  return dlsym(RTLD_DEFAULT, "gtk_widget_show_all") != NULL ||
         dlsym(RTLD_DEFAULT, "gtk_init_abi_check") != NULL;
}

static int file_is_executable(const char *path) {
  struct stat st;
  return path && *path && stat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, X_OK) == 0;
}

static int file_is_readable(const char *path) {
  struct stat st;
  return path && *path && stat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, R_OK) == 0;
}

static int find_artifact(
    const char *env_var,
    const char *filename,
    int require_exec,
    char *out_path,
    size_t out_cap) {
  const char *env_val = getenv(env_var);
  if (env_val && *env_val) {
    if (require_exec ? file_is_executable(env_val) : file_is_readable(env_val)) {
      snprintf(out_path, out_cap, "%s", env_val);
      return 1;
    }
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
        snprintf(cand, sizeof(cand), "%s%s/%s", dir, subpaths[i], filename);
        if (require_exec ? file_is_executable(cand) : file_is_readable(cand)) {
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
      snprintf(cand, sizeof(cand), "%s%s/%s", cwd, cwd_subpaths[i], filename);
      if (require_exec ? file_is_executable(cand) : file_is_readable(cand)) {
        snprintf(out_path, out_cap, "%s", cand);
        return 1;
      }
    }
  }

  return 0;
}

static int load_in_process_lib(const char *path) {
  g_lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (!g_lib) {
    snprintf(g_loader_error, sizeof(g_loader_error), "dlopen(%s) failed: %s", path, dlerror());
    return 0;
  }

  #define LOAD_SYM(var, sym, type)                                                      \
    var = (type)dlsym(g_lib, sym);                                                      \
    if (!var) {                                                                         \
      snprintf(g_loader_error, sizeof(g_loader_error), "Missing symbol %s in %s", sym, path); \
      dlclose(g_lib);                                                                   \
      g_lib = NULL;                                                                     \
      return 0;                                                                         \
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
  p_host_set_frameless = (fn_gtk4_host_set_frameless)dlsym(g_lib, "gtk4_impl_host_set_frameless");
  p_host_set_min_size = (fn_gtk4_host_set_min_size)dlsym(g_lib, "gtk4_impl_host_set_min_size");
  p_host_minimize = (fn_gtk4_host_minimize)dlsym(g_lib, "gtk4_impl_host_minimize");
  p_host_set_maximized = (fn_gtk4_host_set_maximized)dlsym(g_lib, "gtk4_impl_host_set_maximized");
  p_host_close = (fn_gtk4_host_close)dlsym(g_lib, "gtk4_impl_host_close");
  p_host_start_dragging = (fn_gtk4_host_start_dragging)dlsym(g_lib, "gtk4_impl_host_start_dragging");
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
    return g_use_ipc ? (g_host_exe_path[0] != '\0') : (g_lib != NULL);
  }
  g_probe_done = 1;

  int force_ipc = 0;
  const char *mode = getenv("CROSS_SWIFTUI_GTK4_MODE");
  if (mode && strcmp(mode, "ipc") == 0) force_ipc = 1;

  if (!force_ipc && !has_gtk23_in_process()) {
    if (find_artifact("CROSS_SWIFTUI_GTK4_LIB", "libCrossSwiftUIGTK4.so", 0, g_lib_path, sizeof(g_lib_path))) {
      if (load_in_process_lib(g_lib_path)) {
        g_use_ipc = 0;
        return 1;
      }
    }
  }

  /* When libgtk-3 is linked in-process by another library,
   * GTK 4 forbids initializing in the same symbol namespace, so we run the exact same
   * pure-native GTK 4 host via CrossSwiftUIGTK4Host over a local AF_UNIX socketpair. */
  if (find_artifact("CROSS_SWIFTUI_GTK4_HOST", "CrossSwiftUIGTK4Host", 1, g_host_exe_path, sizeof(g_host_exe_path))) {
    g_use_ipc = 1;
    g_loader_error[0] = '\0';
    return 1;
  }

  snprintf(g_loader_error, sizeof(g_loader_error),
           "GTK 4 host not found (CrossSwiftUIGTK4Host / libCrossSwiftUIGTK4.so). "
           "Run scripts/build-gtk4.sh or set CROSS_SWIFTUI_GTK4_HOST.");
  return 0;
}

/* ---------------- Buffered wire transport helpers ---------------- */

static void buf_reserve(ByteBuf *b, size_t add) {
  if (b->len + add <= b->cap) return;
  size_t next = b->cap ? b->cap * 2 : 4096;
  while (next < b->len + add) next *= 2;
  uint8_t *p = (uint8_t *)realloc(b->data, next);
  if (!p) return;
  b->data = p;
  b->cap = next;
}

static void buf_append(ByteBuf *b, const void *src, size_t n) {
  if (n == 0) return;
  buf_reserve(b, n);
  memcpy(b->data + b->len, src, n);
  b->len += n;
}

static void buf_append_msg(ByteBuf *b, uint32_t type, const void *payload, uint32_t len) {
  SuiGTK4WireHeader h;
  h.type = type;
  h.payload_len = len;
  buf_append(b, &h, sizeof(h));
  if (len > 0 && payload) buf_append(b, payload, len);
}

static int read_exact(int fd, void *dst, size_t n, int timeout_ms) {
  uint8_t *p = (uint8_t *)dst;
  size_t got = 0;
  struct timespec deadline;
  int has_deadline = (timeout_ms >= 0);
  if (has_deadline) {
    clock_gettime(CLOCK_MONOTONIC, &deadline);
    deadline.tv_sec += timeout_ms / 1000;
    deadline.tv_nsec += (long)(timeout_ms % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) {
      deadline.tv_sec += 1;
      deadline.tv_nsec -= 1000000000L;
    }
  }
  int first_iter = 1;
  while (got < n) {
    int wait_ms = -1;
    if (timeout_ms == 0 && got == 0) {
      if (!first_iter) return 0;
      wait_ms = 0;
    } else if (has_deadline) {
      struct timespec now;
      clock_gettime(CLOCK_MONOTONIC, &now);
      long diff = (deadline.tv_sec - now.tv_sec) * 1000L + (deadline.tv_nsec - now.tv_nsec) / 1000000L;
      if (diff <= 0) {
        if (got == 0) return 0; /* timeout before message started */
        wait_ms = 50;           /* finish in-flight message */
      } else {
        wait_ms = (int)diff;
      }
    }
    first_iter = 0;
    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int pr = poll(&pfd, 1, wait_ms);
    if (pr < 0) {
      if (errno == EINTR) continue;
      return -1;
    }
    if (pr == 0) {
      if (got == 0) return 0;
      continue;
    }
    if (pfd.revents & (POLLERR | POLLNVAL)) return -1;
    ssize_t r = read(fd, p + got, n - got);
    if (r < 0) {
      if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
      return -1;
    }
    if (r == 0) return -1; /* EOF */
    got += (size_t)r;
  }
  return 1;
}

static int ipc_flush(SuiGTK4Host *host);
static int ipc_process_one(SuiGTK4Host *host, int timeout_ms, uint32_t wait_sync_seq, int *got_sync);

static int ipc_flush(SuiGTK4Host *host) {
  if (!host || host->fd < 0 || host->closed) return 0;
  size_t off = 0;
  while (off < host->outbuf.len) {
    ssize_t w = send(host->fd, host->outbuf.data + off, host->outbuf.len - off, MSG_NOSIGNAL | MSG_DONTWAIT);
    if (w > 0) {
      off += (size_t)w;
      continue;
    }
    if (w < 0 && errno == EINTR) continue;
    if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
      /* Wait until writable (and avoid deadlock if peer wrote back simultaneously). */
      struct pollfd pfd;
      pfd.fd = host->fd;
      pfd.events = POLLOUT;
      pfd.revents = 0;
      int pr = poll(&pfd, 1, 5000);
      if (pr <= 0) {
        host->closed = 1;
        break;
      }
      continue;
    }
    host->closed = 1;
    break;
  }
  host->outbuf.len = 0;
  return !host->closed;
}

static int ipc_process_one(SuiGTK4Host *host, int timeout_ms, uint32_t wait_sync_seq, int *got_sync) {
  if (!host || host->fd < 0 || host->closed) return -1;

  SuiGTK4WireHeader hdr;
  int rc = read_exact(host->fd, &hdr, sizeof(hdr), timeout_ms);
  if (rc <= 0) {
    if (rc < 0) host->closed = 1;
    return rc;
  }

  uint8_t stack_buf[512];
  uint8_t *payload = stack_buf;
  if (hdr.payload_len >= sizeof(stack_buf)) {
    payload = (uint8_t *)malloc((size_t)hdr.payload_len + 1);
    if (!payload) {
      host->closed = 1;
      return -1;
    }
  }
  if (hdr.payload_len > 0) {
    int prc = read_exact(host->fd, payload, hdr.payload_len, 5000);
    if (prc <= 0) {
      if (payload != stack_buf) free(payload);
      host->closed = 1;
      return -1;
    }
  }
  payload[hdr.payload_len] = 0;

  host->in_dispatch++;
  switch (hdr.type) {
    case SUI_GTK4_MSG_EVT_TAP:
      if (hdr.payload_len >= 4 && host->callbacks.on_tap) {
        uint32_t id = 0;
        memcpy(&id, payload, 4);
        host->callbacks.on_tap(host->context, id);
      }
      break;
    case SUI_GTK4_MSG_EVT_DOUBLE_TAP:
      if (hdr.payload_len >= 4 && host->callbacks.on_double_tap) {
        uint32_t id = 0;
        memcpy(&id, payload, 4);
        host->callbacks.on_double_tap(host->context, id);
      }
      break;
    case SUI_GTK4_MSG_EVT_HOVER:
      if (hdr.payload_len >= 8 && host->callbacks.on_hover) {
        uint32_t id = 0;
        int32_t hovered = 0;
        memcpy(&id, payload, 4);
        memcpy(&hovered, payload + 4, 4);
        host->callbacks.on_hover(host->context, id, hovered);
      }
      break;
    case SUI_GTK4_MSG_EVT_SECONDARY_TAP:
      if (hdr.payload_len >= 20 && host->callbacks.on_secondary_tap) {
        uint32_t id = 0;
        double x = 0, y = 0;
        memcpy(&id, payload, 4);
        memcpy(&x, payload + 4, 8);
        memcpy(&y, payload + 12, 8);
        host->callbacks.on_secondary_tap(host->context, id, x, y);
      }
      break;
    case SUI_GTK4_MSG_EVT_DRAG:
      if (hdr.payload_len >= 40 && host->callbacks.on_drag) {
        uint32_t id = 0;
        int32_t phase = 0;
        double sx = 0, sy = 0, cx = 0, cy = 0;
        memcpy(&id, payload, 4);
        memcpy(&phase, payload + 4, 4);
        memcpy(&sx, payload + 8, 8);
        memcpy(&sy, payload + 16, 8);
        memcpy(&cx, payload + 24, 8);
        memcpy(&cy, payload + 32, 8);
        host->callbacks.on_drag(host->context, id, phase, sx, sy, cx, cy);
      }
      break;
    case SUI_GTK4_MSG_EVT_NODE_SIZE_CHANGED:
      if (hdr.payload_len >= 20 && host->callbacks.on_node_size_changed) {
        uint32_t id = 0;
        double w = 0, h = 0;
        memcpy(&id, payload, 4);
        memcpy(&w, payload + 4, 8);
        memcpy(&h, payload + 12, 8);
        host->callbacks.on_node_size_changed(host->context, id, w, h);
      }
      break;
    case SUI_GTK4_MSG_EVT_TEXT_CHANGED:
      if (hdr.payload_len >= 4 && host->callbacks.on_text_changed) {
        uint32_t id = 0;
        memcpy(&id, payload, 4);
        host->callbacks.on_text_changed(host->context, id, (const char *)(payload + 4));
      }
      break;
    case SUI_GTK4_MSG_EVT_BOOL_CHANGED:
      if (hdr.payload_len >= 8 && host->callbacks.on_bool_changed) {
        uint32_t id = 0;
        int32_t val = 0;
        memcpy(&id, payload, 4);
        memcpy(&val, payload + 4, 4);
        host->callbacks.on_bool_changed(host->context, id, val);
      }
      break;
    case SUI_GTK4_MSG_EVT_DOUBLE_CHANGED:
      if (hdr.payload_len >= 12 && host->callbacks.on_double_changed) {
        uint32_t id = 0;
        double val = 0;
        memcpy(&id, payload, 4);
        memcpy(&val, payload + 4, 8);
        host->callbacks.on_double_changed(host->context, id, val);
      }
      break;
    case SUI_GTK4_MSG_EVT_INT_CHANGED:
      if (hdr.payload_len >= 8 && host->callbacks.on_int_changed) {
        uint32_t id = 0;
        int32_t val = 0;
        memcpy(&id, payload, 4);
        memcpy(&val, payload + 4, 4);
        host->callbacks.on_int_changed(host->context, id, val);
      }
      break;
    case SUI_GTK4_MSG_EVT_RECYCLE_ROW:
      if (hdr.payload_len >= 12 && host->callbacks.on_recycle_row) {
        uint32_t list_id = 0;
        uint64_t slot_id = 0;
        memcpy(&list_id, payload, 4);
        memcpy(&slot_id, payload + 4, 8);
        host->callbacks.on_recycle_row(host->context, list_id, slot_id);
      }
      break;
    case SUI_GTK4_MSG_EVT_TEARDOWN_ROW:
      if (hdr.payload_len >= 12 && host->callbacks.on_teardown_row) {
        uint32_t list_id = 0;
        uint64_t slot_id = 0;
        memcpy(&list_id, payload, 4);
        memcpy(&slot_id, payload + 4, 8);
        host->callbacks.on_teardown_row(host->context, list_id, slot_id);
      }
      break;
    case SUI_GTK4_MSG_EVT_WINDOW_RESIZED:
      if (hdr.payload_len >= 8 && host->callbacks.on_window_resized) {
        int32_t w = 0, h = 0;
        memcpy(&w, payload, 4);
        memcpy(&h, payload + 4, 4);
        host->callbacks.on_window_resized(host->context, w, h);
      }
      break;
    case SUI_GTK4_MSG_EVT_WINDOW_CLOSED:
      if (host->callbacks.on_window_closed) {
        host->callbacks.on_window_closed(host->context);
      }
      break;
    case SUI_GTK4_MSG_EVT_WINDOW_STATE_CHANGED:
      if (hdr.payload_len >= 12 && host->callbacks.on_window_state_changed) {
        int32_t is_max = 0, is_fs = 0, is_focused = 0;
        memcpy(&is_max, payload, 4);
        memcpy(&is_fs, payload + 4, 4);
        memcpy(&is_focused, payload + 8, 4);
        host->callbacks.on_window_state_changed(host->context, is_max, is_fs, is_focused);
      }
      break;
    case SUI_GTK4_MSG_EVT_SYNC_ACK:
      if (hdr.payload_len >= 4) {
        uint32_t seq = 0;
        memcpy(&seq, payload, 4);
        if (got_sync && seq == wait_sync_seq) *got_sync = 1;
      }
      break;
    case SUI_GTK4_MSG_REQ_BIND_ROW:
      if (hdr.payload_len >= 20) {
        uint32_t req_id = 0, list_id = 0;
        uint64_t slot_id = 0;
        int32_t row_index = 0;
        memcpy(&req_id, payload, 4);
        memcpy(&list_id, payload + 4, 4);
        memcpy(&slot_id, payload + 8, 8);
        memcpy(&row_index, payload + 16, 4);
        uint32_t bound_root = 0;
        if (host->callbacks.on_bind_row) {
          bound_root = host->callbacks.on_bind_row(host->context, list_id, slot_id, row_index);
        }
        uint32_t resp[2] = {req_id, bound_root};
        buf_append_msg(&host->outbuf, SUI_GTK4_MSG_RESP_BIND_ROW, resp, sizeof(resp));
        ipc_flush(host);
      }
      break;
    case SUI_GTK4_MSG_REQ_KEY_DOWN:
      if (hdr.payload_len >= 12) {
        uint32_t req_id = 0, keyval = 0;
        int32_t mods = 0;
        memcpy(&req_id, payload, 4);
        memcpy(&keyval, payload + 4, 4);
        memcpy(&mods, payload + 8, 4);
        int32_t handled = 0;
        if (host->callbacks.on_key_down) {
          handled = host->callbacks.on_key_down(host->context, keyval, mods);
        }
        uint32_t resp[2] = {req_id, (uint32_t)handled};
        buf_append_msg(&host->outbuf, SUI_GTK4_MSG_RESP_KEY_DOWN, resp, sizeof(resp));
        ipc_flush(host);
      }
      break;
    default:
      break;
  }
  host->in_dispatch--;

  if (payload != stack_buf) free(payload);
  return 1;
}

/* ---------------- Public C API ---------------- */

int32_t sui_gtk4_is_available(void) {
  return ensure_probed();
}

int32_t sui_gtk4_bootstrap(void) {
  if (!ensure_probed()) return 0;
  if (!g_use_ipc && p_bootstrap) {
    return p_bootstrap();
  }
  return 1;
}

void sui_gtk4_shutdown(void) {
  if (!g_use_ipc && p_shutdown) {
    p_shutdown();
  }
}

const char *sui_gtk4_last_error(void) {
  if (!g_use_ipc && p_last_error) {
    const char *err = p_last_error();
    if (err && *err) return err;
  }
  return g_loader_error;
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

  SuiGTK4Host *host = (SuiGTK4Host *)calloc(1, sizeof(SuiGTK4Host));
  if (!host) return NULL;
  host->fd = -1;
  host->child_pid = -1;
  if (callbacks) host->callbacks = *callbacks;
  host->context = context;

  if (!g_use_ipc) {
    void *impl = p_host_create(native_window_hint, title, width, height, frameless, callbacks, context);
    if (!impl) {
      free(host);
      return NULL;
    }
    host->in_process = 1;
    host->impl = impl;
    return host;
  }

  /* Spawn isolated pure-GTK4 host process over AF_UNIX SOCK_STREAM. */
  int sv[2] = {-1, -1};
  if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, sv) != 0) {
    snprintf(g_loader_error, sizeof(g_loader_error), "socketpair failed: %s", strerror(errno));
    free(host);
    return NULL;
  }

  /* Increase socket buffers so large frame batches never stall. */
  int sndbuf = 1024 * 1024;
  setsockopt(sv[0], SOL_SOCKET, SO_SNDBUF, &sndbuf, sizeof(sndbuf));
  setsockopt(sv[0], SOL_SOCKET, SO_RCVBUF, &sndbuf, sizeof(sndbuf));
  setsockopt(sv[1], SOL_SOCKET, SO_SNDBUF, &sndbuf, sizeof(sndbuf));
  setsockopt(sv[1], SOL_SOCKET, SO_RCVBUF, &sndbuf, sizeof(sndbuf));

  pid_t pid = fork();
  if (pid < 0) {
    snprintf(g_loader_error, sizeof(g_loader_error), "fork failed: %s", strerror(errno));
    close(sv[0]);
    close(sv[1]);
    free(host);
    return NULL;
  }

  if (pid == 0) {
    close(sv[0]);
    int flags = fcntl(sv[1], F_GETFD);
    if (flags >= 0) fcntl(sv[1], F_SETFD, flags & ~FD_CLOEXEC);
    char fd_arg[32];
    snprintf(fd_arg, sizeof(fd_arg), "%d", sv[1]);
    char *argv[] = {g_host_exe_path, "--fd", fd_arg, NULL};
    execv(g_host_exe_path, argv);
    _exit(127);
  }

  close(sv[1]);
  host->in_process = 0;
  host->fd = sv[0];
  host->child_pid = pid;

  /* Send HOST_CREATE and wait for EVT_READY. */
  const char *t = title ? title : "";
  uint32_t tlen = (uint32_t)strlen(t);
  ByteBuf create_payload = {0};
  buf_append(&create_payload, &width, 4);
  buf_append(&create_payload, &height, 4);
  buf_append(&create_payload, &frameless, 4);
  buf_append(&create_payload, &tlen, 4);
  if (tlen > 0) buf_append(&create_payload, t, tlen);
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_CREATE, create_payload.data, (uint32_t)create_payload.len);
  free(create_payload.data);
  if (!ipc_flush(host)) {
    snprintf(g_loader_error, sizeof(g_loader_error), "Failed to send HOST_CREATE to GTK 4 host");
    sui_gtk4_host_destroy(host);
    return NULL;
  }

  SuiGTK4WireHeader hdr;
  int r = read_exact(host->fd, &hdr, sizeof(hdr), 8000);
  if (r <= 0 || hdr.type != SUI_GTK4_MSG_EVT_READY) {
    snprintf(g_loader_error, sizeof(g_loader_error),
             "CrossSwiftUIGTK4Host failed to start (check WAYLAND_DISPLAY / DISPLAY)");
    sui_gtk4_host_destroy(host);
    return NULL;
  }
  uint8_t *ready_buf = (uint8_t *)malloc(hdr.payload_len + 1);
  if (!ready_buf || (hdr.payload_len > 0 && read_exact(host->fd, ready_buf, hdr.payload_len, 5000) <= 0)) {
    free(ready_buf);
    snprintf(g_loader_error, sizeof(g_loader_error), "Failed reading EVT_READY payload");
    sui_gtk4_host_destroy(host);
    return NULL;
  }
  ready_buf[hdr.payload_len] = 0;
  int32_t ok = 0;
  if (hdr.payload_len >= 4) memcpy(&ok, ready_buf, 4);
  if (!ok) {
    const char *msg = hdr.payload_len > 4 ? (const char *)(ready_buf + 4) : "GTK 4 init failed";
    snprintf(g_loader_error, sizeof(g_loader_error), "%s", msg);
    free(ready_buf);
    sui_gtk4_host_destroy(host);
    return NULL;
  }
  free(ready_buf);
  g_loader_error[0] = '\0';
  return host;
}

void sui_gtk4_host_destroy(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_destroy && host->impl) p_host_destroy(host->impl);
    free(host);
    return;
  }
  if (host->fd >= 0 && !host->closed) {
    buf_append_msg(&host->outbuf, SUI_GTK4_MSG_SHUTDOWN, NULL, 0);
    ipc_flush(host);
  }
  if (host->fd >= 0) {
    close(host->fd);
    host->fd = -1;
  }
  if (host->child_pid > 0) {
    int status = 0;
    for (int i = 0; i < 40; ++i) {
      pid_t w = waitpid(host->child_pid, &status, WNOHANG);
      if (w == host->child_pid || w < 0) {
        host->child_pid = -1;
        break;
      }
      usleep(5000);
    }
    if (host->child_pid > 0) {
      kill(host->child_pid, SIGTERM);
      waitpid(host->child_pid, &status, 0);
      host->child_pid = -1;
    }
  }
  free(host->outbuf.data);
  free(host);
}

void sui_gtk4_host_set_title(SuiGTK4Host *host, const char *title) {
  if (!host) return;
  if (host->in_process) {
    p_host_set_title(host->impl, title);
    return;
  }
  const char *t = title ? title : "";
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_TITLE, t, (uint32_t)strlen(t));
}

void sui_gtk4_host_resize(SuiGTK4Host *host, int32_t width_px, int32_t height_px) {
  if (!host) return;
  if (host->in_process) {
    p_host_resize(host->impl, width_px, height_px);
    return;
  }
  int32_t args[2] = {width_px, height_px};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_RESIZE, args, sizeof(args));
  ipc_flush(host);
}

void sui_gtk4_host_show(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    p_host_show(host->impl);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SHOW, NULL, 0);
  ipc_flush(host);
}

void sui_gtk4_host_hide(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    p_host_hide(host->impl);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_HIDE, NULL, 0);
  ipc_flush(host);
}

void sui_gtk4_host_set_root(SuiGTK4Host *host, uint32_t root_node_id) {
  if (!host) return;
  if (host->in_process) {
    p_host_set_root(host->impl, root_node_id);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_ROOT, &root_node_id, 4);
}

void sui_gtk4_host_set_theme(SuiGTK4Host *host, int32_t is_dark) {
  if (!host) return;
  if (host->in_process) {
    p_host_set_theme(host->impl, is_dark);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_THEME, &is_dark, 4);
}

void sui_gtk4_host_set_background(SuiGTK4Host *host, int32_t has_bg, uint32_t argb) {
  if (!host) return;
  if (host->in_process) {
    p_host_set_background(host->impl, has_bg, argb);
    return;
  }
  uint32_t args[2] = {(uint32_t)has_bg, argb};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_BACKGROUND, args, sizeof(args));
}

void sui_gtk4_host_set_frameless(SuiGTK4Host *host, int32_t frameless) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_set_frameless) p_host_set_frameless(host->impl, frameless);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_FRAMELESS, &frameless, 4);
  ipc_flush(host);
}

void sui_gtk4_host_set_min_size(SuiGTK4Host *host, int32_t min_width, int32_t min_height) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_set_min_size) p_host_set_min_size(host->impl, min_width, min_height);
    return;
  }
  int32_t args[2] = {min_width, min_height};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_MIN_SIZE, args, sizeof(args));
  ipc_flush(host);
}

void sui_gtk4_host_minimize(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_minimize) p_host_minimize(host->impl);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_MINIMIZE, NULL, 0);
  ipc_flush(host);
}

void sui_gtk4_host_set_maximized(SuiGTK4Host *host, int32_t maximized) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_set_maximized) p_host_set_maximized(host->impl, maximized);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_SET_MAXIMIZED, &maximized, 4);
  ipc_flush(host);
}

void sui_gtk4_host_close(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_close) p_host_close(host->impl);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_CLOSE, NULL, 0);
  ipc_flush(host);
}

void sui_gtk4_host_start_dragging(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    if (p_host_start_dragging) p_host_start_dragging(host->impl);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_HOST_START_DRAGGING, NULL, 0);
  ipc_flush(host);
}

void sui_gtk4_node_create(SuiGTK4Host *host, uint32_t id, uint8_t kind) {
  if (!host) return;
  if (host->in_process) {
    p_node_create(host->impl, id, kind);
    return;
  }
  uint32_t args[2] = {id, (uint32_t)kind};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_NODE_CREATE, args, sizeof(args));
}

void sui_gtk4_node_remove(SuiGTK4Host *host, uint32_t id) {
  if (!host) return;
  if (host->in_process) {
    p_node_remove(host->impl, id);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_NODE_REMOVE, &id, 4);
}

void sui_gtk4_node_insert(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  if (!host) return;
  if (host->in_process) {
    p_node_insert(host->impl, parent_id, child_id, index);
    return;
  }
  uint32_t args[3] = {parent_id, child_id, (uint32_t)index};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_NODE_INSERT, args, sizeof(args));
}

void sui_gtk4_node_move(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  if (!host) return;
  if (host->in_process) {
    p_node_move(host->impl, parent_id, child_id, index);
    return;
  }
  uint32_t args[3] = {parent_id, child_id, (uint32_t)index};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_NODE_MOVE, args, sizeof(args));
}

void sui_gtk4_node_apply_props(
    SuiGTK4Host *host,
    uint32_t id,
    uint64_t changed_mask,
    const SuiGTK4NodeProps *props) {
  if (!host || !props) return;
  if (host->in_process) {
    p_node_apply_props(host->impl, id, changed_mask, props);
    return;
  }

  SuiGTK4WirePropsFixed fixed;
  memset(&fixed, 0, sizeof(fixed));
  fixed.node_id = id;
  fixed.changed_mask = changed_mask;

  fixed.font_size = props->font_size;
  fixed.font_weight = props->font_weight;
  fixed.text_alignment = props->text_alignment;
  fixed.line_limit = props->line_limit;
  fixed.multiline = props->multiline;
  fixed.secure = props->secure;
  fixed.plain_text_field = props->plain_text_field;
  fixed.focus_requested = props->focus_requested;
  fixed.is_styled_button = props->is_styled_button;

  fixed.has_foreground = props->has_foreground;
  fixed.foreground_argb = props->foreground_argb;
  fixed.has_background = props->has_background;
  fixed.background_argb = props->background_argb;
  fixed.has_border = props->has_border;
  fixed.border_argb = props->border_argb;
  fixed.border_width = props->border_width;
  fixed.corner_radius = props->corner_radius;
  fixed.opacity = props->opacity;
  fixed.visible = props->visible;
  fixed.enabled = props->enabled;
  fixed.hit_testing = props->hit_testing;
  fixed.clipped = props->clipped;

  fixed.has_shadow = props->has_shadow;
  fixed.shadow_argb = props->shadow_argb;
  fixed.shadow_radius = props->shadow_radius;
  fixed.shadow_offset_x = props->shadow_offset_x;
  fixed.shadow_offset_y = props->shadow_offset_y;

  fixed.pad_top = props->pad_top;
  fixed.pad_leading = props->pad_leading;
  fixed.pad_bottom = props->pad_bottom;
  fixed.pad_trailing = props->pad_trailing;
  fixed.margin_top = props->margin_top;
  fixed.margin_leading = props->margin_leading;
  fixed.margin_bottom = props->margin_bottom;
  fixed.margin_trailing = props->margin_trailing;

  fixed.width = props->width;
  fixed.height = props->height;
  fixed.min_width = props->min_width;
  fixed.min_height = props->min_height;
  fixed.max_width = props->max_width;
  fixed.max_height = props->max_height;
  fixed.fill_width = props->fill_width;
  fixed.fill_height = props->fill_height;

  fixed.spacing = props->spacing;
  fixed.horizontal_alignment = props->horizontal_alignment;
  fixed.vertical_alignment = props->vertical_alignment;
  fixed.offset_x = props->offset_x;
  fixed.offset_y = props->offset_y;
  fixed.flex = props->flex;
  fixed.spacer_min_length = props->spacer_min_length;

  fixed.scroll_axes = props->scroll_axes;
  fixed.shows_scroll_indicators = props->shows_scroll_indicators;

  fixed.bool_value = props->bool_value;
  fixed.double_value = props->double_value;
  fixed.min_value = props->min_value;
  fixed.max_value = props->max_value;
  fixed.step_value = props->step_value;
  fixed.is_indeterminate = props->is_indeterminate;

  fixed.aspect_fit = props->aspect_fit;

  fixed.virtual_list_count = props->virtual_list_count;
  fixed.virtual_list_axis = props->virtual_list_axis;
  fixed.virtual_list_spacing = props->virtual_list_spacing;
  fixed.virtual_list_grid_lanes = props->virtual_list_grid_lanes;
  fixed.virtual_list_revision = props->virtual_list_revision;

  fixed.has_tap_action = props->has_tap_action;
  fixed.has_double_tap_action = props->has_double_tap_action;
  fixed.has_hover_action = props->has_hover_action;
  fixed.has_secondary_action = props->has_secondary_action;
  fixed.has_drag_action = props->has_drag_action;
  fixed.reports_size = props->reports_size;
  fixed.has_text_action = props->has_text_action;
  fixed.has_bool_action = props->has_bool_action;
  fixed.has_double_action = props->has_double_action;
  fixed.has_int_action = props->has_int_action;
  fixed.color_scheme = props->color_scheme;
  fixed.picker_selected_index = props->picker_selected_index;

  fixed.has_gradient = props->has_gradient;
  fixed.grad_start_x = props->grad_start_x;
  fixed.grad_start_y = props->grad_start_y;
  fixed.grad_end_x = props->grad_end_x;
  fixed.grad_end_y = props->grad_end_y;
  fixed.path_fill_rule = props->path_fill_rule;
  fixed.non_sizing_layer = props->non_sizing_layer;
  fixed.popup_anchor_id = props->popup_anchor_id;
  fixed.popup_style = props->popup_style;
  fixed.popup_edge = props->popup_edge;
  fixed.has_popup_point = props->has_popup_point;
  fixed.popup_point_x = props->popup_point_x;
  fixed.popup_point_y = props->popup_point_y;

  const uint32_t text_len =
      ((changed_mask & SUI_GTK4_PROP_TEXT) && props->text) ? (uint32_t)strlen(props->text) : 0;
  const uint32_t placeholder_len =
      ((changed_mask & (SUI_GTK4_PROP_PLACEHOLDER | SUI_GTK4_PROP_TEXT_FIELD_FLAGS)) && props->placeholder)
          ? (uint32_t)strlen(props->placeholder)
          : 0;
  const uint32_t font_family_len =
      ((changed_mask & SUI_GTK4_PROP_FONT) && props->font_family) ? (uint32_t)strlen(props->font_family) : 0;
  const uint32_t image_path_len =
      ((changed_mask & SUI_GTK4_PROP_IMAGE) && props->image_path) ? (uint32_t)strlen(props->image_path) : 0;
  const uint32_t a11y_len =
      ((changed_mask & SUI_GTK4_PROP_ACCESSIBILITY) && props->accessibility_label)
          ? (uint32_t)strlen(props->accessibility_label)
          : 0;
  const uint32_t tooltip_len =
      ((changed_mask & SUI_GTK4_PROP_ACCESSIBILITY) && props->tooltip)
          ? (uint32_t)strlen(props->tooltip)
          : 0;
  const uint32_t picker_items_len =
      ((changed_mask & SUI_GTK4_PROP_PICKER_ITEMS) && props->picker_items_utf8)
          ? (uint32_t)strlen(props->picker_items_utf8)
          : 0;
  const uint32_t grad_stops =
      ((changed_mask & (SUI_GTK4_PROP_BACKGROUND | SUI_GTK4_PROP_GRADIENT)) &&
       props->has_gradient && props->grad_stop_count > 0 && props->grad_colors_argb)
          ? (uint32_t)props->grad_stop_count
          : 0;
  const uint32_t grad_has_locs = (grad_stops > 0 && props->grad_locations) ? 1 : 0;
  const uint32_t path_cnt =
      ((changed_mask & SUI_GTK4_PROP_PATH) && props->path_command_count > 0 && props->path_commands)
          ? (uint32_t)props->path_command_count
          : 0;

  fixed.text_len = text_len;
  fixed.placeholder_len = placeholder_len;
  fixed.font_family_len = font_family_len;
  fixed.image_path_len = image_path_len;
  fixed.a11y_len = a11y_len;
  fixed.tooltip_len = tooltip_len;
  fixed.picker_items_len = picker_items_len;
  fixed.grad_stop_count = grad_stops;
  fixed.grad_has_locations = grad_has_locs;
  fixed.path_command_count = path_cnt;

  uint32_t total_len = (uint32_t)sizeof(fixed) + text_len + placeholder_len + font_family_len +
                       image_path_len + a11y_len + tooltip_len + picker_items_len +
                       grad_stops * (uint32_t)sizeof(uint32_t) +
                       (grad_has_locs ? grad_stops * (uint32_t)sizeof(double) : 0) +
                       path_cnt * (uint32_t)sizeof(double);

  SuiGTK4WireHeader hdr = {SUI_GTK4_MSG_NODE_APPLY_PROPS, total_len};
  buf_reserve(&host->outbuf, sizeof(hdr) + total_len);
  buf_append(&host->outbuf, &hdr, sizeof(hdr));
  buf_append(&host->outbuf, &fixed, sizeof(fixed));
  if (text_len) buf_append(&host->outbuf, props->text, text_len);
  if (placeholder_len) buf_append(&host->outbuf, props->placeholder, placeholder_len);
  if (font_family_len) buf_append(&host->outbuf, props->font_family, font_family_len);
  if (image_path_len) buf_append(&host->outbuf, props->image_path, image_path_len);
  if (a11y_len) buf_append(&host->outbuf, props->accessibility_label, a11y_len);
  if (tooltip_len) buf_append(&host->outbuf, props->tooltip, tooltip_len);
  if (picker_items_len) buf_append(&host->outbuf, props->picker_items_utf8, picker_items_len);
  if (grad_stops) buf_append(&host->outbuf, props->grad_colors_argb, grad_stops * sizeof(uint32_t));
  if (grad_has_locs) buf_append(&host->outbuf, props->grad_locations, grad_stops * sizeof(double));
  if (path_cnt) buf_append(&host->outbuf, props->path_commands, path_cnt * sizeof(double));
}

void sui_gtk4_virtual_list_scroll_to(SuiGTK4Host *host, uint32_t list_id, int32_t index) {
  if (!host) return;
  if (host->in_process) {
    p_virtual_list_scroll_to(host->impl, list_id, index);
    return;
  }
  uint32_t args[2] = {list_id, (uint32_t)index};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_VIRTUAL_LIST_SCROLL_TO, args, sizeof(args));
  ipc_flush(host);
}

void sui_gtk4_scroll_to_offset(
    SuiGTK4Host *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated) {
  if (!host) return;
  if (host->in_process) {
    p_scroll_to_offset(host->impl, scroll_id, offset_x, offset_y, animated);
    return;
  }
  uint8_t args[4 + 8 + 8 + 4];
  memcpy(args, &scroll_id, 4);
  memcpy(args + 4, &offset_x, 8);
  memcpy(args + 12, &offset_y, 8);
  memcpy(args + 20, &animated, 4);
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_SCROLL_TO_OFFSET, args, sizeof(args));
  ipc_flush(host);
}

void sui_gtk4_host_commit(SuiGTK4Host *host) {
  if (!host) return;
  if (host->in_process) {
    p_host_commit(host->impl);
    return;
  }
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_COMMIT, NULL, 0);
  ipc_flush(host);
}

int32_t sui_gtk4_host_get_fd(SuiGTK4Host *host) {
  if (!host || host->in_process) return -1;
  return host->fd;
}

int32_t sui_gtk4_host_poll(SuiGTK4Host *host, int32_t timeout_ms) {
  if (!host) return 0;
  if (host->in_process) {
    return p_host_poll ? p_host_poll(host->impl, timeout_ms) : 0;
  }
  if (host->fd < 0 || host->closed) return -1;
  int count = 0;
  int rc = ipc_process_one(host, timeout_ms, 0, NULL);
  if (rc < 0) return -1;
  if (rc > 0) {
    count++;
    /* Drain any additional queued messages immediately without waiting. */
    while (!host->closed) {
      int more = ipc_process_one(host, 0, 0, NULL);
      if (more <= 0) break;
      count++;
    }
  }
  return count;
}

int32_t sui_gtk4_host_sync(SuiGTK4Host *host, int32_t settle_frames, int32_t timeout_ms) {
  if (!host) return 0;
  if (host->in_process) {
    return p_host_sync ? p_host_sync(host->impl, settle_frames, timeout_ms) : 1;
  }
  if (host->fd < 0 || host->closed) return 0;
  uint32_t seq = ++host->next_sync_seq;
  uint32_t args[2] = {seq, (uint32_t)(settle_frames < 0 ? 0 : settle_frames)};
  buf_append_msg(&host->outbuf, SUI_GTK4_MSG_SYNC, args, sizeof(args));
  if (!ipc_flush(host)) return 0;

  int got_sync = 0;
  struct timespec deadline;
  clock_gettime(CLOCK_MONOTONIC, &deadline);
  int eff_timeout = timeout_ms > 0 ? timeout_ms : 2000;
  deadline.tv_sec += eff_timeout / 1000;
  deadline.tv_nsec += (long)(eff_timeout % 1000) * 1000000L;
  if (deadline.tv_nsec >= 1000000000L) {
    deadline.tv_sec += 1;
    deadline.tv_nsec -= 1000000000L;
  }

  while (!got_sync && !host->closed) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    long rem = (deadline.tv_sec - now.tv_sec) * 1000L + (deadline.tv_nsec - now.tv_nsec) / 1000000L;
    if (rem <= 0) break;
    int rc = ipc_process_one(host, (int)rem, seq, &got_sync);
    if (rc <= 0) break;
  }
  return got_sync ? 1 : 0;
}

int32_t sui_gtk4_host_is_in_process(SuiGTK4Host *host) {
  return (host && host->in_process) ? 1 : 0;
}

#else

int32_t sui_gtk4_is_available(void) { return 0; }
int32_t sui_gtk4_bootstrap(void) { return 0; }
void sui_gtk4_shutdown(void) {}
const char *sui_gtk4_last_error(void) { return "GTK 4 host is Linux-only"; }
SuiGTK4Host *sui_gtk4_host_create(
    void *native_window_hint,
    const char *title,
    int32_t width,
    int32_t height,
    int32_t frameless,
    const SuiGTK4Callbacks *callbacks,
    void *context) {
  (void)native_window_hint; (void)title; (void)width; (void)height;
  (void)frameless; (void)callbacks; (void)context;
  return NULL;
}
void sui_gtk4_host_destroy(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_set_title(SuiGTK4Host *host, const char *title) { (void)host; (void)title; }
void sui_gtk4_host_resize(SuiGTK4Host *host, int32_t width_px, int32_t height_px) {
  (void)host; (void)width_px; (void)height_px;
}
void sui_gtk4_host_show(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_hide(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_set_root(SuiGTK4Host *host, uint32_t root_node_id) { (void)host; (void)root_node_id; }
void sui_gtk4_host_set_theme(SuiGTK4Host *host, int32_t is_dark) { (void)host; (void)is_dark; }
void sui_gtk4_host_set_background(SuiGTK4Host *host, int32_t has_bg, uint32_t argb) {
  (void)host; (void)has_bg; (void)argb;
}
void sui_gtk4_host_set_frameless(SuiGTK4Host *host, int32_t frameless) {
  (void)host; (void)frameless;
}
void sui_gtk4_host_set_min_size(SuiGTK4Host *host, int32_t min_width, int32_t min_height) {
  (void)host; (void)min_width; (void)min_height;
}
void sui_gtk4_host_minimize(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_set_maximized(SuiGTK4Host *host, int32_t maximized) {
  (void)host; (void)maximized;
}
void sui_gtk4_host_close(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_host_start_dragging(SuiGTK4Host *host) { (void)host; }
void sui_gtk4_node_create(SuiGTK4Host *host, uint32_t id, uint8_t kind) { (void)host; (void)id; (void)kind; }
void sui_gtk4_node_remove(SuiGTK4Host *host, uint32_t id) { (void)host; (void)id; }
void sui_gtk4_node_insert(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  (void)host; (void)parent_id; (void)child_id; (void)index;
}
void sui_gtk4_node_move(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index) {
  (void)host; (void)parent_id; (void)child_id; (void)index;
}
void sui_gtk4_node_apply_props(
    SuiGTK4Host *host,
    uint32_t id,
    uint64_t changed_mask,
    const SuiGTK4NodeProps *props) {
  (void)host; (void)id; (void)changed_mask; (void)props;
}
void sui_gtk4_virtual_list_scroll_to(SuiGTK4Host *host, uint32_t list_id, int32_t index) {
  (void)host; (void)list_id; (void)index;
}
void sui_gtk4_scroll_to_offset(
    SuiGTK4Host *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated) {
  (void)host; (void)scroll_id; (void)offset_x; (void)offset_y; (void)animated;
}
void sui_gtk4_host_commit(SuiGTK4Host *host) { (void)host; }
int32_t sui_gtk4_host_get_fd(SuiGTK4Host *host) { (void)host; return -1; }
int32_t sui_gtk4_host_poll(SuiGTK4Host *host, int32_t timeout_ms) { (void)host; (void)timeout_ms; return 0; }
int32_t sui_gtk4_host_sync(SuiGTK4Host *host, int32_t settle_frames, int32_t timeout_ms) {
  (void)host; (void)settle_frames; (void)timeout_ms; return 0;
}
int32_t sui_gtk4_host_is_in_process(SuiGTK4Host *host) { (void)host; return 0; }

#endif
