#ifndef CROSS_SWIFTUI_WINUI_H
#define CROSS_SWIFTUI_WINUI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SuiWinUIHost SuiWinUIHost;

/* Mirrors SwiftUIRuntime.NativeNodeKind */
enum SuiWinUINodeKind {
  SUI_WINUI_NODE_CONTAINER = 0,
  SUI_WINUI_NODE_VSTACK = 1,
  SUI_WINUI_NODE_HSTACK = 2,
  SUI_WINUI_NODE_ZSTACK = 3,
  SUI_WINUI_NODE_SPACER = 4,
  SUI_WINUI_NODE_SCROLL_VIEW = 5,
  SUI_WINUI_NODE_VIRTUAL_LIST = 6,
  SUI_WINUI_NODE_TEXT = 7,
  SUI_WINUI_NODE_BUTTON = 8,
  SUI_WINUI_NODE_TEXT_FIELD = 9,
  SUI_WINUI_NODE_TOGGLE = 10,
  SUI_WINUI_NODE_SLIDER = 11,
  SUI_WINUI_NODE_PROGRESS = 12,
  SUI_WINUI_NODE_IMAGE = 13,
  SUI_WINUI_NODE_SHAPE = 14,
  SUI_WINUI_NODE_HOSTED_VIEW = 15,
  SUI_WINUI_NODE_CHECKBOX = 16,
  SUI_WINUI_NODE_PICKER = 17,
  SUI_WINUI_NODE_PATH = 18,
  SUI_WINUI_NODE_GRADIENT = 19,
  SUI_WINUI_NODE_GRID = 20,
};

/* Mirrors SwiftUIRuntime.NativePropFields */
#define SUI_WINUI_PROP_TEXT             (1ULL << 0)
#define SUI_WINUI_PROP_PLACEHOLDER      (1ULL << 1)
#define SUI_WINUI_PROP_FONT             (1ULL << 2)
#define SUI_WINUI_PROP_FOREGROUND       (1ULL << 3)
#define SUI_WINUI_PROP_BACKGROUND       (1ULL << 4)
#define SUI_WINUI_PROP_BORDER           (1ULL << 5)
#define SUI_WINUI_PROP_CORNER_RADIUS    (1ULL << 6)
#define SUI_WINUI_PROP_OPACITY          (1ULL << 7)
#define SUI_WINUI_PROP_VISIBILITY       (1ULL << 8)
#define SUI_WINUI_PROP_ENABLED          (1ULL << 9)
#define SUI_WINUI_PROP_PADDING          (1ULL << 10)
#define SUI_WINUI_PROP_SIZE             (1ULL << 11)
#define SUI_WINUI_PROP_LAYOUT           (1ULL << 12)
#define SUI_WINUI_PROP_SCROLL           (1ULL << 13)
#define SUI_WINUI_PROP_CONTROL_VALUE    (1ULL << 14)
#define SUI_WINUI_PROP_IMAGE            (1ULL << 15)
#define SUI_WINUI_PROP_SHADOW           (1ULL << 16)
#define SUI_WINUI_PROP_CLIP             (1ULL << 17)
#define SUI_WINUI_PROP_ACCESSIBILITY    (1ULL << 18)
#define SUI_WINUI_PROP_INTERACTION      (1ULL << 19)
#define SUI_WINUI_PROP_VIRTUAL_LIST     (1ULL << 20)
#define SUI_WINUI_PROP_COLOR_SCHEME     (1ULL << 21)
#define SUI_WINUI_PROP_TEXT_FIELD_FLAGS (1ULL << 22)
#define SUI_WINUI_PROP_PICKER_ITEMS     (1ULL << 23)
#define SUI_WINUI_PROP_GRADIENT         (1ULL << 24)
#define SUI_WINUI_PROP_PATH             (1ULL << 25)
#define SUI_WINUI_PROP_ALPHA_MASK       (1ULL << 26)
#define SUI_WINUI_PROP_GLASS            (1ULL << 27)

/* Per-run inline text styling for native WinUI 3 TextBlock.Inlines(). */
typedef struct SuiWinUITextRun {
  const char *text;
  const char *font_family;
  double font_size;
  int32_t font_weight;
  int32_t font_italic;
  int32_t underline;
  int32_t strikethrough;
  int32_t has_foreground;
  uint32_t foreground_argb;
  int32_t has_background;
  uint32_t background_argb;
  int32_t has_link;
  int32_t link_index;
  double tracking;
} SuiWinUITextRun;

/* Flat POD property transfer struct (valid for the duration of the call). */
typedef struct SuiWinUINodeProps {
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
  int32_t has_hover_action;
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

  /* Drop shadow */
  int32_t has_shadow;
  uint32_t shadow_argb;
  double shadow_radius;
  double shadow_offset_x;
  double shadow_offset_y;

  /* Auxiliary layer / glass / scroll geometry */
  int32_t non_sizing_layer;
  int32_t is_glass_surface;
  int32_t has_scroll_geometry_handler;

  /* Alpha mask linear gradient (EdgeDissolve) */
  int32_t has_alpha_mask;
  double alpha_mask_start_x;
  double alpha_mask_start_y;
  double alpha_mask_end_x;
  double alpha_mask_end_y;
  const uint32_t *alpha_mask_colors_argb;
  const double *alpha_mask_locations;
  int32_t alpha_mask_stop_count;

  /* Extended typography */
  int32_t font_italic;
  int32_t text_underline;
  double text_tracking;
  double line_spacing;
  int32_t fixed_width;

  /* Transforms */
  double scale_x;
  double scale_y;
  double rotation_degrees;

  /* 2D Grid & GridRow */
  int32_t grid_row;
  int32_t grid_column;
  int32_t grid_column_span;
  double column_spacing;

  /* Virtual adaptive grid minimum lane extent */
  double virtual_list_grid_min_extent;

  /* Radial & Angular gradient parameters (0=linear, 1=radial, 2=angular) */
  int32_t grad_kind;
  double grad_start_radius;
  double grad_end_radius;
  double grad_start_angle;
  double grad_end_angle;

  /* Extended interactions & live geometry reporting */
  int32_t has_secondary_action;
  int32_t has_drag_action;
  int32_t focusable;
  int32_t reports_size;

  /* Hoisted anchored popup positioning */
  uint32_t popup_anchor_id;
  int32_t popup_style;             /* 0=none, 1=popover, 2=menu, 3=contextMenu */
  int32_t popup_edge;              /* 0=top, 1=bottom, 2=leading, 3=trailing */
  int32_t has_popup_point;
  double popup_point_x;
  double popup_point_y;

  /* Rich inline runs, strikethrough & per-cell grid column alignment */
  int32_t text_strikethrough;
  int32_t grid_column_alignment;   /* -1=inherit, 0=leading, 1=center, 2=trailing */
  const SuiWinUITextRun *text_runs;
  int32_t text_run_count;
  int32_t activates_on_press;
  int32_t has_double_tap_action;

  /* Resolved fill intent from the Swift coalescer; hosts must not re-derive it. */
  int32_t host_fill_width;
  int32_t host_fill_height;
} SuiWinUINodeProps;

typedef struct SuiWinUICallbacks {
  void (*on_tap)(void *ctx, uint32_t node_id);
  void (*on_hover)(void *ctx, uint32_t node_id, int32_t hovered);
  void (*on_text_changed)(void *ctx, uint32_t node_id, const char *utf8_text);
  void (*on_bool_changed)(void *ctx, uint32_t node_id, int32_t value);
  void (*on_double_changed)(void *ctx, uint32_t node_id, double value);
  void (*on_int_changed)(void *ctx, uint32_t node_id, int32_t value);
  uint32_t (*on_bind_row)(void *ctx, uint32_t list_id, uint64_t slot_id, int32_t row_index);
  void (*on_recycle_row)(void *ctx, uint32_t list_id, uint64_t slot_id);
  void (*on_teardown_row)(void *ctx, uint32_t list_id, uint64_t slot_id);
  int32_t (*on_key_down)(void *ctx, int32_t vk, int32_t modifiers);
  void (*on_scroll_geometry_changed)(
      void *ctx,
      uint32_t scroll_id,
      double offset_x,
      double offset_y,
      double content_w,
      double content_h,
      double container_w,
      double container_h);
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
  void (*on_link_tap)(void *ctx, uint32_t node_id, int32_t link_index);
  void (*on_double_tap)(void *ctx, uint32_t node_id);
  void (*on_node_frame_changed)(
      void *ctx,
      uint32_t node_id,
      double x,
      double y,
      double width,
      double height);
} SuiWinUICallbacks;

/* Dynamic loader & lifecycle */
int32_t sui_winui_is_available(void);
int32_t sui_winui_bootstrap(void);
void sui_winui_shutdown(void);
const char *sui_winui_last_error(void);

/* Host window surface attached to a Win32 HWND via DesktopWindowXamlSource */
SuiWinUIHost *sui_winui_host_create(
    void *hwnd,
    const SuiWinUICallbacks *callbacks,
    void *context);
void sui_winui_host_destroy(SuiWinUIHost *host);
void sui_winui_host_resize(SuiWinUIHost *host, int32_t width_px, int32_t height_px);
void sui_winui_host_set_root(SuiWinUIHost *host, uint32_t root_node_id);
void sui_winui_host_set_theme(SuiWinUIHost *host, int32_t is_dark);
void sui_winui_host_set_background(SuiWinUIHost *host, int32_t has_bg, uint32_t argb);
void sui_winui_host_set_content_layout(
    SuiWinUIHost *host,
    double offset_x,
    double offset_y,
    double width,
    double height);
void sui_winui_host_focus_primary_input(SuiWinUIHost *host);

/* Retained WinUI 3 node operations */
void sui_winui_node_create(SuiWinUIHost *host, uint32_t id, uint8_t kind);
void sui_winui_node_remove(SuiWinUIHost *host, uint32_t id);
void sui_winui_node_insert(SuiWinUIHost *host, uint32_t parent_id, uint32_t child_id, int32_t index);
void sui_winui_node_move(SuiWinUIHost *host, uint32_t parent_id, uint32_t child_id, int32_t index);
void sui_winui_node_apply_props(
    SuiWinUIHost *host,
    uint32_t id,
    uint64_t changed_mask,
    const SuiWinUINodeProps *props);
void sui_winui_virtual_list_scroll_to(SuiWinUIHost *host, uint32_t list_id, int32_t index);
void sui_winui_scroll_to_offset(
    SuiWinUIHost *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated);
void sui_winui_host_commit(SuiWinUIHost *host);

#ifdef __cplusplus
}
#endif

#endif /* CROSS_SWIFTUI_WINUI_H */
