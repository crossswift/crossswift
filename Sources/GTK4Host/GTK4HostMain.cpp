#include "SwiftUIGTK4.h"
#include "GTK4Protocol.h"

#include <glib-unix.h>
#include <gtk/gtk.h>

#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <poll.h>
#include <signal.h>
#include <string>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <unistd.h>
#include <vector>

extern "C" {
const char *gtk4_impl_last_error(void);
int32_t gtk4_impl_bootstrap(void);
void gtk4_impl_shutdown(void);
void *gtk4_impl_host_create(
    void *, const char *, int32_t, int32_t, int32_t, const SuiGTK4Callbacks *, void *);
void gtk4_impl_host_destroy(void *);
void gtk4_impl_host_set_title(void *, const char *);
void gtk4_impl_host_resize(void *, int32_t, int32_t);
void gtk4_impl_host_show(void *);
void gtk4_impl_host_hide(void *);
void gtk4_impl_host_set_root(void *, uint32_t);
void gtk4_impl_host_set_theme(void *, int32_t);
void gtk4_impl_host_set_background(void *, int32_t, uint32_t);
void gtk4_impl_host_set_frameless(void *, int32_t);
void gtk4_impl_host_set_min_size(void *, int32_t, int32_t);
void gtk4_impl_host_minimize(void *);
void gtk4_impl_host_set_maximized(void *, int32_t);
void gtk4_impl_host_close(void *);
void gtk4_impl_host_start_dragging(void *);
void gtk4_impl_node_create(void *, uint32_t, uint8_t);
void gtk4_impl_node_remove(void *, uint32_t);
int32_t gtk4_impl_node_is_ancestor_or_self(void *, uint32_t, uint32_t);
void gtk4_impl_node_insert(void *, uint32_t, uint32_t, int32_t);
void gtk4_impl_node_move(void *, uint32_t, uint32_t, int32_t);
void gtk4_impl_node_apply_props(void *, uint32_t, uint64_t, const SuiGTK4NodeProps *);
void gtk4_impl_virtual_list_scroll_to(void *, uint32_t, int32_t);
void gtk4_impl_scroll_to_offset(void *, uint32_t, double, double, int32_t);
void gtk4_impl_host_commit(void *);
int32_t gtk4_impl_host_sync(void *, int32_t, int32_t);
}

namespace {

struct QueuedMsg {
  uint32_t type = 0;
  std::vector<uint8_t> payload;
};

struct IPCServer {
  int fd = -1;
  void *host = nullptr;
  GMainLoop *loop = nullptr;
  guint fd_source_id = 0;
  guint deferred_source_id = 0;
  uint32_t next_req_id = 1;
  bool running = true;
  int in_bind_callback = 0;
  uint32_t active_bind_list_id = 0;
  std::deque<QueuedMsg> deferred;
};

static bool write_all(int fd, const void *src, size_t n) {
  const uint8_t *p = static_cast<const uint8_t *>(src);
  size_t off = 0;
  while (off < n) {
    ssize_t w = send(fd, p + off, n - off, MSG_NOSIGNAL);
    if (w > 0) {
      off += static_cast<size_t>(w);
      continue;
    }
    if (w < 0 && errno == EINTR) continue;
    return false;
  }
  return true;
}

static bool send_msg(IPCServer *srv, uint32_t type, const void *payload, uint32_t len) {
  if (!srv || srv->fd < 0 || !srv->running) return false;
  SuiGTK4WireHeader hdr{type, len};
  if (!write_all(srv->fd, &hdr, sizeof(hdr))) {
    srv->running = false;
    return false;
  }
  if (len > 0 && payload && !write_all(srv->fd, payload, len)) {
    srv->running = false;
    return false;
  }
  return true;
}

static bool read_exact(int fd, void *dst, size_t n) {
  uint8_t *p = static_cast<uint8_t *>(dst);
  size_t got = 0;
  while (got < n) {
    ssize_t r = read(fd, p + got, n - got);
    if (r > 0) {
      got += static_cast<size_t>(r);
      continue;
    }
    if (r < 0 && errno == EINTR) continue;
    return false;
  }
  return true;
}

static bool has_readable_data(int fd) {
  struct pollfd pfd;
  pfd.fd = fd;
  pfd.events = POLLIN;
  pfd.revents = 0;
  return poll(&pfd, 1, 0) > 0 && (pfd.revents & (POLLIN | POLLHUP | POLLERR));
}

static bool dispatch_incoming_message(
    IPCServer *srv,
    uint32_t expect_resp_type,
    uint32_t expect_req_id,
    bool *got_resp,
    uint32_t *out_resp_val);

/* ---------------- GTK4 callbacks forwarding back to Swift host ---------------- */

static void cb_on_tap(void *ctx, uint32_t node_id) {
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_TAP, &node_id, 4);
}

static void cb_on_double_tap(void *ctx, uint32_t node_id) {
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_DOUBLE_TAP, &node_id, 4);
}

static void cb_on_hover(void *ctx, uint32_t node_id, int32_t hovered) {
  uint32_t args[2] = {node_id, static_cast<uint32_t>(hovered)};
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_HOVER, args, sizeof(args));
}

static void cb_on_secondary_tap(void *ctx, uint32_t node_id, double x, double y) {
  uint8_t buf[20];
  std::memcpy(buf, &node_id, 4);
  std::memcpy(buf + 4, &x, 8);
  std::memcpy(buf + 12, &y, 8);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_SECONDARY_TAP, buf, sizeof(buf));
}

static void cb_on_drag(
    void *ctx,
    uint32_t node_id,
    int32_t phase,
    double start_x,
    double start_y,
    double cur_x,
    double cur_y) {
  uint8_t buf[40];
  std::memcpy(buf, &node_id, 4);
  std::memcpy(buf + 4, &phase, 4);
  std::memcpy(buf + 8, &start_x, 8);
  std::memcpy(buf + 16, &start_y, 8);
  std::memcpy(buf + 24, &cur_x, 8);
  std::memcpy(buf + 32, &cur_y, 8);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_DRAG, buf, sizeof(buf));
}

static void cb_on_node_size_changed(void *ctx, uint32_t node_id, double width, double height) {
  uint8_t buf[20];
  std::memcpy(buf, &node_id, 4);
  std::memcpy(buf + 4, &width, 8);
  std::memcpy(buf + 12, &height, 8);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_NODE_SIZE_CHANGED, buf, sizeof(buf));
}

static void cb_on_text_changed(void *ctx, uint32_t node_id, const char *utf8_text) {
  const char *s = utf8_text ? utf8_text : "";
  size_t len = std::strlen(s);
  std::vector<uint8_t> buf(4 + len);
  std::memcpy(buf.data(), &node_id, 4);
  if (len > 0) std::memcpy(buf.data() + 4, s, len);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_TEXT_CHANGED, buf.data(), static_cast<uint32_t>(buf.size()));
}

static void cb_on_bool_changed(void *ctx, uint32_t node_id, int32_t val) {
  uint32_t args[2] = {node_id, static_cast<uint32_t>(val)};
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_BOOL_CHANGED, args, sizeof(args));
}

static void cb_on_double_changed(void *ctx, uint32_t node_id, double val) {
  uint8_t buf[12];
  std::memcpy(buf, &node_id, 4);
  std::memcpy(buf + 4, &val, 8);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_DOUBLE_CHANGED, buf, sizeof(buf));
}

static void cb_on_int_changed(void *ctx, uint32_t node_id, int32_t val) {
  uint32_t args[2] = {node_id, static_cast<uint32_t>(val)};
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_INT_CHANGED, args, sizeof(args));
}

static void cb_on_recycle_row(void *ctx, uint32_t list_id, uint64_t slot_id) {
  uint8_t buf[12];
  std::memcpy(buf, &list_id, 4);
  std::memcpy(buf + 4, &slot_id, 8);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_RECYCLE_ROW, buf, sizeof(buf));
}

static void cb_on_teardown_row(void *ctx, uint32_t list_id, uint64_t slot_id) {
  uint8_t buf[12];
  std::memcpy(buf, &list_id, 4);
  std::memcpy(buf + 4, &slot_id, 8);
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_TEARDOWN_ROW, buf, sizeof(buf));
}

static void cb_on_window_resized(void *ctx, int32_t width, int32_t height) {
  int32_t args[2] = {width, height};
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_WINDOW_RESIZED, args, sizeof(args));
}

static void cb_on_window_closed(void *ctx) {
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_WINDOW_CLOSED, nullptr, 0);
}

static void cb_on_window_state_changed(
    void *ctx, int32_t is_maximized, int32_t is_fullscreen, int32_t is_focused) {
  int32_t args[3] = {is_maximized, is_fullscreen, is_focused};
  send_msg(static_cast<IPCServer *>(ctx), SUI_GTK4_MSG_EVT_WINDOW_STATE_CHANGED, args, sizeof(args));
}

static uint32_t cb_on_bind_row(void *ctx, uint32_t list_id, uint64_t slot_id, int32_t row_index) {
  auto *srv = static_cast<IPCServer *>(ctx);
  if (!srv || !srv->running) return 0;

  uint32_t req_id = srv->next_req_id++;
  uint8_t req[20];
  std::memcpy(req, &req_id, 4);
  std::memcpy(req + 4, &list_id, 4);
  std::memcpy(req + 8, &slot_id, 8);
  std::memcpy(req + 16, &row_index, 4);
  if (!send_msg(srv, SUI_GTK4_MSG_REQ_BIND_ROW, req, sizeof(req))) return 0;

  /* Synchronously process row creation/update mutations Swift sends while binding this row
   * until RESP_BIND_ROW(req_id) arrives. Non-row mutations (scrolls, host resize/root/shutdown,
   * or removals targeting the active list/ancestors) are deferred until after GtkListView
   * finishes its current bind callback so GTK 4 never sees re-entrant layout/unroot mutation. */
  uint32_t prev_list_id = srv->active_bind_list_id;
  srv->active_bind_list_id = list_id;
  srv->in_bind_callback++;

  bool got = false;
  uint32_t bound_root = 0;
  while (srv->running && !got) {
    if (!dispatch_incoming_message(srv, SUI_GTK4_MSG_RESP_BIND_ROW, req_id, &got, &bound_root)) {
      break;
    }
  }

  srv->in_bind_callback--;
  srv->active_bind_list_id = prev_list_id;
  return bound_root;
}

static int32_t cb_on_key_down(void *ctx, uint32_t keyval, int32_t modifiers) {
  auto *srv = static_cast<IPCServer *>(ctx);
  if (!srv || !srv->running) return 0;

  uint32_t req_id = srv->next_req_id++;
  uint32_t req[3] = {req_id, keyval, static_cast<uint32_t>(modifiers)};
  if (!send_msg(srv, SUI_GTK4_MSG_REQ_KEY_DOWN, req, sizeof(req))) return 0;

  bool got = false;
  uint32_t handled = 0;
  while (srv->running && !got) {
    if (!dispatch_incoming_message(srv, SUI_GTK4_MSG_RESP_KEY_DOWN, req_id, &got, &handled)) {
      break;
    }
  }
  return static_cast<int32_t>(handled);
}

static void handle_apply_props(IPCServer *srv, const uint8_t *payload, uint32_t len) {
  if (!srv->host || len < sizeof(SuiGTK4WirePropsFixed)) return;
  SuiGTK4WirePropsFixed f;
  std::memcpy(&f, payload, sizeof(f));
  size_t off = sizeof(f);

  auto read_str = [&](uint32_t slen, std::string &dst) -> const char * {
    if (slen == 0 || off + slen > len) return "";
    dst.assign(reinterpret_cast<const char *>(payload + off), slen);
    off += slen;
    return dst.c_str();
  };

  std::string s_text, s_placeholder, s_font, s_image, s_a11y, s_tooltip, s_picker;
  SuiGTK4NodeProps p{};
  p.text = read_str(f.text_len, s_text);
  p.placeholder = read_str(f.placeholder_len, s_placeholder);
  p.font_family = read_str(f.font_family_len, s_font);
  p.image_path = read_str(f.image_path_len, s_image);
  p.accessibility_label = read_str(f.a11y_len, s_a11y);
  p.tooltip = read_str(f.tooltip_len, s_tooltip);
  p.picker_items_utf8 = read_str(f.picker_items_len, s_picker);

  std::vector<uint32_t> grad_colors;
  if (f.grad_stop_count > 0 && off + f.grad_stop_count * sizeof(uint32_t) <= len) {
    grad_colors.resize(f.grad_stop_count);
    std::memcpy(grad_colors.data(), payload + off, f.grad_stop_count * sizeof(uint32_t));
    off += f.grad_stop_count * sizeof(uint32_t);
    p.grad_colors_argb = grad_colors.data();
    p.grad_stop_count = static_cast<int32_t>(f.grad_stop_count);
  }
  std::vector<double> grad_locs;
  if (f.grad_has_locations && f.grad_stop_count > 0 && off + f.grad_stop_count * sizeof(double) <= len) {
    grad_locs.resize(f.grad_stop_count);
    std::memcpy(grad_locs.data(), payload + off, f.grad_stop_count * sizeof(double));
    off += f.grad_stop_count * sizeof(double);
    p.grad_locations = grad_locs.data();
  }
  std::vector<double> path_cmds;
  if (f.path_command_count > 0 && off + f.path_command_count * sizeof(double) <= len) {
    path_cmds.resize(f.path_command_count);
    std::memcpy(path_cmds.data(), payload + off, f.path_command_count * sizeof(double));
    off += f.path_command_count * sizeof(double);
    p.path_commands = path_cmds.data();
    p.path_command_count = static_cast<int32_t>(f.path_command_count);
  }

  p.font_size = f.font_size;
  p.font_weight = f.font_weight;
  p.text_alignment = f.text_alignment;
  p.line_limit = f.line_limit;
  p.multiline = f.multiline;
  p.secure = f.secure;
  p.plain_text_field = f.plain_text_field;
  p.focus_requested = f.focus_requested;
  p.is_styled_button = f.is_styled_button;

  p.has_foreground = f.has_foreground;
  p.foreground_argb = f.foreground_argb;
  p.has_background = f.has_background;
  p.background_argb = f.background_argb;
  p.has_border = f.has_border;
  p.border_argb = f.border_argb;
  p.border_width = f.border_width;
  p.corner_radius = f.corner_radius;
  p.opacity = f.opacity;
  p.visible = f.visible;
  p.enabled = f.enabled;
  p.hit_testing = f.hit_testing;
  p.clipped = f.clipped;

  p.has_shadow = f.has_shadow;
  p.shadow_argb = f.shadow_argb;
  p.shadow_radius = f.shadow_radius;
  p.shadow_offset_x = f.shadow_offset_x;
  p.shadow_offset_y = f.shadow_offset_y;

  p.pad_top = f.pad_top;
  p.pad_leading = f.pad_leading;
  p.pad_bottom = f.pad_bottom;
  p.pad_trailing = f.pad_trailing;
  p.margin_top = f.margin_top;
  p.margin_leading = f.margin_leading;
  p.margin_bottom = f.margin_bottom;
  p.margin_trailing = f.margin_trailing;

  p.width = f.width;
  p.height = f.height;
  p.min_width = f.min_width;
  p.min_height = f.min_height;
  p.max_width = f.max_width;
  p.max_height = f.max_height;
  p.fill_width = f.fill_width;
  p.fill_height = f.fill_height;

  p.spacing = f.spacing;
  p.horizontal_alignment = f.horizontal_alignment;
  p.vertical_alignment = f.vertical_alignment;
  p.offset_x = f.offset_x;
  p.offset_y = f.offset_y;
  p.flex = f.flex;
  p.spacer_min_length = f.spacer_min_length;

  p.scroll_axes = f.scroll_axes;
  p.shows_scroll_indicators = f.shows_scroll_indicators;

  p.bool_value = f.bool_value;
  p.double_value = f.double_value;
  p.min_value = f.min_value;
  p.max_value = f.max_value;
  p.step_value = f.step_value;
  p.is_indeterminate = f.is_indeterminate;

  p.aspect_fit = f.aspect_fit;

  p.virtual_list_count = f.virtual_list_count;
  p.virtual_list_axis = f.virtual_list_axis;
  p.virtual_list_spacing = f.virtual_list_spacing;
  p.virtual_list_grid_lanes = f.virtual_list_grid_lanes;
  p.virtual_list_revision = f.virtual_list_revision;

  p.has_tap_action = f.has_tap_action;
  p.has_double_tap_action = f.has_double_tap_action;
  p.has_hover_action = f.has_hover_action;
  p.has_secondary_action = f.has_secondary_action;
  p.has_drag_action = f.has_drag_action;
  p.reports_size = f.reports_size;
  p.has_text_action = f.has_text_action;
  p.has_bool_action = f.has_bool_action;
  p.has_double_action = f.has_double_action;
  p.has_int_action = f.has_int_action;
  p.color_scheme = f.color_scheme;
  p.picker_selected_index = f.picker_selected_index;

  p.has_gradient = f.has_gradient;
  p.grad_start_x = f.grad_start_x;
  p.grad_start_y = f.grad_start_y;
  p.grad_end_x = f.grad_end_x;
  p.grad_end_y = f.grad_end_y;
  p.path_fill_rule = f.path_fill_rule;
  p.non_sizing_layer = f.non_sizing_layer;
  p.popup_anchor_id = f.popup_anchor_id;
  p.popup_style = f.popup_style;
  p.popup_edge = f.popup_edge;
  p.has_popup_point = f.has_popup_point;
  p.popup_point_x = f.popup_point_x;
  p.popup_point_y = f.popup_point_y;

  gtk4_impl_node_apply_props(srv->host, f.node_id, f.changed_mask, &p);
}

static bool execute_message(IPCServer *srv, uint32_t type, const std::vector<uint8_t> &payload, uint32_t payload_len);

static gboolean on_drain_deferred(gpointer user_data) {
  auto *srv = static_cast<IPCServer *>(user_data);
  srv->deferred_source_id = 0;
  if (!srv || !srv->running) return G_SOURCE_REMOVE;
  while (srv->running && srv->in_bind_callback == 0 && !srv->deferred.empty()) {
    QueuedMsg msg = std::move(srv->deferred.front());
    srv->deferred.pop_front();
    uint32_t plen = msg.payload.empty() ? 0 : static_cast<uint32_t>(msg.payload.size() - 1);
    if (!execute_message(srv, msg.type, msg.payload, plen)) {
      break;
    }
  }
  return G_SOURCE_REMOVE;
}

static void schedule_drain_deferred(IPCServer *srv) {
  if (!srv || srv->deferred_source_id != 0 || srv->deferred.empty()) return;
  srv->deferred_source_id = g_idle_add_full(G_PRIORITY_HIGH_IDLE, on_drain_deferred, srv, nullptr);
}

static bool should_defer_during_bind(IPCServer *srv, uint32_t type, const std::vector<uint8_t> &payload, uint32_t payload_len) {
  switch (type) {
    case SUI_GTK4_MSG_SCROLL_TO_OFFSET:
    case SUI_GTK4_MSG_VIRTUAL_LIST_SCROLL_TO:
    case SUI_GTK4_MSG_HOST_SET_ROOT:
    case SUI_GTK4_MSG_HOST_RESIZE:
    case SUI_GTK4_MSG_HOST_SHOW:
    case SUI_GTK4_MSG_HOST_HIDE:
    case SUI_GTK4_MSG_HOST_SET_THEME:
    case SUI_GTK4_MSG_HOST_SET_BACKGROUND:
    case SUI_GTK4_MSG_SYNC:
    case SUI_GTK4_MSG_SHUTDOWN:
      return true;
    case SUI_GTK4_MSG_NODE_INSERT:
    case SUI_GTK4_MSG_NODE_MOVE:
      if (srv->host && payload_len >= 4) {
        uint32_t parent_id = 0;
        std::memcpy(&parent_id, payload.data(), 4);
        if (parent_id == 0 ||
            gtk4_impl_node_is_ancestor_or_self(srv->host, parent_id, srv->active_bind_list_id)) {
          return true;
        }
      }
      return false;
    case SUI_GTK4_MSG_NODE_REMOVE:
      if (srv->host && payload_len >= 4) {
        uint32_t id = 0;
        std::memcpy(&id, payload.data(), 4);
        if (gtk4_impl_node_is_ancestor_or_self(srv->host, id, srv->active_bind_list_id)) {
          return true;
        }
      }
      return false;
    default:
      return false;
  }
}

static bool dispatch_incoming_message(
    IPCServer *srv,
    uint32_t expect_resp_type,
    uint32_t expect_req_id,
    bool *got_resp,
    uint32_t *out_resp_val) {
  SuiGTK4WireHeader hdr{};
  if (!read_exact(srv->fd, &hdr, sizeof(hdr))) {
    srv->running = false;
    if (srv->loop) g_main_loop_quit(srv->loop);
    return false;
  }

  std::vector<uint8_t> payload(hdr.payload_len + 1, 0);
  if (hdr.payload_len > 0 && !read_exact(srv->fd, payload.data(), hdr.payload_len)) {
    srv->running = false;
    if (srv->loop) g_main_loop_quit(srv->loop);
    return false;
  }

  if (expect_resp_type != 0 && hdr.type == expect_resp_type && hdr.payload_len >= 8) {
    uint32_t rid = 0, val = 0;
    std::memcpy(&rid, payload.data(), 4);
    std::memcpy(&val, payload.data() + 4, 4);
    if (rid == expect_req_id) {
      if (got_resp) *got_resp = true;
      if (out_resp_val) *out_resp_val = val;
      return true;
    }
  }

  if (srv->in_bind_callback > 0 && should_defer_during_bind(srv, hdr.type, payload, hdr.payload_len)) {
    bool is_shutdown = (hdr.type == SUI_GTK4_MSG_SHUTDOWN);
    srv->deferred.push_back(QueuedMsg{hdr.type, std::move(payload)});
    schedule_drain_deferred(srv);
    if (is_shutdown) {
      /* Abort synchronous bind wait so GtkListView unwinds cleanly before shutdown runs. */
      return false;
    }
    return true;
  }

  return execute_message(srv, hdr.type, payload, hdr.payload_len);
}

static bool execute_message(IPCServer *srv, uint32_t type, const std::vector<uint8_t> &payload, uint32_t payload_len) {
  switch (type) {
    case SUI_GTK4_MSG_HOST_CREATE: {
      int32_t w = 800, h = 600, frameless = 0;
      uint32_t tlen = 0;
      std::string title = "CrossSwiftUI";
      if (payload_len >= 16) {
        std::memcpy(&w, payload.data(), 4);
        std::memcpy(&h, payload.data() + 4, 4);
        std::memcpy(&frameless, payload.data() + 8, 4);
        std::memcpy(&tlen, payload.data() + 12, 4);
        if (tlen > 0 && 16 + tlen <= payload_len) {
          title.assign(reinterpret_cast<const char *>(payload.data() + 16), tlen);
        }
      }
      SuiGTK4Callbacks cbs{};
      cbs.on_tap = cb_on_tap;
      cbs.on_double_tap = cb_on_double_tap;
      cbs.on_hover = cb_on_hover;
      cbs.on_secondary_tap = cb_on_secondary_tap;
      cbs.on_drag = cb_on_drag;
      cbs.on_node_size_changed = cb_on_node_size_changed;
      cbs.on_text_changed = cb_on_text_changed;
      cbs.on_bool_changed = cb_on_bool_changed;
      cbs.on_double_changed = cb_on_double_changed;
      cbs.on_int_changed = cb_on_int_changed;
      cbs.on_bind_row = cb_on_bind_row;
      cbs.on_recycle_row = cb_on_recycle_row;
      cbs.on_teardown_row = cb_on_teardown_row;
      cbs.on_key_down = cb_on_key_down;
      cbs.on_window_resized = cb_on_window_resized;
      cbs.on_window_closed = cb_on_window_closed;
      cbs.on_window_state_changed = cb_on_window_state_changed;

      srv->host = gtk4_impl_host_create(nullptr, title.c_str(), w, h, frameless, &cbs, srv);
      int32_t ok = srv->host ? 1 : 0;
      const char *err = ok ? "" : gtk4_impl_last_error();
      size_t elen = std::strlen(err);
      std::vector<uint8_t> resp(4 + elen);
      std::memcpy(resp.data(), &ok, 4);
      if (elen > 0) std::memcpy(resp.data() + 4, err, elen);
      send_msg(srv, SUI_GTK4_MSG_EVT_READY, resp.data(), static_cast<uint32_t>(resp.size()));
      if (!ok) {
        srv->running = false;
        if (srv->loop) g_main_loop_quit(srv->loop);
      }
      break;
    }
    case SUI_GTK4_MSG_HOST_SET_TITLE:
      if (srv->host) gtk4_impl_host_set_title(srv->host, reinterpret_cast<const char *>(payload.data()));
      break;
    case SUI_GTK4_MSG_HOST_RESIZE:
      if (srv->host && payload_len >= 8) {
        int32_t w = 0, h = 0;
        std::memcpy(&w, payload.data(), 4);
        std::memcpy(&h, payload.data() + 4, 4);
        gtk4_impl_host_resize(srv->host, w, h);
      }
      break;
    case SUI_GTK4_MSG_HOST_SHOW:
      if (srv->host) gtk4_impl_host_show(srv->host);
      break;
    case SUI_GTK4_MSG_HOST_HIDE:
      if (srv->host) gtk4_impl_host_hide(srv->host);
      break;
    case SUI_GTK4_MSG_HOST_SET_ROOT:
      if (srv->host && payload_len >= 4) {
        uint32_t rid = 0;
        std::memcpy(&rid, payload.data(), 4);
        gtk4_impl_host_set_root(srv->host, rid);
      }
      break;
    case SUI_GTK4_MSG_HOST_SET_THEME:
      if (srv->host && payload_len >= 4) {
        int32_t dark = 0;
        std::memcpy(&dark, payload.data(), 4);
        gtk4_impl_host_set_theme(srv->host, dark);
      }
      break;
    case SUI_GTK4_MSG_HOST_SET_BACKGROUND:
      if (srv->host && payload_len >= 8) {
        uint32_t has_bg = 0, argb = 0;
        std::memcpy(&has_bg, payload.data(), 4);
        std::memcpy(&argb, payload.data() + 4, 4);
        gtk4_impl_host_set_background(srv->host, static_cast<int32_t>(has_bg), argb);
      }
      break;
    case SUI_GTK4_MSG_HOST_SET_FRAMELESS:
      if (srv->host && payload_len >= 4) {
        int32_t frameless = 0;
        std::memcpy(&frameless, payload.data(), 4);
        gtk4_impl_host_set_frameless(srv->host, frameless);
      }
      break;
    case SUI_GTK4_MSG_HOST_SET_MIN_SIZE:
      if (srv->host && payload_len >= 8) {
        int32_t min_w = 0, min_h = 0;
        std::memcpy(&min_w, payload.data(), 4);
        std::memcpy(&min_h, payload.data() + 4, 4);
        gtk4_impl_host_set_min_size(srv->host, min_w, min_h);
      }
      break;
    case SUI_GTK4_MSG_HOST_MINIMIZE:
      if (srv->host) gtk4_impl_host_minimize(srv->host);
      break;
    case SUI_GTK4_MSG_HOST_SET_MAXIMIZED:
      if (srv->host && payload_len >= 4) {
        int32_t maximized = 0;
        std::memcpy(&maximized, payload.data(), 4);
        gtk4_impl_host_set_maximized(srv->host, maximized);
      }
      break;
    case SUI_GTK4_MSG_HOST_CLOSE:
      if (srv->host) gtk4_impl_host_close(srv->host);
      break;
    case SUI_GTK4_MSG_HOST_START_DRAGGING:
      if (srv->host) gtk4_impl_host_start_dragging(srv->host);
      break;
    case SUI_GTK4_MSG_NODE_CREATE:
      if (srv->host && payload_len >= 8) {
        uint32_t id = 0, kind = 0;
        std::memcpy(&id, payload.data(), 4);
        std::memcpy(&kind, payload.data() + 4, 4);
        gtk4_impl_node_create(srv->host, id, static_cast<uint8_t>(kind));
      }
      break;
    case SUI_GTK4_MSG_NODE_REMOVE:
      if (srv->host && payload_len >= 4) {
        uint32_t id = 0;
        std::memcpy(&id, payload.data(), 4);
        gtk4_impl_node_remove(srv->host, id);
      }
      break;
    case SUI_GTK4_MSG_NODE_INSERT:
      if (srv->host && payload_len >= 12) {
        uint32_t pid = 0, cid = 0;
        int32_t idx = 0;
        std::memcpy(&pid, payload.data(), 4);
        std::memcpy(&cid, payload.data() + 4, 4);
        std::memcpy(&idx, payload.data() + 8, 4);
        gtk4_impl_node_insert(srv->host, pid, cid, idx);
      }
      break;
    case SUI_GTK4_MSG_NODE_MOVE:
      if (srv->host && payload_len >= 12) {
        uint32_t pid = 0, cid = 0;
        int32_t idx = 0;
        std::memcpy(&pid, payload.data(), 4);
        std::memcpy(&cid, payload.data() + 4, 4);
        std::memcpy(&idx, payload.data() + 8, 4);
        gtk4_impl_node_move(srv->host, pid, cid, idx);
      }
      break;
    case SUI_GTK4_MSG_NODE_APPLY_PROPS:
      handle_apply_props(srv, payload.data(), payload_len);
      break;
    case SUI_GTK4_MSG_VIRTUAL_LIST_SCROLL_TO:
      if (srv->host && payload_len >= 8) {
        uint32_t lid = 0;
        int32_t idx = 0;
        std::memcpy(&lid, payload.data(), 4);
        std::memcpy(&idx, payload.data() + 4, 4);
        gtk4_impl_virtual_list_scroll_to(srv->host, lid, idx);
      }
      break;
    case SUI_GTK4_MSG_SCROLL_TO_OFFSET:
      if (srv->host && payload_len >= 24) {
        uint32_t sid = 0;
        double ox = 0, oy = 0;
        int32_t anim = 0;
        std::memcpy(&sid, payload.data(), 4);
        std::memcpy(&ox, payload.data() + 4, 8);
        std::memcpy(&oy, payload.data() + 12, 8);
        std::memcpy(&anim, payload.data() + 20, 4);
        gtk4_impl_scroll_to_offset(srv->host, sid, ox, oy, anim);
      }
      break;
    case SUI_GTK4_MSG_COMMIT:
      if (srv->host) gtk4_impl_host_commit(srv->host);
      break;
    case SUI_GTK4_MSG_SYNC:
      if (srv->host && payload_len >= 8) {
        uint32_t seq = 0, settle = 0;
        std::memcpy(&seq, payload.data(), 4);
        std::memcpy(&settle, payload.data() + 4, 4);
        gtk4_impl_host_sync(srv->host, static_cast<int32_t>(settle), 1500);
        send_msg(srv, SUI_GTK4_MSG_EVT_SYNC_ACK, &seq, 4);
      }
      break;
    case SUI_GTK4_MSG_SHUTDOWN:
      srv->running = false;
      if (srv->loop) g_main_loop_quit(srv->loop);
      return false;
    default:
      break;
  }
  return true;
}

static gboolean on_fd_readable(gint /*fd*/, GIOCondition cond, gpointer user_data) {
  auto *srv = static_cast<IPCServer *>(user_data);
  if (cond & (G_IO_HUP | G_IO_ERR | G_IO_NVAL)) {
    srv->running = false;
    srv->fd_source_id = 0;
    if (srv->loop) g_main_loop_quit(srv->loop);
    return G_SOURCE_REMOVE;
  }
  while (srv->running && srv->in_bind_callback == 0 && !srv->deferred.empty()) {
    QueuedMsg msg = std::move(srv->deferred.front());
    srv->deferred.pop_front();
    uint32_t plen = msg.payload.empty() ? 0 : static_cast<uint32_t>(msg.payload.size() - 1);
    if (!execute_message(srv, msg.type, msg.payload, plen)) {
      srv->fd_source_id = 0;
      return G_SOURCE_REMOVE;
    }
  }
  while (srv->running && has_readable_data(srv->fd)) {
    if (!dispatch_incoming_message(srv, 0, 0, nullptr, nullptr)) {
      srv->fd_source_id = 0;
      return G_SOURCE_REMOVE;
    }
  }
  if (!srv->running) {
    srv->fd_source_id = 0;
    return G_SOURCE_REMOVE;
  }
  return G_SOURCE_CONTINUE;
}

} // namespace

int main(int argc, char **argv) {
  /* Auto-exit if parent process dies unexpectedly so no orphan windows linger. */
  prctl(PR_SET_PDEATHSIG, SIGTERM);
  signal(SIGPIPE, SIG_IGN);

  int fd = -1;
  for (int i = 1; i + 1 < argc; ++i) {
    if (std::strcmp(argv[i], "--fd") == 0) {
      fd = std::atoi(argv[i + 1]);
    }
  }
  if (fd < 0) {
    std::fprintf(stderr, "Usage: CrossSwiftUIGTK4Host --fd <socket_fd>\n");
    return 2;
  }

  IPCServer srv;
  srv.fd = fd;
  srv.loop = g_main_loop_new(nullptr, FALSE);
  srv.fd_source_id = g_unix_fd_add(
      fd,
      static_cast<GIOCondition>(G_IO_IN | G_IO_HUP | G_IO_ERR),
      on_fd_readable,
      &srv);

  g_main_loop_run(srv.loop);

  if (srv.deferred_source_id) g_source_remove(srv.deferred_source_id);
  if (srv.fd_source_id) g_source_remove(srv.fd_source_id);
  if (srv.host) gtk4_impl_host_destroy(srv.host);
  gtk4_impl_shutdown();
  g_main_loop_unref(srv.loop);
  close(fd);
  return 0;
}
