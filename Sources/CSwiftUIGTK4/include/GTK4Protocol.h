#ifndef CROSS_SWIFTUI_GTK4_PROTOCOL_H
#define CROSS_SWIFTUI_GTK4_PROTOCOL_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Binary message framing over AF_UNIX SOCK_STREAM between GTK4Loader and CrossSwiftUIGTK4Host.
 * Used transparently whenever libgtk-3.so is already loaded in the host process (since GTK 4
 * forbids GTK 2/3 symbols in the same process). When no GTK 2/3 symbols exist in-process,
 * GTK4Loader calls libCrossSwiftUIGTK4.so directly with zero IPC. */

enum SuiGTK4WireMsgType {
  /* Host -> GTK4Host commands */
  SUI_GTK4_MSG_HOST_CREATE = 1,
  SUI_GTK4_MSG_HOST_SET_TITLE = 2,
  SUI_GTK4_MSG_HOST_RESIZE = 3,
  SUI_GTK4_MSG_HOST_SHOW = 4,
  SUI_GTK4_MSG_HOST_HIDE = 5,
  SUI_GTK4_MSG_HOST_SET_ROOT = 6,
  SUI_GTK4_MSG_HOST_SET_THEME = 7,
  SUI_GTK4_MSG_HOST_SET_BACKGROUND = 8,
  SUI_GTK4_MSG_NODE_CREATE = 9,
  SUI_GTK4_MSG_NODE_REMOVE = 10,
  SUI_GTK4_MSG_NODE_INSERT = 11,
  SUI_GTK4_MSG_NODE_MOVE = 12,
  SUI_GTK4_MSG_NODE_APPLY_PROPS = 13,
  SUI_GTK4_MSG_VIRTUAL_LIST_SCROLL_TO = 14,
  SUI_GTK4_MSG_SCROLL_TO_OFFSET = 15,
  SUI_GTK4_MSG_COMMIT = 16,
  SUI_GTK4_MSG_SYNC = 17,
  SUI_GTK4_MSG_SHUTDOWN = 18,
  SUI_GTK4_MSG_RESP_BIND_ROW = 19,
  SUI_GTK4_MSG_RESP_KEY_DOWN = 20,
  SUI_GTK4_MSG_HOST_SET_FRAMELESS = 21,
  SUI_GTK4_MSG_HOST_SET_MIN_SIZE = 22,
  SUI_GTK4_MSG_HOST_MINIMIZE = 23,
  SUI_GTK4_MSG_HOST_SET_MAXIMIZED = 24,
  SUI_GTK4_MSG_HOST_CLOSE = 25,
  SUI_GTK4_MSG_HOST_START_DRAGGING = 26,

  /* GTK4Host -> Host events & synchronous requests */
  SUI_GTK4_MSG_EVT_READY = 100,
  SUI_GTK4_MSG_EVT_TAP = 101,
  SUI_GTK4_MSG_EVT_HOVER = 102,
  SUI_GTK4_MSG_EVT_TEXT_CHANGED = 103,
  SUI_GTK4_MSG_EVT_BOOL_CHANGED = 104,
  SUI_GTK4_MSG_EVT_DOUBLE_CHANGED = 105,
  SUI_GTK4_MSG_EVT_INT_CHANGED = 106,
  SUI_GTK4_MSG_EVT_RECYCLE_ROW = 107,
  SUI_GTK4_MSG_EVT_TEARDOWN_ROW = 108,
  SUI_GTK4_MSG_EVT_WINDOW_RESIZED = 109,
  SUI_GTK4_MSG_EVT_WINDOW_CLOSED = 110,
  SUI_GTK4_MSG_EVT_SYNC_ACK = 111,
  SUI_GTK4_MSG_REQ_BIND_ROW = 112,
  SUI_GTK4_MSG_REQ_KEY_DOWN = 113,
  SUI_GTK4_MSG_EVT_DOUBLE_TAP = 114,
  SUI_GTK4_MSG_EVT_SECONDARY_TAP = 115,
  SUI_GTK4_MSG_EVT_DRAG = 116,
  SUI_GTK4_MSG_EVT_NODE_SIZE_CHANGED = 117,
  SUI_GTK4_MSG_EVT_WINDOW_STATE_CHANGED = 118,
};

typedef struct SuiGTK4WireHeader {
  uint32_t type;
  uint32_t payload_len;
} SuiGTK4WireHeader;

/* Fixed scalar portion of SuiGTK4NodeProps serialized ahead of variable-length strings & arrays. */
typedef struct SuiGTK4WirePropsFixed {
  uint32_t node_id;
  uint32_t reserved;
  uint64_t changed_mask;

  double font_size;
  int32_t font_weight;
  int32_t text_alignment;
  int32_t line_limit;
  int32_t multiline;
  int32_t secure;
  int32_t plain_text_field;
  int32_t focus_requested;
  int32_t is_styled_button;

  int32_t has_foreground;
  uint32_t foreground_argb;
  int32_t has_background;
  uint32_t background_argb;
  int32_t has_border;
  uint32_t border_argb;
  double border_width;
  double corner_radius;
  double opacity;
  int32_t visible;
  int32_t enabled;
  int32_t hit_testing;
  int32_t clipped;

  int32_t has_shadow;
  uint32_t shadow_argb;
  double shadow_radius;
  double shadow_offset_x;
  double shadow_offset_y;

  double pad_top;
  double pad_leading;
  double pad_bottom;
  double pad_trailing;
  double margin_top;
  double margin_leading;
  double margin_bottom;
  double margin_trailing;

  double width;
  double height;
  double min_width;
  double min_height;
  double max_width;
  double max_height;
  int32_t fill_width;
  int32_t fill_height;

  double spacing;
  int32_t horizontal_alignment;
  int32_t vertical_alignment;
  double offset_x;
  double offset_y;
  double flex;
  double spacer_min_length;

  int32_t scroll_axes;
  int32_t shows_scroll_indicators;

  int32_t bool_value;
  double double_value;
  double min_value;
  double max_value;
  double step_value;
  int32_t is_indeterminate;

  int32_t aspect_fit;

  int32_t virtual_list_count;
  int32_t virtual_list_axis;
  double virtual_list_spacing;
  int32_t virtual_list_grid_lanes;
  uint64_t virtual_list_revision;

  int32_t has_tap_action;
  int32_t has_double_tap_action;
  int32_t has_hover_action;
  int32_t has_secondary_action;
  int32_t has_drag_action;
  int32_t reports_size;
  int32_t has_text_action;
  int32_t has_bool_action;
  int32_t has_double_action;
  int32_t has_int_action;
  int32_t color_scheme;
  int32_t picker_selected_index;

  int32_t has_gradient;
  double grad_start_x;
  double grad_start_y;
  double grad_end_x;
  double grad_end_y;
  int32_t path_fill_rule;
  int32_t non_sizing_layer;
  uint32_t popup_anchor_id;
  int32_t popup_style;
  int32_t popup_edge;
  int32_t has_popup_point;
  double popup_point_x;
  double popup_point_y;

  /* Lengths of variable-length fields appended immediately after this struct:
   * 1. text (text_len bytes, no NUL)
   * 2. placeholder (placeholder_len bytes)
   * 3. font_family (font_family_len bytes)
   * 4. image_path (image_path_len bytes)
   * 5. accessibility_label (a11y_len bytes)
   * 6. tooltip (tooltip_len bytes)
   * 7. picker_items_utf8 (picker_items_len bytes)
   * 8. grad_colors_argb (grad_stop_count * sizeof(uint32_t))
   * 9. grad_locations (grad_has_locations ? grad_stop_count * sizeof(double) : 0)
   * 10. path_commands (path_command_count * sizeof(double))
   */
  uint32_t text_len;
  uint32_t placeholder_len;
  uint32_t font_family_len;
  uint32_t image_path_len;
  uint32_t a11y_len;
  uint32_t tooltip_len;
  uint32_t picker_items_len;
  uint32_t grad_stop_count;
  uint32_t grad_has_locations;
  uint32_t path_command_count;
} SuiGTK4WirePropsFixed;

#ifdef __cplusplus
}
#endif

#endif /* CROSS_SWIFTUI_GTK4_PROTOCOL_H */
