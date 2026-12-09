#ifndef CROSS_SWIFTUI_GTK4_H
#define CROSS_SWIFTUI_GTK4_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SuiGTK4Host SuiGTK4Host;

/* Mirrors SwiftUIRuntime.NativeNodeKind */
enum SuiGTK4NodeKind {
  SUI_GTK4_NODE_CONTAINER = 0,
  SUI_GTK4_NODE_VSTACK = 1,
  SUI_GTK4_NODE_HSTACK = 2,
  SUI_GTK4_NODE_ZSTACK = 3,
  SUI_GTK4_NODE_SPACER = 4,
  SUI_GTK4_NODE_SCROLL_VIEW = 5,
  SUI_GTK4_NODE_VIRTUAL_LIST = 6,
  SUI_GTK4_NODE_TEXT = 7,
  SUI_GTK4_NODE_BUTTON = 8,
  SUI_GTK4_NODE_TEXT_FIELD = 9,
  SUI_GTK4_NODE_TOGGLE = 10,
  SUI_GTK4_NODE_SLIDER = 11,
  SUI_GTK4_NODE_PROGRESS = 12,
  SUI_GTK4_NODE_IMAGE = 13,
  SUI_GTK4_NODE_SHAPE = 14,
  SUI_GTK4_NODE_HOSTED_VIEW = 15,
  SUI_GTK4_NODE_CHECKBOX = 16,
  SUI_GTK4_NODE_PICKER = 17,
  SUI_GTK4_NODE_PATH = 18,
  SUI_GTK4_NODE_GRADIENT = 19,
};

/* Mirrors SwiftUIRuntime.NativePropFields */
#define SUI_GTK4_PROP_TEXT             (1ULL << 0)
#define SUI_GTK4_PROP_PLACEHOLDER      (1ULL << 1)
#define SUI_GTK4_PROP_FONT             (1ULL << 2)
#define SUI_GTK4_PROP_FOREGROUND       (1ULL << 3)
#define SUI_GTK4_PROP_BACKGROUND       (1ULL << 4)
#define SUI_GTK4_PROP_BORDER           (1ULL << 5)
#define SUI_GTK4_PROP_CORNER_RADIUS    (1ULL << 6)
#define SUI_GTK4_PROP_OPACITY          (1ULL << 7)
#define SUI_GTK4_PROP_VISIBILITY       (1ULL << 8)
#define SUI_GTK4_PROP_ENABLED          (1ULL << 9)
#define SUI_GTK4_PROP_PADDING          (1ULL << 10)
#define SUI_GTK4_PROP_SIZE             (1ULL << 11)
#define SUI_GTK4_PROP_LAYOUT           (1ULL << 12)
#define SUI_GTK4_PROP_SCROLL           (1ULL << 13)
#define SUI_GTK4_PROP_CONTROL_VALUE    (1ULL << 14)
#define SUI_GTK4_PROP_IMAGE            (1ULL << 15)
#define SUI_GTK4_PROP_SHADOW           (1ULL << 16)
#define SUI_GTK4_PROP_CLIP             (1ULL << 17)
#define SUI_GTK4_PROP_ACCESSIBILITY    (1ULL << 18)
#define SUI_GTK4_PROP_INTERACTION      (1ULL << 19)
#define SUI_GTK4_PROP_VIRTUAL_LIST     (1ULL << 20)
#define SUI_GTK4_PROP_COLOR_SCHEME     (1ULL << 21)
#define SUI_GTK4_PROP_TEXT_FIELD_FLAGS (1ULL << 22)
#define SUI_GTK4_PROP_PICKER_ITEMS     (1ULL << 23)
#define SUI_GTK4_PROP_GRADIENT         (1ULL << 24)
#define SUI_GTK4_PROP_PATH             (1ULL << 25)

/* Flat POD property transfer struct (valid for the duration of the call). */
typedef struct SuiGTK4NodeProps {
  const char *text;
  const char *placeholder;
  const char *font_family;
  double font_size;
  int32_t font_weight;
  int32_t text_alignment;   /* 0=leading, 1=center, 2=trailing */
  int32_t line_limit;       /* <=0 means unlimited */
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

  double width;       /* < 0 means auto/unset */
  double height;      /* < 0 means auto/unset */
  double min_width;   /* < 0 means unset */
  double min_height;  /* < 0 means unset */
  double max_width;   /* < 0 means unset */
  double max_height;  /* < 0 means unset */
  int32_t fill_width;
  int32_t fill_height;

  double spacing;
  int32_t horizontal_alignment; /* 0=leading, 1=center, 2=trailing */
  int32_t vertical_alignment;   /* 0=top, 1=center, 2=bottom */
  double offset_x;
  double offset_y;
  double flex;
  double spacer_min_length;

  int32_t scroll_axes;             /* bit 0=horizontal, bit 1=vertical */
  int32_t shows_scroll_indicators;

  int32_t bool_value;
  double double_value;
  double min_value;
  double max_value;
  double step_value;
  int32_t is_indeterminate;

  const char *image_path;
  int32_t aspect_fit;

  int32_t virtual_list_count;
  int32_t virtual_list_axis;       /* 0=horizontal, 1=vertical */
  double virtual_list_spacing;
  int32_t virtual_list_grid_lanes;
  uint64_t virtual_list_revision;

  const char *accessibility_label;
  const char *tooltip;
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
  int32_t color_scheme;            /* -1=inherit, 0=light, 1=dark */

  /* Picker items (newline-separated UTF-8 titles) */
  const char *picker_items_utf8;
  int32_t picker_selected_index;

  /* LinearGradient */
  int32_t has_gradient;
  double grad_start_x;
  double grad_start_y;
  double grad_end_x;
  double grad_end_y;
  const uint32_t *grad_colors_argb;
  const double *grad_locations;
  int32_t grad_stop_count;

  /* Vector Path commands: [0,x,y]=Move, [1,x,y]=Line, [2,c1x,c1y,c2x,c2y,x,y]=Cubic, [3]=Close */
  const double *path_commands;
  int32_t path_command_count;
  int32_t path_fill_rule;          /* 0=EvenOdd, 1=NonZero */
  int32_t non_sizing_layer;
  uint32_t popup_anchor_id;
  int32_t popup_style;             /* 0=modal, 1=popover, 2=menuPopover, 3=contextMenu */
  int32_t popup_edge;              /* 0=below(arrow top), 1=above(arrow bottom), 2=right, 3=left */
  int32_t has_popup_point;
  double popup_point_x;
  double popup_point_y;
} SuiGTK4NodeProps;

typedef struct SuiGTK4Callbacks {
  void (*on_tap)(void *ctx, uint32_t node_id);
  void (*on_double_tap)(void *ctx, uint32_t node_id);
  void (*on_hover)(void *ctx, uint32_t node_id, int32_t hovered);
  void (*on_secondary_tap)(void *ctx, uint32_t node_id, double x, double y);
  void (*on_drag)(
      void *ctx,
      uint32_t node_id,
      int32_t phase,
      double start_x,
      double start_y,
      double cur_x,
      double cur_y);
  void (*on_node_size_changed)(void *ctx, uint32_t node_id, double width, double height);
  void (*on_text_changed)(void *ctx, uint32_t node_id, const char *utf8_text);
  void (*on_bool_changed)(void *ctx, uint32_t node_id, int32_t value);
  void (*on_double_changed)(void *ctx, uint32_t node_id, double value);
  void (*on_int_changed)(void *ctx, uint32_t node_id, int32_t value);
  uint32_t (*on_bind_row)(void *ctx, uint32_t list_id, uint64_t slot_id, int32_t row_index);
  void (*on_recycle_row)(void *ctx, uint32_t list_id, uint64_t slot_id);
  void (*on_teardown_row)(void *ctx, uint32_t list_id, uint64_t slot_id);
  int32_t (*on_key_down)(void *ctx, uint32_t keyval, int32_t modifiers);
  void (*on_window_resized)(void *ctx, int32_t width, int32_t height);
  void (*on_window_closed)(void *ctx);
  void (*on_window_state_changed)(
      void *ctx, int32_t is_maximized, int32_t is_fullscreen, int32_t is_focused);
} SuiGTK4Callbacks;

/* Dynamic loader & lifecycle */
int32_t sui_gtk4_is_available(void);
int32_t sui_gtk4_bootstrap(void);
void sui_gtk4_shutdown(void);
const char *sui_gtk4_last_error(void);

/* Native GTK 4 window surface lifecycle */
SuiGTK4Host *sui_gtk4_host_create(
    void *native_window_hint,
    const char *title,
    int32_t width,
    int32_t height,
    int32_t frameless,
    const SuiGTK4Callbacks *callbacks,
    void *context);
void sui_gtk4_host_destroy(SuiGTK4Host *host);
void sui_gtk4_host_set_title(SuiGTK4Host *host, const char *title);
void sui_gtk4_host_resize(SuiGTK4Host *host, int32_t width_px, int32_t height_px);
void sui_gtk4_host_show(SuiGTK4Host *host);
void sui_gtk4_host_hide(SuiGTK4Host *host);
void sui_gtk4_host_set_root(SuiGTK4Host *host, uint32_t root_node_id);
void sui_gtk4_host_set_theme(SuiGTK4Host *host, int32_t is_dark);
void sui_gtk4_host_set_background(SuiGTK4Host *host, int32_t has_bg, uint32_t argb);
void sui_gtk4_host_set_frameless(SuiGTK4Host *host, int32_t frameless);
void sui_gtk4_host_set_min_size(SuiGTK4Host *host, int32_t min_width, int32_t min_height);
void sui_gtk4_host_minimize(SuiGTK4Host *host);
void sui_gtk4_host_set_maximized(SuiGTK4Host *host, int32_t maximized);
void sui_gtk4_host_close(SuiGTK4Host *host);
void sui_gtk4_host_start_dragging(SuiGTK4Host *host);

/* Retained GTK 4 node operations */
void sui_gtk4_node_create(SuiGTK4Host *host, uint32_t id, uint8_t kind);
void sui_gtk4_node_remove(SuiGTK4Host *host, uint32_t id);
void sui_gtk4_node_insert(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index);
void sui_gtk4_node_move(SuiGTK4Host *host, uint32_t parent_id, uint32_t child_id, int32_t index);
void sui_gtk4_node_apply_props(
    SuiGTK4Host *host,
    uint32_t id,
    uint64_t changed_mask,
    const SuiGTK4NodeProps *props);
void sui_gtk4_virtual_list_scroll_to(SuiGTK4Host *host, uint32_t list_id, int32_t index);
void sui_gtk4_scroll_to_offset(
    SuiGTK4Host *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated);
void sui_gtk4_host_commit(SuiGTK4Host *host);

/* Event loop integration & synchronization */
int32_t sui_gtk4_host_get_fd(SuiGTK4Host *host);
int32_t sui_gtk4_host_poll(SuiGTK4Host *host, int32_t timeout_ms);
int32_t sui_gtk4_host_sync(SuiGTK4Host *host, int32_t settle_frames, int32_t timeout_ms);
int32_t sui_gtk4_host_is_in_process(SuiGTK4Host *host);

#ifdef __cplusplus
}
#endif

#endif /* CROSS_SWIFTUI_GTK4_H */
