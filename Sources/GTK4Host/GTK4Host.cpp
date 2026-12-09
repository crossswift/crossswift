#include "SwiftUIGTK4.h"

#include <gtk/gtk.h>
#include <cairo.h>
#include <pango/pango.h>
#include <dlfcn.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

namespace {

/* ---------------- O(1)-memory GListModel for [0, count) ---------------- */

struct _SuiRangeItem {
  GObject parent_instance;
  guint index;
};

struct _SuiRangeItemClass {
  GObjectClass parent_class;
};

G_DECLARE_FINAL_TYPE(SuiRangeItem, sui_range_item, SUI, RANGE_ITEM, GObject)
G_DEFINE_TYPE(SuiRangeItem, sui_range_item, G_TYPE_OBJECT)

static void sui_range_item_class_init(SuiRangeItemClass *) {}
static void sui_range_item_init(SuiRangeItem *self) { self->index = 0; }

static SuiRangeItem *sui_range_item_new(guint index) {
  auto *item = static_cast<SuiRangeItem *>(g_object_new(sui_range_item_get_type(), nullptr));
  item->index = index;
  return item;
}

struct _SuiRangeListModel {
  GObject parent_instance;
  guint count;
};

struct _SuiRangeListModelClass {
  GObjectClass parent_class;
};

G_DECLARE_FINAL_TYPE(SuiRangeListModel, sui_range_list_model, SUI, RANGE_LIST_MODEL, GObject)

static GType sui_range_list_model_get_item_type(GListModel *) {
  return sui_range_item_get_type();
}

static guint sui_range_list_model_get_n_items(GListModel *list) {
  auto *self = SUI_RANGE_LIST_MODEL(list);
  return self->count;
}

static gpointer sui_range_list_model_get_item(GListModel *list, guint position) {
  auto *self = SUI_RANGE_LIST_MODEL(list);
  if (position >= self->count) return nullptr;
  return sui_range_item_new(position);
}

static void sui_range_list_model_iface_init(GListModelInterface *iface) {
  iface->get_item_type = sui_range_list_model_get_item_type;
  iface->get_n_items = sui_range_list_model_get_n_items;
  iface->get_item = sui_range_list_model_get_item;
}

G_DEFINE_TYPE_WITH_CODE(
    SuiRangeListModel,
    sui_range_list_model,
    G_TYPE_OBJECT,
    G_IMPLEMENT_INTERFACE(G_TYPE_LIST_MODEL, sui_range_list_model_iface_init))

static void sui_range_list_model_class_init(SuiRangeListModelClass *) {}
static void sui_range_list_model_init(SuiRangeListModel *self) { self->count = 0; }

static SuiRangeListModel *sui_range_list_model_new(guint count) {
  auto *m = static_cast<SuiRangeListModel *>(g_object_new(sui_range_list_model_get_type(), nullptr));
  m->count = count;
  return m;
}

static void sui_range_list_model_set_count(SuiRangeListModel *self, guint new_count) {
  guint old_count = self->count;
  if (new_count == old_count) return;
  self->count = new_count;
  if (new_count > old_count) {
    g_list_model_items_changed(G_LIST_MODEL(self), old_count, 0, new_count - old_count);
  } else {
    g_list_model_items_changed(G_LIST_MODEL(self), new_count, old_count - new_count, 0);
  }
}

/* ---------------- Sized GdkPaintable wrapper for GtkPicture ----------------
 *
 * GtkPicture reports its inner texture's full pixel size (e.g. 600x600) as its
 * natural size even when gtk_widget_set_size_request() sets a smaller explicit
 * frame. Wrapping the GdkTexture in SuiSizedPaintable clamps the reported
 * intrinsic dimensions to the SwiftUI layout frame while still snapshotting the
 * full-resolution GPU texture cleanly at native HiDPI scale.
 */

struct _SuiSizedPaintable {
  GObject parent_instance;
  GdkPaintable *inner;
  int target_w;
  int target_h;
  int max_w;
  int max_h;
  int scale;
};

struct _SuiSizedPaintableClass {
  GObjectClass parent_class;
};

G_DECLARE_FINAL_TYPE(SuiSizedPaintable, sui_sized_paintable, SUI, SIZED_PAINTABLE, GObject)

static void sui_sized_paintable_snapshot(
    GdkPaintable *paintable, GdkSnapshot *snapshot, double width, double height) {
  auto *self = SUI_SIZED_PAINTABLE(paintable);
  if (self->inner) {
    gdk_paintable_snapshot(self->inner, snapshot, width, height);
  }
}

static int sui_sized_paintable_get_intrinsic_width(GdkPaintable *paintable) {
  auto *self = SUI_SIZED_PAINTABLE(paintable);
  if (self->target_w > 0) return self->target_w;
  int s = std::max(1, self->scale);
  int w = self->inner ? std::max(1, gdk_paintable_get_intrinsic_width(self->inner) / s) : 0;
  int h = self->inner ? std::max(1, gdk_paintable_get_intrinsic_height(self->inner) / s) : 0;
  if (self->target_h > 0 && w > 0 && h > 0) {
    w = std::max(1, static_cast<int>(std::lround(
        static_cast<double>(self->target_h) * static_cast<double>(w) / static_cast<double>(h))));
  }
  if (self->max_w > 0 && w > self->max_w) w = self->max_w;
  return w;
}

static int sui_sized_paintable_get_intrinsic_height(GdkPaintable *paintable) {
  auto *self = SUI_SIZED_PAINTABLE(paintable);
  if (self->target_h > 0) return self->target_h;
  int s = std::max(1, self->scale);
  int w = self->inner ? std::max(1, gdk_paintable_get_intrinsic_width(self->inner) / s) : 0;
  int h = self->inner ? std::max(1, gdk_paintable_get_intrinsic_height(self->inner) / s) : 0;
  if (self->target_w > 0 && w > 0 && h > 0) {
    h = std::max(1, static_cast<int>(std::lround(
        static_cast<double>(self->target_w) * static_cast<double>(h) / static_cast<double>(w))));
  }
  if (self->max_h > 0 && h > self->max_h) h = self->max_h;
  return h;
}

static double sui_sized_paintable_get_intrinsic_aspect_ratio(GdkPaintable *paintable) {
  auto *self = SUI_SIZED_PAINTABLE(paintable);
  if (!self->inner) return 0.0;
  return gdk_paintable_get_intrinsic_aspect_ratio(self->inner);
}

static void sui_sized_paintable_iface_init(GdkPaintableInterface *iface) {
  iface->snapshot = sui_sized_paintable_snapshot;
  iface->get_intrinsic_width = sui_sized_paintable_get_intrinsic_width;
  iface->get_intrinsic_height = sui_sized_paintable_get_intrinsic_height;
  iface->get_intrinsic_aspect_ratio = sui_sized_paintable_get_intrinsic_aspect_ratio;
}

G_DEFINE_TYPE_WITH_CODE(
    SuiSizedPaintable,
    sui_sized_paintable,
    G_TYPE_OBJECT,
    G_IMPLEMENT_INTERFACE(GDK_TYPE_PAINTABLE, sui_sized_paintable_iface_init))

static void sui_sized_paintable_dispose(GObject *object) {
  auto *self = SUI_SIZED_PAINTABLE(object);
  g_clear_object(&self->inner);
  G_OBJECT_CLASS(sui_sized_paintable_parent_class)->dispose(object);
}

static void sui_sized_paintable_class_init(SuiSizedPaintableClass *klass) {
  G_OBJECT_CLASS(klass)->dispose = sui_sized_paintable_dispose;
}

static void sui_sized_paintable_init(SuiSizedPaintable *self) {
  self->inner = nullptr;
  self->target_w = 0;
  self->target_h = 0;
  self->max_w = 0;
  self->max_h = 0;
  self->scale = 1;
}

static SuiSizedPaintable *sui_sized_paintable_new() {
  return static_cast<SuiSizedPaintable *>(g_object_new(sui_sized_paintable_get_type(), nullptr));
}

static void sui_sized_paintable_set_bounds(
    SuiSizedPaintable *self, int target_w, int target_h, int max_w, int max_h) {
  if (!self) return;
  if (self->target_w == target_w && self->target_h == target_h &&
      self->max_w == max_w && self->max_h == max_h) {
    return;
  }
  self->target_w = target_w;
  self->target_h = target_h;
  self->max_w = max_w;
  self->max_h = max_h;
  gdk_paintable_invalidate_size(GDK_PAINTABLE(self));
}

static void sui_sized_paintable_set_inner(
    SuiSizedPaintable *self, GdkPaintable *inner, int scale) {
  if (!self) return;
  if (inner) g_object_ref(inner);
  g_clear_object(&self->inner);
  self->inner = inner;
  self->scale = std::max(1, scale);
  gdk_paintable_invalidate_size(GDK_PAINTABLE(self));
  gdk_paintable_invalidate_contents(GDK_PAINTABLE(self));
}

int InferImageScaleFromPath(const std::string &path) {
  auto slash = path.find_last_of("/\\");
  std::string name = (slash == std::string::npos) ? path : path.substr(slash + 1);
  auto dot = name.find_last_of('.');
  std::string stem = (dot == std::string::npos) ? name : name.substr(0, dot);
  if (stem.size() >= 3 && stem.compare(stem.size() - 3, 3, "@3x") == 0) return 3;
  if (stem.size() >= 3 && stem.compare(stem.size() - 3, 3, "@2x") == 0) return 2;
  return 1;
}

/* ---------------- Clamped / fixed-frame container widget ----------------
 *
 * GTK 4's gtk_widget_set_size_request() only sets a minimum size floor; a
 * GtkBox/GtkOverlay still reports its children's full natural size (e.g.
 * untruncated GtkLabel width) to its parent and never enforces a finite
 * max_width. SuiFrame wraps a container node when it has explicit_width /
 * explicit_height or finite max_width / max_height so:
 *   - explicit_w >= 0  -> min = nat = explicit_w (exact fixed width)
 *   - max_w > 0        -> min = min(child_min, max_w), nat = max_w
 *                         (fills up to max_w, shrinks smoothly below max_w)
 */

struct _SuiFrame {
  GtkWidget parent_instance;
  GtkWidget *child;
  int explicit_w;
  int explicit_h;
  int max_w;
  int max_h;
  int h_align;
  int v_align;
};

struct _SuiFrameClass {
  GtkWidgetClass parent_class;
};

G_DECLARE_FINAL_TYPE(SuiFrame, sui_frame, SUI, FRAME, GtkWidget)
G_DEFINE_TYPE(SuiFrame, sui_frame, GTK_TYPE_WIDGET)

static GtkSizeRequestMode sui_frame_get_request_mode(GtkWidget *widget) {
  auto *self = SUI_FRAME(widget);
  if (self->child && gtk_widget_should_layout(self->child)) {
    return gtk_widget_get_request_mode(self->child);
  }
  return GTK_SIZE_REQUEST_CONSTANT_SIZE;
}

static void sui_frame_measure(
    GtkWidget *widget,
    GtkOrientation orientation,
    int for_size,
    int *minimum,
    int *natural,
    int *minimum_baseline,
    int *natural_baseline) {
  auto *self = SUI_FRAME(widget);
  int cmin = 0, cnat = 0, cmin_b = -1, cnat_b = -1;
  int child_for = for_size;
  if (orientation == GTK_ORIENTATION_VERTICAL) {
    if (self->explicit_w >= 0) {
      child_for = self->explicit_w;
    } else if (self->max_w > 0 && (child_for < 0 || child_for > self->max_w)) {
      child_for = self->max_w;
    }
  } else {
    if (self->explicit_h >= 0) {
      child_for = self->explicit_h;
    } else if (self->max_h > 0 && child_for > self->max_h) {
      child_for = self->max_h;
    }
  }
  if (self->child && gtk_widget_should_layout(self->child)) {
    gtk_widget_measure(self->child, orientation, child_for, &cmin, &cnat, &cmin_b, &cnat_b);
  }
  if (orientation == GTK_ORIENTATION_HORIZONTAL) {
    if (self->explicit_w >= 0) {
      *minimum = self->explicit_w;
      *natural = self->explicit_w;
    } else if (self->max_w > 0) {
      *minimum = std::min(cmin, self->max_w);
      *natural = self->max_w;
    } else {
      *minimum = cmin;
      *natural = cnat;
    }
  } else {
    if (self->explicit_h >= 0) {
      *minimum = self->explicit_h;
      *natural = self->explicit_h;
    } else if (self->max_h > 0) {
      *minimum = std::min(cmin, self->max_h);
      *natural = std::min(cnat, self->max_h);
    } else {
      *minimum = cmin;
      *natural = cnat;
    }
  }
  if (minimum_baseline) *minimum_baseline = cmin_b;
  if (natural_baseline) *natural_baseline = cnat_b;
}

static void sui_frame_size_allocate(GtkWidget *widget, int width, int height, int baseline) {
  auto *self = SUI_FRAME(widget);
  if (!self->child || !gtk_widget_should_layout(self->child)) return;
  int alloc_w = width;
  if (self->explicit_w >= 0) {
    alloc_w = std::min(width, self->explicit_w);
  } else if (self->max_w > 0) {
    alloc_w = std::min(width, self->max_w);
  }
  int alloc_h = height;
  if (self->explicit_h >= 0) {
    alloc_h = std::min(height, self->explicit_h);
  } else if (self->max_h > 0) {
    alloc_h = std::min(height, self->max_h);
  }
  alloc_w = std::max(0, alloc_w);
  alloc_h = std::max(0, alloc_h);

  int x = 0;
  if (alloc_w < width) {
    if (self->h_align == 1) x = (width - alloc_w) / 2;
    else if (self->h_align == 2) x = width - alloc_w;
  }
  int y = 0;
  if (alloc_h < height) {
    if (self->v_align == 1) y = (height - alloc_h) / 2;
    else if (self->v_align == 2) y = height - alloc_h;
  }
  GtkAllocation alloc{x, y, alloc_w, alloc_h};
  gtk_widget_size_allocate(self->child, &alloc, baseline);
}

static void sui_frame_dispose(GObject *object) {
  auto *self = SUI_FRAME(object);
  if (self->child) {
    gtk_widget_unparent(self->child);
    self->child = nullptr;
  }
  G_OBJECT_CLASS(sui_frame_parent_class)->dispose(object);
}

static void sui_frame_class_init(SuiFrameClass *klass) {
  G_OBJECT_CLASS(klass)->dispose = sui_frame_dispose;
  GtkWidgetClass *wklass = GTK_WIDGET_CLASS(klass);
  wklass->get_request_mode = sui_frame_get_request_mode;
  wklass->measure = sui_frame_measure;
  wklass->size_allocate = sui_frame_size_allocate;
}

static void sui_frame_init(SuiFrame *self) {
  self->child = nullptr;
  self->explicit_w = -1;
  self->explicit_h = -1;
  self->max_w = -1;
  self->max_h = -1;
  self->h_align = 1;
  self->v_align = 1;
}

static SuiFrame *sui_frame_new() {
  return static_cast<SuiFrame *>(g_object_new(sui_frame_get_type(), nullptr));
}

static void sui_frame_set_child(SuiFrame *self, GtkWidget *child) {
  if (!self || self->child == child) return;
  if (self->child) {
    gtk_widget_unparent(self->child);
    self->child = nullptr;
  }
  if (child) {
    self->child = child;
    gtk_widget_set_parent(child, GTK_WIDGET(self));
  }
}

static void sui_frame_set_constraints(
    SuiFrame *self,
    int explicit_w,
    int explicit_h,
    int max_w,
    int max_h,
    int h_align,
    int v_align) {
  if (!self) return;
  if (self->explicit_w == explicit_w && self->explicit_h == explicit_h &&
      self->max_w == max_w && self->max_h == max_h &&
      self->h_align == h_align && self->v_align == v_align) {
    return;
  }
  self->explicit_w = explicit_w;
  self->explicit_h = explicit_h;
  self->max_w = max_w;
  self->max_h = max_h;
  self->h_align = h_align;
  self->v_align = v_align;
  gtk_widget_queue_resize(GTK_WIDGET(self));
}

/* ---------------- Globals & helpers ---------------- */

std::string g_last_error;
bool g_bootstrapped = false;
bool g_debug = false;
bool g_has_adwaita = false;

using AdwInitFn = void (*)(void);
using AdwStyleManagerGetDefaultFn = void *(*)(void);
using AdwStyleManagerSetColorSchemeFn = void (*)(void *, int);
AdwStyleManagerGetDefaultFn g_adw_style_manager_get_default = nullptr;
AdwStyleManagerSetColorSchemeFn g_adw_style_manager_set_color_scheme = nullptr;

void TryInitLibadwaita() {
  if (g_has_adwaita) return;
  void *handle = dlopen("libadwaita-1.so.0", RTLD_LAZY | RTLD_GLOBAL);
  if (!handle) return;
  auto init_fn = reinterpret_cast<AdwInitFn>(dlsym(handle, "adw_init"));
  if (!init_fn) return;
  init_fn();
  g_adw_style_manager_get_default =
      reinterpret_cast<AdwStyleManagerGetDefaultFn>(dlsym(handle, "adw_style_manager_get_default"));
  g_adw_style_manager_set_color_scheme =
      reinterpret_cast<AdwStyleManagerSetColorSchemeFn>(dlsym(handle, "adw_style_manager_set_color_scheme"));
  g_has_adwaita = true;
}

void DebugLog(const char *msg) {
  if (!g_debug) return;
  std::fprintf(stderr, "[GTK4Host] %s\n", msg);
  std::fflush(stderr);
}

void SetLastError(const std::string &msg) {
  g_last_error = msg;
  if (g_debug) {
    std::fprintf(stderr, "[GTK4Host ERROR] %s\n", msg.c_str());
    std::fflush(stderr);
  }
}

std::string FormatRgba(uint32_t argb) {
  unsigned a = (argb >> 24) & 0xFF;
  unsigned r = (argb >> 16) & 0xFF;
  unsigned g = (argb >> 8) & 0xFF;
  unsigned b = argb & 0xFF;
  char buf[64];
  std::snprintf(buf, sizeof(buf), "rgba(%u, %u, %u, %.4f)", r, g, b, static_cast<double>(a) / 255.0);
  return std::string(buf);
}

std::string MapFontFamily(const char *raw) {
  if (!raw || !*raw) return "";
  std::string f(raw);
  if (f == "-apple-system" || f == "system-ui" || f == "Segoe UI" || f == ".AppleSystemUIFont") {
    return "sans-serif";
  }
  if (f == "Consolas" || f == "Menlo" || f == "SF Mono" || f.find("Mono") != std::string::npos ||
      f.find("mono") != std::string::npos) {
    return "monospace";
  }
  if (f == "Georgia" || f.find("Serif") != std::string::npos || f.find("serif") != std::string::npos) {
    return "serif";
  }
  return f;
}

GtkAlign MapHAlign(int32_t align, bool stretch) {
  if (stretch) return GTK_ALIGN_FILL;
  switch (align) {
    case 0: return GTK_ALIGN_START;
    case 2: return GTK_ALIGN_END;
    default: return GTK_ALIGN_CENTER;
  }
}

GtkAlign MapVAlign(int32_t align, bool stretch) {
  if (stretch) return GTK_ALIGN_FILL;
  switch (align) {
    case 0: return GTK_ALIGN_START;
    case 2: return GTK_ALIGN_END;
    default: return GTK_ALIGN_CENTER;
  }
}

/* Base CSS installed once per host to ensure SwiftUI chrome composes cleanly on GTK 4. */
const char *kBaseCss = R"CSS(
window.sui-window.sui-light:not(.sui-adw) {
  background-color: #f5f5f7;
  color: #1d1d1f;
}
window.sui-window.sui-dark:not(.sui-adw) {
  background-color: #1c1c1e;
  color: #f5f5f7;
}
window.sui-window.sui-transparent {
  background-color: transparent;
}
button.sui-flat-button {
  background-color: transparent;
  background-image: none;
  border: none;
  box-shadow: none;
  padding: 0;
  min-width: 0;
  min-height: 0;
  border-radius: 0;
  transition: opacity 80ms ease-out, filter 80ms ease-out;
}
button.sui-flat-button:hover {
  background-color: transparent;
  background-image: none;
}
button.sui-flat-button:active {
  background-color: transparent;
  background-image: none;
  opacity: 0.72;
  filter: brightness(0.92);
}
.sui-tappable {
  transition: opacity 80ms ease-out, filter 80ms ease-out;
}
.sui-tappable.sui-pressed {
  opacity: 0.72;
  filter: brightness(0.92);
}
entry.sui-plain-entry,
passwordentry.sui-plain-entry,
textview.sui-plain-entry,
textview.sui-plain-entry text {
  background-color: transparent;
  background-image: none;
  border: none;
  box-shadow: none;
  outline: none;
  min-height: 0;
  padding: 0;
}
listview.sui-virtual-list,
gridview.sui-virtual-list {
  background-color: transparent;
  background-image: none;
}
listview.sui-virtual-list > row,
gridview.sui-virtual-list > child {
  padding: 0;
  margin: 0;
  background-color: transparent;
  background-image: none;
}
listview.sui-virtual-list > row:hover,
listview.sui-virtual-list > row:selected,
gridview.sui-virtual-list > child:hover,
gridview.sui-virtual-list > child:selected {
  background-color: transparent;
  background-image: none;
}
)CSS";

struct NodeRecord;
struct VirtualListState;

struct Gtk4HostImpl {
  GtkWidget *window = nullptr;
  bool owns_window = true;
  GtkWidget *root_overlay = nullptr;
  GtkWidget *root_box = nullptr;
  GtkEventController *key_ctrl = nullptr;
  GtkGesture *bg_click_ctrl = nullptr;
  GtkGesture *capture_press_ctrl = nullptr;
  GtkCssProvider *css_provider = nullptr;
  bool css_dirty = true;
  bool is_dark = false;
  bool has_custom_bg = false;
  uint32_t custom_bg_argb = 0;
  bool frameless = false;
  int32_t last_width = 0;
  int32_t last_height = 0;
  GdkDevice *last_pointer_device = nullptr;
  int last_pointer_button = 1;
  double last_pointer_x = 0.0;
  double last_pointer_y = 0.0;
  uint32_t last_pointer_time = GDK_CURRENT_TIME;

  SuiGTK4Callbacks callbacks{};
  void *context = nullptr;

  std::unordered_map<uint32_t, std::unique_ptr<NodeRecord>> nodes;
  std::unordered_map<uint32_t, std::unique_ptr<VirtualListState>> virtual_lists;
  std::vector<uint32_t> overlay_children;
  uint32_t root_node_id = 0;
  guint size_report_source_id = 0;
  guint css_flush_source_id = 0;
  std::vector<uint32_t> dirty_layout_parents;

  NodeRecord *FindNode(uint32_t id);
  void FlushCss();
  void ScheduleFlushCss();
  void MarkLayoutParentDirty(uint32_t id);
  void FlushDirtyLayouts();
  void ReportNodeSizes();
  void PositionAnchoredPopups();
};

struct PathState {
  std::vector<double> commands;
  int32_t fill_rule = 0;           /* 0=EvenOdd, 1=NonZero */
  bool has_fill = false;
  uint32_t fill_argb = 0;
  bool has_stroke = false;
  uint32_t stroke_argb = 0;
  double stroke_width = 0.0;
};

struct VirtualListState {
  Gtk4HostImpl *host = nullptr;
  uint32_t list_id = 0;
  SuiRangeListModel *model = nullptr;
  GtkNoSelection *selection = nullptr;
  GtkListItemFactory *factory = nullptr;
  GtkWidget *list_widget = nullptr;      /* GtkListView or GtkGridView (owned ref) */
  GtkWidget *own_scrolled = nullptr;     /* GtkScrolledWindow used only when standalone root */
  GtkWidget *inline_container = nullptr; /* GtkGrid or GtkBox when nested inside VStack/HStack */
  bool is_inline = false;
  guint inline_sync_source_id = 0;
  int32_t inline_bound_count = -1;
  uint64_t inline_bound_revision = UINT64_MAX;
  int32_t inline_bound_lanes = -1;
  std::vector<uint64_t> inline_slots;
  int32_t count = 0;
  int32_t axis = 1;                      /* 0=horizontal, 1=vertical */
  double spacing = 0.0;
  int32_t grid_lanes = 0;
  uint64_t revision = 0;
  uint64_t next_slot_id = 1;
  std::unordered_map<uint64_t, uint32_t> slot_root_nodes;
};

struct NodeCssState {
  bool has_foreground = false;
  uint32_t foreground_argb = 0;
  bool has_background = false;
  uint32_t background_argb = 0;
  bool has_gradient = false;
  std::string gradient_css;
  bool has_border = false;
  uint32_t border_argb = 0;
  double border_width = 0.0;
  double corner_radius = 0.0;
  bool is_capsule = false;
  bool has_shadow = false;
  uint32_t shadow_argb = 0;
  double shadow_radius = 0.0;
  double shadow_offset_x = 0.0;
  double shadow_offset_y = 0.0;
  double pad_top = 0.0;
  double pad_leading = 0.0;
  double pad_bottom = 0.0;
  double pad_trailing = 0.0;
  std::string font_family;
  double font_size = 0.0;
  int32_t font_weight = 400;
  double offset_x = 0.0;
  double offset_y = 0.0;
  double min_width = -1.0;
  double min_height = -1.0;
};

struct NodeRecord {
  uint32_t id = 0;
  uint8_t kind = 0;
  GtkWidget *widget = nullptr;        /* Outer widget placed in parent (owned ref via ref_sink) */
  GtkWidget *frame_wrapper = nullptr; /* Optional SuiFrame clamping explicit/max width & height */
  GtkWidget *inner_control = nullptr; /* Inner control when wrapped (e.g. Toggle row or TextView scroller) */
  GtkWidget *toggle_label = nullptr;  /* Optional GtkLabel for Toggle("title", isOn:) */

  std::vector<uint32_t> children;
  uint32_t parent_id = 0;

  bool fill_width = false;
  bool fill_height = false;
  bool has_explicit_width = false;
  bool has_explicit_height = false;
  double explicit_width = -1.0;
  double explicit_height = -1.0;
  double min_width = -1.0;
  double min_height = -1.0;
  double max_width = -1.0;
  double max_height = -1.0;
  double margin_top = 0.0;
  double margin_leading = 0.0;
  double margin_bottom = 0.0;
  double margin_trailing = 0.0;
  double spacer_min_length = 0.0;
  int32_t h_align = 1;
  int32_t v_align = 1;
  int32_t text_alignment = 0;
  int32_t scroll_axes = 2;
  bool updating_from_swift = false;
  bool is_styled_button = false;
  bool is_plain_text_field = false;
  bool is_secure = false;
  bool is_multiline = false;
  bool is_indeterminate = false;
  bool has_tap_action = false;
  bool has_double_tap_action = false;
  bool has_tap_wired = false;
  bool has_hover_wired = false;
  bool has_secondary_wired = false;
  bool has_drag_wired = false;
  bool reports_size = false;
  int32_t last_reported_w = -1;
  int32_t last_reported_h = -1;
  double drag_start_x = 0.0;
  double drag_start_y = 0.0;
  double drag_start_win_x = 0.0;
  double drag_start_win_y = 0.0;
  bool drag_has_win_origin = false;
  bool focus_pending = false;
  bool explicit_line_limit = false;
  bool non_sizing_layer = false;
  bool explicit_hit_testing = true;
  bool explicit_visible = true;
  bool layout_sync_queued = false;
  uint32_t popup_anchor_id = 0;
  int32_t popup_style = 0;
  int32_t popup_edge = 0;
  bool has_popup_point = false;
  double popup_point_x = 0.0;
  double popup_point_y = 0.0;
  GtkWidget *popover_arrow = nullptr;
  int32_t arrow_edge = -1;
  uint32_t arrow_fill_argb = 0xFFFCFCFD;
  uint32_t arrow_border_argb = 0x28000000;

  NodeCssState css;
  std::string css_rule;
  std::unique_ptr<PathState> path_state;
  std::string image_path;
  SuiSizedPaintable *image_paintable = nullptr;

  ~NodeRecord() {
    if (frame_wrapper) {
      sui_frame_set_child(SUI_FRAME(frame_wrapper), nullptr);
      g_clear_object(&frame_wrapper);
    }
    g_clear_object(&image_paintable);
  }
};

inline GtkWidget *OuterWidget(const NodeRecord *n) {
  if (!n) return nullptr;
  return n->frame_wrapper ? n->frame_wrapper : n->widget;
}

NodeRecord *Gtk4HostImpl::FindNode(uint32_t id) {
  auto it = nodes.find(id);
  return it != nodes.end() ? it->second.get() : nullptr;
}

void DetachWidgetFromParent(GtkWidget *child) {
  if (!child) return;
  GtkWidget *parent = gtk_widget_get_parent(child);
  if (!parent) return;

  /* Hold a temporary reference while unparenting so the widget isn't finalized mid-move. */
  g_object_ref(child);
  if (GTK_IS_BOX(parent)) {
    gtk_box_remove(GTK_BOX(parent), child);
  } else if (GTK_IS_OVERLAY(parent)) {
    if (gtk_overlay_get_child(GTK_OVERLAY(parent)) == child) {
      gtk_overlay_set_child(GTK_OVERLAY(parent), nullptr);
    } else {
      gtk_overlay_remove_overlay(GTK_OVERLAY(parent), child);
    }
  } else if (GTK_IS_SCROLLED_WINDOW(parent)) {
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(parent), nullptr);
  } else if (GTK_IS_VIEWPORT(parent)) {
    gtk_viewport_set_child(GTK_VIEWPORT(parent), nullptr);
  } else if (GTK_IS_BUTTON(parent)) {
    gtk_button_set_child(GTK_BUTTON(parent), nullptr);
  } else if (GTK_IS_WINDOW(parent)) {
    gtk_window_set_child(GTK_WINDOW(parent), nullptr);
  } else if (GTK_IS_FRAME(parent)) {
    gtk_frame_set_child(GTK_FRAME(parent), nullptr);
  } else if (SUI_IS_FRAME(parent)) {
    sui_frame_set_child(SUI_FRAME(parent), nullptr);
  } else {
    gtk_widget_unparent(child);
  }
  g_object_unref(child);
}

void TagNodeWidget(GtkWidget *w, uint32_t id) {
  if (!w) return;
  gtk_widget_add_css_class(w, "sui-node");
  char cls[32];
  std::snprintf(cls, sizeof(cls), "sui-n-%u", id);
  gtk_widget_add_css_class(w, cls);
}

/* Rebuild the single CSS rule for one node from its cached NodeCssState. */
void RebuildNodeCss(Gtk4HostImpl *host, NodeRecord *node) {
  if (!host || !node) return;
  const auto &c = node->css;
  const bool is_path = (node->kind == SUI_GTK4_NODE_PATH);
  const bool is_textview = (node->kind == SUI_GTK4_NODE_TEXT_FIELD && node->is_multiline);

  std::ostringstream decls;
  if (!is_path && c.has_gradient && !c.gradient_css.empty()) {
    decls << "background-image: " << c.gradient_css << "; background-color: transparent; ";
  } else if (!is_path && c.has_background) {
    decls << "background-color: " << FormatRgba(c.background_argb) << "; background-image: none; ";
  }
  if (!is_path && c.has_border && c.border_width > 0.0) {
    decls << "border: " << c.border_width << "px solid " << FormatRgba(c.border_argb) << "; ";
  }
  if (!is_path && c.is_capsule) {
    decls << "border-radius: 9999px; ";
  } else if (!is_path && c.corner_radius > 0.0) {
    decls << "border-radius: " << c.corner_radius << "px; ";
  }
  if (!is_path && c.has_shadow && c.shadow_radius >= 0.0) {
    if (c.has_background || c.has_gradient) {
      decls << "box-shadow: " << c.shadow_offset_x << "px " << c.shadow_offset_y << "px "
            << c.shadow_radius << "px " << FormatRgba(c.shadow_argb) << "; ";
    } else {
      /* On transparent wrappers (e.g. Button / Toast where .tokenShadow sits outside
       * .clipShape / .border), CSS box-shadow draws a solid dark rectangle; drop-shadow
       * follows the rounded child's actual alpha shape. */
      decls << "filter: drop-shadow(" << c.shadow_offset_x << "px " << c.shadow_offset_y << "px "
            << c.shadow_radius << "px " << FormatRgba(c.shadow_argb) << "); ";
    }
  }
  if (c.pad_top != 0.0 || c.pad_trailing != 0.0 || c.pad_bottom != 0.0 || c.pad_leading != 0.0) {
    decls << "padding: " << std::max(0.0, c.pad_top) << "px "
          << std::max(0.0, c.pad_trailing) << "px "
          << std::max(0.0, c.pad_bottom) << "px "
          << std::max(0.0, c.pad_leading) << "px; ";
  }
  if (!is_path && c.has_foreground) {
    decls << "color: " << FormatRgba(c.foreground_argb) << "; ";
  }
  if (c.font_size > 0.0) {
    decls << "font-size: " << c.font_size << "px; ";
    int w = std::max(100, std::min(900, c.font_weight));
    decls << "font-weight: " << w << "; ";
    if (!c.font_family.empty()) {
      decls << "font-family: \"" << c.font_family << "\", sans-serif; ";
    }
  }
  if (c.min_width > 0.0) {
    decls << "min-width: " << c.min_width << "px; ";
  }
  if (c.min_height > 0.0) {
    decls << "min-height: " << c.min_height << "px; ";
  }

  std::string body = decls.str();
  std::string rule;
  if (!body.empty()) {
    char sel[160];
    if (is_textview) {
      std::snprintf(sel, sizeof(sel), ".sui-node.sui-n-%u, .sui-node.sui-n-%u text { ", node->id, node->id);
    } else if (node->kind == SUI_GTK4_NODE_BUTTON) {
      std::snprintf(
          sel, sizeof(sel),
          ".sui-node.sui-n-%u, .sui-node.sui-n-%u:hover, .sui-node.sui-n-%u:active { ",
          node->id, node->id, node->id);
    } else {
      std::snprintf(sel, sizeof(sel), ".sui-node.sui-n-%u { ", node->id);
    }
    rule = std::string(sel) + body + "}\n";
  }

  if (rule != node->css_rule) {
    node->css_rule = std::move(rule);
    host->css_dirty = true;
  }
}

static gboolean OnFlushCssIdle(gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host) return G_SOURCE_REMOVE;
  host->css_flush_source_id = 0;
  host->FlushCss();
  return G_SOURCE_REMOVE;
}

void Gtk4HostImpl::ScheduleFlushCss() {
  if (!css_dirty || css_flush_source_id != 0) return;
  css_flush_source_id = g_idle_add_full(G_PRIORITY_HIGH_IDLE, OnFlushCssIdle, this, nullptr);
}

void Gtk4HostImpl::MarkLayoutParentDirty(uint32_t id) {
  if (id == 0) return;
  auto *n = FindNode(id);
  if (!n || n->layout_sync_queued) return;
  n->layout_sync_queued = true;
  dirty_layout_parents.push_back(id);
}

void Gtk4HostImpl::FlushCss() {
  if (css_flush_source_id != 0) {
    g_source_remove(css_flush_source_id);
    css_flush_source_id = 0;
  }
  if (!css_dirty || !css_provider) return;
  css_dirty = false;

  std::string full;
  full.reserve(4096 + nodes.size() * 64);
  full.append(kBaseCss);
  if (has_custom_bg) {
    full.append("window.sui-window { background-color: ");
    full.append(FormatRgba(custom_bg_argb));
    full.append("; }\n");
  }
  for (const auto &kv : virtual_lists) {
    if (kv.second->spacing > 0.0) {
      char buf[160];
      if (kv.second->axis == 0) {
        std::snprintf(buf, sizeof(buf),
                      ".sui-vl-%u > row, .sui-vl-%u > child { margin-end: %.1fpx; }\n",
                      kv.first, kv.first, kv.second->spacing);
      } else {
        std::snprintf(buf, sizeof(buf),
                      ".sui-vl-%u > row, .sui-vl-%u > child { margin-bottom: %.1fpx; }\n",
                      kv.first, kv.first, kv.second->spacing);
      }
      full.append(buf);
    }
  }
  for (const auto &kv : nodes) {
    if (!kv.second->css_rule.empty()) {
      full.append(kv.second->css_rule);
    }
  }
#if GTK_CHECK_VERSION(4, 12, 0)
  gtk_css_provider_load_from_string(css_provider, full.c_str());
#else
  gtk_css_provider_load_from_data(css_provider, full.c_str(), static_cast<gssize>(full.size()));
#endif
}

/* ---------------- Layout propagation (mirrors WinUIHost semantics) ---------------- */

bool NodeWantsFillWidth(Gtk4HostImpl *host, const NodeRecord *n, int depth = 0) {
  if (!n || n->has_explicit_width) return false;
  if (n->max_width > 0.0 && !n->fill_width) return false;
  if (n->fill_width ||
      n->kind == SUI_GTK4_NODE_SCROLL_VIEW ||
      n->kind == SUI_GTK4_NODE_VIRTUAL_LIST) {
    return true;
  }
  if (n->kind == SUI_GTK4_NODE_SPACER) {
    auto *p = n->parent_id ? host->FindNode(n->parent_id) : nullptr;
    return !p || p->kind == SUI_GTK4_NODE_HSTACK;
  }
  if (depth < 16 && (n->kind == SUI_GTK4_NODE_HSTACK || n->kind == SUI_GTK4_NODE_VSTACK ||
                     n->kind == SUI_GTK4_NODE_ZSTACK || n->kind == SUI_GTK4_NODE_CONTAINER ||
                     n->kind == SUI_GTK4_NODE_BUTTON)) {
    for (uint32_t cid : n->children) {
      auto *c = host->FindNode(cid);
      if (c && n->kind == SUI_GTK4_NODE_ZSTACK && c->non_sizing_layer) {
        continue;
      }
      if (c && c->kind == SUI_GTK4_NODE_SPACER &&
          (n->kind == SUI_GTK4_NODE_VSTACK || n->kind == SUI_GTK4_NODE_ZSTACK)) {
        continue;
      }
      if (NodeWantsFillWidth(host, c, depth + 1)) return true;
    }
  }
  return false;
}

bool NodeWantsFillHeight(Gtk4HostImpl *host, const NodeRecord *n, int depth = 0) {
  if (!n || n->has_explicit_height) return false;
  if (n->max_height > 0.0 && !n->fill_height) return false;
  if (n->fill_height) {
    return true;
  }
  if (n->kind == SUI_GTK4_NODE_SCROLL_VIEW) {
    /* Horizontal-only ScrollView(.horizontal) must size to its child's natural height
     * instead of greedily expanding vertically inside VStacks. */
    return (n->scroll_axes & 2) != 0;
  }
  if (n->kind == SUI_GTK4_NODE_VIRTUAL_LIST) {
    auto vit = host->virtual_lists.find(n->id);
    return vit == host->virtual_lists.end() || !vit->second->is_inline;
  }
  if (n->kind == SUI_GTK4_NODE_SPACER) {
    auto *p = n->parent_id ? host->FindNode(n->parent_id) : nullptr;
    return !p || p->kind == SUI_GTK4_NODE_VSTACK;
  }
  if (depth < 16 && (n->kind == SUI_GTK4_NODE_VSTACK || n->kind == SUI_GTK4_NODE_HSTACK ||
                     n->kind == SUI_GTK4_NODE_ZSTACK || n->kind == SUI_GTK4_NODE_CONTAINER ||
                     n->kind == SUI_GTK4_NODE_BUTTON)) {
    for (uint32_t cid : n->children) {
      auto *c = host->FindNode(cid);
      if (c && n->kind == SUI_GTK4_NODE_ZSTACK && c->non_sizing_layer) {
        continue;
      }
      if (c && c->kind == SUI_GTK4_NODE_SPACER &&
          (n->kind == SUI_GTK4_NODE_HSTACK || n->kind == SUI_GTK4_NODE_ZSTACK)) {
        continue;
      }
      if (NodeWantsFillHeight(host, c, depth + 1)) return true;
    }
  }
  return false;
}

void SyncLabelAlignment(NodeRecord *node) {
  if (!node || node->kind != SUI_GTK4_NODE_TEXT || !node->widget || !GTK_IS_LABEL(node->widget)) return;
  GtkLabel *lbl = GTK_LABEL(node->widget);
  int32_t eff_h = node->text_alignment;
  if (eff_h == 0 && (node->has_explicit_width || node->fill_width)) {
    eff_h = node->h_align;
  }
  float xalign = eff_h == 1 ? 0.5f : (eff_h == 2 ? 1.0f : 0.0f);
  GtkJustification just = eff_h == 1
      ? GTK_JUSTIFY_CENTER
      : (eff_h == 2 ? GTK_JUSTIFY_RIGHT : GTK_JUSTIFY_LEFT);
  gtk_label_set_xalign(lbl, xalign);
  gtk_label_set_justify(lbl, just);
  if (node->has_explicit_height || node->fill_height) {
    float yalign = node->v_align == 1 ? 0.5f : (node->v_align == 2 ? 1.0f : 0.0f);
    gtk_label_set_yalign(lbl, yalign);
  }
}

void SyncNodeVisibility(NodeRecord *node) {
  if (!node || !node->widget) return;
  bool collapsed_to_zero =
      (node->has_explicit_width && node->explicit_width <= 0.0) ||
      (node->has_explicit_height && node->explicit_height <= 0.0);
  gtk_widget_set_visible(OuterWidget(node), (node->explicit_visible && !collapsed_to_zero) ? TRUE : FALSE);
}

void ApplyMaxHeightToScrollers(Gtk4HostImpl *host, NodeRecord *node, double max_h, int depth = 0) {
  if (!host || !node || !node->widget || max_h <= 0.0 || depth > 10) return;
  if (node->kind == SUI_GTK4_NODE_SCROLL_VIEW && GTK_IS_SCROLLED_WINDOW(node->widget)) {
    gtk_scrolled_window_set_propagate_natural_height(GTK_SCROLLED_WINDOW(node->widget), TRUE);
    gtk_scrolled_window_set_max_content_height(
        GTK_SCROLLED_WINDOW(node->widget), static_cast<int>(std::lround(max_h)));
    return;
  }
  for (uint32_t cid : node->children) {
    if (auto *c = host->FindNode(cid)) {
      ApplyMaxHeightToScrollers(host, c, max_h, depth + 1);
    }
  }
}

void SyncImagePaintableBounds(Gtk4HostImpl *host, NodeRecord *node) {
  if (!host || !node || node->kind != SUI_GTK4_NODE_IMAGE || !node->image_paintable) return;
  int target_w = (node->has_explicit_width && node->explicit_width >= 0.0)
      ? std::max(0, static_cast<int>(std::lround(node->explicit_width)))
      : 0;
  int target_h = (node->has_explicit_height && node->explicit_height >= 0.0)
      ? std::max(0, static_cast<int>(std::lround(node->explicit_height)))
      : 0;
  int max_w = (node->max_width > 0.0 && node->max_width < 1e6)
      ? static_cast<int>(std::lround(node->max_width))
      : 0;
  int max_h = (node->max_height > 0.0 && node->max_height < 1e6)
      ? static_cast<int>(std::lround(node->max_height))
      : 0;

  /* If the explicit frame sits on an enclosing single-child wrapper (e.g.
   * Image(...).resizable().clipShape(...).frame(width:height:)), inherit it
   * so GtkPicture's natural size never blows up the wrapper container. */
  uint32_t anc_id = node->parent_id;
  for (int depth = 0; depth < 4 && anc_id != 0 && (target_w == 0 || target_h == 0); ++depth) {
    auto *anc = host->FindNode(anc_id);
    if (!anc) break;
    bool is_wrapper = (anc->kind == SUI_GTK4_NODE_CONTAINER ||
                       anc->kind == SUI_GTK4_NODE_ZSTACK ||
                       anc->kind == SUI_GTK4_NODE_BUTTON);
    if (!is_wrapper) break;
    double pad_h = anc->css.pad_leading + anc->css.pad_trailing;
    double pad_v = anc->css.pad_top + anc->css.pad_bottom;
    if (target_w == 0 && anc->has_explicit_width && anc->explicit_width > pad_h) {
      target_w = std::max(1, static_cast<int>(std::lround(anc->explicit_width - pad_h)));
    }
    if (target_h == 0 && anc->has_explicit_height && anc->explicit_height > pad_v) {
      target_h = std::max(1, static_cast<int>(std::lround(anc->explicit_height - pad_v)));
    }
    if (max_w == 0 && anc->max_width > pad_h && anc->max_width < 1e6) {
      max_w = std::max(1, static_cast<int>(std::lround(anc->max_width - pad_h)));
    }
    if (max_h == 0 && anc->max_height > pad_v && anc->max_height < 1e6) {
      max_h = std::max(1, static_cast<int>(std::lround(anc->max_height - pad_v)));
    }
    anc_id = anc->parent_id;
  }

  sui_sized_paintable_set_bounds(node->image_paintable, target_w, target_h, max_w, max_h);
}

void SyncDescendantImageBounds(Gtk4HostImpl *host, NodeRecord *node, int depth = 0) {
  if (!host || !node || depth > 4) return;
  for (uint32_t cid : node->children) {
    auto *c = host->FindNode(cid);
    if (!c) continue;
    if (c->kind == SUI_GTK4_NODE_IMAGE) {
      SyncImagePaintableBounds(host, c);
    } else if (c->kind == SUI_GTK4_NODE_CONTAINER ||
               c->kind == SUI_GTK4_NODE_ZSTACK ||
               c->kind == SUI_GTK4_NODE_BUTTON) {
      SyncDescendantImageBounds(host, c, depth + 1);
    }
  }
}

void SyncFrameWrapper(Gtk4HostImpl *host, NodeRecord *node) {
  if (!host || !node || !node->widget) return;
  bool eligible =
      node->popup_anchor_id == 0 &&
      host->root_node_id != node->id &&
      (node->kind == SUI_GTK4_NODE_CONTAINER ||
       node->kind == SUI_GTK4_NODE_VSTACK ||
       node->kind == SUI_GTK4_NODE_HSTACK ||
       node->kind == SUI_GTK4_NODE_ZSTACK);
  if (!eligible) return;

  int exp_w = (node->has_explicit_width && node->explicit_width >= 0.0)
      ? std::max(0, static_cast<int>(std::lround(node->explicit_width)))
      : -1;
  int exp_h = (node->has_explicit_height && node->explicit_height >= 0.0)
      ? std::max(0, static_cast<int>(std::lround(node->explicit_height)))
      : -1;
  int max_w = (node->max_width > 0.0 && node->max_width < 1e6)
      ? static_cast<int>(std::lround(node->max_width))
      : -1;
  int max_h = (node->max_height > 0.0 && node->max_height < 1e6)
      ? static_cast<int>(std::lround(node->max_height))
      : -1;

  bool needs_frame = (exp_w >= 0 || exp_h >= 0 || max_w > 0 || max_h > 0);
  if (!needs_frame) {
    if (node->frame_wrapper) {
      sui_frame_set_constraints(SUI_FRAME(node->frame_wrapper), -1, -1, -1, -1, node->h_align, node->v_align);
    }
    return;
  }

  if (!node->frame_wrapper) {
    SuiFrame *fw = sui_frame_new();
    g_object_ref_sink(fw);
    GtkWidget *fw_w = GTK_WIDGET(fw);
    TagNodeWidget(fw_w, node->id);

    GtkWidget *parent = gtk_widget_get_parent(node->widget);
    GtkWidget *prev = parent ? gtk_widget_get_prev_sibling(node->widget) : nullptr;
    bool was_overlay_base = (parent && GTK_IS_OVERLAY(parent) &&
                             gtk_overlay_get_child(GTK_OVERLAY(parent)) == node->widget);

    /* Transfer outer layout properties from node->widget onto the SuiFrame wrapper. */
    gtk_widget_set_visible(fw_w, gtk_widget_get_visible(node->widget));
    gtk_widget_set_can_target(fw_w, gtk_widget_get_can_target(node->widget));
    gtk_widget_set_hexpand(fw_w, gtk_widget_get_hexpand(node->widget));
    gtk_widget_set_vexpand(fw_w, gtk_widget_get_vexpand(node->widget));
    gtk_widget_set_halign(fw_w, gtk_widget_get_halign(node->widget));
    gtk_widget_set_valign(fw_w, gtk_widget_get_valign(node->widget));
    gtk_widget_set_margin_top(fw_w, gtk_widget_get_margin_top(node->widget));
    gtk_widget_set_margin_start(fw_w, gtk_widget_get_margin_start(node->widget));
    gtk_widget_set_margin_bottom(fw_w, gtk_widget_get_margin_bottom(node->widget));
    gtk_widget_set_margin_end(fw_w, gtk_widget_get_margin_end(node->widget));

    gtk_widget_set_visible(node->widget, TRUE);
    gtk_widget_set_margin_top(node->widget, 0);
    gtk_widget_set_margin_start(node->widget, 0);
    gtk_widget_set_margin_bottom(node->widget, 0);
    gtk_widget_set_margin_end(node->widget, 0);
    gtk_widget_set_hexpand(node->widget, FALSE);
    gtk_widget_set_vexpand(node->widget, FALSE);
    gtk_widget_set_halign(node->widget, GTK_ALIGN_FILL);
    gtk_widget_set_valign(node->widget, GTK_ALIGN_FILL);

    DetachWidgetFromParent(node->widget);
    sui_frame_set_child(fw, node->widget);
    node->frame_wrapper = fw_w;

    if (parent) {
      if (GTK_IS_BOX(parent)) {
        gtk_box_insert_child_after(GTK_BOX(parent), fw_w, prev);
      } else if (GTK_IS_OVERLAY(parent)) {
        if (was_overlay_base) {
          gtk_overlay_set_child(GTK_OVERLAY(parent), fw_w);
        } else {
          gtk_overlay_add_overlay(GTK_OVERLAY(parent), fw_w);
        }
      } else if (GTK_IS_SCROLLED_WINDOW(parent)) {
        gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(parent), fw_w);
      } else if (GTK_IS_VIEWPORT(parent)) {
        gtk_viewport_set_child(GTK_VIEWPORT(parent), fw_w);
      } else if (GTK_IS_BUTTON(parent)) {
        gtk_button_set_child(GTK_BUTTON(parent), fw_w);
      } else if (SUI_IS_FRAME(parent)) {
        sui_frame_set_child(SUI_FRAME(parent), fw_w);
      }
    }
    if (node->parent_id != 0) {
      host->MarkLayoutParentDirty(node->parent_id);
    }
  }

  sui_frame_set_constraints(SUI_FRAME(node->frame_wrapper), exp_w, exp_h, max_w, max_h, node->h_align, node->v_align);
}

void ApplySizeRequest(Gtk4HostImpl *host, NodeRecord *node) {
  if (!node || !node->widget) return;
  SyncFrameWrapper(host, node);
  int req_w = -1;
  int req_h = -1;
  if (node->has_explicit_width && node->explicit_width >= 0.0) {
    req_w = std::max(0, static_cast<int>(std::lround(node->explicit_width)));
  } else if (node->min_width > 0.0) {
    req_w = static_cast<int>(std::lround(node->min_width));
  }
  if (node->has_explicit_height && node->explicit_height >= 0.0) {
    req_h = std::max(0, static_cast<int>(std::lround(node->explicit_height)));
  } else if (node->min_height > 0.0) {
    req_h = static_cast<int>(std::lround(node->min_height));
  }
  if (node->kind == SUI_GTK4_NODE_SPACER && node->spacer_min_length > 0.0) {
    auto *p = node->parent_id ? host->FindNode(node->parent_id) : nullptr;
    int ml = static_cast<int>(std::lround(node->spacer_min_length));
    if (p && p->kind == SUI_GTK4_NODE_VSTACK) {
      req_h = std::max(req_h, ml);
    } else {
      req_w = std::max(req_w, ml);
    }
  }
  if (node->kind == SUI_GTK4_NODE_PATH && GTK_IS_DRAWING_AREA(node->widget)) {
    gtk_drawing_area_set_content_width(GTK_DRAWING_AREA(node->widget), req_w > 0 ? req_w : 16);
    gtk_drawing_area_set_content_height(GTK_DRAWING_AREA(node->widget), req_h > 0 ? req_h : 16);
  } else if (node->frame_wrapper) {
    /* SuiFrame enforces explicit/max dimensions; only pass non-explicit min bounds to inner widget. */
    int inner_w = (!node->has_explicit_width && node->min_width > 0.0)
        ? static_cast<int>(std::lround(node->min_width))
        : -1;
    int inner_h = (!node->has_explicit_height && node->min_height > 0.0)
        ? static_cast<int>(std::lround(node->min_height))
        : -1;
    gtk_widget_set_size_request(node->widget, inner_w, inner_h);
    SyncDescendantImageBounds(host, node);
  } else {
    gtk_widget_set_size_request(node->widget, req_w, req_h);
    if (node->kind == SUI_GTK4_NODE_IMAGE) {
      SyncImagePaintableBounds(host, node);
    } else if (node->has_explicit_width || node->has_explicit_height ||
               (node->max_width > 0.0 && node->max_width < 1e6) ||
               (node->max_height > 0.0 && node->max_height < 1e6)) {
      SyncDescendantImageBounds(host, node);
    }
  }
}

bool NodeHasInteractiveBehavior(Gtk4HostImpl *host, const NodeRecord *n, int depth = 0) {
  if (!n || !n->explicit_hit_testing) return false;
  if (n->has_tap_action || n->has_double_tap_action ||
      n->has_secondary_wired || n->has_drag_wired) {
    return true;
  }
  switch (n->kind) {
    case SUI_GTK4_NODE_BUTTON:
    case SUI_GTK4_NODE_TEXT_FIELD:
    case SUI_GTK4_NODE_TOGGLE:
    case SUI_GTK4_NODE_CHECKBOX:
    case SUI_GTK4_NODE_SLIDER:
    case SUI_GTK4_NODE_PICKER:
    case SUI_GTK4_NODE_SCROLL_VIEW:
    case SUI_GTK4_NODE_VIRTUAL_LIST:
    case SUI_GTK4_NODE_HOSTED_VIEW:
      return true;
    default:
      break;
  }
  if (depth < 16) {
    for (uint32_t cid : n->children) {
      if (auto *c = host->FindNode(cid)) {
        if (NodeHasInteractiveBehavior(host, c, depth + 1)) return true;
      }
    }
  }
  return false;
}

void SyncOverlayHitTesting(Gtk4HostImpl *host, NodeRecord *parent) {
  if (!host || !parent || parent->kind != SUI_GTK4_NODE_ZSTACK) return;
  for (size_t i = 0; i < parent->children.size(); ++i) {
    auto *child = host->FindNode(parent->children[i]);
    GtkWidget *cw = OuterWidget(child);
    if (!child || !cw) continue;
    if (i == 0) {
      gtk_widget_set_can_target(cw, child->explicit_hit_testing ? TRUE : FALSE);
    } else {
      /* Overlay layers (e.g. decorative .border(), .rule(), or empty overlay containers)
       * must pass touch and pointer events through to the base control underneath unless
       * they or their descendants are genuinely interactive. */
      bool interactive = NodeHasInteractiveBehavior(host, child);
      gtk_widget_set_can_target(cw, interactive ? TRUE : FALSE);
    }
  }
}

void SyncParentLayout(Gtk4HostImpl *host, NodeRecord *parent) {
  if (!host || !parent) return;

  if (parent->kind == SUI_GTK4_NODE_VSTACK) {
    for (uint32_t cid : parent->children) {
      auto *child = host->FindNode(cid);
      GtkWidget *cw = OuterWidget(child);
      if (!child || !cw) continue;
      bool want_w = NodeWantsFillWidth(host, child);
      bool want_h = NodeWantsFillHeight(host, child);
      gtk_widget_set_hexpand(cw, want_w ? TRUE : FALSE);
      gtk_widget_set_vexpand(cw, want_h ? TRUE : FALSE);
      gtk_widget_set_halign(cw, MapHAlign(parent->h_align, want_w));
      gtk_widget_set_valign(cw, want_h ? GTK_ALIGN_FILL : GTK_ALIGN_START);
      if (child->kind == SUI_GTK4_NODE_SPACER) ApplySizeRequest(host, child);
    }
    return;
  }

  if (parent->kind == SUI_GTK4_NODE_HSTACK) {
    for (uint32_t cid : parent->children) {
      auto *child = host->FindNode(cid);
      GtkWidget *cw = OuterWidget(child);
      if (!child || !cw) continue;
      bool want_w = NodeWantsFillWidth(host, child);
      bool want_h = NodeWantsFillHeight(host, child);
      gtk_widget_set_hexpand(cw, want_w ? TRUE : FALSE);
      gtk_widget_set_vexpand(cw, want_h ? TRUE : FALSE);
      gtk_widget_set_halign(cw, want_w ? GTK_ALIGN_FILL : GTK_ALIGN_START);
      gtk_widget_set_valign(cw, MapVAlign(parent->v_align, want_h));
      if (child->kind == SUI_GTK4_NODE_SPACER) ApplySizeRequest(host, child);
    }
    return;
  }

  if (parent->kind == SUI_GTK4_NODE_CONTAINER) {
    for (uint32_t cid : parent->children) {
      auto *child = host->FindNode(cid);
      GtkWidget *cw = OuterWidget(child);
      if (!child || !cw) continue;
      bool want_w = NodeWantsFillWidth(host, child);
      bool want_h = NodeWantsFillHeight(host, child);
      /* GtkBox only honors halign/valign centering when the child expands into the frame. */
      gtk_widget_set_hexpand(cw, TRUE);
      gtk_widget_set_vexpand(cw, TRUE);
      gtk_widget_set_halign(cw, MapHAlign(parent->h_align, want_w));
      gtk_widget_set_valign(cw, MapVAlign(parent->v_align, want_h));
    }
    return;
  }

  if (parent->kind == SUI_GTK4_NODE_ZSTACK) {
    for (size_t i = 0; i < parent->children.size(); ++i) {
      auto *child = host->FindNode(parent->children[i]);
      GtkWidget *cw = OuterWidget(child);
      if (!child || !cw) continue;
      if (child->popup_anchor_id != 0) {
        /* Anchored popups (Combobox, Menu, Popover, ContextMenu) must never stretch to
         * fill the window; they size to their content and are positioned relative to their anchor. */
        gtk_widget_set_hexpand(cw, FALSE);
        gtk_widget_set_vexpand(cw, FALSE);
        gtk_widget_set_halign(cw, GTK_ALIGN_START);
        gtk_widget_set_valign(cw, GTK_ALIGN_START);
        double cap_h = child->max_height > 0.0 ? child->max_height : 360.0;
        ApplyMaxHeightToScrollers(host, child, cap_h);
        if (i >= 1 && GTK_IS_OVERLAY(parent->widget)) {
          gtk_overlay_set_measure_overlay(GTK_OVERLAY(parent->widget), cw, FALSE);
        }
        continue;
      }
      bool want_w = NodeWantsFillWidth(host, child);
      bool want_h = NodeWantsFillHeight(host, child);
      if (child->non_sizing_layer) {
        bool is_fill_chrome =
            child->kind == SUI_GTK4_NODE_SHAPE ||
            child->kind == SUI_GTK4_NODE_GRADIENT ||
            child->css.has_background ||
            child->css.has_border ||
            child->css.has_gradient;
        if (is_fill_chrome) {
          if (!child->has_explicit_width && child->min_width <= 0.0) want_w = true;
          if (!child->has_explicit_height && child->min_height <= 0.0) want_h = true;
        }
      }
      gtk_widget_set_hexpand(cw, want_w ? TRUE : FALSE);
      gtk_widget_set_vexpand(cw, want_h ? TRUE : FALSE);
      gtk_widget_set_halign(cw, MapHAlign(parent->h_align, want_w));
      gtk_widget_set_valign(cw, MapVAlign(parent->v_align, want_h));
      if (i >= 1 && GTK_IS_OVERLAY(parent->widget)) {
        gtk_overlay_set_measure_overlay(
            GTK_OVERLAY(parent->widget), cw, child->non_sizing_layer ? FALSE : TRUE);
      }
    }
    SyncOverlayHitTesting(host, parent);
    return;
  }

  if (parent->kind == SUI_GTK4_NODE_SCROLL_VIEW) {
    for (uint32_t cid : parent->children) {
      auto *child = host->FindNode(cid);
      GtkWidget *cw = OuterWidget(child);
      if (!child || !cw) continue;
      bool horiz = (parent->scroll_axes & 1) != 0;
      bool vert = (parent->scroll_axes & 2) != 0;
      gtk_widget_set_hexpand(cw, !horiz ? TRUE : FALSE);
      gtk_widget_set_vexpand(cw, !vert ? TRUE : FALSE);
      gtk_widget_set_halign(cw, horiz ? GTK_ALIGN_START : GTK_ALIGN_FILL);
      gtk_widget_set_valign(cw, vert ? GTK_ALIGN_START : GTK_ALIGN_FILL);
    }
    return;
  }

  if (parent->kind == SUI_GTK4_NODE_BUTTON) {
    for (uint32_t cid : parent->children) {
      auto *child = host->FindNode(cid);
      GtkWidget *cw = OuterWidget(child);
      if (!child || !cw) continue;
      gtk_widget_set_hexpand(cw, TRUE);
      gtk_widget_set_vexpand(cw, TRUE);
      gtk_widget_set_halign(cw, GTK_ALIGN_FILL);
      gtk_widget_set_valign(cw, GTK_ALIGN_FILL);
    }
  }
}

void RebuildOverlayChildren(Gtk4HostImpl *host, NodeRecord *parent) {
  if (!parent || !GTK_IS_OVERLAY(parent->widget)) return;
  GtkOverlay *overlay = GTK_OVERLAY(parent->widget);

  std::vector<GtkWidget *> widgets;
  widgets.reserve(parent->children.size());
  for (uint32_t cid : parent->children) {
    if (auto *c = host->FindNode(cid)) {
      if (GtkWidget *cw = OuterWidget(c)) {
        widgets.push_back(cw);
      }
    }
  }

  /* Keep the existing base child attached if it hasn't changed, avoiding unnecessary
   * gtk_widget_unparent/unroot cycles (which can hit GTK 4.22 assertions during GtkListView bind). */
  bool keep_base = !widgets.empty() && gtk_overlay_get_child(overlay) == widgets[0];
  size_t start_idx = keep_base ? 1 : 0;

  for (size_t i = start_idx; i < widgets.size(); ++i) {
    g_object_ref(widgets[i]);
    DetachWidgetFromParent(widgets[i]);
  }
  for (size_t i = start_idx; i < widgets.size(); ++i) {
    if (i == 0) {
      gtk_overlay_set_child(overlay, widgets[i]);
    } else {
      gtk_overlay_add_overlay(overlay, widgets[i]);
    }
    g_object_unref(widgets[i]);
  }
  SyncOverlayHitTesting(host, parent);
}

/* ---------------- Cairo Vector Path drawing (SF Symbols & Shapes) ---------------- */

static void DrawPathCallback(GtkDrawingArea *, cairo_t *cr, int width, int height, gpointer user_data) {
  auto *ps = static_cast<PathState *>(user_data);
  if (!ps || ps->commands.empty() || width <= 0 || height <= 0) return;

  cairo_save(cr);
  cairo_set_antialias(cr, CAIRO_ANTIALIAS_BEST);
  cairo_set_fill_rule(cr, ps->fill_rule == 1 ? CAIRO_FILL_RULE_WINDING : CAIRO_FILL_RULE_EVEN_ODD);
  cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
  cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);

  const auto &cmds = ps->commands;
  const size_t n = cmds.size();
  size_t i = 0;
  while (i < n) {
    int op = static_cast<int>(cmds[i]);
    if (op == 0 && i + 2 < n) {
      cairo_move_to(cr, cmds[i + 1], cmds[i + 2]);
      i += 3;
    } else if (op == 1 && i + 2 < n) {
      cairo_line_to(cr, cmds[i + 1], cmds[i + 2]);
      i += 3;
    } else if (op == 2 && i + 6 < n) {
      cairo_curve_to(cr, cmds[i + 1], cmds[i + 2], cmds[i + 3], cmds[i + 4], cmds[i + 5], cmds[i + 6]);
      i += 7;
    } else if (op == 3) {
      cairo_close_path(cr);
      i += 1;
    } else {
      break;
    }
  }

  auto set_argb = [cr](uint32_t argb) {
    double a = static_cast<double>((argb >> 24) & 0xFF) / 255.0;
    double r = static_cast<double>((argb >> 16) & 0xFF) / 255.0;
    double g = static_cast<double>((argb >> 8) & 0xFF) / 255.0;
    double b = static_cast<double>(argb & 0xFF) / 255.0;
    cairo_set_source_rgba(cr, r, g, b, a);
  };

  if (ps->has_fill && ps->has_stroke && ps->stroke_width > 0.0) {
    set_argb(ps->fill_argb);
    cairo_fill_preserve(cr);
    set_argb(ps->stroke_argb);
    cairo_set_line_width(cr, ps->stroke_width);
    cairo_stroke(cr);
  } else if (ps->has_fill) {
    set_argb(ps->fill_argb);
    cairo_fill(cr);
  } else if (ps->has_stroke && ps->stroke_width > 0.0) {
    set_argb(ps->stroke_argb);
    cairo_set_line_width(cr, ps->stroke_width);
    cairo_stroke(cr);
  }
  cairo_restore(cr);
}

/* ---------------- VirtualList GtkSignalListItemFactory callbacks ---------------- */

static void OnListItemSetup(GtkSignalListItemFactory *, GtkListItem *item, gpointer user_data) {
  auto *vstate = static_cast<VirtualListState *>(user_data);
  if (!vstate) return;

  auto *slot_id_ptr = static_cast<uint64_t *>(g_malloc(sizeof(uint64_t)));
  *slot_id_ptr = vstate->next_slot_id++;
  g_object_set_data_full(G_OBJECT(item), "sui-slot-id", slot_id_ptr, g_free);

  GtkWidget *slot_box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_widget_set_hexpand(slot_box, TRUE);
  gtk_widget_set_halign(slot_box, GTK_ALIGN_FILL);
  gtk_list_item_set_child(item, slot_box);
}

static void OnListItemBind(GtkSignalListItemFactory *, GtkListItem *item, gpointer user_data) {
  auto *vstate = static_cast<VirtualListState *>(user_data);
  if (!vstate || !vstate->host || !vstate->host->callbacks.on_bind_row) return;

  auto *slot_id_ptr = static_cast<uint64_t *>(g_object_get_data(G_OBJECT(item), "sui-slot-id"));
  if (!slot_id_ptr) return;
  uint64_t slot_id = *slot_id_ptr;
  guint pos = gtk_list_item_get_position(item);
  if (pos == GTK_INVALID_LIST_POSITION) return;

  uint32_t bound_root = vstate->host->callbacks.on_bind_row(
      vstate->host->context, vstate->list_id, slot_id, static_cast<int32_t>(pos));
  if (bound_root == 0) return;

  vstate->host->FlushDirtyLayouts();
  vstate->host->ScheduleFlushCss();

  GtkWidget *slot_box = gtk_list_item_get_child(item);
  if (!slot_box || !GTK_IS_BOX(slot_box)) return;

  auto prev_it = vstate->slot_root_nodes.find(slot_id);
  if (prev_it == vstate->slot_root_nodes.end() || prev_it->second != bound_root) {
    /* Clear previous child if the slot's root node ID changed. */
    GtkWidget *existing = gtk_widget_get_first_child(slot_box);
    while (existing) {
      GtkWidget *next = gtk_widget_get_next_sibling(existing);
      gtk_box_remove(GTK_BOX(slot_box), existing);
      existing = next;
    }
    if (auto *row_node = vstate->host->FindNode(bound_root)) {
      if (row_node->widget) {
        DetachWidgetFromParent(row_node->widget);
        gtk_widget_set_hexpand(row_node->widget, TRUE);
        gtk_widget_set_halign(row_node->widget, GTK_ALIGN_FILL);
        gtk_box_append(GTK_BOX(slot_box), row_node->widget);
      }
    }
    vstate->slot_root_nodes[slot_id] = bound_root;
  }
}

static void OnListItemUnbind(GtkSignalListItemFactory *, GtkListItem *item, gpointer user_data) {
  auto *vstate = static_cast<VirtualListState *>(user_data);
  if (!vstate || !vstate->host) return;

  auto *slot_id_ptr = static_cast<uint64_t *>(g_object_get_data(G_OBJECT(item), "sui-slot-id"));
  if (!slot_id_ptr) return;
  uint64_t slot_id = *slot_id_ptr;

  /* Detach the recycled row subtree from slot_box while slot_box is still cleanly
   * owned by the active tile, so GTK 4's recycle pool never holds a widget that
   * NativeRenderer reuses for another slot or removes. */
  GtkWidget *slot_box = gtk_list_item_get_child(item);
  if (slot_box && GTK_IS_BOX(slot_box)) {
    GtkWidget *existing = gtk_widget_get_first_child(slot_box);
    while (existing) {
      GtkWidget *next = gtk_widget_get_next_sibling(existing);
      gtk_box_remove(GTK_BOX(slot_box), existing);
      existing = next;
    }
  }
  vstate->slot_root_nodes.erase(slot_id);

  if (vstate->host->callbacks.on_recycle_row) {
    vstate->host->callbacks.on_recycle_row(vstate->host->context, vstate->list_id, slot_id);
  }
}

static void ClearVirtualListModelAndFactory(VirtualListState *v) {
  if (!v) return;
  if (v->inline_sync_source_id != 0) {
    g_source_remove(v->inline_sync_source_id);
    v->inline_sync_source_id = 0;
  }
  if (v->factory) {
    g_signal_handlers_disconnect_by_data(v->factory, v);
  }
  if (!v->list_widget) return;
  if (GTK_IS_LIST_VIEW(v->list_widget)) {
    gtk_list_view_set_model(GTK_LIST_VIEW(v->list_widget), nullptr);
    gtk_list_view_set_factory(GTK_LIST_VIEW(v->list_widget), nullptr);
  } else if (GTK_IS_GRID_VIEW(v->list_widget)) {
    gtk_grid_view_set_model(GTK_GRID_VIEW(v->list_widget), nullptr);
    gtk_grid_view_set_factory(GTK_GRID_VIEW(v->list_widget), nullptr);
  }
}

static gboolean OnSyncInlineVirtualListIdle(gpointer user_data) {
  auto *vstate = static_cast<VirtualListState *>(user_data);
  if (!vstate) return G_SOURCE_REMOVE;
  vstate->inline_sync_source_id = 0;
  auto *host = vstate->host;
  if (!host || !vstate->is_inline || !vstate->inline_container || !host->callbacks.on_bind_row) {
    return G_SOURCE_REMOVE;
  }

  int32_t target = std::max(0, std::min(vstate->count, 256));
  int32_t lanes = vstate->grid_lanes;
  if (vstate->inline_bound_count == target &&
      vstate->inline_bound_revision == vstate->revision &&
      vstate->inline_bound_lanes == lanes) {
    return G_SOURCE_REMOVE;
  }

  /* Recycle any slots beyond target count. */
  while (static_cast<int32_t>(vstate->inline_slots.size()) > target) {
    uint64_t sid = vstate->inline_slots.back();
    vstate->inline_slots.pop_back();
    auto rit = vstate->slot_root_nodes.find(sid);
    if (rit != vstate->slot_root_nodes.end()) {
      if (auto *rn = host->FindNode(rit->second); rn && rn->widget) {
        DetachWidgetFromParent(rn->widget);
      }
      vstate->slot_root_nodes.erase(rit);
    }
    if (host->callbacks.on_teardown_row) {
      host->callbacks.on_teardown_row(host->context, vstate->list_id, sid);
    }
  }

  int sp = std::isfinite(vstate->spacing) ? std::max(0, static_cast<int>(std::lround(vstate->spacing))) : 0;
  if (GTK_IS_GRID(vstate->inline_container)) {
    gtk_grid_set_column_spacing(GTK_GRID(vstate->inline_container), sp);
    gtk_grid_set_row_spacing(GTK_GRID(vstate->inline_container), sp);
  } else if (GTK_IS_BOX(vstate->inline_container)) {
    gtk_box_set_spacing(GTK_BOX(vstate->inline_container), sp);
  }

  /* Bind all rows first; only rebuild container children if structure or widget identity changed. */
  std::vector<GtkWidget *> desired;
  desired.reserve(static_cast<size_t>(target));
  bool structure_changed = (vstate->inline_bound_count != target || vstate->inline_bound_lanes != lanes);
  for (int32_t i = 0; i < target; ++i) {
    if (i >= static_cast<int32_t>(vstate->inline_slots.size())) {
      vstate->inline_slots.push_back(vstate->next_slot_id++);
      structure_changed = true;
    }
    uint64_t sid = vstate->inline_slots[i];
    auto prev_it = vstate->slot_root_nodes.find(sid);
    uint32_t prev_root = (prev_it != vstate->slot_root_nodes.end()) ? prev_it->second : 0;
    uint32_t bound_root = host->callbacks.on_bind_row(host->context, vstate->list_id, sid, i);
    if (bound_root == 0) continue;
    vstate->slot_root_nodes[sid] = bound_root;
    if (auto *rn = host->FindNode(bound_root); rn && rn->widget) {
      if (bound_root != prev_root || gtk_widget_get_parent(rn->widget) != vstate->inline_container) {
        structure_changed = true;
      }
      desired.push_back(rn->widget);
    }
  }

  if (structure_changed) {
    GtkWidget *child = gtk_widget_get_first_child(vstate->inline_container);
    while (child) {
      GtkWidget *next = gtk_widget_get_next_sibling(child);
      if (GTK_IS_GRID(vstate->inline_container)) {
        gtk_grid_remove(GTK_GRID(vstate->inline_container), child);
      } else if (GTK_IS_BOX(vstate->inline_container)) {
        gtk_box_remove(GTK_BOX(vstate->inline_container), child);
      }
      child = next;
    }
    for (int32_t i = 0; i < static_cast<int32_t>(desired.size()); ++i) {
      GtkWidget *w = desired[i];
      DetachWidgetFromParent(w);
      gtk_widget_set_hexpand(w, TRUE);
      gtk_widget_set_halign(w, GTK_ALIGN_FILL);
      if (GTK_IS_GRID(vstate->inline_container) && lanes > 0) {
        gtk_grid_attach(GTK_GRID(vstate->inline_container), w, i % lanes, i / lanes, 1, 1);
      } else if (GTK_IS_BOX(vstate->inline_container)) {
        gtk_box_append(GTK_BOX(vstate->inline_container), w);
      }
    }
    if (GTK_IS_GRID(vstate->inline_container) && lanes > 0 && target > 0 && target < lanes) {
      for (int32_t col = target; col < lanes; ++col) {
        GtkWidget *ph = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
        gtk_widget_set_hexpand(ph, TRUE);
        gtk_widget_set_can_target(ph, FALSE);
        gtk_grid_attach(GTK_GRID(vstate->inline_container), ph, col, 0, 1, 1);
      }
    }
  }

  vstate->inline_bound_count = target;
  vstate->inline_bound_revision = vstate->revision;
  vstate->inline_bound_lanes = lanes;
  host->FlushDirtyLayouts();
  host->ScheduleFlushCss();
  return G_SOURCE_REMOVE;
}

static void ScheduleInlineVirtualListSync(VirtualListState *vstate) {
  if (!vstate || !vstate->is_inline || vstate->inline_sync_source_id != 0) return;
  vstate->inline_sync_source_id =
      g_idle_add_full(G_PRIORITY_HIGH_IDLE, OnSyncInlineVirtualListIdle, vstate, nullptr);
}

static void OnListItemTeardown(GtkSignalListItemFactory *, GtkListItem *item, gpointer user_data) {
  auto *vstate = static_cast<VirtualListState *>(user_data);
  if (!vstate || !vstate->host) return;

  auto *slot_id_ptr = static_cast<uint64_t *>(g_object_get_data(G_OBJECT(item), "sui-slot-id"));
  if (!slot_id_ptr) return;
  uint64_t slot_id = *slot_id_ptr;

  vstate->slot_root_nodes.erase(slot_id);
  if (vstate->host->callbacks.on_teardown_row) {
    vstate->host->callbacks.on_teardown_row(vstate->host->context, vstate->list_id, slot_id);
  }
}

void ReplaceNodeWidgetInParent(Gtk4HostImpl *host, NodeRecord *node, GtkWidget *new_widget);

void EnsureVirtualListWidget(Gtk4HostImpl *host, NodeRecord *node, VirtualListState *vstate) {
  const bool want_grid = (vstate->grid_lanes > 0);
  const bool is_grid = vstate->list_widget && GTK_IS_GRID_VIEW(vstate->list_widget);

  if (!vstate->list_widget || want_grid != is_grid) {
    GtkWidget *old_widget = vstate->list_widget;
    GtkWidget *new_widget = nullptr;
    if (want_grid) {
      new_widget = gtk_grid_view_new(
          GTK_SELECTION_MODEL(g_object_ref(vstate->selection)),
          GTK_LIST_ITEM_FACTORY(g_object_ref(vstate->factory)));
      gtk_grid_view_set_min_columns(GTK_GRID_VIEW(new_widget), static_cast<guint>(vstate->grid_lanes));
      gtk_grid_view_set_max_columns(GTK_GRID_VIEW(new_widget), static_cast<guint>(vstate->grid_lanes));
    } else {
      new_widget = gtk_list_view_new(
          GTK_SELECTION_MODEL(g_object_ref(vstate->selection)),
          GTK_LIST_ITEM_FACTORY(g_object_ref(vstate->factory)));
    }
    g_object_ref_sink(new_widget);
    gtk_widget_add_css_class(new_widget, "sui-virtual-list");
    char vl_cls[32];
    std::snprintf(vl_cls, sizeof(vl_cls), "sui-vl-%u", vstate->list_id);
    gtk_widget_add_css_class(new_widget, vl_cls);
    TagNodeWidget(new_widget, node->id);
    gtk_widget_set_hexpand(new_widget, TRUE);
    gtk_widget_set_vexpand(new_widget, TRUE);
    gtk_widget_set_halign(new_widget, GTK_ALIGN_FILL);
    gtk_widget_set_valign(new_widget, GTK_ALIGN_FILL);

    if (old_widget) {
      GtkWidget *parent = gtk_widget_get_parent(old_widget);
      DetachWidgetFromParent(old_widget);
      if (parent && GTK_IS_SCROLLED_WINDOW(parent)) {
        gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(parent), new_widget);
      }
      g_object_unref(old_widget);
    }

    vstate->list_widget = new_widget;
    if (vstate->is_inline && vstate->inline_container) {
      /* Inline mode keeps inline_container as node->widget. */
    } else if (vstate->own_scrolled) {
      gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(vstate->own_scrolled), new_widget);
    } else {
      if (node->widget) g_object_unref(node->widget);
      node->widget = static_cast<GtkWidget *>(g_object_ref(new_widget));
    }
  }

  if (vstate->is_inline && vstate->inline_container) {
    bool want_inline_grid = (vstate->grid_lanes > 0);
    bool is_inline_grid = GTK_IS_GRID(vstate->inline_container);
    if (want_inline_grid != is_inline_grid) {
      GtkWidget *new_inline = want_inline_grid
          ? gtk_grid_new()
          : gtk_box_new(vstate->axis == 0 ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, 0);
      if (want_inline_grid) {
        gtk_grid_set_column_homogeneous(GTK_GRID(new_inline), TRUE);
      }
      g_object_ref_sink(new_inline);
      gtk_widget_set_hexpand(new_inline, TRUE);
      gtk_widget_set_halign(new_inline, GTK_ALIGN_FILL);
      TagNodeWidget(new_inline, node->id);
      if (node->widget == vstate->inline_container) {
        ReplaceNodeWidgetInParent(host, node, static_cast<GtkWidget *>(g_object_ref(new_inline)));
      }
      g_object_unref(vstate->inline_container);
      vstate->inline_container = new_inline;
      vstate->inline_bound_lanes = -1;
    }
    ScheduleInlineVirtualListSync(vstate);
  }

  gtk_orientable_set_orientation(
      GTK_ORIENTABLE(vstate->list_widget),
      vstate->axis == 0 ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL);
  if (GTK_IS_GRID_VIEW(vstate->list_widget) && vstate->grid_lanes > 0) {
    gtk_grid_view_set_min_columns(GTK_GRID_VIEW(vstate->list_widget), static_cast<guint>(vstate->grid_lanes));
    gtk_grid_view_set_max_columns(GTK_GRID_VIEW(vstate->list_widget), static_cast<guint>(vstate->grid_lanes));
  }
}

void AttachVirtualListToParent(Gtk4HostImpl *host, NodeRecord *parent, NodeRecord *vl_node) {
  auto it = host->virtual_lists.find(vl_node->id);
  if (it == host->virtual_lists.end()) return;
  auto *vstate = it->second.get();
  EnsureVirtualListWidget(host, vl_node, vstate);

  if (parent && parent->kind == SUI_GTK4_NODE_SCROLL_VIEW && GTK_IS_SCROLLED_WINDOW(parent->widget)) {
    /* Mount GtkListView / GtkGridView DIRECTLY inside the parent GtkScrolledWindow so GTK 4
     * binds its GtkAdjustment straight to GtkScrollable with true O(viewport) virtualization! */
    vstate->is_inline = false;
    if (vstate->own_scrolled) {
      DetachWidgetFromParent(vstate->list_widget);
      DetachWidgetFromParent(vstate->own_scrolled);
      g_object_unref(vstate->own_scrolled);
      vstate->own_scrolled = nullptr;
    }
    if (vl_node->widget != vstate->list_widget) {
      if (vl_node->widget) g_object_unref(vl_node->widget);
      vl_node->widget = static_cast<GtkWidget *>(g_object_ref(vstate->list_widget));
    }
    DetachWidgetFromParent(vstate->list_widget);
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(parent->widget), vstate->list_widget);
  } else if (parent != nullptr) {
    /* Nested VirtualList (e.g. LazyVGrid/LazyVStack inside a VStack inside an outer ScrollView):
     * GtkGridView/GtkListView inside GtkScrolledWindow always reports 0 natural height, so render
     * inline in a GtkGrid/GtkBox that natively measures all rows for the outer ScrollView. */
    vstate->is_inline = true;
    if (!vstate->inline_container) {
      bool want_grid = (vstate->grid_lanes > 0);
      vstate->inline_container = want_grid
          ? gtk_grid_new()
          : gtk_box_new(vstate->axis == 0 ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, 0);
      if (want_grid) {
        gtk_grid_set_column_homogeneous(GTK_GRID(vstate->inline_container), TRUE);
      }
      g_object_ref_sink(vstate->inline_container);
      gtk_widget_set_hexpand(vstate->inline_container, TRUE);
      gtk_widget_set_halign(vstate->inline_container, GTK_ALIGN_FILL);
      TagNodeWidget(vstate->inline_container, vl_node->id);
    }
    if (vl_node->widget != vstate->inline_container) {
      if (vl_node->widget) g_object_unref(vl_node->widget);
      vl_node->widget = static_cast<GtkWidget *>(g_object_ref(vstate->inline_container));
    }
    ScheduleInlineVirtualListSync(vstate);
  } else {
    /* Standalone root virtualList (e.g., SwiftUI List not wrapped in ScrollView): provide our own
     * GtkScrolledWindow so GtkListView still virtualizes over the visible viewport. */
    vstate->is_inline = false;
    if (!vstate->own_scrolled) {
      vstate->own_scrolled = gtk_scrolled_window_new();
      g_object_ref_sink(vstate->own_scrolled);
      gtk_scrolled_window_set_kinetic_scrolling(GTK_SCROLLED_WINDOW(vstate->own_scrolled), TRUE);
      gtk_scrolled_window_set_overlay_scrolling(GTK_SCROLLED_WINDOW(vstate->own_scrolled), TRUE);
      gtk_scrolled_window_set_propagate_natural_width(
          GTK_SCROLLED_WINDOW(vstate->own_scrolled), vstate->axis == 0 ? TRUE : FALSE);
      gtk_scrolled_window_set_propagate_natural_height(
          GTK_SCROLLED_WINDOW(vstate->own_scrolled), vstate->axis != 0 ? TRUE : FALSE);
      gtk_scrolled_window_set_policy(
          GTK_SCROLLED_WINDOW(vstate->own_scrolled),
          vstate->axis == 0 ? GTK_POLICY_AUTOMATIC : GTK_POLICY_EXTERNAL,
          vstate->axis == 0 ? GTK_POLICY_EXTERNAL : GTK_POLICY_AUTOMATIC);
      gtk_widget_set_hexpand(vstate->own_scrolled, TRUE);
      gtk_widget_set_vexpand(vstate->own_scrolled, TRUE);
      gtk_widget_set_halign(vstate->own_scrolled, GTK_ALIGN_FILL);
      gtk_widget_set_valign(vstate->own_scrolled, GTK_ALIGN_FILL);
      TagNodeWidget(vstate->own_scrolled, vl_node->id);
      DetachWidgetFromParent(vstate->list_widget);
      gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(vstate->own_scrolled), vstate->list_widget);
    }
    if (vl_node->widget != vstate->own_scrolled) {
      if (vl_node->widget) g_object_unref(vl_node->widget);
      vl_node->widget = static_cast<GtkWidget *>(g_object_ref(vstate->own_scrolled));
    }
  }
}

/* ---------------- Signal callbacks for controls & interactions ---------------- */

struct CallbackTarget {
  Gtk4HostImpl *host;
  uint32_t node_id;
};

static void FreeCallbackTarget(gpointer data, GClosure *) {
  delete static_cast<CallbackTarget *>(data);
}

static void OnButtonClicked(GtkButton *, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (t && t->host && t->host->callbacks.on_tap) {
    t->host->callbacks.on_tap(t->host->context, t->node_id);
  }
}

static void OnEditableChanged(GtkEditable *editable, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_text_changed) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || node->updating_from_swift) return;
  const char *txt = gtk_editable_get_text(editable);
  t->host->callbacks.on_text_changed(t->host->context, t->node_id, txt ? txt : "");
}

static void OnEntryActivate(GtkEntry *, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_key_down) return;
  t->host->callbacks.on_key_down(t->host->context, GDK_KEY_Return, 0);
}

static void OnTextBufferChanged(GtkTextBuffer *buf, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_text_changed) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || node->updating_from_swift) return;
  GtkTextIter start, end;
  gtk_text_buffer_get_bounds(buf, &start, &end);
  char *txt = gtk_text_buffer_get_text(buf, &start, &end, FALSE);
  t->host->callbacks.on_text_changed(t->host->context, t->node_id, txt ? txt : "");
  g_free(txt);
}

static void OnSwitchNotifyActive(GObject *obj, GParamSpec *, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_bool_changed) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || node->updating_from_swift) return;
  gboolean active = gtk_switch_get_active(GTK_SWITCH(obj));
  t->host->callbacks.on_bool_changed(t->host->context, t->node_id, active ? 1 : 0);
}

static void OnCheckToggled(GtkCheckButton *cb, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_bool_changed) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || node->updating_from_swift) return;
  gboolean active = gtk_check_button_get_active(cb);
  t->host->callbacks.on_bool_changed(t->host->context, t->node_id, active ? 1 : 0);
}

static void OnScaleValueChanged(GtkRange *range, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_double_changed) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || node->updating_from_swift) return;
  t->host->callbacks.on_double_changed(t->host->context, t->node_id, gtk_range_get_value(range));
}

static void OnDropDownNotifySelected(GObject *obj, GParamSpec *, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_int_changed) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || node->updating_from_swift) return;
  guint sel = gtk_drop_down_get_selected(GTK_DROP_DOWN(obj));
  if (sel != GTK_INVALID_LIST_POSITION) {
    t->host->callbacks.on_int_changed(t->host->context, t->node_id, static_cast<int32_t>(sel));
  }
}

static bool IsTouchscreenEvent(GtkEventController *ctrl) {
  if (!ctrl) return false;
  GdkDevice *dev = gtk_event_controller_get_current_event_device(ctrl);
  return dev && gdk_device_get_source(dev) == GDK_SOURCE_TOUCHSCREEN;
}

static bool IsEditableWidget(GtkWidget *w) {
  for (GtkWidget *cur = w; cur != nullptr; cur = gtk_widget_get_parent(cur)) {
    if (GTK_IS_EDITABLE(cur) || GTK_IS_TEXT_VIEW(cur) || GTK_IS_PASSWORD_ENTRY(cur)) {
      return true;
    }
  }
  return false;
}

static void OnGestureTapPressed(
    GtkGestureClick *,
    int,
    double,
    double,
    gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host) return;
  if (auto *node = t->host->FindNode(t->node_id); node && node->widget) {
    gtk_widget_add_css_class(node->widget, "sui-pressed");
  }
}

static void OnGestureTapStopped(GtkGestureClick *, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host) return;
  if (auto *node = t->host->FindNode(t->node_id); node && node->widget) {
    gtk_widget_remove_css_class(node->widget, "sui-pressed");
  }
}

static void OnGestureTapReleased(
    GtkGestureClick *gesture,
    int n_press,
    double x,
    double y,
    gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node || !node->widget) return;

  /* Ignore release outside widget bounds (e.g. finger dragged off button). */
  int w = gtk_widget_get_width(node->widget);
  int h = gtk_widget_get_height(node->widget);
  if (w > 0 && h > 0 && (x < 0.0 || y < 0.0 || x > static_cast<double>(w) || y > static_cast<double>(h))) {
    return;
  }

  /* Ignore if the sequence was already denied (e.g. claimed by a parent GtkScrolledWindow). */
  GdkEventSequence *seq = gtk_gesture_single_get_current_sequence(GTK_GESTURE_SINGLE(gesture));
  if (seq && gtk_gesture_get_sequence_state(GTK_GESTURE(gesture), seq) == GTK_EVENT_SEQUENCE_DENIED) {
    return;
  }

  if (n_press == 2 && node->has_double_tap_action && t->host->callbacks.on_double_tap) {
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
    t->host->callbacks.on_double_tap(t->host->context, t->node_id);
  } else if (n_press == 1 && node->has_tap_action && t->host->callbacks.on_tap) {
    t->host->callbacks.on_tap(t->host->context, t->node_id);
  }
}

static void OnMotionEnter(GtkEventControllerMotion *motion, double, double, gpointer user_data) {
  /* Suppress sticky hover state triggered by touchscreen taps on Wayland/X11. */
  if (IsTouchscreenEvent(GTK_EVENT_CONTROLLER(motion))) return;
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (t && t->host && t->host->callbacks.on_hover) {
    t->host->callbacks.on_hover(t->host->context, t->node_id, 1);
  }
}

static void OnMotionLeave(GtkEventControllerMotion *, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (t && t->host && t->host->callbacks.on_hover) {
    t->host->callbacks.on_hover(t->host->context, t->node_id, 0);
  }
}

static void OnSecondaryClickPressed(
    GtkGestureClick *gesture,
    int,
    double x,
    double y,
    gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_secondary_tap) return;
  gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
  t->host->callbacks.on_secondary_tap(t->host->context, t->node_id, x, y);
}

static void OnTouchLongPressPressed(
    GtkGestureLongPress *gesture,
    double x,
    double y,
    gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_secondary_tap) return;
  gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
  t->host->callbacks.on_secondary_tap(t->host->context, t->node_id, x, y);
}

static void OnDragBegin(GtkGestureDrag *, double start_x, double start_y, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_drag) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node) return;
  node->drag_start_x = start_x;
  node->drag_start_y = start_y;
  node->drag_has_win_origin = false;
  if (node->widget && t->host->window) {
    graphene_point_t local_pt = GRAPHENE_POINT_INIT(
        static_cast<float>(start_x), static_cast<float>(start_y));
    graphene_point_t win_pt = GRAPHENE_POINT_INIT(0.0f, 0.0f);
    if (gtk_widget_compute_point(node->widget, t->host->window, &local_pt, &win_pt)) {
      node->drag_start_win_x = win_pt.x;
      node->drag_start_win_y = win_pt.y;
      node->drag_has_win_origin = true;
    }
  }
  t->host->callbacks.on_drag(t->host->context, t->node_id, 0, start_x, start_y, start_x, start_y);
}

static void ComputeStableDragDelta(
    Gtk4HostImpl *host, NodeRecord *node, double offset_x, double offset_y,
    double *out_dx, double *out_dy) {
  /* Convert current pointer location into window coordinates so drags on moving widgets
   * (e.g. Splitter handles) report monotonic deltas without feedback oscillation. */
  if (node->drag_has_win_origin && node->widget && host && host->window) {
    graphene_point_t cur_local = GRAPHENE_POINT_INIT(
        static_cast<float>(node->drag_start_x + offset_x),
        static_cast<float>(node->drag_start_y + offset_y));
    graphene_point_t cur_win = GRAPHENE_POINT_INIT(0.0f, 0.0f);
    if (gtk_widget_compute_point(node->widget, host->window, &cur_local, &cur_win)) {
      *out_dx = cur_win.x - node->drag_start_win_x;
      *out_dy = cur_win.y - node->drag_start_win_y;
      return;
    }
  }
  *out_dx = offset_x;
  *out_dy = offset_y;
}

static void OnDragUpdate(GtkGestureDrag *gesture, double offset_x, double offset_y, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_drag) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node) return;
  double dx = offset_x;
  double dy = offset_y;
  ComputeStableDragDelta(t->host, node, offset_x, offset_y, &dx, &dy);
  if (std::hypot(dx, dy) >= 3.0) {
    /* Claim touch/pointer drag so parent GtkScrolledWindow does not steal Slider/Splitter drags. */
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
  }
  double sx = node->drag_start_x;
  double sy = node->drag_start_y;
  t->host->callbacks.on_drag(t->host->context, t->node_id, 1, sx, sy, sx + dx, sy + dy);
}

static void OnDragEnd(GtkGestureDrag *, double offset_x, double offset_y, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host || !t->host->callbacks.on_drag) return;
  auto *node = t->host->FindNode(t->node_id);
  if (!node) return;
  double dx = offset_x;
  double dy = offset_y;
  ComputeStableDragDelta(t->host, node, offset_x, offset_y, &dx, &dy);
  double sx = node->drag_start_x;
  double sy = node->drag_start_y;
  node->drag_has_win_origin = false;
  t->host->callbacks.on_drag(t->host->context, t->node_id, 2, sx, sy, sx + dx, sy + dy);
}

static void OnWindowBackgroundPressed(
    GtkGestureClick *,
    int,
    double x,
    double y,
    gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host || !host->window) return;
  GtkWidget *focused = gtk_window_get_focus(GTK_WINDOW(host->window));
  if (!focused || !IsEditableWidget(focused)) return;
  GtkWidget *picked = gtk_widget_pick(host->window, x, y, GTK_PICK_DEFAULT);
  if (!picked || !IsEditableWidget(picked)) {
    /* Clear text-input focus on outside tap so GNOME Wayland OSK dismisses cleanly on touchscreens. */
    gtk_window_set_focus(GTK_WINDOW(host->window), nullptr);
  }
}

static gboolean OnWindowKeyPressed(
    GtkEventControllerKey *,
    guint keyval,
    guint,
    GdkModifierType state,
    gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host || !host->callbacks.on_key_down) return FALSE;
  int32_t mods = 0;
  if (state & GDK_SHIFT_MASK) mods |= 1;
  if (state & GDK_CONTROL_MASK) mods |= 2;
  if (state & GDK_ALT_MASK) mods |= 4;
  if (state & (GDK_SUPER_MASK | GDK_META_MASK)) mods |= 8;
  return host->callbacks.on_key_down(host->context, static_cast<uint32_t>(keyval), mods) ? TRUE : FALSE;
}

static gboolean OnWindowCloseRequest(GtkWindow *, gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (host && host->callbacks.on_window_closed) {
    host->callbacks.on_window_closed(host->context);
  }
  return TRUE; /* Let Swift decide destroy/quit cleanly */
}

static void OnWindowCapturePressed(
    GtkGestureClick *gesture,
    int,
    double x,
    double y,
    gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host) return;
  GdkEvent *event = gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(gesture));
  host->last_pointer_device = event ? gdk_event_get_device(event) : nullptr;
  host->last_pointer_button = static_cast<int>(gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(gesture)));
  host->last_pointer_x = x;
  host->last_pointer_y = y;
  host->last_pointer_time = event ? gdk_event_get_time(event) : GDK_CURRENT_TIME;
}

static void OnWindowStateChanged(GObject *, GParamSpec *, gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host || !host->window || !host->callbacks.on_window_state_changed) return;
  GtkWindow *win = GTK_WINDOW(host->window);
  int32_t is_max = gtk_window_is_maximized(win) ? 1 : 0;
  int32_t is_fs = gtk_window_is_fullscreen(win) ? 1 : 0;
  int32_t is_focused = gtk_window_is_active(win) ? 1 : 0;
  host->callbacks.on_window_state_changed(host->context, is_max, is_fs, is_focused);
}

static void DrawPopoverArrowCallback(
    GtkDrawingArea *,
    cairo_t *cr,
    int width,
    int height,
    gpointer user_data) {
  auto *node = static_cast<NodeRecord *>(user_data);
  if (!node || width <= 0 || height <= 0) return;
  double w = static_cast<double>(width);
  double h = static_cast<double>(height);
  cairo_save(cr);
  cairo_set_antialias(cr, CAIRO_ANTIALIAS_BEST);
  cairo_new_path(cr);
  switch (node->arrow_edge) {
    case 0: /* pointing UP (bubble below anchor) */
      cairo_move_to(cr, 0.5, h);
      cairo_line_to(cr, w * 0.5, 1.0);
      cairo_line_to(cr, w - 0.5, h);
      break;
    case 1: /* pointing DOWN (bubble above anchor) */
      cairo_move_to(cr, 0.5, 0.0);
      cairo_line_to(cr, w * 0.5, h - 1.0);
      cairo_line_to(cr, w - 0.5, 0.0);
      break;
    case 2: /* pointing LEFT (bubble right of anchor) */
      cairo_move_to(cr, w, 0.5);
      cairo_line_to(cr, 1.0, h * 0.5);
      cairo_line_to(cr, w, h - 0.5);
      break;
    default: /* 3: pointing RIGHT (bubble left of anchor) */
      cairo_move_to(cr, 0.0, 0.5);
      cairo_line_to(cr, w - 1.0, h * 0.5);
      cairo_line_to(cr, 0.0, h - 0.5);
      break;
  }
  auto set_argb = [cr](uint32_t argb) {
    double a = static_cast<double>((argb >> 24) & 0xFF) / 255.0;
    double r = static_cast<double>((argb >> 16) & 0xFF) / 255.0;
    double g = static_cast<double>((argb >> 8) & 0xFF) / 255.0;
    double b = static_cast<double>(argb & 0xFF) / 255.0;
    cairo_set_source_rgba(cr, r, g, b, a);
  };
  set_argb(node->arrow_fill_argb);
  cairo_fill_preserve(cr);
  set_argb(node->arrow_border_argb);
  cairo_set_line_width(cr, 1.0);
  cairo_stroke(cr);
  cairo_restore(cr);
}

static bool FindPopupChromeColors(
    Gtk4HostImpl *host,
    const NodeRecord *n,
    uint32_t &fill_argb,
    uint32_t &border_argb,
    int depth = 0) {
  if (!host || !n || depth > 6) return false;
  if (n->css.has_background && ((n->css.background_argb >> 24) & 0xFF) > 128) {
    fill_argb = n->css.background_argb;
    if (n->css.has_border) border_argb = n->css.border_argb;
    return true;
  }
  for (uint32_t cid : n->children) {
    if (auto *c = host->FindNode(cid)) {
      if (FindPopupChromeColors(host, c, fill_argb, border_argb, depth + 1)) return true;
    }
  }
  return false;
}

void Gtk4HostImpl::PositionAnchoredPopups() {
  if (!root_overlay || !window) return;
  int win_w = gtk_widget_get_width(root_overlay);
  int win_h = gtk_widget_get_height(root_overlay);
  if (win_w <= 1 || win_h <= 1) return;

  for (auto &kv : nodes) {
    NodeRecord *n = kv.second.get();
    if (!n || n->popup_anchor_id == 0 || !n->widget) continue;
    NodeRecord *anchor = FindNode(n->popup_anchor_id);
    if (!anchor || !anchor->widget) continue;

    graphene_rect_t ab;
    if (!gtk_widget_compute_bounds(anchor->widget, root_overlay, &ab)) continue;

    int pw = gtk_widget_get_width(n->widget);
    int ph = gtk_widget_get_height(n->widget);
    if (pw <= 1 || ph <= 1) {
      int min_w = 0, nat_w = 0, min_h = 0, nat_h = 0;
      gtk_widget_measure(n->widget, GTK_ORIENTATION_HORIZONTAL, -1, &min_w, &nat_w, nullptr, nullptr);
      pw = std::max(min_w, nat_w);
      if (pw <= 1) pw = std::max(180, static_cast<int>(std::lround(ab.size.width)));
      gtk_widget_measure(n->widget, GTK_ORIENTATION_VERTICAL, pw, &min_h, &nat_h, nullptr, nullptr);
      ph = std::max(min_h, nat_h);
      if (ph <= 1) ph = 120;
    }

    double align_x = (!n->has_popup_point && n->popup_point_x >= 0.0 && n->popup_point_x <= 1.0)
        ? n->popup_point_x
        : (n->popup_style == 1 ? 0.5 : 0.0);
    double align_y = (!n->has_popup_point && n->popup_point_y >= 0.0 && n->popup_point_y <= 1.0)
        ? n->popup_point_y
        : 0.5;
    const bool show_arrow =
        (n->popup_style == 1) ||
        (n->popup_style == 2 && (n->popup_edge != 0 || align_x > 0.25));
    const double gap = show_arrow ? 9.0 : 4.0;
    const double pad = 8.0;
    double x = ab.origin.x;
    double y = ab.origin.y + ab.size.height + gap;
    int32_t actual_edge = n->popup_edge;

    if (n->popup_style == 3 && n->has_popup_point) {
      x = ab.origin.x + n->popup_point_x;
      y = ab.origin.y + n->popup_point_y;
      if (x + pw + pad > win_w && x - pw >= pad) x -= pw;
      if (y + ph + pad > win_h && y - ph >= pad) y -= ph;
    } else {
      switch (n->popup_edge) {
        case 1: /* arrow bottom -> bubble above anchor */
          actual_edge = 1;
          x = ab.origin.x + (ab.size.width - pw) * align_x;
          y = ab.origin.y - ph - gap;
          if (y < pad && ab.origin.y + ab.size.height + gap + ph + pad <= win_h) {
            y = ab.origin.y + ab.size.height + gap;
            actual_edge = 0;
          }
          break;
        case 2: /* arrow leading -> bubble right of anchor */
          actual_edge = 2;
          x = ab.origin.x + ab.size.width + gap;
          y = ab.origin.y + (ab.size.height - ph) * align_y;
          if (x + pw + pad > win_w && ab.origin.x - pw - gap >= pad) {
            x = ab.origin.x - pw - gap;
            actual_edge = 3;
          }
          break;
        case 3: /* arrow trailing -> bubble left of anchor */
          actual_edge = 3;
          x = ab.origin.x - pw - gap;
          y = ab.origin.y + (ab.size.height - ph) * align_y;
          if (x < pad && ab.origin.x + ab.size.width + gap + pw + pad <= win_w) {
            x = ab.origin.x + ab.size.width + gap;
            actual_edge = 2;
          }
          break;
        default: /* 0: arrow top -> bubble below anchor */
          actual_edge = 0;
          x = ab.origin.x + (ab.size.width - pw) * align_x;
          y = ab.origin.y + ab.size.height + gap;
          if (y + ph + pad > win_h && ab.origin.y - ph - gap >= pad) {
            y = ab.origin.y - ph - gap;
            actual_edge = 1;
          }
          break;
      }
    }

    x = std::max(pad, std::min(static_cast<double>(win_w) - pw - pad, x));
    y = std::max(pad, std::min(static_cast<double>(win_h) - ph - pad, y));
    gtk_widget_set_margin_start(n->widget, std::max(0, static_cast<int>(std::lround(x))));
    gtk_widget_set_margin_top(n->widget, std::max(0, static_cast<int>(std::lround(y))));

    /* Draw popover arrow/caret pointing at anchor center. */
    if (show_arrow) {
      if (!n->popover_arrow) {
        n->popover_arrow = gtk_drawing_area_new();
        g_object_ref_sink(n->popover_arrow);
        gtk_widget_set_can_target(n->popover_arrow, FALSE);
        gtk_widget_set_halign(n->popover_arrow, GTK_ALIGN_START);
        gtk_widget_set_valign(n->popover_arrow, GTK_ALIGN_START);
        gtk_drawing_area_set_draw_func(
            GTK_DRAWING_AREA(n->popover_arrow), DrawPopoverArrowCallback, n, nullptr);
        gtk_overlay_add_overlay(GTK_OVERLAY(root_overlay), n->popover_arrow);
      }
      n->arrow_edge = actual_edge;
      uint32_t fill_c = is_dark ? 0xFC2A2B2Fu : 0xFCFCFCFDu;
      uint32_t border_c = is_dark ? 0x29FFFFFFu : 0x29000000u;
      FindPopupChromeColors(this, n, fill_c, border_c);
      n->arrow_fill_argb = fill_c;
      n->arrow_border_argb = border_c;
      const int aw_px = (actual_edge == 0 || actual_edge == 1) ? 16 : 9;
      const int ah_px = (actual_edge == 0 || actual_edge == 1) ? 9 : 16;
      gtk_drawing_area_set_content_width(GTK_DRAWING_AREA(n->popover_arrow), aw_px);
      gtk_drawing_area_set_content_height(GTK_DRAWING_AREA(n->popover_arrow), ah_px);
      double ax_c = ab.origin.x + ab.size.width * 0.5;
      double ay_c = ab.origin.y + ab.size.height * 0.5;
      double ar_x = 0.0, ar_y = 0.0;
      if (actual_edge == 0) {
        ar_x = std::max(x + 12.0, std::min(x + pw - 12.0 - aw_px, ax_c - aw_px * 0.5));
        ar_y = y - ah_px + 1.0;
      } else if (actual_edge == 1) {
        ar_x = std::max(x + 12.0, std::min(x + pw - 12.0 - aw_px, ax_c - aw_px * 0.5));
        ar_y = y + ph - 1.0;
      } else if (actual_edge == 2) {
        ar_x = x - aw_px + 1.0;
        ar_y = std::max(y + 12.0, std::min(y + ph - 12.0 - ah_px, ay_c - ah_px * 0.5));
      } else {
        ar_x = x + pw - 1.0;
        ar_y = std::max(y + 12.0, std::min(y + ph - 12.0 - ah_px, ay_c - ah_px * 0.5));
      }
      gtk_widget_set_margin_start(n->popover_arrow, std::max(0, static_cast<int>(std::lround(ar_x))));
      gtk_widget_set_margin_top(n->popover_arrow, std::max(0, static_cast<int>(std::lround(ar_y))));
      gtk_widget_set_visible(n->popover_arrow, TRUE);
      gtk_widget_queue_draw(n->popover_arrow);
    } else if (n->popover_arrow) {
      gtk_widget_set_visible(n->popover_arrow, FALSE);
    }
  }
}

void Gtk4HostImpl::ReportNodeSizes() {
  if (!callbacks.on_node_size_changed) return;
  for (auto &kv : nodes) {
    NodeRecord *n = kv.second.get();
    if (!n || !n->reports_size || !n->widget) continue;
    int w = gtk_widget_get_width(n->widget);
    int h = gtk_widget_get_height(n->widget);
    if (w > 1 && h > 1 && (w != n->last_reported_w || h != n->last_reported_h)) {
      n->last_reported_w = w;
      n->last_reported_h = h;
      callbacks.on_node_size_changed(context, n->id, static_cast<double>(w), static_cast<double>(h));
    }
  }
}

static void OnWindowSizeChanged(GObject *obj, GParamSpec *, gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host) return;
  int w = gtk_widget_get_width(GTK_WIDGET(obj));
  int h = gtk_widget_get_height(GTK_WIDGET(obj));
  if (w > 0 && h > 0 && (w != host->last_width || h != host->last_height)) {
    host->last_width = w;
    host->last_height = h;
    if (host->callbacks.on_window_resized) {
      host->callbacks.on_window_resized(host->context, w, h);
    }
  }
  host->ReportNodeSizes();
  host->PositionAnchoredPopups();
}

static void OnWidgetMapGrabFocus(GtkWidget *w, gpointer user_data) {
  auto *t = static_cast<CallbackTarget *>(user_data);
  if (!t || !t->host) return;
  auto *node = t->host->FindNode(t->node_id);
  if (node && node->focus_pending) {
    node->focus_pending = false;
    gtk_widget_grab_focus(w);
  }
}

void WirePointerInteractions(Gtk4HostImpl *host, NodeRecord *node, const SuiGTK4NodeProps *props) {
  if (!host || !node || !node->widget) return;

  node->has_tap_action = (props->has_tap_action != 0);
  node->has_double_tap_action = (props->has_double_tap_action != 0);

  bool want_click_gesture =
      (node->has_tap_action && node->kind != SUI_GTK4_NODE_BUTTON) || node->has_double_tap_action;
  if (want_click_gesture && !node->has_tap_wired) {
    node->has_tap_wired = true;
    gtk_widget_add_css_class(node->widget, "sui-tappable");
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), 1);
    g_signal_connect_data(
        click, "pressed", G_CALLBACK(OnGestureTapPressed),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    g_signal_connect_data(
        click, "released", G_CALLBACK(OnGestureTapReleased),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    g_signal_connect_data(
        click, "stopped", G_CALLBACK(OnGestureTapStopped),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    gtk_widget_add_controller(node->widget, GTK_EVENT_CONTROLLER(click));
  }

  if (props->has_hover_action && !node->has_hover_wired) {
    node->has_hover_wired = true;
    GtkEventController *motion = gtk_event_controller_motion_new();
    g_signal_connect_data(
        motion, "enter", G_CALLBACK(OnMotionEnter),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    g_signal_connect_data(
        motion, "leave", G_CALLBACK(OnMotionLeave),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    gtk_widget_add_controller(node->widget, motion);
  }

  if (props->has_secondary_action && !node->has_secondary_wired) {
    node->has_secondary_wired = true;
    /* Mouse right-click (button 3) */
    GtkGesture *rclick = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(rclick), 3);
    g_signal_connect_data(
        rclick, "pressed", G_CALLBACK(OnSecondaryClickPressed),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    gtk_widget_add_controller(node->widget, GTK_EVENT_CONTROLLER(rclick));

    /* Touchscreen long-press opens context menu / secondary action */
    GtkGesture *lpress = gtk_gesture_long_press_new();
    gtk_gesture_single_set_touch_only(GTK_GESTURE_SINGLE(lpress), TRUE);
    g_signal_connect_data(
        lpress, "pressed", G_CALLBACK(OnTouchLongPressPressed),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    gtk_widget_add_controller(node->widget, GTK_EVENT_CONTROLLER(lpress));
  }

  if (props->has_drag_action && !node->has_drag_wired) {
    node->has_drag_wired = true;
    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), 1);
    g_signal_connect_data(
        drag, "drag-begin", G_CALLBACK(OnDragBegin),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    g_signal_connect_data(
        drag, "drag-update", G_CALLBACK(OnDragUpdate),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    g_signal_connect_data(
        drag, "drag-end", G_CALLBACK(OnDragEnd),
        new CallbackTarget{host, node->id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
    gtk_widget_add_controller(node->widget, GTK_EVENT_CONTROLLER(drag));
  }
}

void ReplaceNodeWidgetInParent(Gtk4HostImpl *host, NodeRecord *node, GtkWidget *new_widget) {
  GtkWidget *old_widget = node->widget;
  g_object_ref_sink(new_widget);
  TagNodeWidget(new_widget, node->id);

  if (old_widget) {
    GtkWidget *parent = gtk_widget_get_parent(old_widget);
    if (parent && GTK_IS_BOX(parent)) {
      GtkWidget *prev = gtk_widget_get_prev_sibling(old_widget);
      gtk_box_remove(GTK_BOX(parent), old_widget);
      gtk_box_insert_child_after(GTK_BOX(parent), new_widget, prev);
    } else if (parent && GTK_IS_SCROLLED_WINDOW(parent)) {
      gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(parent), new_widget);
    } else if (parent && GTK_IS_VIEWPORT(parent)) {
      gtk_viewport_set_child(GTK_VIEWPORT(parent), new_widget);
    } else if (parent && GTK_IS_BUTTON(parent)) {
      gtk_button_set_child(GTK_BUTTON(parent), new_widget);
    } else if (parent && GTK_IS_OVERLAY(parent)) {
      bool was_base = (gtk_overlay_get_child(GTK_OVERLAY(parent)) == old_widget);
      DetachWidgetFromParent(old_widget);
      if (was_base) {
        gtk_overlay_set_child(GTK_OVERLAY(parent), new_widget);
      } else {
        gtk_overlay_add_overlay(GTK_OVERLAY(parent), new_widget);
      }
    } else if (host->root_node_id == node->id && host->root_box) {
      DetachWidgetFromParent(old_widget);
      gtk_box_append(GTK_BOX(host->root_box), new_widget);
    } else {
      DetachWidgetFromParent(old_widget);
    }
    g_object_unref(old_widget);
  }

  node->widget = new_widget;
  node->has_tap_wired = false;
  node->has_hover_wired = false;
  node->has_secondary_wired = false;
  node->has_drag_wired = false;
}

std::string BuildLinearGradientCss(const SuiGTK4NodeProps *props) {
  if (!props->has_gradient || props->grad_stop_count <= 0 || !props->grad_colors_argb) return "";
  double dx = props->grad_end_x - props->grad_start_x;
  double dy = props->grad_end_y - props->grad_start_y;
  double deg = std::atan2(dx, -dy) * 180.0 / M_PI;
  if (deg < 0.0) deg += 360.0;

  std::ostringstream ss;
  ss << "linear-gradient(" << deg << "deg";
  int32_t n = props->grad_stop_count;
  for (int32_t i = 0; i < n; ++i) {
    double loc = (props->grad_locations && i < n)
        ? props->grad_locations[i]
        : (n > 1 ? static_cast<double>(i) / static_cast<double>(n - 1) : 0.0);
    ss << ", " << FormatRgba(props->grad_colors_argb[i]) << " " << (loc * 100.0) << "%";
  }
  ss << ")";
  return ss.str();
}

} // namespace

/* ---------------- Exported C ABI implementation ---------------- */

#define GTK4_EXPORT extern "C" __attribute__((visibility("default")))

GTK4_EXPORT const char *gtk4_impl_last_error(void) {
  return g_last_error.c_str();
}

GTK4_EXPORT int32_t gtk4_impl_bootstrap(void) {
  if (g_bootstrapped) return 1;
  const char *dbg = std::getenv("CROSS_SWIFTUI_GTK4_DEBUG");
  g_debug = (dbg && dbg[0] == '1');
  if (!gtk_init_check()) {
    SetLastError("gtk_init_check() failed (no Wayland/X11 display available)");
    return 0;
  }
  TryInitLibadwaita();
  g_bootstrapped = true;
  g_last_error.clear();
  DebugLog("bootstrap ok");
  return 1;
}

GTK4_EXPORT void gtk4_impl_shutdown(void) {
  g_bootstrapped = false;
}

GTK4_EXPORT void *gtk4_impl_host_create(
    void * /*native_window_hint*/,
    const char *title,
    int32_t width,
    int32_t height,
    int32_t frameless,
    const SuiGTK4Callbacks *callbacks,
    void *context) {
  if (!g_bootstrapped && !gtk4_impl_bootstrap()) {
    return nullptr;
  }

  auto host = std::make_unique<Gtk4HostImpl>();
  if (callbacks) host->callbacks = *callbacks;
  host->context = context;
  host->frameless = (frameless != 0);

  if (native_window_hint && GTK_IS_WINDOW(native_window_hint)) {
    host->window = GTK_WIDGET(native_window_hint);
    host->owns_window = false;
  } else {
    host->window = gtk_window_new();
    host->owns_window = true;
  }
  if (title && *title) {
    gtk_window_set_title(GTK_WINDOW(host->window), title);
  } else if (host->owns_window) {
    gtk_window_set_title(GTK_WINDOW(host->window), "CrossSwiftUI");
  }
  int32_t w = width > 0 ? width : 800;
  int32_t h = height > 0 ? height : 600;
  gtk_window_set_default_size(GTK_WINDOW(host->window), w, h);
  host->last_width = w;
  host->last_height = h;
  if (host->frameless) {
    gtk_window_set_decorated(GTK_WINDOW(host->window), FALSE);
  } else if (g_has_adwaita && !gtk_window_get_titlebar(GTK_WINDOW(host->window))) {
    GtkWidget *hb = gtk_header_bar_new();
    gtk_window_set_titlebar(GTK_WINDOW(host->window), hb);
  }
  gtk_widget_add_css_class(host->window, "sui-window");
  if (g_has_adwaita) {
    gtk_widget_add_css_class(host->window, "sui-adw");
  }
  gtk_widget_add_css_class(host->window, "sui-light");

  host->root_overlay = gtk_overlay_new();
  gtk_widget_set_hexpand(host->root_overlay, TRUE);
  gtk_widget_set_vexpand(host->root_overlay, TRUE);
  gtk_widget_set_halign(host->root_overlay, GTK_ALIGN_FILL);
  gtk_widget_set_valign(host->root_overlay, GTK_ALIGN_FILL);

  host->root_box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_widget_set_hexpand(host->root_box, TRUE);
  gtk_widget_set_vexpand(host->root_box, TRUE);
  gtk_widget_set_halign(host->root_box, GTK_ALIGN_FILL);
  gtk_widget_set_valign(host->root_box, GTK_ALIGN_FILL);
  gtk_overlay_set_child(GTK_OVERLAY(host->root_overlay), host->root_box);
  gtk_window_set_child(GTK_WINDOW(host->window), host->root_overlay);

  host->css_provider = gtk_css_provider_new();
  GdkDisplay *display = gtk_widget_get_display(host->window);
  if (display) {
    gtk_style_context_add_provider_for_display(
        display,
        GTK_STYLE_PROVIDER(host->css_provider),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  }
  host->css_dirty = true;
  host->FlushCss();

  GtkEventController *key_ctrl = gtk_event_controller_key_new();
  gtk_event_controller_set_propagation_phase(key_ctrl, GTK_PHASE_CAPTURE);
  g_signal_connect(key_ctrl, "key-pressed", G_CALLBACK(OnWindowKeyPressed), host.get());
  gtk_widget_add_controller(host->window, key_ctrl);
  host->key_ctrl = key_ctrl;

  GtkGesture *bg_click = gtk_gesture_click_new();
  gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(bg_click), 1);
  gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(bg_click), GTK_PHASE_BUBBLE);
  g_signal_connect(bg_click, "pressed", G_CALLBACK(OnWindowBackgroundPressed), host.get());
  gtk_widget_add_controller(host->window, GTK_EVENT_CONTROLLER(bg_click));
  host->bg_click_ctrl = bg_click;

  GtkGesture *capture_press = gtk_gesture_click_new();
  gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(capture_press), 0);
  gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(capture_press), GTK_PHASE_CAPTURE);
  g_signal_connect(capture_press, "pressed", G_CALLBACK(OnWindowCapturePressed), host.get());
  gtk_widget_add_controller(host->window, GTK_EVENT_CONTROLLER(capture_press));
  host->capture_press_ctrl = capture_press;

  if (host->owns_window) {
    g_signal_connect(host->window, "close-request", G_CALLBACK(OnWindowCloseRequest), host.get());
  }
  g_signal_connect(host->window, "notify::default-width", G_CALLBACK(OnWindowSizeChanged), host.get());
  g_signal_connect(host->window, "notify::default-height", G_CALLBACK(OnWindowSizeChanged), host.get());
  g_signal_connect(host->window, "notify::maximized", G_CALLBACK(OnWindowStateChanged), host.get());
  g_signal_connect(host->window, "notify::fullscreened", G_CALLBACK(OnWindowStateChanged), host.get());
  g_signal_connect(host->window, "notify::is-active", G_CALLBACK(OnWindowStateChanged), host.get());

  DebugLog("host_create ok");
  return host.release();
}

GTK4_EXPORT void gtk4_impl_host_destroy(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;
  DebugLog("host_destroy");

  host->callbacks = SuiGTK4Callbacks{};
  if (host->size_report_source_id != 0) {
    g_source_remove(host->size_report_source_id);
    host->size_report_source_id = 0;
  }
  if (host->css_flush_source_id != 0) {
    g_source_remove(host->css_flush_source_id);
    host->css_flush_source_id = 0;
  }
  if (host->key_ctrl) {
    g_signal_handlers_disconnect_by_data(host->key_ctrl, host);
    if (!host->owns_window && host->window) {
      gtk_widget_remove_controller(host->window, host->key_ctrl);
    }
    host->key_ctrl = nullptr;
  }
  if (host->bg_click_ctrl) {
    g_signal_handlers_disconnect_by_data(host->bg_click_ctrl, host);
    if (!host->owns_window && host->window) {
      gtk_widget_remove_controller(host->window, GTK_EVENT_CONTROLLER(host->bg_click_ctrl));
    }
    host->bg_click_ctrl = nullptr;
  }
  if (host->capture_press_ctrl) {
    g_signal_handlers_disconnect_by_data(host->capture_press_ctrl, host);
    if (!host->owns_window && host->window) {
      gtk_widget_remove_controller(host->window, GTK_EVENT_CONTROLLER(host->capture_press_ctrl));
    }
    host->capture_press_ctrl = nullptr;
  }
  if (host->window) {
    g_signal_handlers_disconnect_by_data(host->window, host);
  }

  /* Disconnect factory signals and clear models before tearing down the window
   * so GTK 4 unroots the entire hierarchy cleanly with no callbacks into freed state. */
  for (auto &kv : host->virtual_lists) {
    ClearVirtualListModelAndFactory(kv.second.get());
  }

  if (host->css_provider && host->window) {
    GdkDisplay *display = gtk_widget_get_display(host->window);
    if (display) {
      gtk_style_context_remove_provider_for_display(display, GTK_STYLE_PROVIDER(host->css_provider));
    }
    g_object_unref(host->css_provider);
    host->css_provider = nullptr;
  }

  if (host->window) {
    if (host->owns_window) {
      gtk_window_destroy(GTK_WINDOW(host->window));
    } else if (gtk_window_get_child(GTK_WINDOW(host->window)) == host->root_overlay) {
      gtk_window_set_child(GTK_WINDOW(host->window), nullptr);
    }
    host->window = nullptr;
    host->root_overlay = nullptr;
    host->root_box = nullptr;
  }

  for (auto &kv : host->virtual_lists) {
    auto &v = kv.second;
    if (v->own_scrolled) {
      gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(v->own_scrolled), nullptr);
      g_object_unref(v->own_scrolled);
    }
    if (v->inline_container) {
      g_object_unref(v->inline_container);
    }
    if (v->list_widget) g_object_unref(v->list_widget);
    if (v->factory) g_object_unref(v->factory);
    if (v->selection) g_object_unref(v->selection);
    if (v->model) g_object_unref(v->model);
  }
  host->virtual_lists.clear();

  for (auto &kv : host->nodes) {
    if (kv.second->popover_arrow) {
      g_object_unref(kv.second->popover_arrow);
      kv.second->popover_arrow = nullptr;
    }
    if (kv.second->widget) {
      g_object_unref(kv.second->widget);
      kv.second->widget = nullptr;
    }
  }
  host->nodes.clear();

  delete host;
}

GTK4_EXPORT void gtk4_impl_host_set_title(void *host_ptr, const char *title) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  gtk_window_set_title(GTK_WINDOW(host->window), (title && *title) ? title : "CrossSwiftUI");
}

GTK4_EXPORT void gtk4_impl_host_resize(void *host_ptr, int32_t width_px, int32_t height_px) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  if (width_px > 0 && height_px > 0) {
    gtk_window_set_default_size(GTK_WINDOW(host->window), width_px, height_px);
    host->last_width = width_px;
    host->last_height = height_px;
  }
}

static void DumpNodeTreeRecursive(Gtk4HostImpl *host, uint32_t id, int depth, int max_depth) {
  if (!host || depth > max_depth) return;
  auto *n = host->FindNode(id);
  if (!n || !n->widget) return;
  graphene_rect_t b = GRAPHENE_RECT_INIT(0, 0, 0, 0);
  if (!gtk_widget_compute_bounds(OuterWidget(n), host->window, &b)) {
    b = GRAPHENE_RECT_INIT(0, 0, 0, 0);
  }
  std::fprintf(
      stderr,
      "%*sid=%u kind=%u (%.0f,%.0f %.0fx%.0f) exp=(%.0f,%.0f) max=(%.0f,%.0f) fill=(%d,%d) ha=%d non_sz=%d off=(%.0f,%.0f) pad=(%.0f,%.0f,%.0f,%.0f)\n",
      depth * 2, "", n->id, static_cast<unsigned>(n->kind),
      b.origin.x, b.origin.y, b.size.width, b.size.height,
      n->has_explicit_width ? n->explicit_width : -1.0,
      n->has_explicit_height ? n->explicit_height : -1.0,
      n->max_width, n->max_height,
      n->fill_width ? 1 : 0, n->fill_height ? 1 : 0,
      n->h_align, n->non_sizing_layer ? 1 : 0,
      n->css.offset_x, n->css.offset_y,
      n->css.pad_leading, n->css.pad_trailing, n->css.pad_top, n->css.pad_bottom);
  for (uint32_t cid : n->children) {
    DumpNodeTreeRecursive(host, cid, depth + 1, max_depth);
  }
}

static gboolean DumpWindowPngTimer(gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  const char *path = std::getenv("CROSS_SWIFTUI_GTK4_DUMP_PNG");
  if (!host || !host->window || !path || !*path) return G_SOURCE_REMOVE;
  int w = gtk_widget_get_width(host->window);
  int h = gtk_widget_get_height(host->window);
  if (w <= 0 || h <= 0) return G_SOURCE_CONTINUE;
  if (const char *dt = std::getenv("CROSS_SWIFTUI_GTK4_DUMP_TREE"); dt && *dt && host->root_node_id != 0) {
    DumpNodeTreeRecursive(host, host->root_node_id, 0, 8);
    std::fflush(stderr);
  }
  GdkPaintable *paintable = gtk_widget_paintable_new(host->window);
  GtkSnapshot *snapshot = gtk_snapshot_new();
  gdk_paintable_snapshot(paintable, snapshot, static_cast<double>(w), static_cast<double>(h));
  GskRenderNode *node = gtk_snapshot_free_to_node(snapshot);
  if (node) {
    GskRenderer *renderer = gsk_cairo_renderer_new();
    if (gsk_renderer_realize_for_display(renderer, gtk_widget_get_display(host->window), nullptr)) {
      graphene_rect_t vp = GRAPHENE_RECT_INIT(0, 0, static_cast<float>(w), static_cast<float>(h));
      GdkTexture *tex = gsk_renderer_render_texture(renderer, node, &vp);
      if (tex) {
        gdk_texture_save_to_png(tex, path);
        g_object_unref(tex);
      }
      gsk_renderer_unrealize(renderer);
    }
    g_object_unref(renderer);
    gsk_render_node_unref(node);
  }
  g_object_unref(paintable);
  return G_SOURCE_REMOVE;
}

GTK4_EXPORT void gtk4_impl_host_show(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  host->FlushDirtyLayouts();
  host->FlushCss();
  gtk_window_present(GTK_WINDOW(host->window));
  const char *dump_path = std::getenv("CROSS_SWIFTUI_GTK4_DUMP_PNG");
  if (dump_path && *dump_path) {
    g_timeout_add(2500, DumpWindowPngTimer, host);
  }
}

GTK4_EXPORT void gtk4_impl_host_hide(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  gtk_widget_set_visible(host->window, FALSE);
}

GTK4_EXPORT void gtk4_impl_host_set_frameless(void *host_ptr, int32_t frameless) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  const bool next = (frameless != 0);
  host->frameless = next;
  GtkWindow *win = GTK_WINDOW(host->window);
  if (next) {
    if (gtk_window_get_titlebar(win) != nullptr) {
      gtk_window_set_titlebar(win, nullptr);
    }
    gtk_window_set_decorated(win, FALSE);
  } else {
    gtk_window_set_decorated(win, TRUE);
    if (g_has_adwaita && gtk_window_get_titlebar(win) == nullptr) {
      GtkWidget *hb = gtk_header_bar_new();
      gtk_window_set_titlebar(win, hb);
    }
  }
}

GTK4_EXPORT void gtk4_impl_host_set_min_size(void *host_ptr, int32_t min_width, int32_t min_height) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  gtk_widget_set_size_request(
      host->window,
      min_width > 0 ? min_width : -1,
      min_height > 0 ? min_height : -1);
}

GTK4_EXPORT void gtk4_impl_host_minimize(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  gtk_window_minimize(GTK_WINDOW(host->window));
}

GTK4_EXPORT void gtk4_impl_host_set_maximized(void *host_ptr, int32_t maximized) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  GtkWindow *win = GTK_WINDOW(host->window);
  if (maximized) {
    gtk_window_maximize(win);
  } else {
    gtk_window_unmaximize(win);
  }
}

GTK4_EXPORT void gtk4_impl_host_close(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  gtk_window_close(GTK_WINDOW(host->window));
}

GTK4_EXPORT void gtk4_impl_host_start_dragging(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(host->window));
  if (!surface || !GDK_IS_TOPLEVEL(surface)) return;
  GdkDevice *device = host->last_pointer_device;
  if (!device) {
    if (GdkDisplay *display = gtk_widget_get_display(host->window)) {
      if (GdkSeat *seat = gdk_display_get_default_seat(display)) {
        device = gdk_seat_get_pointer(seat);
      }
    }
  }
  if (!device) return;
  int button = host->last_pointer_button > 0 ? host->last_pointer_button : 1;
  gdk_toplevel_begin_move(
      GDK_TOPLEVEL(surface),
      device,
      button,
      host->last_pointer_x,
      host->last_pointer_y,
      host->last_pointer_time);
}

GTK4_EXPORT void gtk4_impl_host_set_root(void *host_ptr, uint32_t root_node_id) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->root_box) return;
  host->root_node_id = root_node_id;

  GtkWidget *existing = gtk_widget_get_first_child(host->root_box);
  while (existing) {
    GtkWidget *next = gtk_widget_get_next_sibling(existing);
    gtk_box_remove(GTK_BOX(host->root_box), existing);
    existing = next;
  }

  if (auto *node = host->FindNode(root_node_id)) {
    if (node->kind == SUI_GTK4_NODE_VIRTUAL_LIST) {
      AttachVirtualListToParent(host, nullptr, node);
    }
    if (node->widget) {
      DetachWidgetFromParent(node->widget);
      gtk_widget_set_hexpand(node->widget, TRUE);
      gtk_widget_set_vexpand(node->widget, TRUE);
      gtk_widget_set_halign(node->widget, GTK_ALIGN_FILL);
      gtk_widget_set_valign(node->widget, GTK_ALIGN_FILL);
      gtk_box_append(GTK_BOX(host->root_box), node->widget);
    }
  }
}

GTK4_EXPORT void gtk4_impl_host_set_theme(void *host_ptr, int32_t is_dark) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  host->is_dark = (is_dark > 0);
  if (g_has_adwaita && g_adw_style_manager_get_default && g_adw_style_manager_set_color_scheme) {
    if (void *mgr = g_adw_style_manager_get_default()) {
      /* AdwColorScheme: 0 = DEFAULT, 1 = FORCE_LIGHT, 4 = FORCE_DARK */
      int adw_scheme = is_dark < 0 ? 0 : (host->is_dark ? 4 : 1);
      g_adw_style_manager_set_color_scheme(mgr, adw_scheme);
    }
  } else if (GtkSettings *settings = gtk_settings_get_default()) {
#if GTK_CHECK_VERSION(4, 20, 0)
    GtkInterfaceColorScheme scheme = is_dark < 0
        ? GTK_INTERFACE_COLOR_SCHEME_DEFAULT
        : (host->is_dark ? GTK_INTERFACE_COLOR_SCHEME_DARK : GTK_INTERFACE_COLOR_SCHEME_LIGHT);
    g_object_set(settings, "gtk-interface-color-scheme", scheme, nullptr);
#else
    g_object_set(settings, "gtk-application-prefer-dark-theme", host->is_dark ? TRUE : FALSE, nullptr);
#endif
  }
  if (host->is_dark) {
    gtk_widget_remove_css_class(host->window, "sui-light");
    gtk_widget_add_css_class(host->window, "sui-dark");
  } else {
    gtk_widget_remove_css_class(host->window, "sui-dark");
    gtk_widget_add_css_class(host->window, "sui-light");
  }
}

GTK4_EXPORT void gtk4_impl_host_set_background(void *host_ptr, int32_t has_bg, uint32_t argb) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !host->window) return;
  host->has_custom_bg = (has_bg != 0);
  host->custom_bg_argb = argb;
  if (!has_bg && host->frameless) {
    gtk_widget_add_css_class(host->window, "sui-transparent");
  } else {
    gtk_widget_remove_css_class(host->window, "sui-transparent");
  }
  host->css_dirty = true;
}

GTK4_EXPORT void gtk4_impl_node_create(void *host_ptr, uint32_t id, uint8_t kind) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;

  auto rec = std::make_unique<NodeRecord>();
  rec->id = id;
  rec->kind = kind;

  switch (kind) {
    case SUI_GTK4_NODE_CONTAINER:
    case SUI_GTK4_NODE_SHAPE:
    case SUI_GTK4_NODE_GRADIENT:
    case SUI_GTK4_NODE_HOSTED_VIEW: {
      rec->widget = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
      break;
    }
    case SUI_GTK4_NODE_VSTACK: {
      rec->widget = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
      break;
    }
    case SUI_GTK4_NODE_HSTACK: {
      rec->widget = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
      break;
    }
    case SUI_GTK4_NODE_ZSTACK: {
      rec->widget = gtk_overlay_new();
      break;
    }
    case SUI_GTK4_NODE_SPACER: {
      rec->widget = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
      gtk_widget_set_can_target(rec->widget, FALSE);
      break;
    }
    case SUI_GTK4_NODE_SCROLL_VIEW: {
      rec->widget = gtk_scrolled_window_new();
      gtk_scrolled_window_set_kinetic_scrolling(GTK_SCROLLED_WINDOW(rec->widget), TRUE);
      gtk_scrolled_window_set_overlay_scrolling(GTK_SCROLLED_WINDOW(rec->widget), TRUE);
      gtk_scrolled_window_set_propagate_natural_width(GTK_SCROLLED_WINDOW(rec->widget), FALSE);
      gtk_scrolled_window_set_propagate_natural_height(GTK_SCROLLED_WINDOW(rec->widget), FALSE);
      gtk_scrolled_window_set_policy(
          GTK_SCROLLED_WINDOW(rec->widget), GTK_POLICY_EXTERNAL, GTK_POLICY_AUTOMATIC);
      gtk_widget_set_hexpand(rec->widget, TRUE);
      gtk_widget_set_vexpand(rec->widget, TRUE);
      break;
    }
    case SUI_GTK4_NODE_VIRTUAL_LIST: {
      auto vstate = std::make_unique<VirtualListState>();
      vstate->host = host;
      vstate->list_id = id;
      vstate->model = sui_range_list_model_new(0);
      vstate->selection = gtk_no_selection_new(G_LIST_MODEL(g_object_ref(vstate->model)));
      vstate->factory = gtk_signal_list_item_factory_new();
      g_signal_connect(vstate->factory, "setup", G_CALLBACK(OnListItemSetup), vstate.get());
      g_signal_connect(vstate->factory, "bind", G_CALLBACK(OnListItemBind), vstate.get());
      g_signal_connect(vstate->factory, "unbind", G_CALLBACK(OnListItemUnbind), vstate.get());
      g_signal_connect(vstate->factory, "teardown", G_CALLBACK(OnListItemTeardown), vstate.get());

      VirtualListState *vraw = vstate.get();
      host->virtual_lists[id] = std::move(vstate);
      EnsureVirtualListWidget(host, rec.get(), vraw);
      /* EnsureVirtualListWidget already ref-sunk rec->widget; store & return early. */
      host->nodes[id] = std::move(rec);
      return;
    }
    case SUI_GTK4_NODE_TEXT: {
      rec->widget = gtk_label_new("");
      gtk_label_set_wrap(GTK_LABEL(rec->widget), TRUE);
      gtk_label_set_wrap_mode(GTK_LABEL(rec->widget), PANGO_WRAP_WORD);
#if GTK_CHECK_VERSION(4, 6, 0)
      gtk_label_set_natural_wrap_mode(GTK_LABEL(rec->widget), GTK_NATURAL_WRAP_NONE);
#endif
      gtk_label_set_xalign(GTK_LABEL(rec->widget), 0.0f);
      break;
    }
    case SUI_GTK4_NODE_BUTTON: {
      rec->widget = gtk_button_new();
      g_signal_connect_data(
          rec->widget, "clicked", G_CALLBACK(OnButtonClicked),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      break;
    }
    case SUI_GTK4_NODE_TEXT_FIELD: {
      rec->widget = gtk_entry_new();
      rec->inner_control = rec->widget;
      g_signal_connect_data(
          rec->widget, "changed", G_CALLBACK(OnEditableChanged),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      g_signal_connect_data(
          rec->widget, "activate", G_CALLBACK(OnEntryActivate),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      g_signal_connect_data(
          rec->widget, "map", G_CALLBACK(OnWidgetMapGrabFocus),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      break;
    }
    case SUI_GTK4_NODE_TOGGLE: {
      GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
      GtkWidget *lbl = gtk_label_new("");
      gtk_widget_set_visible(lbl, FALSE);
      gtk_widget_set_valign(lbl, GTK_ALIGN_CENTER);
      GtkWidget *sw = gtk_switch_new();
      gtk_widget_set_valign(sw, GTK_ALIGN_CENTER);
      gtk_box_append(GTK_BOX(row), lbl);
      gtk_box_append(GTK_BOX(row), sw);
      g_signal_connect_data(
          sw, "notify::active", G_CALLBACK(OnSwitchNotifyActive),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      rec->widget = row;
      rec->inner_control = sw;
      rec->toggle_label = lbl;
      break;
    }
    case SUI_GTK4_NODE_CHECKBOX: {
      rec->widget = gtk_check_button_new();
      g_signal_connect_data(
          rec->widget, "toggled", G_CALLBACK(OnCheckToggled),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      break;
    }
    case SUI_GTK4_NODE_SLIDER: {
      rec->widget = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0.0, 1.0, 0.01);
      gtk_scale_set_draw_value(GTK_SCALE(rec->widget), FALSE);
      gtk_widget_set_hexpand(rec->widget, TRUE);
      g_signal_connect_data(
          rec->widget, "value-changed", G_CALLBACK(OnScaleValueChanged),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      break;
    }
    case SUI_GTK4_NODE_PROGRESS: {
      rec->widget = gtk_progress_bar_new();
      gtk_widget_set_hexpand(rec->widget, TRUE);
      break;
    }
    case SUI_GTK4_NODE_IMAGE: {
      rec->widget = gtk_picture_new();
      gtk_picture_set_can_shrink(GTK_PICTURE(rec->widget), TRUE);
      rec->image_paintable = sui_sized_paintable_new();
      gtk_picture_set_paintable(GTK_PICTURE(rec->widget), GDK_PAINTABLE(rec->image_paintable));
      break;
    }
    case SUI_GTK4_NODE_PICKER: {
      GtkStringList *sl = gtk_string_list_new(nullptr);
      rec->widget = gtk_drop_down_new(G_LIST_MODEL(sl), nullptr);
      g_signal_connect_data(
          rec->widget, "notify::selected", G_CALLBACK(OnDropDownNotifySelected),
          new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
      break;
    }
    case SUI_GTK4_NODE_PATH: {
      rec->widget = gtk_drawing_area_new();
      rec->path_state = std::make_unique<PathState>();
      gtk_drawing_area_set_content_width(GTK_DRAWING_AREA(rec->widget), 16);
      gtk_drawing_area_set_content_height(GTK_DRAWING_AREA(rec->widget), 16);
      gtk_drawing_area_set_draw_func(
          GTK_DRAWING_AREA(rec->widget), DrawPathCallback, rec->path_state.get(), nullptr);
      break;
    }
    default: {
      rec->widget = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
      break;
    }
  }

  if (rec->widget) {
    g_object_ref_sink(rec->widget);
    TagNodeWidget(rec->widget, id);
  }
  host->nodes[id] = std::move(rec);
}

static void ClearDescendantVirtualLists(Gtk4HostImpl *host, uint32_t id) {
  auto *node = host->FindNode(id);
  if (!node) return;
  auto v_it = host->virtual_lists.find(id);
  if (v_it != host->virtual_lists.end()) {
    ClearVirtualListModelAndFactory(v_it->second.get());
  }
  for (uint32_t cid : node->children) {
    ClearDescendantVirtualLists(host, cid);
  }
}

static void RemoveNodeRecursive(Gtk4HostImpl *host, uint32_t id, bool detach_from_parent) {
  auto it = host->nodes.find(id);
  if (it == host->nodes.end()) return;

  if (detach_from_parent) {
    ClearDescendantVirtualLists(host, id);
    if (it->second->parent_id) {
      if (auto *parent = host->FindNode(it->second->parent_id)) {
        auto &pvec = parent->children;
        pvec.erase(std::remove(pvec.begin(), pvec.end(), id), pvec.end());
      }
    } else {
      auto &ovec = host->overlay_children;
      ovec.erase(std::remove(ovec.begin(), ovec.end(), id), ovec.end());
    }
    if (it->second->popover_arrow) {
    DetachWidgetFromParent(it->second->popover_arrow);
    g_object_unref(it->second->popover_arrow);
    it->second->popover_arrow = nullptr;
  }
  if (it->second->widget) {
      DetachWidgetFromParent(it->second->widget);
    }
  }

  auto v_it = host->virtual_lists.find(id);
  if (v_it != host->virtual_lists.end()) {
    auto &v = v_it->second;
    ClearVirtualListModelAndFactory(v.get());
    if (v->own_scrolled) {
      gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(v->own_scrolled), nullptr);
      g_object_unref(v->own_scrolled);
    }
    if (v->inline_container) {
      g_object_unref(v->inline_container);
    }
    if (v->list_widget) {
      g_object_unref(v->list_widget);
    }
    if (v->factory) g_object_unref(v->factory);
    if (v->selection) g_object_unref(v->selection);
    if (v->model) g_object_unref(v->model);
    host->virtual_lists.erase(v_it);
    host->css_dirty = true;
  }

  if (it->second->popover_arrow) {
    DetachWidgetFromParent(it->second->popover_arrow);
    g_object_unref(it->second->popover_arrow);
    it->second->popover_arrow = nullptr;
  }
  if (it->second->frame_wrapper) {
    DetachWidgetFromParent(it->second->frame_wrapper);
    sui_frame_set_child(SUI_FRAME(it->second->frame_wrapper), nullptr);
    g_object_unref(it->second->frame_wrapper);
    it->second->frame_wrapper = nullptr;
  }
  if (it->second->widget) {
    DetachWidgetFromParent(it->second->widget);
    g_object_unref(it->second->widget);
    it->second->widget = nullptr;
  }

  if (!it->second->css_rule.empty()) {
    host->css_dirty = true;
  }

  auto children = std::move(it->second->children);
  host->nodes.erase(it);
  for (uint32_t child_id : children) {
    RemoveNodeRecursive(host, child_id, false);
  }
}

GTK4_EXPORT void gtk4_impl_node_remove(void *host_ptr, uint32_t id) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;
  RemoveNodeRecursive(host, id, true);
}

GTK4_EXPORT int32_t gtk4_impl_node_is_ancestor_or_self(
    void *host_ptr,
    uint32_t maybe_ancestor,
    uint32_t target) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || maybe_ancestor == 0 || target == 0) return 0;
  uint32_t cur_id = target;
  for (int depth = 0; depth < 64 && cur_id != 0; ++depth) {
    if (cur_id == maybe_ancestor) return 1;
    auto *node = host->FindNode(cur_id);
    if (!node) break;
    cur_id = node->parent_id;
  }
  return 0;
}

static bool HasButtonAncestor(Gtk4HostImpl *host, const NodeRecord *node) {
  const NodeRecord *cur = node;
  for (int up = 0; up < 8 && cur; ++up) {
    if (cur->kind == SUI_GTK4_NODE_BUTTON) return true;
    cur = cur->parent_id ? host->FindNode(cur->parent_id) : nullptr;
  }
  return false;
}

static void DisableWrapInButtonSubtree(Gtk4HostImpl *host, NodeRecord *node, int depth = 0) {
  if (!host || !node || depth > 8) return;
  if (node->kind == SUI_GTK4_NODE_TEXT && !node->explicit_line_limit &&
      node->widget && GTK_IS_LABEL(node->widget)) {
    gtk_label_set_wrap(GTK_LABEL(node->widget), FALSE);
  }
  for (uint32_t cid : node->children) {
    if (auto *c = host->FindNode(cid)) {
      DisableWrapInButtonSubtree(host, c, depth + 1);
    }
  }
}

GTK4_EXPORT void gtk4_impl_node_insert(void *host_ptr, uint32_t parent_id, uint32_t child_id, int32_t index) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;
  auto *child = host->FindNode(child_id);
  if (!child || !child->widget) return;

  /* parent_id == 0 means a root-level hoisted overlay (Popover, Menu, ContextMenu, Dialog, Sheet). */
  if (parent_id == 0) {
    if (!host->root_overlay) return;
    int32_t clamped = std::max<int32_t>(
        0, std::min<int32_t>(index, static_cast<int32_t>(host->overlay_children.size())));
    host->overlay_children.insert(host->overlay_children.begin() + clamped, child_id);
    child->parent_id = 0;
    DetachWidgetFromParent(child->widget);
    gtk_overlay_add_overlay(GTK_OVERLAY(host->root_overlay), child->widget);
    return;
  }

  auto *parent = host->FindNode(parent_id);
  if (!parent) return;

  if (child->kind == SUI_GTK4_NODE_VIRTUAL_LIST) {
    AttachVirtualListToParent(host, parent, child);
  }
  if (!child->widget || !parent->widget) return;

  int32_t clamped = std::max<int32_t>(0, std::min<int32_t>(index, static_cast<int32_t>(parent->children.size())));
  parent->children.insert(parent->children.begin() + clamped, child_id);
  child->parent_id = parent_id;
  if (child->kind == SUI_GTK4_NODE_IMAGE) {
    SyncImagePaintableBounds(host, child);
  } else {
    SyncDescendantImageBounds(host, child);
  }

  if (child->kind == SUI_GTK4_NODE_VIRTUAL_LIST && parent->kind == SUI_GTK4_NODE_SCROLL_VIEW) {
    /* Already attached directly to GtkScrolledWindow by AttachVirtualListToParent. */
  } else {
    GtkWidget *cw = OuterWidget(child);
    DetachWidgetFromParent(cw);
    if (GTK_IS_BOX(parent->widget)) {
      GtkWidget *prev = nullptr;
      if (clamped > 0) {
        if (auto *prev_node = host->FindNode(parent->children[clamped - 1])) {
          prev = OuterWidget(prev_node);
        }
      }
      gtk_box_insert_child_after(GTK_BOX(parent->widget), cw, prev);
    } else if (GTK_IS_OVERLAY(parent->widget)) {
      if (parent->children.size() == 1) {
        gtk_overlay_set_child(GTK_OVERLAY(parent->widget), cw);
        SyncOverlayHitTesting(host, parent);
      } else if (static_cast<size_t>(clamped) == parent->children.size() - 1) {
        gtk_overlay_add_overlay(GTK_OVERLAY(parent->widget), cw);
        SyncOverlayHitTesting(host, parent);
      } else {
        RebuildOverlayChildren(host, parent);
      }
    } else if (GTK_IS_SCROLLED_WINDOW(parent->widget)) {
      gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(parent->widget), cw);
    } else if (GTK_IS_BUTTON(parent->widget)) {
      gtk_button_set_child(GTK_BUTTON(parent->widget), cw);
    }
  }

  if (HasButtonAncestor(host, parent)) {
    DisableWrapInButtonSubtree(host, child);
  }

  NodeRecord *anc = parent;
  for (int up = 0; up < 16 && anc; ++up) {
    if (anc->max_height > 0.0) {
      ApplyMaxHeightToScrollers(host, anc, anc->max_height);
    }
    host->MarkLayoutParentDirty(anc->id);
    anc = anc->parent_id ? host->FindNode(anc->parent_id) : nullptr;
  }
}

GTK4_EXPORT void gtk4_impl_node_move(void *host_ptr, uint32_t parent_id, uint32_t child_id, int32_t index) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;
  auto *child = host->FindNode(child_id);
  if (!child || !child->widget) return;
  if (parent_id == 0) {
    if (!host->root_overlay) return;
    auto &vec = host->overlay_children;
    auto old_it = std::find(vec.begin(), vec.end(), child_id);
    if (old_it != vec.end()) vec.erase(old_it);
    int32_t clamped = std::max<int32_t>(0, std::min<int32_t>(index, static_cast<int32_t>(vec.size())));
    vec.insert(vec.begin() + clamped, child_id);
    for (uint32_t oid : vec) {
      if (auto *onode = host->FindNode(oid); onode && onode->widget) {
        DetachWidgetFromParent(onode->widget);
        gtk_overlay_add_overlay(GTK_OVERLAY(host->root_overlay), onode->widget);
      }
    }
    return;
  }
  auto *parent = host->FindNode(parent_id);
  if (!parent || !parent->widget) return;

  auto &vec = parent->children;
  auto old_it = std::find(vec.begin(), vec.end(), child_id);
  if (old_it != vec.end()) vec.erase(old_it);
  int32_t clamped = std::max<int32_t>(0, std::min<int32_t>(index, static_cast<int32_t>(vec.size())));
  vec.insert(vec.begin() + clamped, child_id);

  if (GTK_IS_BOX(parent->widget)) {
    GtkWidget *prev = nullptr;
    if (clamped > 0) {
      if (auto *prev_node = host->FindNode(vec[clamped - 1])) {
        prev = OuterWidget(prev_node);
      }
    }
    gtk_box_reorder_child_after(GTK_BOX(parent->widget), OuterWidget(child), prev);
  } else if (GTK_IS_OVERLAY(parent->widget)) {
    RebuildOverlayChildren(host, parent);
  }
  if (HasButtonAncestor(host, parent)) {
    DisableWrapInButtonSubtree(host, child);
  }

  SyncParentLayout(host, parent);
}

GTK4_EXPORT void gtk4_impl_node_apply_props(
    void *host_ptr,
    uint32_t id,
    uint64_t mask,
    const SuiGTK4NodeProps *props) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || !props) return;
  auto *node = host->FindNode(id);
  if (!node || !node->widget) return;

  bool css_touched = false;
  bool layout_dirty = false;

  /* TextField widget variant switching (Entry vs PasswordEntry vs multiline TextView) */
  if ((mask & (SUI_GTK4_PROP_PLACEHOLDER | SUI_GTK4_PROP_TEXT_FIELD_FLAGS)) &&
      node->kind == SUI_GTK4_NODE_TEXT_FIELD) {
    bool want_secure = (props->secure != 0);
    bool want_multiline = (!want_secure && props->multiline != 0);
    if (want_secure != node->is_secure || want_multiline != node->is_multiline) {
      node->is_secure = want_secure;
      node->is_multiline = want_multiline;
      if (want_secure) {
        GtkWidget *pe = gtk_password_entry_new();
        gtk_password_entry_set_show_peek_icon(GTK_PASSWORD_ENTRY(pe), TRUE);
        g_signal_connect_data(
            pe, "changed", G_CALLBACK(OnEditableChanged),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        g_signal_connect_data(
            pe, "map", G_CALLBACK(OnWidgetMapGrabFocus),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        ReplaceNodeWidgetInParent(host, node, pe);
        node->inner_control = pe;
      } else if (want_multiline) {
        GtkWidget *sw = gtk_scrolled_window_new();
        gtk_scrolled_window_set_kinetic_scrolling(GTK_SCROLLED_WINDOW(sw), TRUE);
        gtk_scrolled_window_set_overlay_scrolling(GTK_SCROLLED_WINDOW(sw), TRUE);
        gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(sw), GTK_POLICY_EXTERNAL, GTK_POLICY_AUTOMATIC);
        GtkWidget *tv = gtk_text_view_new();
        gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(tv), GTK_WRAP_WORD_CHAR);
        TagNodeWidget(tv, id);
        GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(tv));
        g_signal_connect_data(
            buf, "changed", G_CALLBACK(OnTextBufferChanged),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        g_signal_connect_data(
            tv, "map", G_CALLBACK(OnWidgetMapGrabFocus),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(sw), tv);
        ReplaceNodeWidgetInParent(host, node, sw);
        node->inner_control = tv;
      } else {
        GtkWidget *e = gtk_entry_new();
        g_signal_connect_data(
            e, "changed", G_CALLBACK(OnEditableChanged),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        g_signal_connect_data(
            e, "activate", G_CALLBACK(OnEntryActivate),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        g_signal_connect_data(
            e, "map", G_CALLBACK(OnWidgetMapGrabFocus),
            new CallbackTarget{host, id}, FreeCallbackTarget, static_cast<GConnectFlags>(0));
        ReplaceNodeWidgetInParent(host, node, e);
        node->inner_control = e;
      }
      mask |= SUI_GTK4_PROP_TEXT;
      css_touched = true;
      layout_dirty = true;
    }

    if (node->inner_control) {
      if (GTK_IS_ENTRY(node->inner_control)) {
        gtk_entry_set_placeholder_text(GTK_ENTRY(node->inner_control), props->placeholder ? props->placeholder : "");
      } else if (GTK_IS_PASSWORD_ENTRY(node->inner_control)) {
        g_object_set(
            node->inner_control, "placeholder-text", props->placeholder ? props->placeholder : "", nullptr);
      }
      if (props->plain_text_field && !node->is_plain_text_field) {
        node->is_plain_text_field = true;
        gtk_widget_add_css_class(node->inner_control, "sui-plain-entry");
      } else if (!props->plain_text_field && node->is_plain_text_field) {
        node->is_plain_text_field = false;
        gtk_widget_remove_css_class(node->inner_control, "sui-plain-entry");
      }
      if (props->focus_requested) {
        if (gtk_widget_get_mapped(node->inner_control)) {
          gtk_widget_grab_focus(node->inner_control);
        } else {
          node->focus_pending = true;
        }
      }
    }
  }

  /* Text */
  if (mask & SUI_GTK4_PROP_TEXT) {
    const char *txt = props->text ? props->text : "";
    if (node->kind == SUI_GTK4_NODE_TEXT && GTK_IS_LABEL(node->widget)) {
      GtkLabel *lbl = GTK_LABEL(node->widget);
      gtk_label_set_text(lbl, txt);
      if (props->line_limit > 0) {
        node->explicit_line_limit = true;
        gtk_label_set_lines(lbl, props->line_limit);
        gtk_label_set_ellipsize(lbl, PANGO_ELLIPSIZE_END);
        gtk_label_set_wrap(lbl, props->line_limit > 1 ? TRUE : FALSE);
      } else {
        node->explicit_line_limit = false;
        gtk_label_set_lines(lbl, -1);
        gtk_label_set_ellipsize(lbl, PANGO_ELLIPSIZE_NONE);
        bool in_button = HasButtonAncestor(host, node);
        gtk_label_set_wrap(lbl, in_button ? FALSE : TRUE);
      }
      node->text_alignment = props->text_alignment;
      SyncLabelAlignment(node);
    } else if (node->kind == SUI_GTK4_NODE_BUTTON && GTK_IS_BUTTON(node->widget)) {
      if (node->children.empty() && !props->is_styled_button) {
        gtk_button_set_label(GTK_BUTTON(node->widget), txt);
      }
    } else if (node->kind == SUI_GTK4_NODE_TEXT_FIELD && node->inner_control) {
      if (GTK_IS_EDITABLE(node->inner_control)) {
        const char *cur = gtk_editable_get_text(GTK_EDITABLE(node->inner_control));
        if (!cur || std::strcmp(cur, txt) != 0) {
          node->updating_from_swift = true;
          gtk_editable_set_text(GTK_EDITABLE(node->inner_control), txt);
          node->updating_from_swift = false;
        }
      } else if (GTK_IS_TEXT_VIEW(node->inner_control)) {
        GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(node->inner_control));
        GtkTextIter s, e;
        gtk_text_buffer_get_bounds(buf, &s, &e);
        char *cur = gtk_text_buffer_get_text(buf, &s, &e, FALSE);
        if (!cur || std::strcmp(cur, txt) != 0) {
          node->updating_from_swift = true;
          gtk_text_buffer_set_text(buf, txt, -1);
          node->updating_from_swift = false;
        }
        g_free(cur);
      }
    } else if (node->kind == SUI_GTK4_NODE_TOGGLE && node->toggle_label) {
      gtk_label_set_text(GTK_LABEL(node->toggle_label), txt);
      gtk_widget_set_visible(node->toggle_label, txt[0] != '\0' ? TRUE : FALSE);
    } else if (node->kind == SUI_GTK4_NODE_CHECKBOX && GTK_IS_CHECK_BUTTON(node->widget)) {
      gtk_check_button_set_label(GTK_CHECK_BUTTON(node->widget), txt);
    }
  }

  /* Font */
  if (mask & SUI_GTK4_PROP_FONT) {
    node->css.font_size = props->font_size;
    node->css.font_weight = props->font_weight;
    node->css.font_family = MapFontFamily(props->font_family);
    css_touched = true;
  }

  /* Foreground */
  if (mask & SUI_GTK4_PROP_FOREGROUND) {
    node->css.has_foreground = (props->has_foreground != 0);
    node->css.foreground_argb = props->foreground_argb;
    css_touched = true;
  }

  /* Background & Gradient */
  if (mask & (SUI_GTK4_PROP_BACKGROUND | SUI_GTK4_PROP_GRADIENT)) {
    node->css.has_background = (props->has_background != 0);
    node->css.background_argb = props->background_argb;
    node->css.has_gradient = (props->has_gradient != 0 && props->grad_stop_count > 0);
    node->css.gradient_css = node->css.has_gradient ? BuildLinearGradientCss(props) : "";
    css_touched = true;
  }

  /* Border & CornerRadius */
  if (mask & (SUI_GTK4_PROP_BORDER | SUI_GTK4_PROP_CORNER_RADIUS)) {
    node->css.has_border = (props->has_border != 0 && props->border_width > 0.0);
    node->css.border_argb = props->border_argb;
    node->css.border_width = std::isfinite(props->border_width) ? std::max(0.0, props->border_width) : 0.0;
    const bool is_capsule =
        (std::isinf(props->corner_radius) && props->corner_radius > 0) ||
        (std::isfinite(props->corner_radius) && props->corner_radius >= 9000.0);
    node->css.is_capsule = is_capsule;
    node->css.corner_radius =
        (!is_capsule && std::isfinite(props->corner_radius) && props->corner_radius > 0.0)
            ? props->corner_radius
            : 0.0;
    if ((is_capsule || node->css.corner_radius > 0.0) &&
        node->kind != SUI_GTK4_NODE_PATH && !node->css.has_shadow) {
      gtk_widget_set_overflow(node->widget, GTK_OVERFLOW_HIDDEN);
    }
    css_touched = true;
  }

  /* Shadow */
  if (mask & SUI_GTK4_PROP_SHADOW) {
    node->css.has_shadow = (props->has_shadow != 0 && props->shadow_radius > 0.0);
    node->css.shadow_argb = props->shadow_argb;
    node->css.shadow_radius = std::isfinite(props->shadow_radius) ? std::max(0.0, props->shadow_radius) : 0.0;
    node->css.shadow_offset_x = std::isfinite(props->shadow_offset_x) ? props->shadow_offset_x : 0.0;
    node->css.shadow_offset_y = std::isfinite(props->shadow_offset_y) ? props->shadow_offset_y : 0.0;
    if (node->css.has_shadow) {
      gtk_widget_set_overflow(node->widget, GTK_OVERFLOW_VISIBLE);
    }
    css_touched = true;
  }

  /* Clip */
  if (mask & SUI_GTK4_PROP_CLIP) {
    if (!node->css.has_shadow && (props->clipped || node->css.is_capsule || node->css.corner_radius > 0.0)) {
      gtk_widget_set_overflow(node->widget, GTK_OVERFLOW_HIDDEN);
    } else {
      gtk_widget_set_overflow(node->widget, GTK_OVERFLOW_VISIBLE);
    }
  }

  /* Opacity, Visibility, Enabled, HitTesting */
  if (mask & SUI_GTK4_PROP_OPACITY) {
    double op = std::isfinite(props->opacity) ? std::max(0.0, std::min(1.0, props->opacity)) : 1.0;
    gtk_widget_set_opacity(node->widget, op);
  }
  if (mask & SUI_GTK4_PROP_VISIBILITY) {
    node->explicit_visible = (props->visible != 0);
    SyncNodeVisibility(node);
  }
  if (mask & SUI_GTK4_PROP_ENABLED) {
    node->explicit_hit_testing = (props->hit_testing != 0);
    gtk_widget_set_sensitive(node->widget, props->enabled ? TRUE : FALSE);
    gtk_widget_set_can_target(node->widget, node->explicit_hit_testing ? TRUE : FALSE);
    layout_dirty = true;
  }

  /* Padding & Margin */
  if (mask & SUI_GTK4_PROP_PADDING) {
    node->css.pad_top = std::isfinite(props->pad_top) ? std::max(0.0, props->pad_top) : 0.0;
    node->css.pad_leading = std::isfinite(props->pad_leading) ? std::max(0.0, props->pad_leading) : 0.0;
    node->css.pad_bottom = std::isfinite(props->pad_bottom) ? std::max(0.0, props->pad_bottom) : 0.0;
    node->css.pad_trailing = std::isfinite(props->pad_trailing) ? std::max(0.0, props->pad_trailing) : 0.0;
    css_touched = true;

    node->margin_top = std::isfinite(props->margin_top) ? props->margin_top : 0.0;
    node->margin_leading = std::isfinite(props->margin_leading) ? props->margin_leading : 0.0;
    node->margin_bottom = std::isfinite(props->margin_bottom) ? props->margin_bottom : 0.0;
    node->margin_trailing = std::isfinite(props->margin_trailing) ? props->margin_trailing : 0.0;
    GtkWidget *mw = OuterWidget(node);
    gtk_widget_set_margin_top(mw, std::max(0, static_cast<int>(std::lround(node->margin_top + node->css.offset_y))));
    gtk_widget_set_margin_start(mw, std::max(0, static_cast<int>(std::lround(node->margin_leading + node->css.offset_x))));
    gtk_widget_set_margin_bottom(mw, std::max(0, static_cast<int>(std::lround(node->margin_bottom))));
    gtk_widget_set_margin_end(mw, std::max(0, static_cast<int>(std::lround(node->margin_trailing))));
  }

  /* Size */
  if (mask & SUI_GTK4_PROP_SIZE) {
    node->has_explicit_width = (props->width >= 0.0 && std::isfinite(props->width));
    node->has_explicit_height = (props->height >= 0.0 && std::isfinite(props->height));
    node->explicit_width = node->has_explicit_width ? props->width : -1.0;
    node->explicit_height = node->has_explicit_height ? props->height : -1.0;
    node->min_width = (props->min_width >= 0.0 && std::isfinite(props->min_width)) ? props->min_width : -1.0;
    node->min_height = (props->min_height >= 0.0 && std::isfinite(props->min_height)) ? props->min_height : -1.0;
    node->max_width = (props->max_width > 0.0 && std::isfinite(props->max_width)) ? props->max_width : -1.0;
    node->max_height = (props->max_height > 0.0 && std::isfinite(props->max_height)) ? props->max_height : -1.0;
    node->fill_width = (props->fill_width != 0);
    node->fill_height = (props->fill_height != 0);
    ApplySizeRequest(host, node);
    SyncLabelAlignment(node);
    SyncNodeVisibility(node);
    if (node->max_height > 0.0) {
      ApplyMaxHeightToScrollers(host, node, node->max_height);
    }
    layout_dirty = true;
  }

  /* Layout */
  if (mask & SUI_GTK4_PROP_LAYOUT) {
    node->h_align = props->horizontal_alignment;
    node->v_align = props->vertical_alignment;
    SyncLabelAlignment(node);
    node->non_sizing_layer = (props->non_sizing_layer != 0);
    node->reports_size = (props->reports_size != 0);
    node->popup_anchor_id = props->popup_anchor_id;
    node->popup_style = props->popup_style;
    node->popup_edge = props->popup_edge;
    node->has_popup_point = (props->has_popup_point != 0);
    node->popup_point_x = std::isfinite(props->popup_point_x) ? props->popup_point_x : 0.0;
    node->popup_point_y = std::isfinite(props->popup_point_y) ? props->popup_point_y : 0.0;
    node->spacer_min_length = std::isfinite(props->spacer_min_length) ? std::max(0.0, props->spacer_min_length) : 0.0;
    if ((node->kind == SUI_GTK4_NODE_VSTACK || node->kind == SUI_GTK4_NODE_HSTACK) &&
        GTK_IS_BOX(node->widget)) {
      int sp = std::isfinite(props->spacing) ? std::max(0, static_cast<int>(std::lround(props->spacing))) : 0;
      gtk_box_set_spacing(GTK_BOX(node->widget), sp);
    } else if (node->kind == SUI_GTK4_NODE_SPACER) {
      ApplySizeRequest(host, node);
    } else if (node->kind == SUI_GTK4_NODE_BUTTON) {
      if (props->is_styled_button && !node->is_styled_button) {
        node->is_styled_button = true;
        gtk_widget_add_css_class(node->widget, "sui-flat-button");
      } else if (!props->is_styled_button && node->is_styled_button) {
        node->is_styled_button = false;
        gtk_widget_remove_css_class(node->widget, "sui-flat-button");
      }
    }
    node->css.offset_x = std::isfinite(props->offset_x) ? props->offset_x : 0.0;
    node->css.offset_y = std::isfinite(props->offset_y) ? props->offset_y : 0.0;
    if (node->popup_anchor_id == 0) {
      GtkWidget *mw = OuterWidget(node);
      gtk_widget_set_margin_top(mw, std::max(0, static_cast<int>(std::lround(node->margin_top + node->css.offset_y))));
      gtk_widget_set_margin_start(mw, std::max(0, static_cast<int>(std::lround(node->margin_leading + node->css.offset_x))));
    }
    css_touched = true;
    layout_dirty = true;
  }

  /* ScrollView */
  if ((mask & SUI_GTK4_PROP_SCROLL) && node->kind == SUI_GTK4_NODE_SCROLL_VIEW &&
      GTK_IS_SCROLLED_WINDOW(node->widget)) {
    node->scroll_axes = props->scroll_axes;
    bool horiz = (props->scroll_axes & 1) != 0;
    bool vert = (props->scroll_axes & 2) != 0;
    GtkPolicyType active_policy = props->shows_scroll_indicators ? GTK_POLICY_AUTOMATIC : GTK_POLICY_EXTERNAL;
    gtk_scrolled_window_set_policy(
        GTK_SCROLLED_WINDOW(node->widget),
        horiz ? active_policy : GTK_POLICY_EXTERNAL,
        vert ? active_policy : GTK_POLICY_NEVER);
    gtk_scrolled_window_set_propagate_natural_height(
        GTK_SCROLLED_WINDOW(node->widget),
        (!vert || node->max_height > 0.0) ? TRUE : FALSE);
    gtk_widget_set_vexpand(
        node->widget,
        (vert || node->fill_height) ? TRUE : FALSE);
    layout_dirty = true;
  }

  /* Control values */
  if (mask & SUI_GTK4_PROP_CONTROL_VALUE) {
    if (node->kind == SUI_GTK4_NODE_TOGGLE && node->inner_control && GTK_IS_SWITCH(node->inner_control)) {
      gboolean want = props->bool_value != 0 ? TRUE : FALSE;
      if (gtk_switch_get_active(GTK_SWITCH(node->inner_control)) != want) {
        node->updating_from_swift = true;
        gtk_switch_set_active(GTK_SWITCH(node->inner_control), want);
        node->updating_from_swift = false;
      }
    } else if (node->kind == SUI_GTK4_NODE_CHECKBOX && GTK_IS_CHECK_BUTTON(node->widget)) {
      gboolean want = props->bool_value != 0 ? TRUE : FALSE;
      if (gtk_check_button_get_active(GTK_CHECK_BUTTON(node->widget)) != want) {
        node->updating_from_swift = true;
        gtk_check_button_set_active(GTK_CHECK_BUTTON(node->widget), want);
        node->updating_from_swift = false;
      }
    } else if (node->kind == SUI_GTK4_NODE_SLIDER && GTK_IS_RANGE(node->widget)) {
      double lo = std::isfinite(props->min_value) ? props->min_value : 0.0;
      double hi = std::isfinite(props->max_value) && props->max_value > lo ? props->max_value : lo + 1.0;
      double step = (props->step_value > 0.0 && std::isfinite(props->step_value))
          ? props->step_value
          : (hi - lo) / 100.0;
      node->updating_from_swift = true;
      gtk_range_set_range(GTK_RANGE(node->widget), lo, hi);
      gtk_range_set_increments(GTK_RANGE(node->widget), step, step * 5.0);
      gtk_range_set_value(GTK_RANGE(node->widget), std::max(lo, std::min(hi, props->double_value)));
      node->updating_from_swift = false;
    } else if (node->kind == SUI_GTK4_NODE_PROGRESS) {
      bool want_indet = (props->is_indeterminate != 0);
      if (want_indet != node->is_indeterminate) {
        node->is_indeterminate = want_indet;
        if (want_indet) {
          GtkWidget *sp = gtk_spinner_new();
          gtk_spinner_start(GTK_SPINNER(sp));
          ReplaceNodeWidgetInParent(host, node, sp);
        } else {
          GtkWidget *pb = gtk_progress_bar_new();
          gtk_widget_set_hexpand(pb, TRUE);
          ReplaceNodeWidgetInParent(host, node, pb);
        }
        layout_dirty = true;
      }
      if (!want_indet && GTK_IS_PROGRESS_BAR(node->widget)) {
        double span = std::max(1e-9, props->max_value - props->min_value);
        double frac = std::max(0.0, std::min(1.0, (props->double_value - props->min_value) / span));
        gtk_progress_bar_set_fraction(GTK_PROGRESS_BAR(node->widget), frac);
      } else if (want_indet && GTK_IS_SPINNER(node->widget)) {
        gtk_spinner_set_spinning(GTK_SPINNER(node->widget), TRUE);
      }
    }
  }

  /* Picker items (GtkDropDown) */
  if ((mask & SUI_GTK4_PROP_PICKER_ITEMS) && node->kind == SUI_GTK4_NODE_PICKER &&
      GTK_IS_DROP_DOWN(node->widget)) {
    node->updating_from_swift = true;
    GtkStringList *sl = gtk_string_list_new(nullptr);
    guint item_count = 0;
    if (props->picker_items_utf8 && *props->picker_items_utf8) {
      std::string all(props->picker_items_utf8);
      size_t start = 0;
      while (start <= all.size()) {
        size_t nl = all.find('\n', start);
        std::string item = (nl == std::string::npos) ? all.substr(start) : all.substr(start, nl - start);
        gtk_string_list_append(sl, item.c_str());
        item_count++;
        if (nl == std::string::npos) break;
        start = nl + 1;
      }
    }
    gtk_drop_down_set_model(GTK_DROP_DOWN(node->widget), G_LIST_MODEL(sl));
    g_object_unref(sl);
    if (props->picker_selected_index >= 0 &&
        static_cast<guint>(props->picker_selected_index) < item_count) {
      gtk_drop_down_set_selected(GTK_DROP_DOWN(node->widget), static_cast<guint>(props->picker_selected_index));
    }
    node->updating_from_swift = false;
  }

  /* Vector Path (SF Symbols & Shapes) */
  if (node->kind == SUI_GTK4_NODE_PATH && node->path_state &&
      (mask & (SUI_GTK4_PROP_PATH | SUI_GTK4_PROP_FOREGROUND | SUI_GTK4_PROP_BACKGROUND | SUI_GTK4_PROP_BORDER))) {
    auto &ps = *node->path_state;
    if (mask & SUI_GTK4_PROP_PATH) {
      ps.fill_rule = props->path_fill_rule;
      ps.commands.clear();
      if (props->path_commands && props->path_command_count > 0) {
        ps.commands.assign(props->path_commands, props->path_commands + props->path_command_count);
      }
    }
    ps.has_stroke = (props->has_border != 0 && props->border_width > 0.0);
    ps.stroke_argb = props->border_argb;
    ps.stroke_width = props->border_width;
    if (props->has_background) {
      ps.has_fill = true;
      ps.fill_argb = props->background_argb;
    } else if (!ps.has_stroke && props->has_foreground) {
      ps.has_fill = true;
      ps.fill_argb = props->foreground_argb;
    } else {
      ps.has_fill = false;
    }
    gtk_widget_queue_draw(node->widget);
  }

  /* Image (GtkPicture) */
  if ((mask & SUI_GTK4_PROP_IMAGE) && node->kind == SUI_GTK4_NODE_IMAGE && GTK_IS_PICTURE(node->widget)) {
#if GTK_CHECK_VERSION(4, 8, 0)
    gtk_picture_set_content_fit(
        GTK_PICTURE(node->widget),
        props->aspect_fit ? GTK_CONTENT_FIT_CONTAIN : GTK_CONTENT_FIT_COVER);
#endif
    if (props->image_path && *props->image_path) {
      std::string path(props->image_path);
      if (path.rfind("file://", 0) == 0) {
        path = path.substr(7);
      }
      if (path != node->image_path) {
        node->image_path = path;
        GdkTexture *tex = gdk_texture_new_from_filename(path.c_str(), nullptr);
        sui_sized_paintable_set_inner(
            node->image_paintable,
            tex ? GDK_PAINTABLE(tex) : nullptr,
            InferImageScaleFromPath(path));
        g_clear_object(&tex);
      }
      SyncImagePaintableBounds(host, node);
    }
  }

  /* Accessibility & Tooltip */
  if (mask & SUI_GTK4_PROP_ACCESSIBILITY) {
    if (props->tooltip && *props->tooltip) {
      gtk_widget_set_tooltip_text(node->widget, props->tooltip);
    } else {
      gtk_widget_set_tooltip_text(node->widget, nullptr);
    }
    if (props->accessibility_label && *props->accessibility_label) {
      gtk_accessible_update_property(
          GTK_ACCESSIBLE(node->widget),
          GTK_ACCESSIBLE_PROPERTY_LABEL, props->accessibility_label,
          -1);
    }
  }

  /* VirtualList */
  if ((mask & SUI_GTK4_PROP_VIRTUAL_LIST) && node->kind == SUI_GTK4_NODE_VIRTUAL_LIST) {
    auto it = host->virtual_lists.find(id);
    if (it != host->virtual_lists.end()) {
      auto *vstate = it->second.get();
      bool spacing_changed = (vstate->spacing != props->virtual_list_spacing);
      vstate->axis = props->virtual_list_axis;
      vstate->spacing = props->virtual_list_spacing;
      vstate->grid_lanes = props->virtual_list_grid_lanes;
      vstate->revision = props->virtual_list_revision;
      EnsureVirtualListWidget(host, node, vstate);
      if (spacing_changed) host->css_dirty = true;
      int32_t clamped_count = std::max<int32_t>(0, props->virtual_list_count);
    if (vstate->is_inline) {
        ScheduleInlineVirtualListSync(vstate);
      } else if (vstate->count != clamped_count) {
        vstate->count = clamped_count;
        sui_range_list_model_set_count(vstate->model, static_cast<guint>(clamped_count));
      }
      if (vstate->is_inline) {
        vstate->count = clamped_count;
      }
    }
  }

  /* Pointer Interactions */
  if (mask & SUI_GTK4_PROP_INTERACTION) {
    WirePointerInteractions(host, node, props);
    layout_dirty = true;
  }

  if (css_touched) {
    RebuildNodeCss(host, node);
  }

  if (layout_dirty) {
    if (host->root_node_id == id) {
      gtk_widget_set_hexpand(node->widget, TRUE);
      gtk_widget_set_vexpand(node->widget, TRUE);
      gtk_widget_set_halign(node->widget, GTK_ALIGN_FILL);
      gtk_widget_set_valign(node->widget, GTK_ALIGN_FILL);
    }
    host->MarkLayoutParentDirty(id);
    NodeRecord *anc = node->parent_id ? host->FindNode(node->parent_id) : nullptr;
    for (int up = 0; up < 16 && anc; ++up) {
      host->MarkLayoutParentDirty(anc->id);
      anc = anc->parent_id ? host->FindNode(anc->parent_id) : nullptr;
    }
  }
}

GTK4_EXPORT void gtk4_impl_virtual_list_scroll_to(void *host_ptr, uint32_t list_id, int32_t index) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host || index < 0) return;
  auto it = host->virtual_lists.find(list_id);
  if (it == host->virtual_lists.end()) return;
  auto *vstate = it->second.get();
  if (!vstate->list_widget) return;
#if GTK_CHECK_VERSION(4, 12, 0)
  if (GTK_IS_LIST_VIEW(vstate->list_widget)) {
    gtk_list_view_scroll_to(
        GTK_LIST_VIEW(vstate->list_widget), static_cast<guint>(index), GTK_LIST_SCROLL_NONE, nullptr);
  } else if (GTK_IS_GRID_VIEW(vstate->list_widget)) {
    gtk_grid_view_scroll_to(
        GTK_GRID_VIEW(vstate->list_widget), static_cast<guint>(index), GTK_LIST_SCROLL_NONE, nullptr);
  }
#endif
}

GTK4_EXPORT void gtk4_impl_scroll_to_offset(
    void *host_ptr,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t /*animated*/) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;
  auto *node = host->FindNode(scroll_id);
  if (!node || !node->widget) return;
  GtkScrolledWindow *sw = nullptr;
  if (GTK_IS_SCROLLED_WINDOW(node->widget)) {
    sw = GTK_SCROLLED_WINDOW(node->widget);
  } else if (node->kind == SUI_GTK4_NODE_VIRTUAL_LIST) {
    auto it = host->virtual_lists.find(scroll_id);
    if (it != host->virtual_lists.end() && it->second->own_scrolled) {
      sw = GTK_SCROLLED_WINDOW(it->second->own_scrolled);
    }
  }
  if (!sw) return;

  if (GtkAdjustment *hadj = gtk_scrolled_window_get_hadjustment(sw)) {
    double upper = std::max(0.0, gtk_adjustment_get_upper(hadj) - gtk_adjustment_get_page_size(hadj));
    gtk_adjustment_set_value(hadj, std::max(0.0, std::min(upper, offset_x)));
  }
  if (GtkAdjustment *vadj = gtk_scrolled_window_get_vadjustment(sw)) {
    double upper = std::max(0.0, gtk_adjustment_get_upper(vadj) - gtk_adjustment_get_page_size(vadj));
    gtk_adjustment_set_value(vadj, std::max(0.0, std::min(upper, offset_y)));
  }
}

static gboolean OnDeferredReportNodeSizes(gpointer user_data) {
  auto *host = static_cast<Gtk4HostImpl *>(user_data);
  if (!host) return G_SOURCE_REMOVE;
  host->size_report_source_id = 0;
  host->ReportNodeSizes();
  host->PositionAnchoredPopups();
  return G_SOURCE_REMOVE;
}

void Gtk4HostImpl::FlushDirtyLayouts() {
  if (dirty_layout_parents.empty()) return;
  auto ids = std::move(dirty_layout_parents);
  dirty_layout_parents.clear();
  for (uint32_t id : ids) {
    if (auto *n = FindNode(id)) {
      n->layout_sync_queued = false;
      SyncParentLayout(this, n);
    }
  }
}

GTK4_EXPORT void gtk4_impl_host_commit(void *host_ptr) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return;
  host->FlushDirtyLayouts();
  host->ScheduleFlushCss();
  host->ReportNodeSizes();
  host->PositionAnchoredPopups();
  if (host->size_report_source_id == 0) {
    host->size_report_source_id = g_timeout_add(30, OnDeferredReportNodeSizes, host);
  }
}

GTK4_EXPORT int32_t gtk4_impl_host_poll(void *host_ptr, int32_t timeout_ms) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (host) host->FlushCss();
  GMainContext *ctx = g_main_context_default();
  int32_t count = 0;
  while (g_main_context_iteration(ctx, FALSE)) {
    count++;
  }
  if (count == 0 && timeout_ms > 0) {
    g_usleep(static_cast<gulong>(std::min(timeout_ms, 50)) * 1000UL);
    while (g_main_context_iteration(ctx, FALSE)) {
      count++;
    }
  }
  if (host) host->ReportNodeSizes();
  return count;
}

GTK4_EXPORT int32_t gtk4_impl_host_sync(void *host_ptr, int32_t settle_frames, int32_t timeout_ms) {
  auto *host = static_cast<Gtk4HostImpl *>(host_ptr);
  if (!host) return 0;
  host->FlushDirtyLayouts();
  host->FlushCss();

  GMainContext *ctx = g_main_context_default();
  int64_t deadline = g_get_monotonic_time() + static_cast<int64_t>(timeout_ms > 0 ? timeout_ms : 2000) * 1000;

  /* First drain all immediately pending GTK layout / bind / resize events. */
  while (g_main_context_iteration(ctx, FALSE)) {}

  if (settle_frames > 0 && host->window && gtk_widget_get_visible(host->window)) {
    GdkFrameClock *clock = gtk_widget_get_frame_clock(host->window);
    if (clock) {
      int64_t start_frame = gdk_frame_clock_get_frame_counter(clock);
      int64_t target_frame = start_frame + settle_frames;
      gtk_widget_queue_allocate(host->window);
      gtk_widget_queue_draw(host->window);
      while (gdk_frame_clock_get_frame_counter(clock) < target_frame &&
             g_get_monotonic_time() < deadline) {
        if (!g_main_context_iteration(ctx, FALSE)) {
          g_usleep(1000);
        }
      }
    } else {
      /* Window not yet mapped to compositor; pump briefly until mapped or timeout. */
      int64_t map_limit = std::min(deadline, g_get_monotonic_time() + 150000);
      while (!gtk_widget_get_mapped(host->window) && g_get_monotonic_time() < map_limit) {
        if (!g_main_context_iteration(ctx, FALSE)) {
          g_usleep(2000);
        }
      }
      while (g_main_context_iteration(ctx, FALSE)) {}
    }
  }
  host->ReportNodeSizes();
  return 1;
}
