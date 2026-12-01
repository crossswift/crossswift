#include "pch.h"
#include "SwiftUIWinUI.h"
#include <charconv>
#include <cstring>
#include <string_view>
#include <commctrl.h>
#include <dwmapi.h>
#include <shcore.h>
#include <shlwapi.h>
#pragma comment(lib, "comctl32.lib")
#pragma comment(lib, "dwmapi.lib")
#pragma comment(lib, "shcore.lib")
#pragma comment(lib, "shlwapi.lib")

namespace wf = winrt::Windows::Foundation;
namespace wfc = winrt::Windows::Foundation::Collections;
namespace wfn = winrt::Windows::Foundation::Numerics;
namespace wss = winrt::Windows::Storage::Streams;
namespace wui = winrt::Windows::UI;
namespace mui = winrt::Microsoft::UI;
namespace muic = winrt::Microsoft::UI::Composition;
namespace muics = winrt::Microsoft::UI::Composition::SystemBackdrops;
namespace muid = winrt::Microsoft::UI::Dispatching;
namespace mux = winrt::Microsoft::UI::Xaml;
namespace muxa = winrt::Microsoft::UI::Xaml::Automation;
namespace muxc = winrt::Microsoft::UI::Xaml::Controls;
namespace muxd = winrt::Microsoft::UI::Xaml::Documents;
namespace muxh = winrt::Microsoft::UI::Xaml::Hosting;
namespace muxi = winrt::Microsoft::UI::Xaml::Input;
namespace muxinterop = winrt::Microsoft::UI::Xaml::Interop;
namespace muxm = winrt::Microsoft::UI::Xaml::Media;
namespace muxmi = winrt::Microsoft::UI::Xaml::Media::Imaging;
namespace muxmk = winrt::Microsoft::UI::Xaml::Markup;
namespace muxs = winrt::Microsoft::UI::Xaml::Shapes;
namespace muxti = winrt::Microsoft::UI::Xaml::XamlTypeInfo;

namespace {

struct HostXamlApplication
    : mux::ApplicationT<HostXamlApplication, muxmk::IXamlMetadataProvider> {
  muxti::XamlControlsXamlMetaDataProvider provider;

  HostXamlApplication() = default;

  muxmk::IXamlType GetXamlType(winrt::Windows::UI::Xaml::Interop::TypeName const &type) {
    return provider.GetXamlType(type);
  }
  muxmk::IXamlType GetXamlType(winrt::hstring const &fullName) {
    return provider.GetXamlType(fullName);
  }
  winrt::com_array<muxmk::XmlnsDefinition> GetXmlnsDefinitions() {
    return provider.GetXmlnsDefinitions();
  }
};

std::string g_last_error;
bool g_bootstrapped = false;
bool g_mdd_initialized = false;
bool g_debug = false;
muid::DispatcherQueueController g_dispatcher_controller{nullptr};
winrt::com_ptr<HostXamlApplication> g_xaml_app;
muxh::WindowsXamlManager g_xaml_manager{nullptr};

void DebugLog(const char *step) {
  if (!g_debug) return;
  fprintf(stderr, "[WinUIHost] %s\n", step);
  fflush(stderr);
}

void SetLastErrorMessage(const std::string &msg) {
  g_last_error = msg;
  if (g_debug) {
    fprintf(stderr, "[WinUIHost ERROR] %s\n", msg.c_str());
    fflush(stderr);
  }
}

winrt::hstring Utf8ToHString(const char *s) {
  if (!s || !*s) return {};
  int len = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
  if (len <= 1) return {};
  std::wstring wide(static_cast<size_t>(len - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s, -1, wide.data(), len - 1);
  return winrt::hstring(wide);
}

std::string HStringToUtf8(const winrt::hstring &hs) {
  if (hs.empty()) return {};
  int len = WideCharToMultiByte(
      CP_UTF8, 0, hs.c_str(), static_cast<int>(hs.size()), nullptr, 0, nullptr, nullptr);
  if (len <= 0) return {};
  std::string out(static_cast<size_t>(len), '\0');
  WideCharToMultiByte(
      CP_UTF8, 0, hs.c_str(), static_cast<int>(hs.size()), out.data(), len, nullptr, nullptr);
  return out;
}

wui::Color ArgbToColor(uint32_t argb) {
  return wui::Color{
      static_cast<uint8_t>((argb >> 24) & 0xFF),
      static_cast<uint8_t>((argb >> 16) & 0xFF),
      static_cast<uint8_t>((argb >> 8) & 0xFF),
      static_cast<uint8_t>(argb & 0xFF),
  };
}

muxm::SolidColorBrush ArgbToBrush(uint32_t argb) {
  return muxm::SolidColorBrush(ArgbToColor(argb));
}

mux::HorizontalAlignment MapHAlign(int32_t align, bool stretch) {
  if (stretch) return mux::HorizontalAlignment::Stretch;
  switch (align) {
    case 0: return mux::HorizontalAlignment::Left;
    case 2: return mux::HorizontalAlignment::Right;
    default: return mux::HorizontalAlignment::Center;
  }
}

mux::VerticalAlignment MapVAlign(int32_t align, bool stretch) {
  if (stretch) return mux::VerticalAlignment::Stretch;
  switch (align) {
    case 0: return mux::VerticalAlignment::Top;
    case 2: return mux::VerticalAlignment::Bottom;
    default: return mux::VerticalAlignment::Center;
  }
}

mux::TextAlignment MapTextAlign(int32_t align) {
  switch (align) {
    case 1: return mux::TextAlignment::Center;
    case 2: return mux::TextAlignment::Right;
    default: return mux::TextAlignment::Left;
  }
}

/// O(1)-memory WinUI IBindableVector representing [0, count) for ItemsRepeater.
/// 100,000 rows consumes 32 bytes instead of allocating 100,000 boxed items.
struct SwiftRangeIterator
    : winrt::implements<SwiftRangeIterator, muxinterop::IBindableIterator> {
  uint32_t count;
  uint32_t index = 0;

  explicit SwiftRangeIterator(uint32_t c) : count(c) {}

  wf::IInspectable Current() const {
    if (index >= count) throw winrt::hresult_out_of_bounds();
    return winrt::box_value(static_cast<int32_t>(index));
  }
  bool HasCurrent() const noexcept { return index < count; }
  bool MoveNext() noexcept {
    if (index < count) {
      ++index;
      return index < count;
    }
    return false;
  }
};

struct SwiftRangeVector
    : winrt::implements<
          SwiftRangeVector,
          muxinterop::IBindableVector,
          muxinterop::IBindableIterable> {
  uint32_t count = 0;

  explicit SwiftRangeVector(uint32_t c) : count(c) {}

  muxinterop::IBindableIterator First() const {
    return winrt::make<SwiftRangeIterator>(count);
  }
  wf::IInspectable GetAt(uint32_t index) const {
    if (index >= count) throw winrt::hresult_out_of_bounds();
    return winrt::box_value(static_cast<int32_t>(index));
  }
  uint32_t Size() const noexcept { return count; }
  muxinterop::IBindableVectorView GetView() const {
    throw winrt::hresult_not_implemented();
  }
  bool IndexOf(wf::IInspectable const &value, uint32_t &index) const noexcept {
    if (auto boxed = value.try_as<wf::IPropertyValue>()) {
      if (boxed.Type() == wf::PropertyType::Int32) {
        int32_t v = boxed.GetInt32();
        if (v >= 0 && static_cast<uint32_t>(v) < count) {
          index = static_cast<uint32_t>(v);
          return true;
        }
      }
    }
    return false;
  }
  void SetAt(uint32_t, wf::IInspectable const &) { throw winrt::hresult_not_implemented(); }
  void InsertAt(uint32_t, wf::IInspectable const &) { throw winrt::hresult_not_implemented(); }
  void RemoveAt(uint32_t) { throw winrt::hresult_not_implemented(); }
  void Append(wf::IInspectable const &) { throw winrt::hresult_not_implemented(); }
  void RemoveAtEnd() { throw winrt::hresult_not_implemented(); }
  void Clear() { throw winrt::hresult_not_implemented(); }
};

struct NodeRecord;
struct VirtualListState;

} // namespace

struct SuiWinUIHost {
  HWND hwnd = nullptr;
  SuiWinUICallbacks callbacks{};
  void *context = nullptr;

  muxh::DesktopWindowXamlSource xaml_source{nullptr};
  muxc::Grid root_container{nullptr};
  muxc::ContentControl focus_sink{nullptr};

  std::unordered_map<uint32_t, std::unique_ptr<NodeRecord>> nodes;
  std::unordered_map<uint32_t, std::unique_ptr<VirtualListState>> virtual_lists;
  std::vector<uint32_t> root_overlays;
  std::vector<uint32_t> dirty_layout_nodes;
  uint64_t layout_batch_gen = 1;
  uint64_t fill_w_gen = 1;
  uint64_t fill_h_gen = 1;
  int in_element_prepared = 0;
  bool root_layout_dirty = true;
  muxc::ControlTemplate flat_button_template{nullptr};
  muxc::ControlTemplate flat_toggle_button_template{nullptr};
  muxc::ControlTemplate mac_slider_template{nullptr};
  muxc::ControlTemplate plain_textbox_template{nullptr};
  muxc::ControlTemplate plain_multiline_textbox_template{nullptr};
  muxc::ControlTemplate plain_passwordbox_template{nullptr};
  muxm::SolidColorBrush transparent_brush{nullptr};
  std::unordered_map<uint32_t, muxm::SolidColorBrush> brush_cache;
  std::unordered_map<std::string, muxm::FontFamily> font_family_cache;
  std::unordered_map<std::string, muxmi::WriteableBitmap> gradient_bitmap_cache;
  std::unordered_map<std::string, muxm::LinearGradientBrush> linear_gradient_cache;
  struct PathMiniCacheEntry {
    int32_t fill_rule = 0;
    std::vector<double> cmds;
    winrt::hstring mini;
  };
  std::unordered_map<uint64_t, PathMiniCacheEntry> path_mini_cache;

  // Bounded recycle pools for heavy templated WinUI 3 controls. Each entry
  // owns a shared `id_slot` read by its wired event handlers (set to 0 while
  // parked) so recycled controls skip COM allocation, event re-subscription,
  // and expensive XAML ControlTemplate inflation (`ApplyTemplate`).
  struct TextFieldPropCache {
    double font_size = 13.0;
    uint16_t font_weight = 400;
    bool font_italic = false;
    std::string font_family;
    bool has_fg = false;
    uint32_t fg_argb = 0;
    std::string text;
    std::string placeholder;
    bool is_enabled = true;
    uint32_t sel_argb = 0;
  };
  struct PooledTextField {
    muxc::Control ctrl{nullptr};
    std::shared_ptr<uint32_t> id_slot;
    int32_t template_kind = 0;
    TextFieldPropCache cache;
  };
  struct PooledButton {
    muxc::Button btn{nullptr};
    std::shared_ptr<uint32_t> id_slot;
    bool is_flat = false;
    bool press_mode = false;
  };
  struct PooledSlider {
    muxc::Slider sl{nullptr};
    std::shared_ptr<uint32_t> id_slot;
  };
  struct PooledSwitch {
    muxc::Primitives::ToggleButton btn{nullptr};
    muxc::Border track{nullptr};
    muxc::Border thumb{nullptr};
    std::shared_ptr<uint32_t> id_slot;
  };
  struct PooledCheckBox {
    muxc::Primitives::ToggleButton btn{nullptr};
    muxc::Border box{nullptr};
    muxs::Path mark{nullptr};
    std::shared_ptr<uint32_t> id_slot;
  };
  struct PooledComboBox {
    muxc::ComboBox combo{nullptr};
    std::shared_ptr<uint32_t> id_slot;
  };
  struct PooledProgressBar {
    muxc::Grid bar{nullptr};
    muxc::Border track{nullptr};
    muxc::Border fill{nullptr};
    std::shared_ptr<uint32_t> id_slot;
  };
  struct PooledProgressRing {
    muxc::Viewbox vb{nullptr};
    muxc::ProgressRing ring{nullptr};
  };
  std::vector<PooledTextField> pool_textbox_single;
  std::vector<PooledTextField> pool_textbox_multi;
  std::vector<PooledTextField> pool_passwordbox;
  std::vector<PooledButton> pool_flat_button;
  std::vector<PooledButton> pool_default_button;
  std::vector<PooledSlider> pool_slider;
  std::vector<PooledSwitch> pool_switch;
  std::vector<PooledCheckBox> pool_checkbox;
  std::vector<PooledComboBox> pool_combobox;
  std::vector<PooledProgressBar> pool_progress_bar;
  std::vector<PooledProgressRing> pool_progress_ring;
  bool site_bridge_raised = false;
  struct CachedBitmap {
    muxmi::BitmapImage image{nullptr};
    uint64_t file_size = 0;
    uint64_t write_time = 0;
  };
  std::unordered_map<std::string, CachedBitmap> image_cache;
  std::vector<std::string> image_cache_order;
  uint32_t root_node_id = 0;
  uint32_t focused_input_node_id = 0;
  bool is_dark = false;
  bool is_transparent = false;
  bool has_content_layout = false;
  double content_offset_x = 0.0;
  double content_offset_y = 0.0;
  double content_width = 0.0;
  double content_height = 0.0;
  std::shared_ptr<bool> alive = std::make_shared<bool>(true);

  NodeRecord *FindNode(uint32_t id);
  mux::UIElement OuterElement(uint32_t id);
};

namespace {

/// Recycled row element factory for WinUI 3 `ItemsRepeater`.
/// Keeps a pool of Border slot hosts; each slot carries a stable `slot_id`
/// passed to Swift's `on_bind_row` / `on_recycle_row` so native controls inside
/// the row are reused in place during 165 Hz scrolling.
struct SwiftRowElementFactory
    : winrt::implements<SwiftRowElementFactory, mux::IElementFactory> {
  SuiWinUIHost *host = nullptr;
  uint32_t list_id = 0;
  uint64_t next_slot_id = 1;
  std::vector<muxc::Border> recycle_pool;

  SwiftRowElementFactory(SuiWinUIHost *h, uint32_t lid) : host(h), list_id(lid) {}

  mux::UIElement GetElement(mux::ElementFactoryGetArgs const &) {
    if (!recycle_pool.empty()) {
      auto reused = recycle_pool.back();
      recycle_pool.pop_back();
      return reused;
    }
    muxc::Border slot_host;
    slot_host.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    slot_host.Tag(winrt::box_value(next_slot_id++));
    return slot_host;
  }

  void RecycleElement(mux::ElementFactoryRecycleArgs const &args) {
    if (auto border = args.Element().try_as<muxc::Border>()) {
      recycle_pool.push_back(border);
    }
  }
};

constexpr int32_t kDirectVirtualListMaxCount = 16;

struct VirtualListState {
  struct DirectSlot {
    uint64_t slot_id = 0;
    uint32_t bound_root = 0;
    muxc::Border border{nullptr};
  };

  muxc::ItemsRepeater repeater{nullptr};
  winrt::com_ptr<SwiftRowElementFactory> factory;
  bool is_direct = false;
  bool is_direct_grid = false;
  muxc::StackPanel direct_stack{nullptr};
  muxc::Grid direct_grid{nullptr};
  winrt::event_token direct_grid_size_token{};
  bool has_direct_grid_size_wired = false;
  int32_t direct_grid_cols = 0;
  uint64_t next_direct_slot_id = 1;
  std::vector<DirectSlot> direct_slots;

  int32_t count = -1;
  int32_t axis = 1;
  double spacing = 0;
  int32_t grid_lanes = 0;
  double grid_min_extent = 0;
  uint64_t revision = 0;
  std::unordered_map<uint64_t, uint32_t> slot_root_nodes;
  winrt::event_token prepared_token{};
  winrt::event_token clearing_token{};
};

struct NodeRecord {
  uint32_t id = 0;
  uint8_t kind = 0;

  /// Optional wrappers from outermost to innermost:
  /// `shadow_host` -> `alpha_mask_host` -> `chrome_border` -> `control`.
  /// Simple controls pay zero wrapper overhead.
  muxc::Grid shadow_host{nullptr};
  muxc::Border shadow_canvas{nullptr};
  muxc::Border rim_overlay{nullptr};

  muxc::Grid alpha_mask_host{nullptr};
  muxc::Border alpha_mask_source_clip{nullptr};
  muxc::Border alpha_mask_overlay{nullptr};

  muxc::Border chrome_border{nullptr};
  mux::UIElement control{nullptr};

  std::vector<uint32_t> children;
  uint32_t parent_id = 0;
  uint32_t virtual_list_id = 0;
  std::shared_ptr<uint32_t> id_slot;
  bool control_has_adhoc_events = false;
  bool has_applied_props = false;
  bool is_attached_visual = false;
  bool activates_on_press = false;
  int32_t sv_applied_axes = 2;
  bool sv_applied_indicators = true;
  bool tb_has_runs = false;
  bool tb_has_highlighters = false;
  bool tb_has_line_height = false;
  int32_t tb_alignment = 0;
  int32_t tb_char_spacing = 0;
  uint32_t tb_decorations = 0;
  int32_t tb_wrap_mode = 1; // 0=NoWrap/None, 1=Wrap/None, 2=NoWrap/Ellipsis/1, 3=Wrap/Ellipsis/N
  bool layout_dirty = false;
  uint64_t layout_prop_gen = 0;
  uint64_t fill_w_gen = 0;
  bool cached_fill_w = false;
  uint64_t fill_h_gen = 0;
  bool cached_fill_h = false;
  std::string last_image_path;
  bool fill_width = false;
  bool fill_height = false;
  bool has_explicit_width = false;
  bool has_explicit_height = false;
  double requested_height = -1.0;
  double requested_min_height = 0.0;
  double pad_v = 0.0;
  bool text_has_wide_script = false;
  double max_width = std::numeric_limits<double>::infinity();
  bool has_finite_max_width = false;
  bool has_finite_max_height = false;
  bool has_vstack_clamp_wired = false;
  int32_t grid_row = -1;
  int32_t grid_col = -1;
  int32_t grid_col_span = 1;
  int32_t grid_col_align = -1;
  double col_spacing = 0.0;
  bool non_sizing_layer = false;
  bool is_glass_surface = false;
  int32_t h_align = 1; // 0=left, 1=center, 2=right
  int32_t v_align = 1; // 0=top, 1=center, 2=bottom
  int32_t scroll_axes = 2; // 1=horizontal, 2=vertical
  bool updating_from_swift = false;
  bool is_styled_button = false;
  bool is_plain_text_field = false;
  bool tf_is_multiline = false;
  bool tf_is_focused = false;
  bool tf_is_hovered = false;
  bool tf_is_enabled = true;
  bool tf_has_explicit_bg = false;
  bool tf_has_explicit_border = false;
  bool tf_has_explicit_radius = false;
  bool tf_has_explicit_padding = false;
  bool tf_has_explicit_min_height = false;
  bool tf_events_wired = false;
  bool tf_from_pool = false;
  int32_t tf_applied_template_kind = 0; // 0=none, 1=single_tb, 2=multi_tb, 3=pb
  SuiWinUIHost::TextFieldPropCache tf_cache;
  bool is_capsule_radius = false;
  bool has_capsule_size_wired = false;
  bool has_custom_ctrl_radius = false;
  bool has_tap_wired = false;
  bool has_double_tap_wired = false;
  bool has_hover_wired = false;
  bool has_secondary_wired = false;
  bool has_drag_wired = false;
  bool has_tooltip = false;
  bool drag_active = false;
  double drag_start_x = 0.0;
  double drag_start_y = 0.0;
  bool has_chrome = false;
  double font_size = 13.0;
  int32_t text_line_limit = 0;
  bool text_fixed_width = false;
  bool reports_size = false;
  bool has_size_report_wired = false;
  bool size_report_pending = false;
  double last_reported_x = -1e9;
  double last_reported_y = -1e9;
  double last_reported_w = -1.0;
  double last_reported_h = -1.0;
  uint32_t popup_anchor_id = 0;
  int32_t popup_style = 0;
  int32_t popup_edge = 0;
  bool has_popup_point = false;
  double popup_point_x = 0.0;
  double popup_point_y = 0.0;
  bool has_popup_size_wired = false;
  muxc::Canvas popover_arrow_canvas{nullptr};
  muxs::Path popover_arrow_fill{nullptr};
  muxs::Path popover_arrow_stroke{nullptr};
  int32_t last_arrow_edge = -1;
  double last_arrow_tip = -1e9;
  double last_arrow_pw = -1.0;
  double last_arrow_ph = -1.0;

  // DirectComposition rounded clip
  bool is_clipped = false;
  double clip_radius = 0.0;
  bool has_comp_clip = false;
  bool has_clip_size_wired = false;
  float last_clip_w = -1.0f;
  float last_clip_h = -1.0f;
  float last_clip_r = -1.0f;
  muic::CompositionRoundedRectangleGeometry clip_geom{nullptr};
  muic::CompositionGeometricClip comp_clip{nullptr};

  // DirectComposition DropShadow (rendered behind ClipTarget inside shadow_host)
  bool has_shadow = false;
  bool is_window_root_shadow = false;
  uint32_t shadow_argb = 0;
  double shadow_radius = 0.0;
  double shadow_offset_x = 0.0;
  double shadow_offset_y = 0.0;
  bool has_shadow_size_wired = false;
  muic::SpriteVisual shadow_visual{nullptr};
  muic::DropShadow drop_shadow{nullptr};
  muic::ShapeVisual shadow_mask_shape_visual{nullptr};
  muic::CompositionRoundedRectangleGeometry shadow_mask_geom{nullptr};
  muic::CompositionVisualSurface shadow_mask_surface{nullptr};
  muic::CompositionSurfaceBrush shadow_mask_brush{nullptr};

  // DirectComposition EdgeDissolve alpha mask
  bool has_alpha_mask = false;
  double alpha_mask_sx = 0.5;
  double alpha_mask_sy = 0.0;
  double alpha_mask_ex = 0.5;
  double alpha_mask_ey = 1.0;
  std::vector<uint32_t> alpha_mask_colors;
  std::vector<double> alpha_mask_locs;
  bool has_alpha_mask_size_wired = false;
  muic::CompositionVisualSurface alpha_mask_surface{nullptr};
  muic::SpriteVisual alpha_mask_sprite{nullptr};
  muic::CompositionMaskBrush alpha_mask_brush{nullptr};
  muic::CompositionLinearGradientBrush alpha_mask_grad{nullptr};

  // Custom macOS Switch / CheckBox / Slider visual state
  muxc::Border toggle_track{nullptr};
  muxc::Border toggle_thumb{nullptr};
  muxs::Path checkbox_mark{nullptr};
  bool toggle_is_on = false;
  bool toggle_is_enabled = true;
  bool toggle_has_tint = false;
  uint32_t toggle_tint_argb = 0xFF007AFFu;

  // Progress bar / ring state (determinate capsule track+fill; indeterminate Viewbox+ProgressRing)
  muxc::Border progress_track{nullptr};
  muxc::Border progress_fill{nullptr};
  muxc::ProgressRing progress_ring{nullptr};
  double progress_min = 0.0;
  double progress_max = 1.0;
  double progress_val = 0.0;

  // ScrollViewer geometry callback state
  bool has_scroll_geo_handler = false;
  bool has_scroll_geo_wired = false;
  bool scroll_geo_dispatch_pending = false;
  winrt::event_token sv_view_changed_token{};
  winrt::event_token sv_size_changed_token{};
  winrt::event_token sv_layout_updated_token{};
  double last_scroll_ox = -1e9;
  double last_scroll_oy = -1e9;
  double last_scroll_cw = -1.0;
  double last_scroll_ch = -1.0;
  double last_scroll_vw = -1.0;
  double last_scroll_vh = -1.0;

  mux::UIElement Outer() const {
    if (shadow_host) return shadow_host.as<mux::UIElement>();
    if (alpha_mask_host) return alpha_mask_host.as<mux::UIElement>();
    if (chrome_border) return chrome_border.as<mux::UIElement>();
    return control;
  }

  mux::UIElement ClipTarget() const {
    if (alpha_mask_host) return alpha_mask_host.as<mux::UIElement>();
    if (chrome_border) return chrome_border.as<mux::UIElement>();
    return control;
  }

  mux::UIElement BodyInsideMask() const {
    return chrome_border ? chrome_border.as<mux::UIElement>() : control;
  }
};

bool IsLayoutContainerKind(uint8_t kind) {
  return kind == SUI_WINUI_NODE_VSTACK || kind == SUI_WINUI_NODE_HSTACK ||
         kind == SUI_WINUI_NODE_GRID || kind == SUI_WINUI_NODE_ZSTACK ||
         kind == SUI_WINUI_NODE_SCROLL_VIEW || kind == SUI_WINUI_NODE_CONTAINER;
}

bool NodeWantsFillWidth(SuiWinUIHost *host, const NodeRecord *n_const, int depth = 0) {
  if (!n_const) return false;
  auto *n = const_cast<NodeRecord *>(n_const);
  if (n->fill_w_gen == host->fill_w_gen) {
    return n->cached_fill_w;
  }
  bool result = false;
  if (!n->has_explicit_width && !n->text_fixed_width) {
    if (n->fill_width ||
        n->kind == SUI_WINUI_NODE_SCROLL_VIEW ||
        n->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
      result = true;
    } else if (n->kind == SUI_WINUI_NODE_SPACER) {
      auto *p = n->parent_id ? host->FindNode(n->parent_id) : nullptr;
      result = !p || p->kind == SUI_WINUI_NODE_HSTACK;
    } else if (depth < 16 && (n->kind == SUI_WINUI_NODE_HSTACK || n->kind == SUI_WINUI_NODE_VSTACK ||
                              n->kind == SUI_WINUI_NODE_ZSTACK || n->kind == SUI_WINUI_NODE_GRID ||
                              n->kind == SUI_WINUI_NODE_CONTAINER || n->kind == SUI_WINUI_NODE_BUTTON)) {
      for (uint32_t cid : n->children) {
        auto *c = host->FindNode(cid);
        if (!c || c->non_sizing_layer) continue;
        if (c->kind == SUI_WINUI_NODE_SPACER &&
            (n->kind == SUI_WINUI_NODE_VSTACK || n->kind == SUI_WINUI_NODE_ZSTACK)) continue;
        if (NodeWantsFillWidth(host, c, depth + 1)) {
          result = true;
          break;
        }
      }
    }
  }
  if (depth < 16) {
    n->fill_w_gen = host->fill_w_gen;
    n->cached_fill_w = result;
  }
  return result;
}

bool NodeWantsFillHeight(SuiWinUIHost *host, const NodeRecord *n_const, int depth = 0) {
  if (!n_const) return false;
  auto *n = const_cast<NodeRecord *>(n_const);
  if (n->fill_h_gen == host->fill_h_gen) {
    return n->cached_fill_h;
  }
  bool result = false;
  if (!n->has_explicit_height) {
    if (n->fill_height ||
        n->kind == SUI_WINUI_NODE_SCROLL_VIEW ||
        n->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
      result = true;
    } else if (n->kind == SUI_WINUI_NODE_SPACER) {
      auto *p = n->parent_id ? host->FindNode(n->parent_id) : nullptr;
      result = !p || p->kind == SUI_WINUI_NODE_VSTACK;
    } else if (depth < 16 && (n->kind == SUI_WINUI_NODE_VSTACK || n->kind == SUI_WINUI_NODE_HSTACK ||
                              n->kind == SUI_WINUI_NODE_ZSTACK || n->kind == SUI_WINUI_NODE_GRID ||
                              n->kind == SUI_WINUI_NODE_CONTAINER || n->kind == SUI_WINUI_NODE_BUTTON)) {
      for (uint32_t cid : n->children) {
        auto *c = host->FindNode(cid);
        if (!c || c->non_sizing_layer) continue;
        if (c->kind == SUI_WINUI_NODE_SPACER &&
            (n->kind == SUI_WINUI_NODE_HSTACK || n->kind == SUI_WINUI_NODE_ZSTACK)) continue;
        if (NodeWantsFillHeight(host, c, depth + 1)) {
          result = true;
          break;
        }
      }
    }
  }
  if (depth < 16) {
    n->fill_h_gen = host->fill_h_gen;
    n->cached_fill_h = result;
  }
  return result;
}

void UpdateVStackMaxWidthClamps(SuiWinUIHost *host, NodeRecord *parent, double grid_w) {
  if (!host || !parent || parent->kind != SUI_WINUI_NODE_VSTACK || parent->h_align == 1) return;
  auto grid = parent->control.try_as<muxc::Grid>();
  if (!grid) return;
  auto pad = grid.Padding();
  double inner_w = grid_w > 0.5 ? std::max(0.0, grid_w - pad.Left - pad.Right) : -1.0;
  for (uint32_t cid : parent->children) {
    auto *child = host->FindNode(cid);
    if (!child || child->has_explicit_width || !child->has_finite_max_width) continue;
    if (!NodeWantsFillWidth(host, child)) continue;
    if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
      auto m = fe.Margin();
      double target_w = child->max_width;
      if (inner_w > 0.5) {
        double avail = std::max(0.0, inner_w - m.Left - m.Right);
        if (avail > 0.5) target_w = std::min(avail, child->max_width);
      }
      fe.Width(target_w);
      fe.HorizontalAlignment(MapHAlign(parent->h_align, false));
    }
  }
}

bool HasWideScript(const char *utf8) {
  if (!utf8) return false;
  const unsigned char *p = reinterpret_cast<const unsigned char *>(utf8);
  while (*p) {
    unsigned char c = *p;
    uint32_t cp = 0;
    if (c < 0x80) {
      cp = c;
      p += 1;
    } else if ((c & 0xE0) == 0xC0 && p[1]) {
      cp = ((c & 0x1Fu) << 6) | (p[1] & 0x3Fu);
      p += 2;
    } else if ((c & 0xF0) == 0xE0 && p[1] && p[2]) {
      cp = ((c & 0x0Fu) << 12) | ((p[1] & 0x3Fu) << 6) | (p[2] & 0x3Fu);
      p += 3;
    } else if ((c & 0xF8) == 0xF0 && p[1] && p[2] && p[3]) {
      cp = ((c & 0x07u) << 18) | ((p[1] & 0x3Fu) << 12) | ((p[2] & 0x3Fu) << 6) | (p[3] & 0x3Fu);
      p += 4;
    } else {
      p += 1;
      continue;
    }
    if (cp > 0x2E80) return true;
  }
  return false;
}

void SyncTextBlockHeight(NodeRecord *node) {
  if (!node || node->kind != SUI_WINUI_NODE_TEXT) return;
  auto outer_fe = node->Outer().try_as<mux::FrameworkElement>();
  if (!outer_fe) return;
  if (node->requested_height >= 0.0 && !node->is_clipped) {
    const double fs = (node->font_size > 0.5) ? node->font_size : 13.0;
    const double min_line_h = std::ceil(fs * (node->text_has_wide_script ? 1.52 : 1.36));
    if (node->requested_height - node->pad_v < min_line_h) {
      outer_fe.Height(std::numeric_limits<double>::quiet_NaN());
      outer_fe.MinHeight(std::max(node->requested_min_height, node->requested_height));
      node->has_explicit_height = false;
      return;
    }
  }
  const bool has_h = (node->requested_height >= 0.0);
  outer_fe.Height(has_h ? node->requested_height : std::numeric_limits<double>::quiet_NaN());
  outer_fe.MinHeight(node->requested_min_height);
  node->has_explicit_height = has_h;
}

void SyncVirtualSlotChildLayout(SuiWinUIHost *host, NodeRecord *row_node) {
  if (!host || !row_node || row_node->virtual_list_id == 0) return;
  auto fe = row_node->Outer().try_as<mux::FrameworkElement>();
  if (!fe) return;
  int32_t list_axis = 1;
  auto vit = host->virtual_lists.find(row_node->virtual_list_id);
  if (vit != host->virtual_lists.end()) {
    list_axis = vit->second->axis;
  }
  if (!row_node->has_explicit_width && NodeWantsFillWidth(host, row_node)) {
    fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  } else if (row_node->kind == SUI_WINUI_NODE_BUTTON) {
    fe.HorizontalAlignment(mux::HorizontalAlignment::Left);
  }
  if (list_axis == 0 && !row_node->has_explicit_height && NodeWantsFillHeight(host, row_node)) {
    fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
  }
}

/// Synchronizes a parent container's Grid tracks and children's alignment to match
/// SwiftUI VStack / HStack / ZStack / Grid / ScrollView / Container layout semantics.
void SyncParentLayout(SuiWinUIHost *host, NodeRecord *parent) {
  if (!host || !parent) return;

  if (parent->kind == SUI_WINUI_NODE_VSTACK || parent->kind == SUI_WINUI_NODE_HSTACK) {
    auto grid = parent->control.try_as<muxc::Grid>();
    if (!grid) return;
    const bool vertical = (parent->kind == SUI_WINUI_NODE_VSTACK);
    if (vertical) {
      auto rows = grid.RowDefinitions();
      const uint32_t child_count = static_cast<uint32_t>(parent->children.size());
      const bool reuse_rows = (rows.Size() == child_count);
      if (!reuse_rows) {
        rows.Clear();
      }
      bool needs_clamp_listener = false;
      bool has_unbounded_non_spacer_star = false;
      for (uint32_t i = 0; i < child_count; ++i) {
        auto *child = host->FindNode(parent->children[i]);
        if (child && child->kind != SUI_WINUI_NODE_SPACER &&
            !child->has_finite_max_height && NodeWantsFillHeight(host, child)) {
          has_unbounded_non_spacer_star = true;
          break;
        }
      }
      for (uint32_t i = 0; i < child_count; ++i) {
        auto *child = host->FindNode(parent->children[i]);
        bool star = child && NodeWantsFillHeight(host, child);
        if (star && has_unbounded_non_spacer_star && child->kind == SUI_WINUI_NODE_SPACER) {
          star = false;
        }
        const auto target_len = star
            ? mux::GridLengthHelper::FromValueAndType(1.0, mux::GridUnitType::Star)
            : mux::GridLengthHelper::Auto();
        if (reuse_rows) {
          rows.GetAt(i).Height(target_len);
        } else {
          muxc::RowDefinition rd;
          rd.Height(target_len);
          rows.Append(rd);
        }
        if (child) {
          if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
            muxc::Grid::SetRow(fe, static_cast<int32_t>(i));
            muxc::Grid::SetColumn(fe, 0);
            const bool stretch_h = NodeWantsFillWidth(host, child);
            if (stretch_h && !child->has_explicit_width && child->has_finite_max_width && parent->h_align != 1) {
              // XAML centers `HorizontalAlignment=Stretch` when clamped by finite `MaxWidth`.
              // Align left/right explicitly and size to `min(available, max_width)`.
              fe.HorizontalAlignment(MapHAlign(parent->h_align, false));
              needs_clamp_listener = true;
            } else {
              fe.HorizontalAlignment(MapHAlign(parent->h_align, stretch_h));
            }
            fe.VerticalAlignment(star ? mux::VerticalAlignment::Stretch : mux::VerticalAlignment::Top);
          }
        }
      }
      if (needs_clamp_listener) {
        if (!parent->has_vstack_clamp_wired) {
          parent->has_vstack_clamp_wired = true;
          uint32_t pid = parent->id;
          auto alive = host->alive;
          grid.SizeChanged([host, alive, pid](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
            if (!alive || !*alive) return;
            if (auto *p = host->FindNode(pid)) {
              UpdateVStackMaxWidthClamps(host, p, e.NewSize().Width);
            }
          });
        }
        UpdateVStackMaxWidthClamps(host, parent, grid.ActualWidth());
      }
    } else {
      auto cols = grid.ColumnDefinitions();
      const uint32_t child_count = static_cast<uint32_t>(parent->children.size());
      const bool reuse_cols = (cols.Size() == child_count);
      if (!reuse_cols) {
        cols.Clear();
      }
      bool any_explicit_star = false;
      bool has_unbounded_non_spacer_star = false;
      for (uint32_t i = 0; i < child_count; ++i) {
        auto *child = host->FindNode(parent->children[i]);
        if (child && NodeWantsFillWidth(host, child)) {
          any_explicit_star = true;
          if (child->kind != SUI_WINUI_NODE_SPACER && !child->has_finite_max_width) {
            has_unbounded_non_spacer_star = true;
          }
        }
      }
      auto *grandparent = parent->parent_id ? host->FindNode(parent->parent_id) : nullptr;
      const bool inside_button = (grandparent && grandparent->kind == SUI_WINUI_NODE_BUTTON);
      for (uint32_t i = 0; i < child_count; ++i) {
        auto *child = host->FindNode(parent->children[i]);
        bool star = child && NodeWantsFillWidth(host, child);
        if (star && has_unbounded_non_spacer_star && child->kind == SUI_WINUI_NODE_SPACER) {
          star = false;
        }
        if (!star && !any_explicit_star && !inside_button && child &&
            !child->has_explicit_width && i + 1 == child_count &&
            child_count >= 2 &&
            (child->kind == SUI_WINUI_NODE_VSTACK ||
             (child->kind == SUI_WINUI_NODE_TEXT && child->text_line_limit > 0 && !child->text_fixed_width))) {
          star = true;
        }
        const auto target_len = star
            ? mux::GridLengthHelper::FromValueAndType(1.0, mux::GridUnitType::Star)
            : mux::GridLengthHelper::Auto();
        const double target_max_w =
            (star && child && !child->has_explicit_width && child->has_finite_max_width)
                ? child->max_width
                : std::numeric_limits<double>::infinity();
        if (reuse_cols) {
          auto cd = cols.GetAt(i);
          cd.Width(target_len);
          cd.MaxWidth(target_max_w);
        } else {
          muxc::ColumnDefinition cd;
          cd.Width(target_len);
          if (std::isfinite(target_max_w)) {
            cd.MaxWidth(target_max_w);
          }
          cols.Append(cd);
        }
        if (child) {
          if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
            muxc::Grid::SetColumn(fe, static_cast<int32_t>(i));
            muxc::Grid::SetRow(fe, 0);
            const bool stretch_v = NodeWantsFillHeight(host, child);
            fe.VerticalAlignment(MapVAlign(parent->v_align, stretch_v));
            fe.HorizontalAlignment(star ? mux::HorizontalAlignment::Stretch : mux::HorizontalAlignment::Left);
          }
        }
      }
    }
    return;
  }

  if (parent->kind == SUI_WINUI_NODE_GRID) {
    auto grid = parent->control.try_as<muxc::Grid>();
    if (!grid) return;
    int32_t max_row = -1;
    int32_t max_col = -1;
    for (uint32_t cid : parent->children) {
      if (auto *child = host->FindNode(cid)) {
        if (child->grid_row > max_row) max_row = child->grid_row;
        int32_t end_col = child->grid_col + std::max<int32_t>(1, child->grid_col_span) - 1;
        if (end_col > max_col) max_col = end_col;
      }
    }
    grid.RowDefinitions().Clear();
    for (int32_t r = 0; r <= max_row; ++r) {
      muxc::RowDefinition rd;
      rd.Height(mux::GridLengthHelper::Auto());
      grid.RowDefinitions().Append(rd);
    }
    grid.ColumnDefinitions().Clear();
    for (int32_t c = 0; c <= max_col; ++c) {
      muxc::ColumnDefinition cd;
      cd.Width(mux::GridLengthHelper::Auto());
      grid.ColumnDefinitions().Append(cd);
    }
    for (uint32_t cid : parent->children) {
      if (auto *child = host->FindNode(cid)) {
        if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
          int32_t r = std::max<int32_t>(0, child->grid_row);
          int32_t c = std::max<int32_t>(0, child->grid_col);
          int32_t span = std::max<int32_t>(1, child->grid_col_span);
          muxc::Grid::SetRow(fe, r);
          muxc::Grid::SetColumn(fe, c);
          muxc::Grid::SetColumnSpan(fe, span);
          const bool sh = NodeWantsFillWidth(host, child) || span > 1;
          const bool sv = NodeWantsFillHeight(host, child);
          const int32_t cell_h_align =
              (child->grid_col_align >= 0) ? child->grid_col_align : parent->h_align;
          fe.HorizontalAlignment(MapHAlign(cell_h_align, sh));
          fe.VerticalAlignment(MapVAlign(parent->v_align, sv));
        }
      }
    }
    return;
  }

  if (parent->kind == SUI_WINUI_NODE_ZSTACK) {
    for (uint32_t cid : parent->children) {
      if (auto *child = host->FindNode(cid)) {
        if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
          if (child->popup_anchor_id != 0) {
            fe.HorizontalAlignment(mux::HorizontalAlignment::Left);
            fe.VerticalAlignment(mux::VerticalAlignment::Top);
            continue;
          }
          const bool sh = NodeWantsFillWidth(host, child);
          const bool sv = NodeWantsFillHeight(host, child);
          fe.HorizontalAlignment(MapHAlign(parent->h_align, sh));
          fe.VerticalAlignment(MapVAlign(parent->v_align, sv));
        }
      }
    }
    return;
  }

  if (parent->kind == SUI_WINUI_NODE_SCROLL_VIEW) {
    for (uint32_t cid : parent->children) {
      if (auto *child = host->FindNode(cid)) {
        if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
          const bool horiz = (parent->scroll_axes & 1) != 0;
          const bool vert = (parent->scroll_axes & 2) != 0;
          fe.HorizontalAlignment(horiz ? mux::HorizontalAlignment::Left : mux::HorizontalAlignment::Stretch);
          fe.VerticalAlignment(vert ? mux::VerticalAlignment::Top : mux::VerticalAlignment::Stretch);
        }
      }
    }
    return;
  }

  if (parent->kind == SUI_WINUI_NODE_CONTAINER) {
    for (uint32_t cid : parent->children) {
      if (auto *child = host->FindNode(cid)) {
        if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
          const bool sh = NodeWantsFillWidth(host, child);
          const bool sv = NodeWantsFillHeight(host, child);
          fe.HorizontalAlignment(MapHAlign(parent->h_align, sh));
          fe.VerticalAlignment(MapVAlign(parent->v_align, sv));
        }
      }
    }
  }
}

void MarkLayoutDirty(SuiWinUIHost *host, NodeRecord *start, bool include_ancestors = true) {
  if (!host || !start) return;
  if (!start->parent_id && !IsLayoutContainerKind(start->kind) && start->virtual_list_id == 0) {
    return;
  }
  NodeRecord *cur = start;
  const int max_steps = include_ancestors ? 17 : 1;
  const uint64_t gen = host->layout_batch_gen;
  for (int step = 0; step < max_steps && cur; ++step) {
    if ((IsLayoutContainerKind(cur->kind) || cur->virtual_list_id != 0) && !cur->layout_dirty) {
      cur->layout_dirty = true;
      host->dirty_layout_nodes.push_back(cur->id);
    }
    if (include_ancestors) {
      if (cur->layout_prop_gen == gen) break;
      cur->layout_prop_gen = gen;
    }
    cur = cur->parent_id ? host->FindNode(cur->parent_id) : nullptr;
  }
}

void FlushDirtyLayouts(SuiWinUIHost *host) {
  if (!host || host->dirty_layout_nodes.empty()) return;
  std::vector<uint32_t> pending;
  pending.swap(host->dirty_layout_nodes);
  host->layout_batch_gen++;
  host->fill_w_gen++;
  host->fill_h_gen++;
  for (uint32_t id : pending) {
    if (auto *node = host->FindNode(id)) {
      node->layout_dirty = false;
      SyncParentLayout(host, node);
      if (node->virtual_list_id != 0) {
        SyncVirtualSlotChildLayout(host, node);
      }
    }
  }
}

void DetachFromParentVisual(mux::UIElement const &element) {
  if (!element) return;
  auto fe = element.try_as<mux::FrameworkElement>();
  if (!fe) return;
  auto parent = fe.Parent();
  if (!parent) return;
  if (auto panel = parent.try_as<muxc::Panel>()) {
    uint32_t idx = 0;
    if (panel.Children().IndexOf(element, idx)) {
      panel.Children().RemoveAt(idx);
    }
  } else if (auto border = parent.try_as<muxc::Border>()) {
    if (border.Child() == element) border.Child(nullptr);
  } else if (auto cc = parent.try_as<muxc::ContentControl>()) {
    if (cc.Content() == element) cc.Content(nullptr);
  }
}

void TransferOuterLayoutProps(mux::UIElement const &from_el, mux::UIElement const &to_el) {
  auto from_fe = from_el.try_as<mux::FrameworkElement>();
  auto to_fe = to_el.try_as<mux::FrameworkElement>();
  if (!from_fe || !to_fe) return;
  to_fe.HorizontalAlignment(from_fe.HorizontalAlignment());
  to_fe.VerticalAlignment(from_fe.VerticalAlignment());
  to_fe.Width(from_fe.Width());
  to_fe.Height(from_fe.Height());
  to_fe.MinWidth(from_fe.MinWidth());
  to_fe.MinHeight(from_fe.MinHeight());
  to_fe.MaxWidth(from_fe.MaxWidth());
  to_fe.MaxHeight(from_fe.MaxHeight());
  to_fe.Margin(from_fe.Margin());
  to_fe.Opacity(from_fe.Opacity());
  to_fe.Visibility(from_fe.Visibility());
  to_fe.IsHitTestVisible(from_fe.IsHitTestVisible());
  if (auto rt = from_fe.RenderTransform()) {
    to_fe.RenderTransformOrigin(from_fe.RenderTransformOrigin());
    to_fe.RenderTransform(rt);
    from_fe.RenderTransform(nullptr);
  }
  const double nan = std::numeric_limits<double>::quiet_NaN();
  from_fe.Width(nan);
  from_fe.Height(nan);
  from_fe.MinWidth(0.0);
  from_fe.MinHeight(0.0);
  from_fe.MaxWidth(std::numeric_limits<double>::infinity());
  from_fe.MaxHeight(std::numeric_limits<double>::infinity());
  from_fe.Margin(mux::ThicknessHelper::FromUniformLength(0.0));
  from_fe.Opacity(1.0);
  from_fe.Visibility(mux::Visibility::Visible);
  from_fe.IsHitTestVisible(true);
}

void ReplaceInParentVisual(
    SuiWinUIHost *host,
    NodeRecord *node,
    mux::UIElement const &old_el,
    mux::UIElement const &new_el) {
  if (auto old_fe = old_el.try_as<mux::FrameworkElement>()) {
    auto parent = old_fe.Parent();
    if (auto panel = parent.try_as<muxc::Panel>()) {
      uint32_t idx = 0;
      if (panel.Children().IndexOf(old_el, idx)) {
        int32_t row = muxc::Grid::GetRow(old_fe);
        int32_t col = muxc::Grid::GetColumn(old_fe);
        int32_t col_span = muxc::Grid::GetColumnSpan(old_fe);
        panel.Children().RemoveAt(idx);
        if (auto new_fe = new_el.try_as<mux::FrameworkElement>()) {
          muxc::Grid::SetRow(new_fe, row);
          muxc::Grid::SetColumn(new_fe, col);
          if (col_span > 1) muxc::Grid::SetColumnSpan(new_fe, col_span);
        }
        panel.Children().InsertAt(idx, new_el);
        return;
      }
    } else if (auto border = parent.try_as<muxc::Border>()) {
      if (border.Child() == old_el) {
        border.Child(nullptr);
        border.Child(new_el);
        return;
      }
    } else if (auto cc = parent.try_as<muxc::ContentControl>()) {
      if (cc.Content() == old_el) {
        cc.Content(nullptr);
        cc.Content(new_el);
        return;
      }
    }
  }
  if (host && host->root_node_id == node->id && host->root_container) {
    uint32_t insert_at = host->focus_sink ? 1u : 0u;
    if (insert_at > host->root_container.Children().Size()) {
      insert_at = host->root_container.Children().Size();
    }
    host->root_container.Children().InsertAt(insert_at, new_el);
  }
}

void SyncInnerControlAlignment(NodeRecord *node) {
  if (!node || !node->chrome_border || !node->control) return;
  auto fe = node->control.try_as<mux::FrameworkElement>();
  if (!fe) return;
  if (node->kind == SUI_WINUI_NODE_VSTACK || node->kind == SUI_WINUI_NODE_HSTACK ||
      node->kind == SUI_WINUI_NODE_ZSTACK || node->kind == SUI_WINUI_NODE_GRID ||
      node->kind == SUI_WINUI_NODE_SCROLL_VIEW || node->kind == SUI_WINUI_NODE_VIRTUAL_LIST ||
      node->kind == SUI_WINUI_NODE_TEXT_FIELD || node->kind == SUI_WINUI_NODE_BUTTON ||
      node->kind == SUI_WINUI_NODE_SLIDER || node->kind == SUI_WINUI_NODE_PROGRESS) {
    fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
  } else {
    fe.HorizontalAlignment(MapHAlign(node->h_align, false));
    fe.VerticalAlignment(MapVAlign(node->v_align, false));
  }
}

void SwapNodeControl(SuiWinUIHost *host, NodeRecord *node, mux::UIElement const &new_ctrl) {
  if (!host || !node || !new_ctrl) return;
  auto old_ctrl = node->control;
  if (old_ctrl == new_ctrl) return;
  const bool is_outer = (!node->shadow_host && !node->alpha_mask_host && !node->chrome_border);
  if (is_outer && old_ctrl) {
    TransferOuterLayoutProps(old_ctrl, new_ctrl);
  }
  if (node->chrome_border) {
    node->chrome_border.Child(nullptr);
    node->chrome_border.Child(new_ctrl);
  } else if (old_ctrl) {
    ReplaceInParentVisual(host, node, old_ctrl, new_ctrl);
  }
  node->control = new_ctrl;
  SyncInnerControlAlignment(node);
}

void EnsureChromeBorder(SuiWinUIHost *host, NodeRecord *node) {
  if (node->chrome_border) return;
  if (node->control.try_as<muxc::Border>()) return;

  muxc::Border wrapper;
  auto inner = node->control;
  const bool was_outer = (!node->shadow_host && !node->alpha_mask_host);

  if (was_outer) {
    if (!node->has_applied_props && !node->is_attached_visual && node->parent_id == 0) {
      // Fresh unmounted control has default layout props and no parent visual;
      // skip 20+ redundant WinRT property transfers and parent lookups.
      wrapper.Child(inner);
    } else {
      TransferOuterLayoutProps(inner, wrapper);
      ReplaceInParentVisual(host, node, inner, wrapper);
      wrapper.Child(inner);
    }
  } else {
    wrapper.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    wrapper.VerticalAlignment(mux::VerticalAlignment::Stretch);
    ReplaceInParentVisual(host, node, inner, wrapper);
    wrapper.Child(inner);
  }
  if (node->has_comp_clip) {
    if (auto vis = muxh::ElementCompositionPreview::GetElementVisual(inner)) {
      vis.Clip(nullptr);
    }
    node->has_comp_clip = false;
    node->last_clip_w = -1.0f;
    node->last_clip_h = -1.0f;
    node->last_clip_r = -1.0f;
    node->has_clip_size_wired = false;
  }
  if (auto inner_grid = inner.try_as<muxc::Grid>()) {
    auto old_pad = inner_grid.Padding();
    if (old_pad.Left != 0.0 || old_pad.Top != 0.0 || old_pad.Right != 0.0 || old_pad.Bottom != 0.0) {
      wrapper.Padding(old_pad);
      inner_grid.Padding(mux::ThicknessHelper::FromUniformLength(0.0));
    }
  }
  node->has_capsule_size_wired = false;
  node->chrome_border = wrapper;
  SyncInnerControlAlignment(node);
}

void UpdateCompositionRoundedClip(NodeRecord *node, double w, double h) {
  if (!node) return;
  auto target_el = node->ClipTarget();
  if (!target_el) return;
  if (!node->is_clipped || (!node->is_capsule_radius && node->clip_radius <= 0.0)) {
    if (node->has_comp_clip) {
      if (auto visual = muxh::ElementCompositionPreview::GetElementVisual(target_el)) {
        visual.Clip(nullptr);
      }
      node->has_comp_clip = false;
      node->last_clip_w = -1.0f;
      node->last_clip_h = -1.0f;
      node->last_clip_r = -1.0f;
    }
    return;
  }
  if (w <= 0.5 || h <= 0.5) return;
  float fw = static_cast<float>(w);
  float fh = static_cast<float>(h);
  float r = node->is_capsule_radius
      ? std::min(fw, fh) * 0.5f
      : std::min(static_cast<float>(node->clip_radius), std::min(fw, fh) * 0.5f);
  if (node->has_comp_clip &&
      std::abs(node->last_clip_w - fw) < 0.25f &&
      std::abs(node->last_clip_h - fh) < 0.25f &&
      std::abs(node->last_clip_r - r) < 0.25f) {
    return;
  }
  auto visual = muxh::ElementCompositionPreview::GetElementVisual(target_el);
  if (!visual) return;
  try {
    auto compositor = visual.Compositor();
    if (!node->clip_geom) {
      node->clip_geom = compositor.CreateRoundedRectangleGeometry();
      node->comp_clip = compositor.CreateGeometricClip(node->clip_geom);
    }
    node->clip_geom.Size(wfn::float2{fw, fh});
    node->clip_geom.CornerRadius(wfn::float2{r, r});
    if (!node->has_comp_clip) {
      visual.Clip(node->comp_clip);
      node->has_comp_clip = true;
    }
    node->last_clip_w = fw;
    node->last_clip_h = fh;
    node->last_clip_r = r;
  } catch (...) {
  }
}

void ResetPooledFE(mux::UIElement const &el) {
  auto fe = el.try_as<mux::FrameworkElement>();
  if (!fe) return;
  const double nan = std::numeric_limits<double>::quiet_NaN();
  fe.Width(nan);
  fe.Height(nan);
  fe.MinWidth(0.0);
  fe.MinHeight(0.0);
  fe.MaxWidth(std::numeric_limits<double>::infinity());
  fe.MaxHeight(std::numeric_limits<double>::infinity());
  fe.Margin(mux::ThicknessHelper::FromUniformLength(0.0));
  fe.Opacity(1.0);
  fe.Visibility(mux::Visibility::Visible);
  fe.IsHitTestVisible(true);
  if (fe.RenderTransform()) {
    fe.RenderTransform(nullptr);
  }
}

void UpdateCompositionShadow(NodeRecord *node, double w, double h) {
  if (!node || !node->shadow_canvas) return;
  if (!node->has_shadow || node->shadow_radius <= 0.0 || ((node->shadow_argb >> 24) == 0)) {
    if (node->shadow_visual) {
      muxh::ElementCompositionPreview::SetElementChildVisual(node->shadow_canvas, nullptr);
      node->shadow_visual = nullptr;
    }
    return;
  }
  if (w <= 0.5 || h <= 0.5) return;
  try {
    auto host_visual = muxh::ElementCompositionPreview::GetElementVisual(node->shadow_canvas);
    if (!host_visual) return;
    auto compositor = host_visual.Compositor();
    float fw = static_cast<float>(w);
    float fh = static_cast<float>(h);
    float r = node->is_capsule_radius
        ? std::min(fw, fh) * 0.5f
        : std::min(static_cast<float>(std::max(0.0, node->clip_radius)), std::min(fw, fh) * 0.5f);

    if (!node->drop_shadow) {
      node->drop_shadow = compositor.CreateDropShadow();
    }
    node->drop_shadow.Color(ArgbToColor(node->shadow_argb));
    node->drop_shadow.Opacity(0.72f);
    node->drop_shadow.BlurRadius(
        static_cast<float>(std::min(72.0, std::max(1.0, node->shadow_radius * 2.25))));
    node->drop_shadow.Offset(wfn::float3{
        static_cast<float>(node->shadow_offset_x),
        static_cast<float>(node->shadow_offset_y),
        0.0f});

    if (r > 0.5f) {
      if (!node->shadow_mask_geom) {
        node->shadow_mask_geom = compositor.CreateRoundedRectangleGeometry();
        auto sprite_shape = compositor.CreateSpriteShape(node->shadow_mask_geom);
        sprite_shape.FillBrush(compositor.CreateColorBrush(wui::Colors::White()));
        node->shadow_mask_shape_visual = compositor.CreateShapeVisual();
        node->shadow_mask_shape_visual.Shapes().Append(sprite_shape);
        node->shadow_mask_surface = compositor.CreateVisualSurface();
        node->shadow_mask_surface.SourceVisual(node->shadow_mask_shape_visual);
        node->shadow_mask_brush = compositor.CreateSurfaceBrush(node->shadow_mask_surface);
        node->shadow_mask_brush.Stretch(muic::CompositionStretch::None);
      }
      node->shadow_mask_geom.Size(wfn::float2{fw, fh});
      node->shadow_mask_geom.CornerRadius(wfn::float2{r, r});
      node->shadow_mask_shape_visual.Size(wfn::float2{fw, fh});
      node->shadow_mask_surface.SourceSize(wfn::float2{fw, fh});
      node->drop_shadow.Mask(node->shadow_mask_brush);
    } else {
      node->drop_shadow.Mask(nullptr);
    }

    if (!node->shadow_visual) {
      node->shadow_visual = compositor.CreateSpriteVisual();
      node->shadow_visual.Shadow(node->drop_shadow);
    }
    node->shadow_visual.Size(wfn::float2{fw, fh});
    muxh::ElementCompositionPreview::SetElementChildVisual(node->shadow_canvas, node->shadow_visual);
  } catch (...) {
  }
}

void EnsureShadowHost(SuiWinUIHost *host, NodeRecord *node) {
  if (node->shadow_host) return;
  auto current_outer = node->Outer();
  if (!current_outer) return;

  muxc::Grid grid;
  muxc::Border canvas;
  canvas.IsHitTestVisible(false);
  canvas.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  canvas.VerticalAlignment(mux::VerticalAlignment::Stretch);

  TransferOuterLayoutProps(current_outer, grid);
  ReplaceInParentVisual(host, node, current_outer, grid);
  if (auto inner_fe = current_outer.try_as<mux::FrameworkElement>()) {
    inner_fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    inner_fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
  }
  grid.Children().Append(canvas);
  grid.Children().Append(current_outer);

  node->shadow_canvas = canvas;
  node->shadow_host = grid;
  if (!node->has_shadow_size_wired) {
    node->has_shadow_size_wired = true;
    uint32_t nid = node->id;
    auto alive = host->alive;
    canvas.SizeChanged([host, alive, nid](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
      if (!alive || !*alive) return;
      if (auto *n = host->FindNode(nid)) {
        UpdateCompositionShadow(n, e.NewSize().Width, e.NewSize().Height);
      }
    });
  }
}

void UpdateAlphaMask(NodeRecord *node, double w, double h) {
  if (!node || !node->alpha_mask_host || !node->alpha_mask_source_clip || !node->alpha_mask_overlay) {
    return;
  }
  try {
    auto src_clip_vis =
        muxh::ElementCompositionPreview::GetElementVisual(node->alpha_mask_source_clip);
    auto body_el = node->BodyInsideMask();
    if (!src_clip_vis || !body_el) return;

    if (!node->has_alpha_mask || node->alpha_mask_colors.size() < 2) {
      src_clip_vis.Clip(nullptr);
      muxh::ElementCompositionPreview::SetElementChildVisual(node->alpha_mask_overlay, nullptr);
      return;
    }
    if (w <= 0.5 || h <= 0.5) return;

    auto compositor = src_clip_vis.Compositor();
    float fw = static_cast<float>(w);
    float fh = static_cast<float>(h);

    auto zero_rect = compositor.CreateRectangleGeometry();
    zero_rect.Size(wfn::float2{0.0f, 0.0f});
    src_clip_vis.Clip(compositor.CreateGeometricClip(zero_rect));

    auto body_vis = muxh::ElementCompositionPreview::GetElementVisual(body_el);
    if (!node->alpha_mask_surface) {
      node->alpha_mask_surface = compositor.CreateVisualSurface();
    }
    node->alpha_mask_surface.SourceVisual(body_vis);
    node->alpha_mask_surface.SourceSize(wfn::float2{fw, fh});

    auto src_brush = compositor.CreateSurfaceBrush(node->alpha_mask_surface);
    src_brush.Stretch(muic::CompositionStretch::None);

    auto grad = compositor.CreateLinearGradientBrush();
    grad.MappingMode(muic::CompositionMappingMode::Relative);
    grad.StartPoint(wfn::float2{
        static_cast<float>(node->alpha_mask_sx), static_cast<float>(node->alpha_mask_sy)});
    grad.EndPoint(wfn::float2{
        static_cast<float>(node->alpha_mask_ex), static_cast<float>(node->alpha_mask_ey)});
    const size_t n = node->alpha_mask_colors.size();
    for (size_t i = 0; i < n; ++i) {
      float loc = (i < node->alpha_mask_locs.size())
          ? static_cast<float>(node->alpha_mask_locs[i])
          : (n > 1 ? static_cast<float>(i) / static_cast<float>(n - 1) : 0.0f);
      grad.ColorStops().Append(
          compositor.CreateColorGradientStop(loc, ArgbToColor(node->alpha_mask_colors[i])));
    }
    node->alpha_mask_grad = grad;

    if (!node->alpha_mask_brush) {
      node->alpha_mask_brush = compositor.CreateMaskBrush();
    }
    node->alpha_mask_brush.Source(src_brush);
    node->alpha_mask_brush.Mask(grad);

    if (!node->alpha_mask_sprite) {
      node->alpha_mask_sprite = compositor.CreateSpriteVisual();
    }
    node->alpha_mask_sprite.Size(wfn::float2{fw, fh});
    node->alpha_mask_sprite.Brush(node->alpha_mask_brush);
    muxh::ElementCompositionPreview::SetElementChildVisual(
        node->alpha_mask_overlay, node->alpha_mask_sprite);
  } catch (...) {
  }
}

void EnsureAlphaMaskHost(SuiWinUIHost *host, NodeRecord *node) {
  if (node->alpha_mask_host) return;
  auto body_el = node->BodyInsideMask();
  if (!body_el) return;

  muxc::Grid grid;
  muxc::Border src_clip;
  src_clip.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  src_clip.VerticalAlignment(mux::VerticalAlignment::Stretch);

  muxc::Border overlay;
  overlay.IsHitTestVisible(false);
  overlay.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  overlay.VerticalAlignment(mux::VerticalAlignment::Stretch);

  const bool was_outer = !node->shadow_host;
  if (was_outer) {
    TransferOuterLayoutProps(body_el, grid);
  } else {
    grid.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    grid.VerticalAlignment(mux::VerticalAlignment::Stretch);
  }
  ReplaceInParentVisual(host, node, body_el, grid);
  if (auto body_fe = body_el.try_as<mux::FrameworkElement>()) {
    body_fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    body_fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
  }
  src_clip.Child(body_el);
  grid.Children().Append(src_clip);
  grid.Children().Append(overlay);

  node->alpha_mask_source_clip = src_clip;
  node->alpha_mask_overlay = overlay;
  node->alpha_mask_host = grid;
  if (!node->has_alpha_mask_size_wired) {
    node->has_alpha_mask_size_wired = true;
    uint32_t nid = node->id;
    auto alive = host->alive;
    overlay.SizeChanged([host, alive, nid](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
      if (!alive || !*alive) return;
      if (auto *n = host->FindNode(nid)) {
        UpdateAlphaMask(n, e.NewSize().Width, e.NewSize().Height);
      }
    });
  }
}

void ScheduleScrollGeometryReport(SuiWinUIHost *host, uint32_t id, NodeRecord *node) {
  if (!host || !node || !node->has_scroll_geo_handler || !host->callbacks.on_scroll_geometry_changed) {
    return;
  }
  if (node->scroll_geo_dispatch_pending) return;
  node->scroll_geo_dispatch_pending = true;
  auto dq = muid::DispatcherQueue::GetForCurrentThread();
  if (!dq) {
    node->scroll_geo_dispatch_pending = false;
    return;
  }
  auto alive = host->alive;
  dq.TryEnqueue([host, alive, id]() {
    if (!alive || !*alive) return;
    auto *n = host->FindNode(id);
    if (!n) return;
    n->scroll_geo_dispatch_pending = false;
    if (!n->has_scroll_geo_handler || !host->callbacks.on_scroll_geometry_changed) return;
    auto sv = n->control.try_as<muxc::ScrollViewer>();
    if (!sv) return;
    double ox = sv.HorizontalOffset();
    double oy = sv.VerticalOffset();
    double cw = sv.ExtentWidth();
    double ch = sv.ExtentHeight();
    double vw = sv.ViewportWidth();
    double vh = sv.ViewportHeight();
    if (vw <= 0.5 || vh <= 0.5) return;
    if (std::abs(ox - n->last_scroll_ox) < 0.5 &&
        std::abs(oy - n->last_scroll_oy) < 0.5 &&
        std::abs(cw - n->last_scroll_cw) < 0.5 &&
        std::abs(ch - n->last_scroll_ch) < 0.5 &&
        std::abs(vw - n->last_scroll_vw) < 0.5 &&
        std::abs(vh - n->last_scroll_vh) < 0.5) {
      return;
    }
    n->last_scroll_ox = ox;
    n->last_scroll_oy = oy;
    n->last_scroll_cw = cw;
    n->last_scroll_ch = ch;
    n->last_scroll_vw = vw;
    n->last_scroll_vh = vh;
    host->callbacks.on_scroll_geometry_changed(host->context, id, ox, oy, cw, ch, vw, vh);
  });
}

muxm::SolidColorBrush GetTransparentBrush(SuiWinUIHost *host) {
  if (host) {
    if (!host->transparent_brush) {
      host->transparent_brush = muxm::SolidColorBrush(wui::Colors::Transparent());
    }
    return host->transparent_brush;
  }
  return muxm::SolidColorBrush(wui::Colors::Transparent());
}

muxm::SolidColorBrush GetSolidBrush(SuiWinUIHost *host, uint32_t argb) {
  if ((argb >> 24) == 0) return GetTransparentBrush(host);
  if (host) {
    auto it = host->brush_cache.find(argb);
    if (it != host->brush_cache.end() && it->second) {
      return it->second;
    }
    if (host->brush_cache.size() >= 256) {
      host->brush_cache.clear();
    }
    auto brush = muxm::SolidColorBrush(ArgbToColor(argb));
    host->brush_cache.emplace(argb, brush);
    return brush;
  }
  return ArgbToBrush(argb);
}

muxm::FontFamily GetFontFamily(SuiWinUIHost *host, const char *family) {
  if (host && family && *family) {
    std::string key(family);
    auto it = host->font_family_cache.find(key);
    if (it != host->font_family_cache.end() && it->second) {
      return it->second;
    }
    if (host->font_family_cache.size() >= 32) {
      host->font_family_cache.clear();
    }
    muxm::FontFamily ff(Utf8ToHString(family));
    host->font_family_cache.emplace(std::move(key), ff);
    return ff;
  }
  return muxm::FontFamily(Utf8ToHString(family));
}

void UpdateCustomTextFieldChrome(SuiWinUIHost *host, NodeRecord *node) {
  if (!host || !node || node->kind != SUI_WINUI_NODE_TEXT_FIELD) return;
  try {
    const uint32_t sel_argb = host->is_dark ? 0xFF0A84FFu : 0xFF007AFFu;
    if (node->tf_cache.sel_argb != sel_argb) {
      node->tf_cache.sel_argb = sel_argb;
      if (auto tb = node->control.try_as<muxc::TextBox>()) {
        tb.SelectionHighlightColor(GetSolidBrush(host, sel_argb));
      } else if (auto pb = node->control.try_as<muxc::PasswordBox>()) {
        pb.SelectionHighlightColor(GetSolidBrush(host, sel_argb));
      }
    }

    if (!node->is_plain_text_field) {
      EnsureChromeBorder(host, node);
      auto border = node->chrome_border;
      if (!border) return;

      if (!node->tf_has_explicit_bg) {
        uint32_t bg_argb = 0;
        if (!node->tf_is_enabled) {
          bg_argb = host->is_dark ? 0x08FFFFFFu : 0xFFF5F5F7u;
        } else if (host->is_dark) {
          bg_argb = (node->tf_is_focused || node->tf_is_hovered) ? 0x15FFFFFFu : 0x0FFFFFFFu;
        } else {
          bg_argb = 0xFFFFFFFFu;
        }
        border.Background(GetSolidBrush(host, bg_argb));
      }

      if (!node->tf_has_explicit_radius) {
        border.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(6.0));
      }

      // Keep BorderThickness and Padding layout-invariant across hover/focus states so
      // WinUI UseLayoutRounding never shifts input height or text position at any DPI.
      if (!node->tf_has_explicit_border) {
        uint32_t border_argb = 0;
        if (!node->tf_is_enabled) {
          border_argb = host->is_dark ? 0x14FFFFFFu : 0x14000000u;
        } else if (node->tf_is_focused) {
          border_argb = host->is_dark ? 0xFF0A84FFu : 0xFF007AFFu;
        } else if (node->tf_is_hovered) {
          border_argb = host->is_dark ? 0x38FFFFFFu : 0x36000000u;
        } else {
          border_argb = host->is_dark ? 0x22FFFFFFu : 0x22000000u;
        }
        border.BorderBrush(GetSolidBrush(host, border_argb));
        border.BorderThickness(mux::ThicknessHelper::FromUniformLength(1.0));
      }

      if (!node->tf_has_explicit_padding) {
        const double h_pad = node->tf_is_multiline ? 8.0 : 7.0;
        const double v_pad = node->tf_is_multiline ? 5.0 : 2.0;
        border.Padding(mux::ThicknessHelper::FromLengths(h_pad, v_pad, h_pad, v_pad));
      }

      if (!node->tf_has_explicit_min_height) {
        border.MinHeight(node->tf_is_multiline ? 0.0 : 24.0);
      }
    } else if (node->chrome_border) {
      auto border = node->chrome_border;
      if (!node->tf_has_explicit_bg) {
        border.Background(nullptr);
      }
      if (!node->tf_has_explicit_border) {
        border.BorderBrush(nullptr);
        border.BorderThickness(mux::ThicknessHelper::FromUniformLength(0.0));
      }
      if (!node->tf_has_explicit_radius) {
        border.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(0.0));
      }
      if (!node->tf_has_explicit_padding) {
        border.Padding(mux::ThicknessHelper::FromUniformLength(0.0));
      }
      if (!node->tf_has_explicit_min_height) {
        border.MinHeight(0.0);
      }
    }
  } catch (...) {
  }
}

void ApplyHeadlessTextFieldStyle(
    SuiWinUIHost *host,
    NodeRecord *node,
    muxc::Control const &ctrl,
    bool multiline) {
  const bool is_pb = static_cast<bool>(ctrl.try_as<muxc::PasswordBox>());
  const int32_t want_kind = is_pb ? 3 : (multiline ? 2 : 1);
  if (node && node->tf_applied_template_kind == want_kind && node->tf_events_wired) {
    return;
  }
  auto transparent = GetTransparentBrush(host);
  auto zero_thick = mux::ThicknessHelper::FromUniformLength(0);
  ctrl.Background(transparent);
  ctrl.BorderBrush(transparent);
  ctrl.BorderThickness(zero_thick);
  ctrl.Padding(zero_thick);
  ctrl.MinWidth(0);
  ctrl.MinHeight(0);
  ctrl.VerticalContentAlignment(
      multiline ? mux::VerticalAlignment::Top : mux::VerticalAlignment::Center);
  ctrl.UseSystemFocusVisuals(false);
  ctrl.FocusVisualPrimaryThickness(zero_thick);
  ctrl.FocusVisualSecondaryThickness(zero_thick);
  try {
    if (auto tb = ctrl.try_as<muxc::TextBox>()) {
      tb.SelectionFlyout(nullptr);
      if (!node || node->tf_applied_template_kind != want_kind) {
        if (multiline) {
          if (host && !host->plain_multiline_textbox_template) {
            static const wchar_t *kPlainMultilineTextBoxTemplate =
                L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' "
                L"xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='TextBox'>"
                L"<Grid Background='Transparent'>"
                L"<ScrollViewer x:Name='ContentElement' IsTabStop='False' "
                L"HorizontalScrollMode='{TemplateBinding ScrollViewer.HorizontalScrollMode}' "
                L"HorizontalScrollBarVisibility='{TemplateBinding ScrollViewer.HorizontalScrollBarVisibility}' "
                L"VerticalScrollMode='{TemplateBinding ScrollViewer.VerticalScrollMode}' "
                L"VerticalScrollBarVisibility='{TemplateBinding ScrollViewer.VerticalScrollBarVisibility}' "
                L"IsHorizontalRailEnabled='{TemplateBinding ScrollViewer.IsHorizontalRailEnabled}' "
                L"IsVerticalRailEnabled='{TemplateBinding ScrollViewer.IsVerticalRailEnabled}' "
                L"IsDeferredScrollingEnabled='{TemplateBinding ScrollViewer.IsDeferredScrollingEnabled}' "
                L"Margin='0' Padding='0' HorizontalAlignment='Stretch' VerticalAlignment='Stretch' Foreground='{TemplateBinding Foreground}'/>"
                L"<TextBlock x:Name='PlaceholderTextContentPresenter' "
                L"Text='{TemplateBinding PlaceholderText}' "
                L"Foreground='{TemplateBinding Foreground}' "
                L"FontSize='{TemplateBinding FontSize}' FontWeight='{TemplateBinding FontWeight}' "
                L"FontFamily='{TemplateBinding FontFamily}' FontStyle='{TemplateBinding FontStyle}' "
                L"TextWrapping='Wrap' Margin='2,0,0,0' Padding='0' HorizontalAlignment='Left' TextAlignment='Left' VerticalAlignment='Top' IsHitTestVisible='False' Opacity='0.45'/>"
                L"</Grid></ControlTemplate>";
            host->plain_multiline_textbox_template =
                muxmk::XamlReader::Load(kPlainMultilineTextBoxTemplate).try_as<muxc::ControlTemplate>();
          }
          if (host && host->plain_multiline_textbox_template) {
            ctrl.Template(host->plain_multiline_textbox_template);
            if (node) node->tf_applied_template_kind = 2;
          }
        } else {
          if (host && !host->plain_textbox_template) {
            static const wchar_t *kPlainTextBoxTemplate =
                L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' "
                L"xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='TextBox'>"
                L"<Grid Background='Transparent'>"
                L"<ScrollViewer x:Name='ContentElement' IsTabStop='False' "
                L"HorizontalScrollMode='{TemplateBinding ScrollViewer.HorizontalScrollMode}' "
                L"HorizontalScrollBarVisibility='{TemplateBinding ScrollViewer.HorizontalScrollBarVisibility}' "
                L"VerticalScrollMode='{TemplateBinding ScrollViewer.VerticalScrollMode}' "
                L"VerticalScrollBarVisibility='{TemplateBinding ScrollViewer.VerticalScrollBarVisibility}' "
                L"IsHorizontalRailEnabled='{TemplateBinding ScrollViewer.IsHorizontalRailEnabled}' "
                L"IsVerticalRailEnabled='{TemplateBinding ScrollViewer.IsVerticalRailEnabled}' "
                L"IsDeferredScrollingEnabled='{TemplateBinding ScrollViewer.IsDeferredScrollingEnabled}' "
                L"Margin='0' Padding='0' HorizontalAlignment='Stretch' VerticalAlignment='Center' Foreground='{TemplateBinding Foreground}'/>"
                L"<TextBlock x:Name='PlaceholderTextContentPresenter' "
                L"Text='{TemplateBinding PlaceholderText}' "
                L"Foreground='{TemplateBinding Foreground}' "
                L"FontSize='{TemplateBinding FontSize}' FontWeight='{TemplateBinding FontWeight}' "
                L"FontFamily='{TemplateBinding FontFamily}' FontStyle='{TemplateBinding FontStyle}' "
                L"Margin='2,0,0,0' Padding='0' HorizontalAlignment='Left' TextAlignment='Left' VerticalAlignment='Center' IsHitTestVisible='False' Opacity='0.45'/>"
                L"</Grid></ControlTemplate>";
            host->plain_textbox_template =
                muxmk::XamlReader::Load(kPlainTextBoxTemplate).try_as<muxc::ControlTemplate>();
          }
          if (host && host->plain_textbox_template) {
            ctrl.Template(host->plain_textbox_template);
            if (node) node->tf_applied_template_kind = 1;
          }
        }
      }
    } else if (auto pb = ctrl.try_as<muxc::PasswordBox>()) {
      pb.SelectionFlyout(nullptr);
      if (!node || node->tf_applied_template_kind != 3) {
        if (host && !host->plain_passwordbox_template) {
          static const wchar_t *kPlainPasswordBoxTemplate =
              L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' "
              L"xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='PasswordBox'>"
              L"<Grid Background='Transparent'>"
              L"<ScrollViewer x:Name='ContentElement' IsTabStop='False' "
              L"HorizontalScrollMode='{TemplateBinding ScrollViewer.HorizontalScrollMode}' "
              L"HorizontalScrollBarVisibility='{TemplateBinding ScrollViewer.HorizontalScrollBarVisibility}' "
              L"VerticalScrollMode='{TemplateBinding ScrollViewer.VerticalScrollMode}' "
              L"VerticalScrollBarVisibility='{TemplateBinding ScrollViewer.VerticalScrollBarVisibility}' "
              L"IsHorizontalRailEnabled='{TemplateBinding ScrollViewer.IsHorizontalRailEnabled}' "
              L"IsVerticalRailEnabled='{TemplateBinding ScrollViewer.IsVerticalRailEnabled}' "
              L"IsDeferredScrollingEnabled='{TemplateBinding ScrollViewer.IsDeferredScrollingEnabled}' "
              L"Margin='0' Padding='0' HorizontalAlignment='Stretch' VerticalAlignment='Center' Foreground='{TemplateBinding Foreground}'/>"
              L"<TextBlock x:Name='PlaceholderTextContentPresenter' "
              L"Text='{TemplateBinding PlaceholderText}' "
              L"Foreground='{TemplateBinding Foreground}' "
              L"FontSize='{TemplateBinding FontSize}' FontWeight='{TemplateBinding FontWeight}' "
              L"FontFamily='{TemplateBinding FontFamily}' FontStyle='{TemplateBinding FontStyle}' "
              L"Margin='2,0,0,0' Padding='0' HorizontalAlignment='Left' TextAlignment='Left' VerticalAlignment='Center' IsHitTestVisible='False' Opacity='0.45'/>"
              L"</Grid></ControlTemplate>";
          host->plain_passwordbox_template =
              muxmk::XamlReader::Load(kPlainPasswordBoxTemplate).try_as<muxc::ControlTemplate>();
        }
        if (host && host->plain_passwordbox_template) {
          ctrl.Template(host->plain_passwordbox_template);
          if (node) node->tf_applied_template_kind = 3;
        }
      }
    }

    if (host && node && !node->tf_events_wired) {
      node->tf_events_wired = true;
      if (!node->id_slot) {
        node->id_slot = std::make_shared<uint32_t>(node->id);
      }
      auto id_slot = node->id_slot;
      auto alive = host->alive;
      ctrl.GotFocus([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
        if (!alive || !*alive) return;
        uint32_t id = *id_slot;
        if (!id) return;
        if (auto *n = host->FindNode(id)) {
          n->tf_is_focused = true;
          host->focused_input_node_id = id;
          UpdateCustomTextFieldChrome(host, n);
        }
      });
      ctrl.LostFocus([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
        if (!alive || !*alive) return;
        uint32_t id = *id_slot;
        if (!id) return;
        if (auto *n = host->FindNode(id)) {
          n->tf_is_focused = false;
          UpdateCustomTextFieldChrome(host, n);
        }
      });
      ctrl.PointerEntered([host, alive, id_slot](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &) {
        if (!alive || !*alive) return;
        uint32_t id = *id_slot;
        if (!id) return;
        if (auto *n = host->FindNode(id)) {
          n->tf_is_hovered = true;
          UpdateCustomTextFieldChrome(host, n);
        }
      });
      ctrl.PointerExited([host, alive, id_slot](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &) {
        if (!alive || !*alive) return;
        uint32_t id = *id_slot;
        if (!id) return;
        if (auto *n = host->FindNode(id)) {
          n->tf_is_hovered = false;
          UpdateCustomTextFieldChrome(host, n);
        }
      });
    }
  } catch (...) {
  }
}

void ApplyFlatButtonStyle(SuiWinUIHost *host, muxc::Button const &btn) {
  btn.Background(GetTransparentBrush(host));
  btn.BorderThickness(mux::ThicknessHelper::FromUniformLength(0));
  btn.Padding(mux::ThicknessHelper::FromUniformLength(0));
  btn.MinWidth(0);
  btn.MinHeight(0);
  btn.AllowFocusOnInteraction(false);
  btn.IsTabStop(false);
  btn.HorizontalContentAlignment(mux::HorizontalAlignment::Stretch);
  btn.VerticalContentAlignment(mux::VerticalAlignment::Stretch);
  try {
    if (host && !host->flat_button_template) {
      static const wchar_t *kFlatTemplate =
          L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Button'>"
          L"<Border Background='Transparent'>"
          L"<ContentPresenter Content='{TemplateBinding Content}' "
          L"HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' "
          L"VerticalAlignment='{TemplateBinding VerticalContentAlignment}'/>"
          L"</Border>"
          L"</ControlTemplate>";
      host->flat_button_template =
          muxmk::XamlReader::Load(kFlatTemplate).try_as<muxc::ControlTemplate>();
    }
    if (host && host->flat_button_template) {
      btn.Template(host->flat_button_template);
    }
  } catch (...) {
  }
}

void ApplyFlatToggleButtonStyle(SuiWinUIHost *host, muxc::Primitives::ToggleButton const &btn) {
  btn.Background(GetTransparentBrush(host));
  btn.BorderThickness(mux::ThicknessHelper::FromUniformLength(0));
  btn.Padding(mux::ThicknessHelper::FromUniformLength(0));
  btn.MinWidth(0);
  btn.MinHeight(0);
  btn.AllowFocusOnInteraction(false);
  btn.HorizontalContentAlignment(mux::HorizontalAlignment::Center);
  btn.VerticalContentAlignment(mux::VerticalAlignment::Center);
  try {
    if (host && !host->flat_toggle_button_template) {
      static const wchar_t *kFlatToggleTemplate =
          L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='ToggleButton'>"
          L"<Border Background='Transparent'>"
          L"<ContentPresenter Content='{TemplateBinding Content}' "
          L"HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' "
          L"VerticalAlignment='{TemplateBinding VerticalContentAlignment}'/>"
          L"</Border>"
          L"</ControlTemplate>";
      host->flat_toggle_button_template =
          muxmk::XamlReader::Load(kFlatToggleTemplate).try_as<muxc::ControlTemplate>();
    }
    if (host && host->flat_toggle_button_template) {
      btn.Template(host->flat_toggle_button_template);
    }
  } catch (...) {
  }
}

void UpdateMacSwitchVisual(SuiWinUIHost *host, NodeRecord *node) {
  if (!host || !node || !node->toggle_track || !node->toggle_thumb) return;
  const uint32_t on_argb = node->toggle_has_tint
      ? node->toggle_tint_argb
      : (host->is_dark ? 0xFF0A84FFu : 0xFF007AFFu);
  const uint32_t off_argb = host->is_dark ? 0x2EFFFFFFu : 0x24000000u;
  node->toggle_track.Background(GetSolidBrush(host, node->toggle_is_on ? on_argb : off_argb));
  node->toggle_track.Opacity(node->toggle_is_enabled ? 1.0 : 0.45);
  node->toggle_thumb.Margin(
      mux::ThicknessHelper::FromLengths(node->toggle_is_on ? 18.0 : 2.0, 0.0, 0.0, 0.0));
  node->toggle_thumb.BorderBrush(GetSolidBrush(host, host->is_dark ? 0x26000000u : 0x22000000u));
}

muxc::Primitives::ToggleButton CreateMacSwitch(SuiWinUIHost *host, NodeRecord *rec, uint32_t id) {
  if (host && !host->pool_switch.empty()) {
    auto pooled = std::move(host->pool_switch.back());
    host->pool_switch.pop_back();
    *pooled.id_slot = id;
    rec->id_slot = std::move(pooled.id_slot);
    rec->toggle_track = std::move(pooled.track);
    rec->toggle_thumb = std::move(pooled.thumb);
    rec->toggle_is_on = false;
    rec->toggle_is_enabled = true;
    rec->toggle_has_tint = false;
    UpdateMacSwitchVisual(host, rec);
    return pooled.btn;
  }

  muxc::Primitives::ToggleButton btn;
  ApplyFlatToggleButtonStyle(host, btn);

  muxc::Border track;
  track.Width(38.0);
  track.Height(22.0);
  track.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(11.0));
  track.BorderThickness(mux::ThicknessHelper::FromUniformLength(0.0));

  muxc::Border thumb;
  thumb.Width(18.0);
  thumb.Height(18.0);
  thumb.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(9.0));
  thumb.Background(GetSolidBrush(host, 0xFFFFFFFFu));
  thumb.BorderThickness(mux::ThicknessHelper::FromUniformLength(1.0));
  thumb.HorizontalAlignment(mux::HorizontalAlignment::Left);
  thumb.VerticalAlignment(mux::VerticalAlignment::Center);

  track.Child(thumb);
  btn.Content(track);

  auto id_slot = std::make_shared<uint32_t>(id);
  rec->id_slot = id_slot;
  rec->toggle_track = track;
  rec->toggle_thumb = thumb;
  rec->toggle_is_on = false;
  rec->toggle_is_enabled = true;
  UpdateMacSwitchVisual(host, rec);

  auto alive = host->alive;
  btn.Checked([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
    if (!alive || !*alive) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n) return;
    n->toggle_is_on = true;
    UpdateMacSwitchVisual(host, n);
    if (!n->updating_from_swift && host->callbacks.on_bool_changed) {
      host->callbacks.on_bool_changed(host->context, cur_id, 1);
    }
  });
  btn.Unchecked([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
    if (!alive || !*alive) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n) return;
    n->toggle_is_on = false;
    UpdateMacSwitchVisual(host, n);
    if (!n->updating_from_swift && host->callbacks.on_bool_changed) {
      host->callbacks.on_bool_changed(host->context, cur_id, 0);
    }
  });
  return btn;
}

void UpdateMacCheckBoxVisual(SuiWinUIHost *host, NodeRecord *node) {
  if (!host || !node || !node->toggle_track || !node->checkbox_mark) return;
  const uint32_t on_argb = node->toggle_has_tint
      ? node->toggle_tint_argb
      : (host->is_dark ? 0xFF0A84FFu : 0xFF007AFFu);
  if (node->toggle_is_on) {
    node->toggle_track.Background(GetSolidBrush(host, on_argb));
    node->toggle_track.BorderBrush(nullptr);
    node->toggle_track.BorderThickness(mux::ThicknessHelper::FromUniformLength(0.0));
    node->checkbox_mark.Visibility(mux::Visibility::Visible);
  } else {
    node->toggle_track.Background(GetSolidBrush(host, host->is_dark ? 0x1AFFFFFFu : 0x12000000u));
    node->toggle_track.BorderBrush(GetSolidBrush(host, host->is_dark ? 0x26FFFFFFu : 0x1E000000u));
    node->toggle_track.BorderThickness(mux::ThicknessHelper::FromUniformLength(1.0));
    node->checkbox_mark.Visibility(mux::Visibility::Collapsed);
  }
  node->toggle_track.Opacity(node->toggle_is_enabled ? 1.0 : 0.42);
}

muxc::Primitives::ToggleButton CreateMacCheckBox(SuiWinUIHost *host, NodeRecord *rec, uint32_t id) {
  if (host && !host->pool_checkbox.empty()) {
    auto pooled = std::move(host->pool_checkbox.back());
    host->pool_checkbox.pop_back();
    *pooled.id_slot = id;
    rec->id_slot = std::move(pooled.id_slot);
    rec->toggle_track = std::move(pooled.box);
    rec->checkbox_mark = std::move(pooled.mark);
    rec->toggle_is_on = false;
    rec->toggle_is_enabled = true;
    rec->toggle_has_tint = false;
    UpdateMacCheckBoxVisual(host, rec);
    return pooled.btn;
  }

  muxc::Primitives::ToggleButton btn;
  ApplyFlatToggleButtonStyle(host, btn);

  muxc::Border box;
  box.Width(15.0);
  box.Height(15.0);
  box.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(4.0));

  muxs::Path mark;
  mark.Width(13.0);
  mark.Height(13.0);
  mark.HorizontalAlignment(mux::HorizontalAlignment::Center);
  mark.VerticalAlignment(mux::VerticalAlignment::Center);
  mark.Stroke(GetSolidBrush(host, 0xFFFFFFFFu));
  mark.StrokeThickness(1.8);
  mark.StrokeStartLineCap(muxm::PenLineCap::Round);
  mark.StrokeEndLineCap(muxm::PenLineCap::Round);
  mark.StrokeLineJoin(muxm::PenLineJoin::Round);
  try {
    auto geom = muxmk::XamlBindingHelper::ConvertValue(
        winrt::xaml_typename<muxm::Geometry>(),
        winrt::box_value(L"M 2.3,6.8 L 5.2,9.7 L 10.6,3.4"))
        .try_as<muxm::Geometry>();
    if (geom) mark.Data(geom);
  } catch (...) {
  }

  box.Child(mark);
  btn.Content(box);

  auto id_slot = std::make_shared<uint32_t>(id);
  rec->id_slot = id_slot;
  rec->toggle_track = box;
  rec->checkbox_mark = mark;
  rec->toggle_is_on = false;
  rec->toggle_is_enabled = true;
  UpdateMacCheckBoxVisual(host, rec);

  auto alive = host->alive;
  btn.Checked([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
    if (!alive || !*alive) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n) return;
    n->toggle_is_on = true;
    UpdateMacCheckBoxVisual(host, n);
    if (!n->updating_from_swift && host->callbacks.on_bool_changed) {
      host->callbacks.on_bool_changed(host->context, cur_id, 1);
    }
  });
  btn.Unchecked([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
    if (!alive || !*alive) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n) return;
    n->toggle_is_on = false;
    UpdateMacCheckBoxVisual(host, n);
    if (!n->updating_from_swift && host->callbacks.on_bool_changed) {
      host->callbacks.on_bool_changed(host->context, cur_id, 0);
    }
  });
  return btn;
}

void UpdateMacSliderVisual(SuiWinUIHost *host, NodeRecord *node) {
  if (!host || !node) return;
  auto sl = node->control.try_as<muxc::Slider>();
  if (!sl) return;
  const uint32_t track_argb = host->is_dark ? 0x2CFFFFFFu : 0x1E000000u;
  const uint32_t fill_argb = node->toggle_is_enabled
      ? (node->toggle_has_tint ? node->toggle_tint_argb : (host->is_dark ? 0xFF0A84FFu : 0xFF007AFFu))
      : (host->is_dark ? 0x38FFFFFFu : 0x38000000u);
  sl.Background(GetSolidBrush(host, track_argb));
  sl.Foreground(GetSolidBrush(host, fill_argb));
  sl.Opacity(node->toggle_is_enabled ? 1.0 : 0.55);
}

void ApplyMacSliderStyle(SuiWinUIHost *host, NodeRecord *rec, muxc::Slider const &sl) {
  sl.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  sl.VerticalAlignment(mux::VerticalAlignment::Center);
  sl.MinHeight(18.0);
  sl.Height(20.0);
  sl.Padding(mux::ThicknessHelper::FromUniformLength(0.0));
  sl.IsThumbToolTipEnabled(false);
  try {
    if (host && !host->mac_slider_template) {
      static const wchar_t *kMacSliderTemplate =
          L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' "
          L"xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='Slider'>"
          L"<Grid x:Name='SliderContainer' Background='Transparent' Control.IsTemplateFocusTarget='True'>"
          L"<Grid x:Name='HorizontalTemplate' MinHeight='20' VerticalAlignment='Center'>"
          L"<Grid.RowDefinitions>"
          L"<RowDefinition Height='*'/>"
          L"<RowDefinition Height='Auto'/>"
          L"<RowDefinition Height='*'/>"
          L"</Grid.RowDefinitions>"
          L"<Grid.ColumnDefinitions>"
          L"<ColumnDefinition Width='Auto'/>"
          L"<ColumnDefinition Width='Auto'/>"
          L"<ColumnDefinition Width='*'/>"
          L"</Grid.ColumnDefinitions>"
          L"<Rectangle x:Name='HorizontalTrackRect' Grid.Row='1' Grid.ColumnSpan='3' Height='4' RadiusX='2' RadiusY='2' Fill='{TemplateBinding Background}'/>"
          L"<Rectangle x:Name='HorizontalDecreaseRect' Grid.Row='1' Grid.Column='0' Height='4' RadiusX='2' RadiusY='2' Fill='{TemplateBinding Foreground}'/>"
          L"<Thumb x:Name='HorizontalThumb' Grid.Row='0' Grid.RowSpan='3' Grid.Column='1' Width='16' Height='16' VerticalAlignment='Center' FocusVisualMargin='-2' AutomationProperties.AccessibilityView='Raw'>"
          L"<Thumb.Template>"
          L"<ControlTemplate TargetType='Thumb'>"
          L"<Border Width='16' Height='16' CornerRadius='8' Background='White' BorderBrush='#2C000000' BorderThickness='1'/>"
          L"</ControlTemplate>"
          L"</Thumb.Template>"
          L"</Thumb>"
          L"</Grid>"
          L"</Grid>"
          L"</ControlTemplate>";
      host->mac_slider_template =
          muxmk::XamlReader::Load(kMacSliderTemplate).try_as<muxc::ControlTemplate>();
    }
    if (host && host->mac_slider_template) {
      sl.Template(host->mac_slider_template);
    }
  } catch (...) {
  }
  if (rec) {
    rec->toggle_is_enabled = true;
    rec->toggle_has_tint = false;
    UpdateMacSliderVisual(host, rec);
  }
}

wui::Color SampleGradientStops(
    const uint32_t *colors,
    const double *locs,
    int32_t count,
    double t) {
  if (!colors || count <= 0) return wui::Color{0, 0, 0, 0};
  if (count == 1) return ArgbToColor(colors[0]);
  double tc = std::max(0.0, std::min(1.0, t));
  auto stop_loc = [&](int32_t i) -> double {
    if (locs) return locs[i];
    return static_cast<double>(i) / static_cast<double>(count - 1);
  };
  if (tc <= stop_loc(0)) return ArgbToColor(colors[0]);
  if (tc >= stop_loc(count - 1)) return ArgbToColor(colors[count - 1]);
  for (int32_t i = 0; i + 1 < count; ++i) {
    double l0 = stop_loc(i);
    double l1 = stop_loc(i + 1);
    if (tc <= l1 || i + 2 == count) {
      double span = l1 - l0;
      double f = span > 1e-6 ? std::max(0.0, std::min(1.0, (tc - l0) / span)) : 0.0;
      auto c0 = ArgbToColor(colors[i]);
      auto c1 = ArgbToColor(colors[i + 1]);
      auto lerp_u8 = [f](uint8_t a, uint8_t b) -> uint8_t {
        return static_cast<uint8_t>(std::lround(a + (b - a) * f));
      };
      return wui::Color{
          lerp_u8(c0.A, c1.A),
          lerp_u8(c0.R, c1.R),
          lerp_u8(c0.G, c1.G),
          lerp_u8(c0.B, c1.B),
      };
    }
  }
  return ArgbToColor(colors[count - 1]);
}

muxm::Brush BuildRadialOrAngularGradientBrush(SuiWinUIHost *host, const SuiWinUINodeProps *props) {
  const double ref_h = (props->height > 1.0 && std::isfinite(props->height)) ? props->height : 84.0;
  const double ref_w = (props->width > 1.0 && std::isfinite(props->width))
      ? props->width
      : std::max(ref_h * 2.2, 200.0);

  std::string cache_key;
  if (host) {
    char hdr[192];
    snprintf(
        hdr, sizeof(hdr), "%d|%.2f,%.2f|%.1f,%.1f|%.1f,%.1f|%.1f,%.1f|%d:",
        props->grad_kind, props->grad_start_x, props->grad_start_y,
        ref_w, ref_h, props->grad_start_radius, props->grad_end_radius,
        props->grad_start_angle, props->grad_end_angle, props->grad_stop_count);
    cache_key.assign(hdr);
    for (int32_t i = 0; i < props->grad_stop_count; ++i) {
      char stop_buf[32];
      double loc = props->grad_locations ? props->grad_locations[i] : -1.0;
      snprintf(stop_buf, sizeof(stop_buf), "%08x@%.3f;", props->grad_colors_argb[i], loc);
      cache_key.append(stop_buf);
    }
    auto cit = host->gradient_bitmap_cache.find(cache_key);
    if (cit != host->gradient_bitmap_cache.end() && cit->second) {
      muxm::ImageBrush img_brush;
      img_brush.ImageSource(cit->second);
      img_brush.Stretch(muxm::Stretch::Fill);
      return img_brush;
    }
  }

  const int32_t bw = 256;
  const int32_t bh = 160;
  muxmi::WriteableBitmap wb(bw, bh);
  uint8_t *px = wb.PixelBuffer().data();
  if (!px) return GetSolidBrush(host, props->grad_colors_argb[0]);

  const double cx = props->grad_start_x * bw;
  const double cy = props->grad_start_y * bh;
  const bool is_angular = (props->grad_kind == 2);

  // Normalize SwiftUI point radii against an approximate reference tile size when exact size is unknown.
  const double sx = static_cast<double>(bw) / std::max(1.0, ref_w);
  const double sy = static_cast<double>(bh) / std::max(1.0, ref_h);
  const double start_r = std::max(0.0, props->grad_start_radius);
  const double end_r = std::max(start_r + 1.0, props->grad_end_radius > 0.0 ? props->grad_end_radius : std::min(ref_w, ref_h) * 0.5);

  const double start_deg = props->grad_start_angle;
  const double end_deg = props->grad_end_angle;
  const double sweep_deg = std::abs(end_deg - start_deg) > 1e-4 ? (end_deg - start_deg) : 360.0;
  constexpr double kRadToDeg = 180.0 / 3.14159265358979323846;

  for (int32_t y = 0; y < bh; ++y) {
    uint8_t *row = px + static_cast<size_t>(y) * static_cast<size_t>(bw) * 4;
    for (int32_t x = 0; x < bw; ++x) {
      double t = 0.0;
      if (is_angular) {
        double dx = (x + 0.5 - cx) / sx;
        double dy = (y + 0.5 - cy) / sy;
        double deg = std::atan2(dy, dx) * kRadToDeg; // 0 = right (+x), clockwise +y
        double rel = std::fmod(deg - start_deg, 360.0);
        if (rel < 0.0) rel += 360.0;
        t = sweep_deg > 0.0 ? (rel / sweep_deg) : ((360.0 - rel) / (-sweep_deg));
      } else {
        double dx = (x + 0.5 - cx) / sx;
        double dy = (y + 0.5 - cy) / sy;
        double dist = std::sqrt(dx * dx + dy * dy);
        t = (dist - start_r) / (end_r - start_r);
      }
      wui::Color c = SampleGradientStops(
          props->grad_colors_argb, props->grad_locations, props->grad_stop_count, t);
      uint32_t a = c.A;
      row[x * 4 + 0] = static_cast<uint8_t>((static_cast<uint32_t>(c.B) * a) / 255);
      row[x * 4 + 1] = static_cast<uint8_t>((static_cast<uint32_t>(c.G) * a) / 255);
      row[x * 4 + 2] = static_cast<uint8_t>((static_cast<uint32_t>(c.R) * a) / 255);
      row[x * 4 + 3] = c.A;
    }
  }
  wb.Invalidate();
  if (host && !cache_key.empty()) {
    if (host->gradient_bitmap_cache.size() >= 32) {
      host->gradient_bitmap_cache.clear();
    }
    host->gradient_bitmap_cache.emplace(std::move(cache_key), wb);
  }
  muxm::ImageBrush img_brush;
  img_brush.ImageSource(wb);
  img_brush.Stretch(muxm::Stretch::Fill);
  return img_brush;
}

muxm::Brush BuildLinearGradientBrush(SuiWinUIHost *host, const SuiWinUINodeProps *props) {
  if (props->grad_kind == 1 || props->grad_kind == 2) {
    try {
      return BuildRadialOrAngularGradientBrush(host, props);
    } catch (...) {
    }
  }
  const int32_t n = props->grad_stop_count;
  std::string cache_key;
  if (host) {
    char hdr[96];
    snprintf(hdr, sizeof(hdr), "%.3f,%.3f->%.3f,%.3f|%d:",
             props->grad_start_x, props->grad_start_y,
             props->grad_end_x, props->grad_end_y, n);
    cache_key.assign(hdr);
    for (int32_t i = 0; i < n; ++i) {
      char sbuf[32];
      double loc = (props->grad_locations && i < n)
          ? props->grad_locations[i]
          : (n > 1 ? static_cast<double>(i) / static_cast<double>(n - 1) : 0.0);
      snprintf(sbuf, sizeof(sbuf), "%08x@%.3f;", props->grad_colors_argb[i], loc);
      cache_key.append(sbuf);
    }
    auto it = host->linear_gradient_cache.find(cache_key);
    if (it != host->linear_gradient_cache.end() && it->second) {
      return it->second;
    }
  }
  muxm::LinearGradientBrush brush;
  brush.StartPoint(wf::Point{static_cast<float>(props->grad_start_x), static_cast<float>(props->grad_start_y)});
  brush.EndPoint(wf::Point{static_cast<float>(props->grad_end_x), static_cast<float>(props->grad_end_y)});
  for (int32_t i = 0; i < n; ++i) {
    muxm::GradientStop stop;
    stop.Color(ArgbToColor(props->grad_colors_argb[i]));
    double loc = (props->grad_locations && i < n)
        ? props->grad_locations[i]
        : (n > 1 ? static_cast<double>(i) / static_cast<double>(n - 1) : 0.0);
    stop.Offset(loc);
    brush.GradientStops().Append(stop);
  }
  if (host && !cache_key.empty()) {
    if (host->linear_gradient_cache.size() >= 64) {
      host->linear_gradient_cache.clear();
    }
    host->linear_gradient_cache.emplace(std::move(cache_key), brush);
  }
  return brush;
}

muxm::Brush BuildAcrylicBrush(SuiWinUIHost *host, bool has_bg, uint32_t argb) {
  wui::Color tint = has_bg
      ? ArgbToColor(argb)
      : (host && host->is_dark ? wui::Color{235, 38, 38, 43} : wui::Color{242, 248, 248, 252});
  double tint_opacity = std::max(0.78, static_cast<double>(tint.A) / 255.0);
  try {
    muxm::AcrylicBrush acrylic;
    acrylic.TintColor(wui::Color{255, tint.R, tint.G, tint.B});
    acrylic.TintOpacity(tint_opacity);
    acrylic.TintLuminosityOpacity(host && host->is_dark ? 0.88 : 0.92);
    acrylic.FallbackColor(tint);
    return acrylic;
  } catch (...) {
    return muxm::SolidColorBrush(tint);
  }
}

void UpdateDeterminateProgressBar(SuiWinUIHost *host, NodeRecord *node, double avail_w, double avail_h) {
  if (!host || !node || !node->progress_track || !node->progress_fill) return;
  const double span = node->progress_max - node->progress_min;
  const double frac = (span > 1e-9)
      ? std::max(0.0, std::min(1.0, (node->progress_val - node->progress_min) / span))
      : 0.0;
  node->progress_track.Background(GetSolidBrush(host, host->is_dark ? 0x24FFFFFFu : 0x1A000000u));
  double h = (avail_h > 0.5) ? avail_h : 5.0;
  double r = std::max(2.0, h * 0.5);
  auto cr = mux::CornerRadiusHelper::FromUniformRadius(r);
  node->progress_track.CornerRadius(cr);
  node->progress_fill.CornerRadius(cr);
  if (avail_w > 0.5) {
    node->progress_fill.Width(avail_w * frac);
  }
}

muxc::Grid CreateDeterminateProgressBar(SuiWinUIHost *host, NodeRecord *rec, uint32_t id) {
  if (host && !host->pool_progress_bar.empty()) {
    auto pooled = std::move(host->pool_progress_bar.back());
    host->pool_progress_bar.pop_back();
    *pooled.id_slot = id;
    rec->id_slot = std::move(pooled.id_slot);
    rec->progress_track = std::move(pooled.track);
    rec->progress_fill = std::move(pooled.fill);
    rec->progress_ring = nullptr;
    rec->progress_track.Background(GetSolidBrush(host, host->is_dark ? 0x24FFFFFFu : 0x1A000000u));
    rec->progress_fill.Background(GetSolidBrush(host, 0xFF007AFFu));
    rec->progress_fill.Width(0.0);
    return pooled.bar;
  }

  muxc::Grid bar;
  bar.MinHeight(5.0);
  bar.Height(5.0);
  bar.HorizontalAlignment(mux::HorizontalAlignment::Stretch);

  muxc::Border track;
  track.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  track.VerticalAlignment(mux::VerticalAlignment::Stretch);
  track.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(2.5));
  track.Background(GetSolidBrush(host, host && host->is_dark ? 0x24FFFFFFu : 0x1A000000u));

  muxc::Border fill;
  fill.HorizontalAlignment(mux::HorizontalAlignment::Left);
  fill.VerticalAlignment(mux::VerticalAlignment::Stretch);
  fill.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(2.5));
  fill.Width(0.0);
  fill.Background(GetSolidBrush(host, 0xFF007AFFu));

  bar.Children().Append(track);
  bar.Children().Append(fill);
  auto id_slot = std::make_shared<uint32_t>(id);
  rec->id_slot = id_slot;
  rec->progress_track = track;
  rec->progress_fill = fill;
  rec->progress_ring = nullptr;

  auto alive = host->alive;
  bar.SizeChanged([host, alive, id_slot](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
    if (!alive || !*alive) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    if (auto *n = host->FindNode(cur_id)) {
      UpdateDeterminateProgressBar(host, n, e.NewSize().Width, e.NewSize().Height);
    }
  });
  return bar;
}

muxc::Viewbox CreateIndeterminateProgressRing(SuiWinUIHost *host, NodeRecord *rec) {
  if (host && !host->pool_progress_ring.empty()) {
    auto pooled = std::move(host->pool_progress_ring.back());
    host->pool_progress_ring.pop_back();
    rec->progress_ring = std::move(pooled.ring);
    rec->progress_track = nullptr;
    rec->progress_fill = nullptr;
    rec->progress_ring.Foreground(GetSolidBrush(host, host->is_dark ? 0x88FFFFFFu : 0x7A000000u));
    rec->progress_ring.IsActive(true);
    return pooled.vb;
  }

  muxc::Viewbox vb;
  vb.Stretch(muxm::Stretch::Uniform);
  vb.Width(18.0);
  vb.Height(18.0);
  muxc::ProgressRing ring;
  ring.Width(20.0);
  ring.Height(20.0);
  ring.Foreground(GetSolidBrush(host, host && host->is_dark ? 0x88FFFFFFu : 0x7A000000u));
  ring.IsActive(true);
  vb.Child(ring);
  rec->progress_ring = ring;
  rec->progress_track = nullptr;
  rec->progress_fill = nullptr;
  return vb;
}

muxc::Button AcquireButtonControl(SuiWinUIHost *host, NodeRecord *rec, bool want_flat) {
  auto &pool = want_flat ? host->pool_flat_button : host->pool_default_button;
  if (!pool.empty()) {
    auto pooled = std::move(pool.back());
    pool.pop_back();
    *pooled.id_slot = rec->id;
    rec->id_slot = std::move(pooled.id_slot);
    rec->is_styled_button = pooled.is_flat;
    rec->activates_on_press = pooled.press_mode;
    return pooled.btn;
  }
  muxc::Button btn;
  auto id_slot = std::make_shared<uint32_t>(rec->id);
  rec->id_slot = id_slot;
  auto alive = host->alive;
  btn.Click([host, alive, id_slot](wf::IInspectable const &, mux::RoutedEventArgs const &) {
    if (!alive || !*alive || !host->callbacks.on_tap) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id || !host->FindNode(cur_id)) return;
    host->callbacks.on_tap(host->context, cur_id);
  });
  if (want_flat) {
    rec->is_styled_button = true;
    ApplyFlatButtonStyle(host, btn);
  }
  return btn;
}

muxc::Control AcquireTextFieldControl(
    SuiWinUIHost *host,
    NodeRecord *rec,
    bool secure,
    bool multiline,
    const char *hint_text = nullptr) {
  std::string_view hint_sv(hint_text ? hint_text : "");
  if (secure) {
    if (!host->pool_passwordbox.empty()) {
      auto pooled = std::move(host->pool_passwordbox.back());
      host->pool_passwordbox.pop_back();
      *pooled.id_slot = rec->id;
      rec->id_slot = std::move(pooled.id_slot);
      rec->tf_applied_template_kind = pooled.template_kind;
      rec->tf_events_wired = true;
      rec->tf_from_pool = true;
      rec->tf_cache = std::move(pooled.cache);
      return pooled.ctrl;
    }
    muxc::PasswordBox pb;
    pb.FontSize(13.0);
    auto id_slot = std::make_shared<uint32_t>(rec->id);
    rec->id_slot = id_slot;
    auto alive = host->alive;
    pb.PasswordChanged([host, alive, id_slot](wf::IInspectable const &sender, mux::RoutedEventArgs const &) {
      if (!alive || !*alive || !host->callbacks.on_text_changed) return;
      uint32_t cur_id = *id_slot;
      if (!cur_id) return;
      auto *n = host->FindNode(cur_id);
      if (!n || n->updating_from_swift) return;
      if (auto box = sender.try_as<muxc::PasswordBox>()) {
        std::string utf8 = HStringToUtf8(box.Password());
        n->tf_cache.text = utf8;
        host->callbacks.on_text_changed(host->context, cur_id, utf8.c_str());
      }
    });
    rec->tf_events_wired = false;
    rec->tf_from_pool = false;
    rec->tf_applied_template_kind = 0;
    rec->tf_cache = SuiWinUIHost::TextFieldPropCache{};
    ApplyHeadlessTextFieldStyle(host, rec, pb, false);
    return pb;
  }

  auto &pool = multiline ? host->pool_textbox_multi : host->pool_textbox_single;
  if (!pool.empty()) {
    // Prefer a parked TextBox whose cached text already matches `hint_text`
    // (zero RichEdit SetText), else prefer an empty parked TextBox over
    // overwriting non-empty RichEdit content.
    size_t pick = pool.size() - 1;
    size_t empty_pick = pool.size();
    bool matched_exact = false;
    if (hint_text != nullptr) {
      for (size_t i = pool.size(); i > 0; --i) {
        const auto &cached_txt = pool[i - 1].cache.text;
        if (cached_txt == hint_sv) {
          pick = i - 1;
          matched_exact = true;
          break;
        }
        if (empty_pick == pool.size() && cached_txt.empty()) {
          empty_pick = i - 1;
        }
      }
      if (!matched_exact && empty_pick < pool.size()) {
        pick = empty_pick;
      }
    }
    auto pooled = std::move(pool[pick]);
    if (pick + 1 < pool.size()) {
      pool[pick] = std::move(pool.back());
    }
    pool.pop_back();
    *pooled.id_slot = rec->id;
    rec->id_slot = std::move(pooled.id_slot);
    rec->tf_applied_template_kind = pooled.template_kind;
    rec->tf_events_wired = true;
    rec->tf_from_pool = true;
    rec->tf_cache = std::move(pooled.cache);
    return pooled.ctrl;
  }
  muxc::TextBox tb;
  tb.FontSize(13.0);
  tb.VerticalContentAlignment(
      multiline ? mux::VerticalAlignment::Top : mux::VerticalAlignment::Center);
  if (multiline) {
    tb.AcceptsReturn(true);
    tb.TextWrapping(mux::TextWrapping::Wrap);
    muxc::ScrollViewer::SetVerticalScrollBarVisibility(tb, muxc::ScrollBarVisibility::Auto);
    muxc::ScrollViewer::SetHorizontalScrollBarVisibility(tb, muxc::ScrollBarVisibility::Disabled);
  }
  auto id_slot = std::make_shared<uint32_t>(rec->id);
  rec->id_slot = id_slot;
  auto alive = host->alive;
  tb.TextChanged([host, alive, id_slot](wf::IInspectable const &sender, muxc::TextChangedEventArgs const &) {
    if (!alive || !*alive || !host->callbacks.on_text_changed) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n || n->updating_from_swift) return;
    if (auto box = sender.try_as<muxc::TextBox>()) {
      std::string utf8 = HStringToUtf8(box.Text());
      n->tf_cache.text = utf8;
      host->callbacks.on_text_changed(host->context, cur_id, utf8.c_str());
    }
  });
  rec->tf_events_wired = false;
  rec->tf_from_pool = false;
  rec->tf_applied_template_kind = 0;
  rec->tf_cache = SuiWinUIHost::TextFieldPropCache{};
  ApplyHeadlessTextFieldStyle(host, rec, tb, multiline);
  return tb;
}

muxc::ScrollViewer AcquireScrollViewer(
    SuiWinUIHost *host,
    NodeRecord *rec,
    int32_t want_axes,
    bool want_indicators) {
  (void)host;
  muxc::ScrollViewer sv;
  sv.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  sv.VerticalAlignment(mux::VerticalAlignment::Stretch);
  const bool horiz = (want_axes & 1) != 0;
  const bool vert = (want_axes & 2) != 0;
  const auto vis = want_indicators
      ? muxc::ScrollBarVisibility::Auto
      : muxc::ScrollBarVisibility::Hidden;
  sv.HorizontalScrollMode(horiz ? muxc::ScrollMode::Auto : muxc::ScrollMode::Disabled);
  sv.HorizontalScrollBarVisibility(horiz ? vis : muxc::ScrollBarVisibility::Disabled);
  sv.VerticalScrollMode(vert ? muxc::ScrollMode::Auto : muxc::ScrollMode::Disabled);
  sv.VerticalScrollBarVisibility(vert ? vis : muxc::ScrollBarVisibility::Disabled);
  rec->sv_applied_axes = want_axes;
  rec->sv_applied_indicators = want_indicators;
  return sv;
}

muxc::Slider AcquireSliderControl(SuiWinUIHost *host, NodeRecord *rec) {
  if (!host->pool_slider.empty()) {
    auto pooled = std::move(host->pool_slider.back());
    host->pool_slider.pop_back();
    *pooled.id_slot = rec->id;
    rec->id_slot = std::move(pooled.id_slot);
    rec->toggle_is_enabled = true;
    rec->toggle_has_tint = false;
    rec->control = pooled.sl;
    UpdateMacSliderVisual(host, rec);
    return pooled.sl;
  }
  muxc::Slider slider;
  auto id_slot = std::make_shared<uint32_t>(rec->id);
  rec->id_slot = id_slot;
  auto alive = host->alive;
  slider.ValueChanged([host, alive, id_slot](
      wf::IInspectable const &,
      muxc::Primitives::RangeBaseValueChangedEventArgs const &args) {
    if (!alive || !*alive || !host->callbacks.on_double_changed) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n || n->updating_from_swift) return;
    host->callbacks.on_double_changed(host->context, cur_id, args.NewValue());
  });
  rec->control = slider;
  ApplyMacSliderStyle(host, rec, slider);
  return slider;
}

muxc::ComboBox AcquireComboBoxControl(SuiWinUIHost *host, NodeRecord *rec) {
  if (!host->pool_combobox.empty()) {
    auto pooled = std::move(host->pool_combobox.back());
    host->pool_combobox.pop_back();
    *pooled.id_slot = rec->id;
    rec->id_slot = std::move(pooled.id_slot);
    return pooled.combo;
  }
  muxc::ComboBox combo;
  combo.MinHeight(24);
  combo.Padding(mux::ThicknessHelper::FromLengths(10, 3, 8, 3));
  auto id_slot = std::make_shared<uint32_t>(rec->id);
  rec->id_slot = id_slot;
  auto alive = host->alive;
  combo.SelectionChanged([host, alive, id_slot](wf::IInspectable const &sender, muxc::SelectionChangedEventArgs const &) {
    if (!alive || !*alive || !host->callbacks.on_int_changed) return;
    uint32_t cur_id = *id_slot;
    if (!cur_id) return;
    auto *n = host->FindNode(cur_id);
    if (!n || n->updating_from_swift) return;
    if (auto box = sender.try_as<muxc::ComboBox>()) {
      int32_t idx = box.SelectedIndex();
      if (idx >= 0) {
        host->callbacks.on_int_changed(host->context, cur_id, idx);
      }
    }
  });
  return combo;
}

muxm::Geometry BuildPathGeometry(SuiWinUIHost *host, const double *cmds, int32_t count, int32_t fill_rule) {
  if (!cmds || count <= 0) {
    muxm::PathGeometry empty;
    empty.FillRule(fill_rule == 1 ? muxm::FillRule::Nonzero : muxm::FillRule::EvenOdd);
    return empty;
  }

  uint64_t path_hash = 14695981039346656037ULL ^ static_cast<uint64_t>(fill_rule);
  if (host) {
    const auto *bytes = reinterpret_cast<const uint8_t *>(cmds);
    const size_t nbytes = static_cast<size_t>(count) * sizeof(double);
    for (size_t bi = 0; bi < nbytes; ++bi) {
      path_hash ^= bytes[bi];
      path_hash *= 1099511628211ULL;
    }
    auto pit = host->path_mini_cache.find(path_hash);
    if (pit != host->path_mini_cache.end() &&
        pit->second.fill_rule == fill_rule &&
        pit->second.cmds.size() == static_cast<size_t>(count) &&
        std::memcmp(pit->second.cmds.data(), cmds, nbytes) == 0) {
      try {
        auto converted = muxmk::XamlBindingHelper::ConvertValue(
            winrt::xaml_typename<muxm::Geometry>(),
            winrt::box_value(pit->second.mini));
        if (auto g = converted.try_as<muxm::Geometry>()) {
          return g;
        }
      } catch (...) {
      }
    }
  }

  // Fast path: emit WinUI SVG path mini-language and parse into a compact native StreamGeometry
  // via XamlBindingHelper::ConvertValue. Avoids allocating thousands of WinRT PathFigure /
  // BezierSegment COM objects (e.g. EmojiGridDots allocates ~12,500 COM objects / +145 MB
  // with PathGeometry, vs. < 1 MB with StreamGeometry).
  auto append_num = [](std::string &out, double v) -> bool {
    if (!std::isfinite(v)) return false;
    if (std::abs(v) < 0.0005) {
      out.push_back('0');
      return true;
    }
    char buf[48];
    auto res = std::to_chars(buf, buf + sizeof(buf), v, std::chars_format::fixed, 3);
    if (res.ec != std::errc{}) return false;
    char *end = res.ptr;
    const char *dot = nullptr;
    for (const char *p = buf; p < end; ++p) {
      if (*p == '.') {
        dot = p;
        break;
      }
    }
    if (dot) {
      while (end > dot && *(end - 1) == '0') --end;
      if (end > dot && *(end - 1) == '.') --end;
    }
    out.append(buf, static_cast<size_t>(end - buf));
    return true;
  };

  std::string mini;
  mini.reserve(static_cast<size_t>(count) * 8 + 8);
  mini.append(fill_rule == 1 ? "F1 " : "F0 ");
  bool has_figure = false;
  bool mini_ok = true;
  {
    int32_t i = 0;
    while (i < count) {
      int op = static_cast<int>(cmds[i]);
      if (op == 0 && i + 2 < count) { // MoveTo
        mini.push_back('M');
        if (!append_num(mini, cmds[i + 1])) { mini_ok = false; break; }
        mini.push_back(',');
        if (!append_num(mini, cmds[i + 2])) { mini_ok = false; break; }
        has_figure = true;
        i += 3;
      } else if (op == 1 && i + 2 < count) { // LineTo
        if (!has_figure) {
          mini.append("M0,0");
          has_figure = true;
        }
        mini.push_back('L');
        if (!append_num(mini, cmds[i + 1])) { mini_ok = false; break; }
        mini.push_back(',');
        if (!append_num(mini, cmds[i + 2])) { mini_ok = false; break; }
        i += 3;
      } else if (op == 2 && i + 6 < count) { // CubicBezier
        if (!has_figure) {
          mini.append("M0,0");
          has_figure = true;
        }
        mini.push_back('C');
        if (!append_num(mini, cmds[i + 1])) { mini_ok = false; break; }
        mini.push_back(',');
        if (!append_num(mini, cmds[i + 2])) { mini_ok = false; break; }
        mini.push_back(' ');
        if (!append_num(mini, cmds[i + 3])) { mini_ok = false; break; }
        mini.push_back(',');
        if (!append_num(mini, cmds[i + 4])) { mini_ok = false; break; }
        mini.push_back(' ');
        if (!append_num(mini, cmds[i + 5])) { mini_ok = false; break; }
        mini.push_back(',');
        if (!append_num(mini, cmds[i + 6])) { mini_ok = false; break; }
        i += 7;
      } else if (op == 3) { // Close
        if (has_figure) mini.push_back('Z');
        i += 1;
      } else {
        break;
      }
    }
  }

  if (mini_ok && has_figure) {
    try {
      std::wstring wide(mini.begin(), mini.end());
      winrt::hstring mini_hs(wide);
      auto converted = muxmk::XamlBindingHelper::ConvertValue(
          winrt::xaml_typename<muxm::Geometry>(),
          winrt::box_value(mini_hs));
      if (auto g = converted.try_as<muxm::Geometry>()) {
        if (host) {
          if (host->path_mini_cache.size() >= 256) {
            host->path_mini_cache.clear();
          }
          SuiWinUIHost::PathMiniCacheEntry entry;
          entry.fill_rule = fill_rule;
          entry.cmds.assign(cmds, cmds + count);
          entry.mini = std::move(mini_hs);
          host->path_mini_cache[path_hash] = std::move(entry);
        }
        return g;
      }
    } catch (...) {
    }
  }

  muxm::PathGeometry geom;
  geom.FillRule(fill_rule == 1 ? muxm::FillRule::Nonzero : muxm::FillRule::EvenOdd);
  muxm::PathFigure current{nullptr};
  int32_t i = 0;
  while (i < count) {
    int op = static_cast<int>(cmds[i]);
    if (op == 0 && i + 2 < count) { // MoveTo
      if (current) geom.Figures().Append(current);
      current = muxm::PathFigure();
      current.StartPoint(wf::Point{static_cast<float>(cmds[i + 1]), static_cast<float>(cmds[i + 2])});
      current.IsClosed(false);
      i += 3;
    } else if (op == 1 && i + 2 < count) { // LineTo
      if (!current) {
        current = muxm::PathFigure();
        current.StartPoint(wf::Point{0.f, 0.f});
      }
      muxm::LineSegment seg;
      seg.Point(wf::Point{static_cast<float>(cmds[i + 1]), static_cast<float>(cmds[i + 2])});
      current.Segments().Append(seg);
      i += 3;
    } else if (op == 2 && i + 6 < count) { // CubicBezier
      if (!current) {
        current = muxm::PathFigure();
        current.StartPoint(wf::Point{0.f, 0.f});
      }
      muxm::BezierSegment seg;
      seg.Point1(wf::Point{static_cast<float>(cmds[i + 1]), static_cast<float>(cmds[i + 2])});
      seg.Point2(wf::Point{static_cast<float>(cmds[i + 3]), static_cast<float>(cmds[i + 4])});
      seg.Point3(wf::Point{static_cast<float>(cmds[i + 5]), static_cast<float>(cmds[i + 6])});
      current.Segments().Append(seg);
      i += 7;
    } else if (op == 3) { // Close
      if (current) current.IsClosed(true);
      i += 1;
    } else {
      break;
    }
  }
  if (current) geom.Figures().Append(current);
  return geom;
}

void ScheduleNodeSizeReport(SuiWinUIHost *host, uint32_t id, NodeRecord *node) {
  if (!host || !node || !node->reports_size ||
      (!host->callbacks.on_node_size_changed && !host->callbacks.on_node_frame_changed)) {
    return;
  }
  if (node->size_report_pending) return;
  node->size_report_pending = true;
  auto dq = muid::DispatcherQueue::GetForCurrentThread();
  if (!dq) {
    node->size_report_pending = false;
    return;
  }
  auto alive = host->alive;
  dq.TryEnqueue([host, alive, id]() {
    if (!alive || !*alive) return;
    auto *n = host->FindNode(id);
    if (!n) return;
    n->size_report_pending = false;
    if (!n->reports_size ||
        (!host->callbacks.on_node_size_changed && !host->callbacks.on_node_frame_changed)) {
      return;
    }
    auto fe = n->Outer().try_as<mux::FrameworkElement>();
    if (!fe) return;
    double w = fe.ActualWidth();
    double h = fe.ActualHeight();
    if (w <= 1.0 || h <= 1.0) return;
    double x = 0.0;
    double y = 0.0;
    if (host->root_container) {
      try {
        auto xf = fe.TransformToVisual(host->root_container);
        auto origin = xf.TransformPoint(wf::Point{0.0f, 0.0f});
        if (std::isfinite(origin.X) && std::isfinite(origin.Y)) {
          x = origin.X;
          y = origin.Y;
        }
      } catch (...) {
      }
    }
    if (std::abs(x - n->last_reported_x) <= 1.0 && std::abs(y - n->last_reported_y) <= 1.0 &&
        std::abs(w - n->last_reported_w) <= 1.0 && std::abs(h - n->last_reported_h) <= 1.0) {
      return;
    }
    n->last_reported_x = x;
    n->last_reported_y = y;
    n->last_reported_w = w;
    n->last_reported_h = h;
    if (host->callbacks.on_node_frame_changed) {
      host->callbacks.on_node_frame_changed(host->context, id, x, y, w, h);
    } else if (host->callbacks.on_node_size_changed) {
      host->callbacks.on_node_size_changed(host->context, id, w, h);
    }
  });
}

void UpdatePopoverArrow(
    SuiWinUIHost *host,
    NodeRecord *node,
    int32_t actual_edge,
    double pw,
    double ph,
    double tip_pos) {
  if (!host || !node) return;
  if (node->popup_style != 1 || pw <= 24.0 || ph <= 24.0 || actual_edge < 0 || actual_edge > 3) {
    if (node->popover_arrow_canvas) {
      node->popover_arrow_canvas.Visibility(mux::Visibility::Collapsed);
    }
    return;
  }
  if (!node->shadow_host) {
    EnsureShadowHost(host, node);
  }
  if (!node->shadow_host) return;
  try {
    if (!node->popover_arrow_canvas) {
      muxc::Canvas canvas;
      canvas.IsHitTestVisible(false);
      canvas.HorizontalAlignment(mux::HorizontalAlignment::Left);
      canvas.VerticalAlignment(mux::VerticalAlignment::Top);
      canvas.Width(0.0);
      canvas.Height(0.0);

      muxs::Path fill_path;
      fill_path.IsHitTestVisible(false);

      muxs::Path stroke_path;
      stroke_path.IsHitTestVisible(false);
      stroke_path.StrokeThickness(1.0);
      stroke_path.StrokeLineJoin(muxm::PenLineJoin::Round);
      stroke_path.StrokeStartLineCap(muxm::PenLineCap::Round);
      stroke_path.StrokeEndLineCap(muxm::PenLineCap::Round);

      canvas.Children().Append(fill_path);
      canvas.Children().Append(stroke_path);
      node->shadow_host.Children().Append(canvas);

      node->popover_arrow_canvas = canvas;
      node->popover_arrow_fill = fill_path;
      node->popover_arrow_stroke = stroke_path;
    }

    node->popover_arrow_canvas.Visibility(mux::Visibility::Visible);

    // Match the bubble's exact surface fill and hairline border brush.
    muxm::Brush fill_brush{nullptr};
    muxm::Brush stroke_brush{nullptr};
    if (node->chrome_border) {
      fill_brush = node->chrome_border.Background();
      stroke_brush = node->chrome_border.BorderBrush();
    }
    if (!fill_brush) {
      fill_brush = GetSolidBrush(host, host->is_dark ? 0xFA2A2B2Fu : 0xFCFDFDFEu);
    }
    if (!stroke_brush) {
      stroke_brush = GetSolidBrush(host, host->is_dark ? 0x29FFFFFFu : 0x24000000u);
    }
    node->popover_arrow_fill.Fill(fill_brush);
    node->popover_arrow_stroke.Stroke(stroke_brush);

    constexpr double kArrowH = 9.0;
    constexpr double kHalfW = 10.0;
    constexpr double kOverlap = 1.6;
    const double corner = std::max(12.0, node->clip_radius);
    const bool vertical_edge = (actual_edge == 0 || actual_edge == 1);
    const double span = vertical_edge ? pw : ph;
    const double min_c = corner + kHalfW + 1.0;
    const double max_c = span - min_c;
    const double c = (min_c <= max_c)
        ? std::max(min_c, std::min(tip_pos, max_c))
        : (span * 0.5);

    if (node->last_arrow_edge == actual_edge &&
        std::abs(node->last_arrow_tip - c) < 0.25 &&
        std::abs(node->last_arrow_pw - pw) < 0.25 &&
        std::abs(node->last_arrow_ph - ph) < 0.25) {
      return;
    }
    node->last_arrow_edge = actual_edge;
    node->last_arrow_tip = c;
    node->last_arrow_pw = pw;
    node->last_arrow_ph = ph;

    char fill_buf[512];
    char stroke_buf[512];
    const double shoulder = kHalfW * 0.55;
    const double tip_ctrl = 2.2;
    if (actual_edge == 1) {
      // Bottom edge: arrow points DOWN toward anchor below bubble.
      const double b = ph - 0.5;
      const double in_y = ph - kOverlap;
      const double tip_y = ph + kArrowH;
      snprintf(
          stroke_buf, sizeof(stroke_buf),
          "M %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f",
          c - kHalfW, b,
          c - shoulder, b, c - tip_ctrl, tip_y, c, tip_y,
          c + tip_ctrl, tip_y, c + shoulder, b, c + kHalfW, b);
      snprintf(
          fill_buf, sizeof(fill_buf),
          "M %.2f,%.2f L %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f L %.2f,%.2f Z",
          c - kHalfW, in_y, c - kHalfW, b,
          c - shoulder, b, c - tip_ctrl, tip_y, c, tip_y,
          c + tip_ctrl, tip_y, c + shoulder, b, c + kHalfW, b,
          c + kHalfW, in_y);
    } else if (actual_edge == 0) {
      // Top edge: arrow points UP toward anchor above bubble.
      const double b = 0.5;
      const double in_y = kOverlap;
      const double tip_y = -kArrowH;
      snprintf(
          stroke_buf, sizeof(stroke_buf),
          "M %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f",
          c - kHalfW, b,
          c - shoulder, b, c - tip_ctrl, tip_y, c, tip_y,
          c + tip_ctrl, tip_y, c + shoulder, b, c + kHalfW, b);
      snprintf(
          fill_buf, sizeof(fill_buf),
          "M %.2f,%.2f L %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f L %.2f,%.2f Z",
          c - kHalfW, in_y, c - kHalfW, b,
          c - shoulder, b, c - tip_ctrl, tip_y, c, tip_y,
          c + tip_ctrl, tip_y, c + shoulder, b, c + kHalfW, b,
          c + kHalfW, in_y);
    } else if (actual_edge == 2) {
      // Leading (left) edge: arrow points LEFT toward anchor on left.
      const double b = 0.5;
      const double in_x = kOverlap;
      const double tip_x = -kArrowH;
      snprintf(
          stroke_buf, sizeof(stroke_buf),
          "M %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f",
          b, c - kHalfW,
          b, c - shoulder, tip_x, c - tip_ctrl, tip_x, c,
          tip_x, c + tip_ctrl, b, c + shoulder, b, c + kHalfW);
      snprintf(
          fill_buf, sizeof(fill_buf),
          "M %.2f,%.2f L %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f L %.2f,%.2f Z",
          in_x, c - kHalfW, b, c - kHalfW,
          b, c - shoulder, tip_x, c - tip_ctrl, tip_x, c,
          tip_x, c + tip_ctrl, b, c + shoulder, b, c + kHalfW,
          in_x, c + kHalfW);
    } else {
      // Trailing (right) edge: arrow points RIGHT toward anchor on right.
      const double b = pw - 0.5;
      const double in_x = pw - kOverlap;
      const double tip_x = pw + kArrowH;
      snprintf(
          stroke_buf, sizeof(stroke_buf),
          "M %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f",
          b, c - kHalfW,
          b, c - shoulder, tip_x, c - tip_ctrl, tip_x, c,
          tip_x, c + tip_ctrl, b, c + shoulder, b, c + kHalfW);
      snprintf(
          fill_buf, sizeof(fill_buf),
          "M %.2f,%.2f L %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f C %.2f,%.2f %.2f,%.2f %.2f,%.2f L %.2f,%.2f Z",
          in_x, c - kHalfW, b, c - kHalfW,
          b, c - shoulder, tip_x, c - tip_ctrl, tip_x, c,
          tip_x, c + tip_ctrl, b, c + shoulder, b, c + kHalfW,
          in_x, c + kHalfW);
    }

    auto fill_geom = muxmk::XamlBindingHelper::ConvertValue(
        winrt::xaml_typename<muxm::Geometry>(),
        winrt::box_value(Utf8ToHString(fill_buf)))
        .try_as<muxm::Geometry>();
    auto stroke_geom = muxmk::XamlBindingHelper::ConvertValue(
        winrt::xaml_typename<muxm::Geometry>(),
        winrt::box_value(Utf8ToHString(stroke_buf)))
        .try_as<muxm::Geometry>();
    if (fill_geom) node->popover_arrow_fill.Data(fill_geom);
    if (stroke_geom) node->popover_arrow_stroke.Data(stroke_geom);
  } catch (...) {
  }
}

void UpdateAnchoredPopupPosition(SuiWinUIHost *host, NodeRecord *node) {
  if (!host || !node || node->popup_anchor_id == 0 || !host->root_container) return;
  auto *anchor = host->FindNode(node->popup_anchor_id);
  if (!anchor) return;
  auto anchor_el = anchor->Outer();
  auto popup_el = node->Outer();
  auto anchor_fe = anchor_el.try_as<mux::FrameworkElement>();
  auto popup_fe = popup_el.try_as<mux::FrameworkElement>();
  if (!anchor_fe || !popup_fe) return;
  try {
    double rw = host->root_container.ActualWidth();
    double rh = host->root_container.ActualHeight();
    if (rw <= 1.0 || rh <= 1.0) return;
    auto xf = anchor_el.TransformToVisual(host->root_container);
    auto origin = xf.TransformPoint(wf::Point{0.0f, 0.0f});
    double ax = origin.X;
    double ay = origin.Y;
    double aw = anchor_fe.ActualWidth();
    double ah = anchor_fe.ActualHeight();
    double pw = popup_fe.ActualWidth();
    double ph = popup_fe.ActualHeight();
    if (pw <= 1.0 || ph <= 1.0) {
      popup_fe.Measure(wf::Size{static_cast<float>(rw), static_cast<float>(rh)});
      auto ds = popup_fe.DesiredSize();
      if (pw <= 1.0) pw = ds.Width;
      if (ph <= 1.0) ph = ds.Height;
    }
    if (pw <= 1.0) pw = 180.0;
    if (ph <= 1.0) ph = 80.0;

    const double margin = 8.0;
    double x = ax;
    double y = ay + ah + 6.0;
    int32_t actual_edge = node->popup_edge;
    if (node->popup_style == 3 && node->has_popup_point) {
      // ContextMenu at right-click local point inside anchor
      x = ax + node->popup_point_x;
      y = ay + node->popup_point_y;
      if (x + pw + margin > rw && x - pw >= margin) x -= pw;
      if (y + ph + margin > rh && y - ph >= margin) y -= ph;
    } else if (node->popup_style == 2) {
      // Menu dropdown left-aligned under anchor
      const double gap = 4.0;
      x = ax;
      y = ay + ah + gap;
      if (y + ph + margin > rh && ay - gap - ph >= margin) {
        y = ay - gap - ph;
      }
    } else {
      // Anchored Popover with 4-edge placement + automatic edge flip + 10pt beak clearance
      const double gap = (node->popup_style == 1) ? 10.0 : 8.0;
      switch (node->popup_edge) {
        case 0: // top arrow -> bubble below anchor
          actual_edge = 0;
          x = ax + (aw - pw) * 0.5;
          y = ay + ah + gap;
          if (y + ph + margin > rh && ay - gap - ph >= margin) {
            y = ay - gap - ph;
            actual_edge = 1;
          }
          break;
        case 1: // bottom arrow -> bubble above anchor
          actual_edge = 1;
          x = ax + (aw - pw) * 0.5;
          y = ay - gap - ph;
          if (y < margin && ay + ah + gap + ph + margin <= rh) {
            y = ay + ah + gap;
            actual_edge = 0;
          }
          break;
        case 2: // leading arrow -> bubble right of anchor
          actual_edge = 2;
          x = ax + aw + gap;
          y = ay + (ah - ph) * 0.5;
          if (x + pw + margin > rw && ax - gap - pw >= margin) {
            x = ax - gap - pw;
            actual_edge = 3;
          }
          break;
        case 3: // trailing arrow -> bubble left of anchor
          actual_edge = 3;
          x = ax - gap - pw;
          y = ay + (ah - ph) * 0.5;
          if (x < margin && ax + aw + gap + pw + margin <= rw) {
            x = ax + aw + gap;
            actual_edge = 2;
          }
          break;
      }
    }
    const double min_x = (node->popup_style == 1 && actual_edge == 2) ? (margin + 10.0) : margin;
    const double max_x = std::max(min_x, rw - pw - ((node->popup_style == 1 && actual_edge == 3) ? (margin + 10.0) : margin));
    const double min_y = (node->popup_style == 1 && actual_edge == 0) ? (margin + 10.0) : margin;
    const double max_y = std::max(min_y, rh - ph - ((node->popup_style == 1 && actual_edge == 1) ? (margin + 10.0) : margin));
    x = std::max(min_x, std::min(x, max_x));
    y = std::max(min_y, std::min(y, max_y));
    popup_fe.HorizontalAlignment(mux::HorizontalAlignment::Left);
    popup_fe.VerticalAlignment(mux::VerticalAlignment::Top);
    popup_fe.Margin(mux::ThicknessHelper::FromLengths(x, y, 0.0, 0.0));

    if (node->popup_style == 1) {
      const double tip_pos = (actual_edge == 0 || actual_edge == 1)
          ? ((ax + aw * 0.5) - x)
          : ((ay + ah * 0.5) - y);
      UpdatePopoverArrow(host, node, actual_edge, pw, ph, tip_pos);
    } else if (node->popover_arrow_canvas) {
      node->popover_arrow_canvas.Visibility(mux::Visibility::Collapsed);
    }
  } catch (...) {
  }
}

void FocusXamlSink(SuiWinUIHost *host) {
  if (!host) return;
  try {
    if (host->xaml_source) {
      if (auto br = host->xaml_source.SiteBridge()) {
        HWND bh = mui::GetWindowFromWindowId(br.WindowId());
        if (bh && IsWindow(bh) && IsWindowVisible(bh)) {
          SetFocus(bh);
        }
      }
    }
    if (host->focus_sink) {
      if (host->focus_sink.IsLoaded()) {
        host->focus_sink.Focus(mux::FocusState::Programmatic);
      } else {
        auto alive = host->alive;
        host->focus_sink.Loaded([alive](wf::IInspectable const &sender, mux::RoutedEventArgs const &) {
          if (!alive || !*alive) return;
          if (auto ctrl = sender.try_as<muxc::Control>()) {
            ctrl.Focus(mux::FocusState::Programmatic);
          }
        });
      }
    }
  } catch (...) {
  }
}

void WirePointerInteractions(SuiWinUIHost *host, NodeRecord *node, const SuiWinUINodeProps *props) {
  auto target = node->Outer();
  if (!target) return;
  uint32_t id = node->id;
  auto alive = host->alive;

  if ((props->has_tap_action || props->focusable) && !node->has_tap_wired &&
      node->kind != SUI_WINUI_NODE_BUTTON && node->kind != SUI_WINUI_NODE_TEXT_FIELD) {
    node->has_tap_wired = true;
    if (target == node->control) node->control_has_adhoc_events = true;
    const bool wants_focus = (props->focusable != 0);
    const bool wants_tap = (props->has_tap_action != 0);
    target.PointerPressed([host, alive, id, wants_focus, wants_tap](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &args) {
      if (!alive || !*alive) return;
      auto pt = args.GetCurrentPoint(nullptr);
      if (pt.Properties().IsRightButtonPressed()) return;
      if (wants_focus) {
        FocusXamlSink(host);
      }
      if (wants_tap && host->callbacks.on_tap && host->FindNode(id)) {
        args.Handled(true);
        host->callbacks.on_tap(host->context, id);
      }
    });
  }
  if (props->has_double_tap_action && !node->has_double_tap_wired) {
    node->has_double_tap_wired = true;
    if (target == node->control) node->control_has_adhoc_events = true;
    target.DoubleTapped([host, alive, id](wf::IInspectable const &, muxi::DoubleTappedRoutedEventArgs const &args) {
      if (!alive || !*alive || !host->callbacks.on_double_tap || !host->FindNode(id)) return;
      args.Handled(true);
      host->callbacks.on_double_tap(host->context, id);
    });
  }
  if (props->has_hover_action && !node->has_hover_wired) {
    node->has_hover_wired = true;
    if (target == node->control) node->control_has_adhoc_events = true;
    target.PointerEntered([host, alive, id](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &) {
      if (!alive || !*alive || !host->callbacks.on_hover || !host->FindNode(id)) return;
      host->callbacks.on_hover(host->context, id, 1);
    });
    target.PointerExited([host, alive, id](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &) {
      if (!alive || !*alive || !host->callbacks.on_hover || !host->FindNode(id)) return;
      host->callbacks.on_hover(host->context, id, 0);
    });
  }
  if (props->has_secondary_action && !node->has_secondary_wired) {
    node->has_secondary_wired = true;
    if (target == node->control) node->control_has_adhoc_events = true;
    target.RightTapped([host, alive, id](wf::IInspectable const &sender, muxi::RightTappedRoutedEventArgs const &args) {
      if (!alive || !*alive || !host->callbacks.on_secondary_tap || !host->FindNode(id)) return;
      auto el = sender.try_as<mux::UIElement>();
      wf::Point pt = el ? args.GetPosition(el) : wf::Point{0.0f, 0.0f};
      args.Handled(true);
      host->callbacks.on_secondary_tap(host->context, id, pt.X, pt.Y);
    });
  }
  if (props->has_drag_action && !node->has_drag_wired) {
    node->has_drag_wired = true;
    if (target == node->control) node->control_has_adhoc_events = true;
    target.PointerPressed([host, alive, id](wf::IInspectable const &sender, muxi::PointerRoutedEventArgs const &args) {
      if (!alive || !*alive) return;
      auto *n = host->FindNode(id);
      if (!n || !host->callbacks.on_drag) return;
      auto cur = args.GetCurrentPoint(host->root_container);
      if (!cur.Properties().IsLeftButtonPressed()) return;
      if (auto el = sender.try_as<mux::UIElement>()) {
        el.CapturePointer(args.Pointer());
      }
      n->drag_active = true;
      n->drag_start_x = cur.Position().X;
      n->drag_start_y = cur.Position().Y;
      if (!n->has_double_tap_wired) {
        args.Handled(true);
      }
      host->callbacks.on_drag(
          host->context, id, 0, n->drag_start_x, n->drag_start_y, n->drag_start_x, n->drag_start_y);
    });
    target.PointerMoved([host, alive, id](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &args) {
      if (!alive || !*alive) return;
      auto *n = host->FindNode(id);
      if (!n || !n->drag_active || !host->callbacks.on_drag) return;
      auto cur = args.GetCurrentPoint(host->root_container);
      args.Handled(true);
      host->callbacks.on_drag(
          host->context, id, 1, n->drag_start_x, n->drag_start_y, cur.Position().X, cur.Position().Y);
    });
    auto end_drag = [host, alive, id](wf::IInspectable const &sender, muxi::PointerRoutedEventArgs const &args) {
      if (!alive || !*alive) return;
      auto *n = host->FindNode(id);
      if (!n || !n->drag_active) return;
      n->drag_active = false;
      if (auto el = sender.try_as<mux::UIElement>()) {
        el.ReleasePointerCapture(args.Pointer());
      }
      if (host->callbacks.on_drag) {
        auto cur = args.GetCurrentPoint(host->root_container);
        host->callbacks.on_drag(
            host->context, id, 2, n->drag_start_x, n->drag_start_y, cur.Position().X, cur.Position().Y);
      }
    };
    target.PointerReleased(end_drag);
    target.PointerCaptureLost(end_drag);
  }
}

void CleanupVirtualListState(VirtualListState &state) {
  if (state.repeater) {
    state.repeater.ElementPrepared(state.prepared_token);
    state.repeater.ElementClearing(state.clearing_token);
    state.repeater.ItemsSource(nullptr);
    state.repeater.ItemTemplate(nullptr);
    state.repeater = nullptr;
  }
  if (state.factory) {
    for (auto &b : state.factory->recycle_pool) {
      if (b) b.Child(nullptr);
    }
    state.factory->recycle_pool.clear();
    state.factory = nullptr;
  }
  if (state.direct_grid && state.has_direct_grid_size_wired) {
    state.direct_grid.SizeChanged(state.direct_grid_size_token);
    state.has_direct_grid_size_wired = false;
  }
  for (auto &slot : state.direct_slots) {
    if (slot.border) slot.border.Child(nullptr);
  }
  state.direct_slots.clear();
  if (state.direct_stack) {
    state.direct_stack.Children().Clear();
    state.direct_stack = nullptr;
  }
  if (state.direct_grid) {
    state.direct_grid.Children().Clear();
    state.direct_grid = nullptr;
  }
  state.slot_root_nodes.clear();
  state.is_direct = false;
  state.is_direct_grid = false;
  state.direct_grid_cols = 0;
}

int32_t ComputeDirectGridLanes(const VirtualListState &state, double avail_extent) {
  if (state.grid_lanes > 0) return state.grid_lanes;
  if (state.grid_min_extent > 0.5) {
    const double extent = (avail_extent > 1.0) ? avail_extent : 720.0;
    const double cell = state.grid_min_extent + std::max(0.0, state.spacing);
    const int32_t lanes = static_cast<int32_t>(std::floor((extent + std::max(0.0, state.spacing)) / std::max(1.0, cell)));
    return std::max<int32_t>(1, lanes);
  }
  return 1;
}

void LayoutDirectGrid(VirtualListState &state, int32_t lanes, bool force_tracks = false) {
  if (!state.direct_grid) return;
  const int32_t n = static_cast<int32_t>(state.direct_slots.size());
  const int32_t safe_lanes = std::max<int32_t>(1, lanes);
  const uint32_t want_primary = static_cast<uint32_t>((n + safe_lanes - 1) / safe_lanes);
  const bool vertical = (state.axis != 0);
  auto rows = state.direct_grid.RowDefinitions();
  auto cols = state.direct_grid.ColumnDefinitions();
  if (vertical) {
    if (!force_tracks && state.direct_grid_cols == safe_lanes &&
        cols.Size() == static_cast<uint32_t>(safe_lanes) && rows.Size() == want_primary) {
      return;
    }
    state.direct_grid_cols = safe_lanes;
    if (cols.Size() != static_cast<uint32_t>(safe_lanes)) {
      cols.Clear();
      for (int32_t c = 0; c < safe_lanes; ++c) {
        muxc::ColumnDefinition cd;
        cd.Width(mux::GridLengthHelper::FromValueAndType(1.0, mux::GridUnitType::Star));
        cols.Append(cd);
      }
    }
    if (rows.Size() != want_primary) {
      rows.Clear();
      for (uint32_t r = 0; r < want_primary; ++r) {
        muxc::RowDefinition rd;
        rd.Height(mux::GridLengthHelper::Auto());
        rows.Append(rd);
      }
    }
    for (int32_t i = 0; i < n; ++i) {
      auto &b = state.direct_slots[static_cast<size_t>(i)].border;
      if (b) {
        muxc::Grid::SetRow(b, i / safe_lanes);
        muxc::Grid::SetColumn(b, i % safe_lanes);
      }
    }
  } else {
    if (!force_tracks && state.direct_grid_cols == safe_lanes &&
        rows.Size() == static_cast<uint32_t>(safe_lanes) && cols.Size() == want_primary) {
      return;
    }
    state.direct_grid_cols = safe_lanes;
    if (rows.Size() != static_cast<uint32_t>(safe_lanes)) {
      rows.Clear();
      for (int32_t r = 0; r < safe_lanes; ++r) {
        muxc::RowDefinition rd;
        rd.Height(mux::GridLengthHelper::Auto());
        rows.Append(rd);
      }
    }
    if (cols.Size() != want_primary) {
      cols.Clear();
      for (uint32_t c = 0; c < want_primary; ++c) {
        muxc::ColumnDefinition cd;
        cd.Width(mux::GridLengthHelper::Auto());
        cols.Append(cd);
      }
    }
    for (int32_t i = 0; i < n; ++i) {
      auto &b = state.direct_slots[static_cast<size_t>(i)].border;
      if (b) {
        muxc::Grid::SetRow(b, i % safe_lanes);
        muxc::Grid::SetColumn(b, i / safe_lanes);
      }
    }
  }
}

mux::UIElement BuildItemsRepeaterControl(SuiWinUIHost *host, uint32_t id, VirtualListState &state) {
  muxc::ItemsRepeater repeater;
  repeater.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
  repeater.VerticalCacheLength(0.25);
  repeater.HorizontalCacheLength(0.25);
  state.repeater = repeater;
  state.factory = winrt::make_self<SwiftRowElementFactory>(host, id);
  repeater.ItemTemplate(state.factory.as<mux::IElementFactory>());

  VirtualListState *vstate_raw = &state;
  state.prepared_token = repeater.ElementPrepared(
      [host, id, vstate_raw](
          muxc::ItemsRepeater const &,
          muxc::ItemsRepeaterElementPreparedEventArgs const &args) {
        if (!host || !host->callbacks.on_bind_row) return;
        auto slot_border = args.Element().try_as<muxc::Border>();
        if (!slot_border) return;
        uint64_t slot_id = winrt::unbox_value<uint64_t>(slot_border.Tag());
        int32_t row_index = args.Index();
        struct PreparedScope {
          SuiWinUIHost *h;
          explicit PreparedScope(SuiWinUIHost *host_ptr) : h(host_ptr) { h->in_element_prepared++; }
          ~PreparedScope() { h->in_element_prepared--; }
        } scope(host);
        uint32_t bound_root =
            host->callbacks.on_bind_row(host->context, id, slot_id, row_index);
        if (bound_root == 0) return;
        FlushDirtyLayouts(host);
        slot_border.VerticalAlignment(
            vstate_raw->axis == 0
                ? mux::VerticalAlignment::Stretch
                : mux::VerticalAlignment::Top);
        auto prev_it = vstate_raw->slot_root_nodes.find(slot_id);
        if (prev_it == vstate_raw->slot_root_nodes.end() || prev_it->second != bound_root) {
          if (auto row_el = host->OuterElement(bound_root)) {
            DetachFromParentVisual(row_el);
            slot_border.Child(row_el);
          }
          vstate_raw->slot_root_nodes[slot_id] = bound_root;
        }
        if (auto *bound_node = host->FindNode(bound_root)) {
          bound_node->virtual_list_id = id;
          SyncVirtualSlotChildLayout(host, bound_node);
        }
      });

  state.clearing_token = repeater.ElementClearing(
      [host, id](
          muxc::ItemsRepeater const &,
          muxc::ItemsRepeaterElementClearingEventArgs const &args) {
        if (!host || !host->callbacks.on_recycle_row) return;
        auto slot_border = args.Element().try_as<muxc::Border>();
        if (!slot_border) return;
        uint64_t slot_id = winrt::unbox_value<uint64_t>(slot_border.Tag());
        host->callbacks.on_recycle_row(host->context, id, slot_id);
      });
  state.is_direct = false;
  state.is_direct_grid = false;
  return repeater;
}

mux::UIElement BuildDirectVirtualPanel(
    SuiWinUIHost *host,
    uint32_t id,
    VirtualListState &state,
    int32_t axis,
    double spacing,
    int32_t grid_lanes,
    double grid_min_extent) {
  const bool want_grid = (grid_lanes > 0 || grid_min_extent > 0.5);
  state.is_direct = true;
  state.is_direct_grid = want_grid;
  state.axis = axis;
  state.spacing = spacing;
  state.grid_lanes = grid_lanes;
  state.grid_min_extent = grid_min_extent;
  state.direct_grid_cols = 0;

  if (want_grid) {
    muxc::Grid grid;
    grid.HorizontalAlignment(axis == 0 ? mux::HorizontalAlignment::Left : mux::HorizontalAlignment::Stretch);
    grid.RowSpacing(spacing);
    grid.ColumnSpacing(spacing);
    state.direct_grid = grid;
    if (grid_min_extent > 0.5 && grid_lanes == 0) {
      auto alive = host->alive;
      state.has_direct_grid_size_wired = true;
      state.direct_grid_size_token = grid.SizeChanged(
          [host, alive, id](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
            if (!alive || !*alive) return;
            auto vit = host->virtual_lists.find(id);
            if (vit == host->virtual_lists.end()) return;
            auto &st = *vit->second;
            if (!st.is_direct || !st.is_direct_grid || !st.direct_grid) return;
            const double extent = (st.axis == 0) ? e.NewSize().Height : e.NewSize().Width;
            if (extent <= 1.0) return;
            const int32_t cols = ComputeDirectGridLanes(st, extent);
            if (cols != st.direct_grid_cols) {
              LayoutDirectGrid(st, cols);
            }
          });
    }
    return grid;
  }

  muxc::StackPanel sp;
  sp.Orientation(axis == 0 ? muxc::Orientation::Horizontal : muxc::Orientation::Vertical);
  sp.Spacing(spacing);
  sp.HorizontalAlignment(axis == 0 ? mux::HorizontalAlignment::Left : mux::HorizontalAlignment::Stretch);
  state.direct_stack = sp;
  return sp;
}

void EnsureVirtualListControl(
    SuiWinUIHost *host,
    NodeRecord *node,
    int32_t count,
    int32_t axis,
    double spacing,
    int32_t grid_lanes,
    double grid_min_extent) {
  if (!host || !node || node->control) return;
  auto it = host->virtual_lists.find(node->id);
  if (it == host->virtual_lists.end()) {
    auto created = std::make_unique<VirtualListState>();
    it = host->virtual_lists.emplace(node->id, std::move(created)).first;
  }
  auto &state = *it->second;
  if (count >= 0 && count <= kDirectVirtualListMaxCount) {
    node->control = BuildDirectVirtualPanel(host, node->id, state, axis, spacing, grid_lanes, grid_min_extent);
  } else {
    node->control = BuildItemsRepeaterControl(host, node->id, state);
  }
}

void UpdateVirtualList(SuiWinUIHost *host, uint32_t list_id, const SuiWinUINodeProps *props) {
  auto it = host->virtual_lists.find(list_id);
  if (it == host->virtual_lists.end()) return;
  auto &state = *it->second;
  auto *node = host->FindNode(list_id);
  if (!node) return;

  const int32_t want_count = std::max<int32_t>(0, props->virtual_list_count);
  const bool want_grid =
      (props->virtual_list_grid_lanes > 0 || props->virtual_list_grid_min_extent > 0.5);

  // If a small direct panel outgrows the threshold (or switches between stack and grid),
  // tear down its direct slots cleanly and upgrade its underlying control.
  if (state.is_direct && (want_count > kDirectVirtualListMaxCount || want_grid != state.is_direct_grid)) {
    for (auto &slot : state.direct_slots) {
      if (host->callbacks.on_teardown_row) {
        host->callbacks.on_teardown_row(host->context, list_id, slot.slot_id);
      }
    }
    CleanupVirtualListState(state);
    state.count = -1;
    mux::UIElement next_ctrl = (want_count > kDirectVirtualListMaxCount)
        ? BuildItemsRepeaterControl(host, list_id, state)
        : BuildDirectVirtualPanel(
              host, list_id, state,
              props->virtual_list_axis, props->virtual_list_spacing,
              props->virtual_list_grid_lanes, props->virtual_list_grid_min_extent);
    SwapNodeControl(host, node, next_ctrl);
  }

  if (state.is_direct) {
    const bool layout_changed =
        state.axis != props->virtual_list_axis ||
        state.spacing != props->virtual_list_spacing ||
        state.grid_lanes != props->virtual_list_grid_lanes ||
        std::abs(state.grid_min_extent - props->virtual_list_grid_min_extent) > 0.5;
    state.axis = props->virtual_list_axis;
    state.spacing = props->virtual_list_spacing;
    state.grid_lanes = props->virtual_list_grid_lanes;
    state.grid_min_extent = props->virtual_list_grid_min_extent;

    if (layout_changed) {
      if (state.direct_stack) {
        state.direct_stack.Orientation(
            state.axis == 0 ? muxc::Orientation::Horizontal : muxc::Orientation::Vertical);
        state.direct_stack.Spacing(state.spacing);
        state.direct_stack.HorizontalAlignment(
            state.axis == 0 ? mux::HorizontalAlignment::Left : mux::HorizontalAlignment::Stretch);
      } else if (state.direct_grid) {
        state.direct_grid.RowSpacing(state.spacing);
        state.direct_grid.ColumnSpacing(state.spacing);
        state.direct_grid.HorizontalAlignment(
            state.axis == 0 ? mux::HorizontalAlignment::Left : mux::HorizontalAlignment::Stretch);
      }
    }

    auto children = state.direct_grid
        ? state.direct_grid.Children()
        : (state.direct_stack ? state.direct_stack.Children() : wfc::IVector<mux::UIElement>{nullptr});
    if (children) {
      const int32_t old_count = static_cast<int32_t>(state.direct_slots.size());
      if (want_count < old_count) {
        for (int32_t i = old_count - 1; i >= want_count; --i) {
          auto &slot = state.direct_slots[static_cast<size_t>(i)];
          if (slot.border) {
            uint32_t idx = 0;
            if (children.IndexOf(slot.border, idx)) {
              children.RemoveAt(idx);
            }
            slot.border.Child(nullptr);
          }
          if (host->callbacks.on_teardown_row) {
            host->callbacks.on_teardown_row(host->context, list_id, slot.slot_id);
          }
        }
        state.direct_slots.resize(static_cast<size_t>(want_count));
      } else if (want_count > old_count && host->callbacks.on_bind_row) {
        state.direct_slots.reserve(static_cast<size_t>(want_count));
        struct BatchScope {
          SuiWinUIHost *h;
          explicit BatchScope(SuiWinUIHost *host_ptr) : h(host_ptr) { h->in_element_prepared++; }
          ~BatchScope() { h->in_element_prepared--; }
        } scope(host);
        std::vector<uint32_t> newly_bound;
        newly_bound.reserve(static_cast<size_t>(want_count - old_count));
        for (int32_t row_idx = old_count; row_idx < want_count; ++row_idx) {
          const uint64_t slot_id = state.next_direct_slot_id++;
          uint32_t bound_root = host->callbacks.on_bind_row(host->context, list_id, slot_id, row_idx);
          muxc::Border slot_border;
          slot_border.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
          slot_border.VerticalAlignment(
              state.axis == 0 ? mux::VerticalAlignment::Stretch : mux::VerticalAlignment::Top);
          if (bound_root != 0) {
            if (auto row_el = host->OuterElement(bound_root)) {
              DetachFromParentVisual(row_el);
              slot_border.Child(row_el);
            }
            if (auto *bound_node = host->FindNode(bound_root)) {
              bound_node->virtual_list_id = list_id;
            }
            newly_bound.push_back(bound_root);
          }
          children.Append(slot_border);
          state.direct_slots.push_back(VirtualListState::DirectSlot{slot_id, bound_root, slot_border});
        }
        // Let the outer `winui_impl_host_commit` flush dirty layouts once for
        // the entire render pass rather than flushing mid-batch.
        for (uint32_t rid : newly_bound) {
          if (auto *bn = host->FindNode(rid)) {
            MarkLayoutDirty(host, bn, false);
          }
        }
      }
      if (state.is_direct_grid && state.direct_grid) {
        const double cur_ext = (state.axis == 0)
            ? state.direct_grid.ActualHeight()
            : state.direct_grid.ActualWidth();
        const int32_t lanes = ComputeDirectGridLanes(state, cur_ext);
        LayoutDirectGrid(state, lanes, layout_changed || want_count != old_count);
      }
    }
    state.count = want_count;
    state.revision = props->virtual_list_revision;
    return;
  }

  bool layout_changed =
      state.axis != props->virtual_list_axis ||
      state.spacing != props->virtual_list_spacing ||
      state.grid_lanes != props->virtual_list_grid_lanes ||
      std::abs(state.grid_min_extent - props->virtual_list_grid_min_extent) > 0.5;

  if (layout_changed || !state.repeater.Layout()) {
    state.axis = props->virtual_list_axis;
    state.spacing = props->virtual_list_spacing;
    state.grid_lanes = props->virtual_list_grid_lanes;
    state.grid_min_extent = props->virtual_list_grid_min_extent;
    if (want_grid) {
      muxc::UniformGridLayout grid_layout;
      grid_layout.Orientation(
          state.axis == 0 ? muxc::Orientation::Vertical : muxc::Orientation::Horizontal);
      grid_layout.MinRowSpacing(state.spacing);
      grid_layout.MinColumnSpacing(state.spacing);
      if (state.axis == 1) {
        grid_layout.ItemsStretch(muxc::UniformGridLayoutItemsStretch::Fill);
        if (state.grid_min_extent > 0.5) {
          grid_layout.MinItemWidth(state.grid_min_extent);
        } else if (state.grid_lanes > 0) {
          grid_layout.MaximumRowsOrColumns(state.grid_lanes);
        }
      } else {
        if (state.grid_lanes > 0) {
          grid_layout.MaximumRowsOrColumns(state.grid_lanes);
        }
        if (state.grid_min_extent > 0.5) {
          grid_layout.MinItemHeight(state.grid_min_extent);
        }
      }
      state.repeater.Layout(grid_layout);
    } else {
      muxc::StackLayout stack_layout;
      stack_layout.Orientation(
          state.axis == 0 ? muxc::Orientation::Horizontal : muxc::Orientation::Vertical);
      stack_layout.Spacing(state.spacing);
      state.repeater.Layout(stack_layout);
    }
  }

  if (state.count != want_count) {
    state.count = want_count;
    auto range_vec = winrt::make<SwiftRangeVector>(static_cast<uint32_t>(want_count));
    state.repeater.ItemsSource(range_vec);
  }
  state.revision = props->virtual_list_revision;
}

} // namespace

NodeRecord *SuiWinUIHost::FindNode(uint32_t id) {
  auto it = nodes.find(id);
  return it != nodes.end() ? it->second.get() : nullptr;
}

mux::UIElement SuiWinUIHost::OuterElement(uint32_t id) {
  auto *n = FindNode(id);
  return n ? n->Outer() : nullptr;
}

#define WINUI_EXPORT extern "C" __declspec(dllexport)

WINUI_EXPORT const char *winui_impl_last_error(void) {
  return g_last_error.c_str();
}

WINUI_EXPORT int32_t winui_impl_bootstrap(void) {
  if (g_bootstrapped) return 1;
  wchar_t dbg[8]{};
  g_debug = GetEnvironmentVariableW(L"CROSS_SWIFTUI_WINUI_DEBUG", dbg, 8) > 0 && dbg[0] == L'1';
  DebugLog("bootstrap: enter");
  try {
    HRESULT hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (FAILED(hr) && hr != RPC_E_CHANGED_MODE) {
      char buf[128];
      snprintf(buf, sizeof(buf), "CoInitializeEx failed: 0x%08lX", static_cast<unsigned long>(hr));
      SetLastErrorMessage(buf);
      return 0;
    }
    DebugLog("bootstrap: CoInitializeEx ok");

    PACKAGE_VERSION min_ver{};
    min_ver.Version = WINDOWSAPPSDK_RUNTIME_VERSION_UINT64;
    hr = MddBootstrapInitialize2(
        WINDOWSAPPSDK_RELEASE_MAJORMINOR,
        WINDOWSAPPSDK_RELEASE_VERSION_TAG_W,
        min_ver,
        MddBootstrapInitializeOptions_None);
    if (FAILED(hr)) {
      // Retry with minor-only floor (0.0.0.0) to accept any installed servicing version of this major.minor.
      PACKAGE_VERSION any_ver{};
      hr = MddBootstrapInitialize2(
          WINDOWSAPPSDK_RELEASE_MAJORMINOR,
          WINDOWSAPPSDK_RELEASE_VERSION_TAG_W,
          any_ver,
          MddBootstrapInitializeOptions_None);
    }
    if (FAILED(hr)) {
      char buf[160];
      snprintf(buf, sizeof(buf),
               "MddBootstrapInitialize2(0x%08X) failed: 0x%08lX",
               static_cast<unsigned>(WINDOWSAPPSDK_RELEASE_MAJORMINOR),
               static_cast<unsigned long>(hr));
      SetLastErrorMessage(buf);
      return 0;
    }
    g_mdd_initialized = true;
    DebugLog("bootstrap: MddBootstrapInitialize2 ok");

    if (!muid::DispatcherQueue::GetForCurrentThread()) {
      g_dispatcher_controller = muid::DispatcherQueueController::CreateOnCurrentThread();
      DebugLog("bootstrap: DispatcherQueueController created");
    }
    try {
      g_xaml_app = winrt::make_self<HostXamlApplication>();
      DebugLog("bootstrap: HostXamlApplication created");
    } catch (winrt::hresult_error const &e) {
      DebugLog(("bootstrap: HostXamlApplication skipped: " + HStringToUtf8(e.message())).c_str());
    }
    g_xaml_manager = muxh::WindowsXamlManager::InitializeForCurrentThread();
    DebugLog("bootstrap: WindowsXamlManager ok");
    if (g_xaml_app) {
      try {
        g_xaml_app->Resources().MergedDictionaries().Append(muxc::XamlControlsResources());
        DebugLog("bootstrap: XamlControlsResources merged into Application ok");
      } catch (winrt::hresult_error const &e) {
        DebugLog(("bootstrap: XamlControlsResources merge skipped: " + HStringToUtf8(e.message())).c_str());
      }
    }
    g_bootstrapped = true;
    g_last_error.clear();
    return 1;
  } catch (winrt::hresult_error const &e) {
    SetLastErrorMessage("WinUI bootstrap hresult_error: " + HStringToUtf8(e.message()));
    return 0;
  } catch (std::exception const &e) {
    SetLastErrorMessage(std::string("WinUI bootstrap exception: ") + e.what());
    return 0;
  }
}

WINUI_EXPORT void winui_impl_shutdown(void) {
  if (!g_bootstrapped) return;
  try {
    if (g_xaml_manager) {
      g_xaml_manager.Close();
      g_xaml_manager = nullptr;
    }
    g_dispatcher_controller = nullptr;
  } catch (...) {
  }
  if (g_mdd_initialized) {
    MddBootstrapShutdown();
    g_mdd_initialized = false;
  }
  g_bootstrapped = false;
}

constexpr UINT_PTR kTransparentHwndSubclassId = 0x53554957u;
constexpr UINT_PTR kFocusForwardSubclassId = 0x53554958u;

WINUI_EXPORT void winui_impl_host_resize(SuiWinUIHost *host, int32_t width_px, int32_t height_px);

LRESULT CALLBACK FocusForwardSubclassProc(
    HWND hwnd,
    UINT msg,
    WPARAM wParam,
    LPARAM lParam,
    UINT_PTR uIdSubclass,
    DWORD_PTR dwRefData) {
  if (msg == WM_SETFOCUS) {
    auto *host = reinterpret_cast<SuiWinUIHost *>(dwRefData);
    if (host && host->xaml_source) {
      try {
        if (auto br = host->xaml_source.SiteBridge()) {
          HWND bh = mui::GetWindowFromWindowId(br.WindowId());
          if (bh && IsWindow(bh) && IsWindowVisible(bh) && GetFocus() != bh) {
            SetFocus(bh);
          }
        }
        if (host->root_container && host->focus_sink && host->focus_sink.IsLoaded()) {
          auto xr = host->root_container.XamlRoot();
          if (xr && !muxi::FocusManager::GetFocusedElement(xr)) {
            host->focus_sink.Focus(mux::FocusState::Programmatic);
          }
        }
      } catch (...) {
      }
    }
  } else if (msg == WM_NCDESTROY) {
    RemoveWindowSubclass(hwnd, FocusForwardSubclassProc, uIdSubclass);
  }
  return DefSubclassProc(hwnd, msg, wParam, lParam);
}

LRESULT CALLBACK TransparentHwndSubclassProc(
    HWND hwnd,
    UINT msg,
    WPARAM wParam,
    LPARAM lParam,
    UINT_PTR uIdSubclass,
    DWORD_PTR dwRefData) {
  if (msg == WM_ERASEBKGND) {
    HDC hdc = reinterpret_cast<HDC>(wParam);
    RECT rc{};
    if (hdc && GetClientRect(hwnd, &rc)) {
      FillRect(hdc, &rc, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
      return 1;
    }
  } else if (msg == WM_PAINT) {
    PAINTSTRUCT ps{};
    HDC hdc = BeginPaint(hwnd, &ps);
    if (hdc) {
      FillRect(hdc, &ps.rcPaint, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
    }
    EndPaint(hwnd, &ps);
    return 0;
  } else if (msg == WM_SHOWWINDOW && wParam == TRUE) {
    auto *host = reinterpret_cast<SuiWinUIHost *>(dwRefData);
    if (host && host->alive) {
      auto alive = host->alive;
      if (auto dq = muid::DispatcherQueue::GetForCurrentThread()) {
        dq.TryEnqueue([host, alive]() {
          if (!alive || !*alive) return;
          winui_impl_host_resize(host, 0, 0);
        });
      }
    }
  } else if (msg == WM_NCDESTROY) {
    RemoveWindowSubclass(hwnd, TransparentHwndSubclassProc, uIdSubclass);
  }
  return DefSubclassProc(hwnd, msg, wParam, lParam);
}

void EnsureDirectCompositionHwnd(
    HWND hwnd,
    bool transparent_frameless,
    bool is_dark,
    SuiWinUIHost *host = nullptr) {
  if (!hwnd || !IsWindow(hwnd)) return;
  bool style_changed = false;
  LONG_PTR st = GetWindowLongPtrW(hwnd, GWL_STYLE);
  if (!(st & WS_CLIPCHILDREN)) {
    SetWindowLongPtrW(hwnd, GWL_STYLE, st | WS_CLIPCHILDREN);
    style_changed = true;
  }
  LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
  if (ex & WS_EX_LAYERED) {
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex & ~WS_EX_LAYERED);
    style_changed = true;
    DebugLog("hwnd: stripped WS_EX_LAYERED for DirectComposition");
  }
  if (style_changed) {
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }
  // Disable any ACCENT_ENABLE_TRANSPARENTGRADIENT (alpha=0) previously set by nativeapi
  // for legacy GDI+ layered rendering, which would otherwise make DirectComposition invisible.
  struct AccentPolicy { int AccentState; int AccentFlags; uint32_t GradientColor; int AnimationId; };
  struct WindowCompAttrData { int Attribute; void *Data; size_t SizeOfData; };
  using FnSetWCA = BOOL(WINAPI *)(HWND, WindowCompAttrData *);
  if (auto hUser = GetModuleHandleW(L"user32.dll")) {
    if (auto fn = reinterpret_cast<FnSetWCA>(GetProcAddress(hUser, "SetWindowCompositionAttribute"))) {
      AccentPolicy ap{0 /* ACCENT_DISABLED */, 0, 0, 0};
      WindowCompAttrData data{19 /* WCA_ACCENT_POLICY */, &ap, sizeof(ap)};
      fn(hwnd, &data);
    }
  }
  BOOL dark_val = is_dark ? TRUE : FALSE;
  DwmSetWindowAttribute(hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark_val, sizeof(dark_val));
  if (transparent_frameless) {
    DWORD corner = 1; /* DWMWCP_DONOTROUND */
    DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &corner, sizeof(corner));
    COLORREF border_none = 0xFFFFFFFEu; /* DWMWA_COLOR_NONE */
    DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &border_none, sizeof(border_none));
    MARGINS m{-1, -1, -1, -1};
    DwmExtendFrameIntoClientArea(hwnd, &m);
    SetWindowSubclass(
        hwnd, TransparentHwndSubclassProc, kTransparentHwndSubclassId,
        reinterpret_cast<DWORD_PTR>(host));
    InvalidateRect(hwnd, nullptr, TRUE);
  } else {
    RemoveWindowSubclass(hwnd, TransparentHwndSubclassProc, kTransparentHwndSubclassId);
    MARGINS m{0, 0, 0, 0};
    DwmExtendFrameIntoClientArea(hwnd, &m);
  }
}

void ApplyRootContentLayout(SuiWinUIHost *host) {
  if (!host || !host->root_node_id) return;
  auto el = host->OuterElement(host->root_node_id);
  if (!el) return;
  auto fe = el.try_as<mux::FrameworkElement>();
  if (!fe) return;
  if (host->is_transparent && host->has_content_layout &&
      host->content_width > 0.5 && host->content_height > 0.5) {
    fe.HorizontalAlignment(mux::HorizontalAlignment::Left);
    fe.VerticalAlignment(mux::VerticalAlignment::Top);
    fe.Width(host->content_width);
    fe.Height(host->content_height);
    fe.Margin(mux::ThicknessHelper::FromLengths(
        host->content_offset_x, host->content_offset_y, 0.0, 0.0));
  } else {
    fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
    const double nan = std::numeric_limits<double>::quiet_NaN();
    fe.Width(nan);
    fe.Height(nan);
    fe.Margin(mux::ThicknessHelper::FromUniformLength(0.0));
  }
}

void SyncTransparentRootWindowChrome(SuiWinUIHost *host, NodeRecord *node) {
  if (!host || !node || host->root_node_id != node->id) return;
  const bool want_root_chrome =
      host->is_transparent && node->is_clipped &&
      (node->is_capsule_radius || node->clip_radius > 0.5);
  if (want_root_chrome) {
    if (!node->has_shadow || node->is_window_root_shadow) {
      node->has_shadow = true;
      node->is_window_root_shadow = true;
      node->shadow_argb = host->is_dark ? 0x7A000000u : 0x2E000000u;
      node->shadow_radius = 20.0;
      node->shadow_offset_x = 0.0;
      node->shadow_offset_y = 8.0;
      EnsureShadowHost(host, node);
    }
    if (node->shadow_host) {
      if (!node->rim_overlay) {
        muxc::Border rim;
        rim.IsHitTestVisible(false);
        rim.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
        rim.VerticalAlignment(mux::VerticalAlignment::Stretch);
        rim.BorderThickness(mux::ThicknessHelper::FromUniformLength(1.0));
        node->shadow_host.Children().Append(rim);
        node->rim_overlay = rim;
      }
      node->rim_overlay.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(node->clip_radius));
      node->rim_overlay.BorderBrush(ArgbToBrush(host->is_dark ? 0x28FFFFFFu : 0x18000000u));
      node->rim_overlay.Visibility(mux::Visibility::Visible);
    }
    if (node->shadow_canvas && node->shadow_canvas.ActualWidth() > 0.5) {
      UpdateCompositionShadow(
          node, node->shadow_canvas.ActualWidth(), node->shadow_canvas.ActualHeight());
    }
  } else {
    if (node->is_window_root_shadow) {
      node->is_window_root_shadow = false;
      node->has_shadow = false;
      node->shadow_radius = 0.0;
      UpdateCompositionShadow(node, 0.0, 0.0);
    }
    if (node->rim_overlay) {
      node->rim_overlay.Visibility(mux::Visibility::Collapsed);
    }
  }
}

void RaiseSiteBridgeToTop(SuiWinUIHost *host) {
  if (!host || !host->xaml_source || host->site_bridge_raised) return;
  try {
    auto bridge = host->xaml_source.SiteBridge();
    if (!bridge) return;
    HWND bridge_hwnd = mui::GetWindowFromWindowId(bridge.WindowId());
    if (bridge_hwnd && IsWindow(bridge_hwnd)) {
      const bool visible = IsWindowVisible(bridge_hwnd) != FALSE;
      const bool on_top = (!host->hwnd || GetTopWindow(host->hwnd) == bridge_hwnd);
      if (visible && on_top) {
        host->site_bridge_raised = true;
        return;
      }
      bridge.Show();
      SetWindowPos(bridge_hwnd, HWND_TOP, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
      host->site_bridge_raised = true;
    } else {
      bridge.Show();
    }
  } catch (...) {
  }
}

WINUI_EXPORT SuiWinUIHost *winui_impl_host_create(
    void *hwnd_ptr,
    const SuiWinUICallbacks *callbacks,
    void *context) {
  if (!g_bootstrapped && !winui_impl_bootstrap()) {
    return nullptr;
  }
  try {
    DebugLog("host_create: enter");
    auto host = std::make_unique<SuiWinUIHost>();
    host->hwnd = static_cast<HWND>(hwnd_ptr);
    if (callbacks) host->callbacks = *callbacks;
    host->context = context;

    EnsureDirectCompositionHwnd(host->hwnd, false, false);
    auto window_id = mui::GetWindowIdFromWindow(host->hwnd);
    DebugLog("host_create: creating DesktopWindowXamlSource");
    host->xaml_source = muxh::DesktopWindowXamlSource();
    DebugLog("host_create: Initialize(window_id)");
    host->xaml_source.Initialize(window_id);
    DebugLog("host_create: creating root Grid");

    muxc::Grid root_grid;
    root_grid.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
    root_grid.VerticalAlignment(mux::VerticalAlignment::Stretch);
    muxc::ContentControl focus_sink;
    focus_sink.Width(1.0);
    focus_sink.Height(1.0);
    focus_sink.Opacity(0.0);
    focus_sink.HorizontalAlignment(mux::HorizontalAlignment::Left);
    focus_sink.VerticalAlignment(mux::VerticalAlignment::Top);
    focus_sink.IsTabStop(true);
    root_grid.Children().Append(focus_sink);
    host->focus_sink = focus_sink;
    host->root_container = root_grid;
    SuiWinUIHost *host_raw = host.get();
    root_grid.PreviewKeyDown([host_raw](wf::IInspectable const &, muxi::KeyRoutedEventArgs const &args) {
      if (!host_raw || !host_raw->callbacks.on_key_down) return;
      int32_t raw_vk = static_cast<int32_t>(args.Key());
      int32_t orig_vk = static_cast<int32_t>(args.OriginalKey());
      int32_t vk = ((raw_vk == 0 || raw_vk == 229) && orig_vk != 0 && orig_vk != 229) ? orig_vk : raw_vk;
      uint32_t sc = args.KeyStatus().ScanCode;
      if ((vk == 0 || vk == 229) && sc != 0) {
        UINT mapped = MapVirtualKeyW(sc, MAPVK_VSC_TO_VK);
        if (mapped != 0) vk = static_cast<int32_t>(mapped);
      }
      int32_t mods = 0;
      if (GetKeyState(VK_SHIFT) & 0x8000) mods |= 1;
      if (GetKeyState(VK_CONTROL) & 0x8000) mods |= 2;
      if (GetKeyState(VK_MENU) & 0x8000) mods |= 4;
      if ((GetKeyState(VK_LWIN) & 0x8000) || (GetKeyState(VK_RWIN) & 0x8000)) mods |= 8;
      int32_t handled = host_raw->callbacks.on_key_down(host_raw->context, vk, mods);
      if (handled != 0) {
        args.Handled(true);
      }
    });
    DebugLog("host_create: setting xaml_source.Content");
    host->xaml_source.Content(root_grid);
    if (g_debug) {
      char buf[128];
      snprintf(buf, sizeof(buf), "host_create: Content ok xr=%d loaded=%d",
               root_grid.XamlRoot() != nullptr ? 1 : 0,
               root_grid.IsLoaded() ? 1 : 0);
      DebugLog(buf);
    }

    RECT rc{};
    if (GetClientRect(host->hwnd, &rc)) {
      winrt::Windows::Graphics::RectInt32 rect{
          0, 0,
          std::max<int32_t>(1, rc.right - rc.left),
          std::max<int32_t>(1, rc.bottom - rc.top)};
      host->xaml_source.SiteBridge().MoveAndResize(rect);
    }
    if (host->hwnd && IsWindow(host->hwnd)) {
      SetWindowSubclass(
          host->hwnd, FocusForwardSubclassProc, kFocusForwardSubclassId,
          reinterpret_cast<DWORD_PTR>(host.get()));
    }
    return host.release();
  } catch (winrt::hresult_error const &e) {
    SetLastErrorMessage("DesktopWindowXamlSource init failed: " + HStringToUtf8(e.message()));
    return nullptr;
  } catch (std::exception const &e) {
    SetLastErrorMessage(std::string("host_create exception: ") + e.what());
    return nullptr;
  }
}

WINUI_EXPORT void winui_impl_host_destroy(SuiWinUIHost *host) {
  if (!host) return;
  if (host->alive) *host->alive = false;
  DebugLog("host_destroy: enter");
  try {
    if (host->hwnd && IsWindow(host->hwnd)) {
      RemoveWindowSubclass(host->hwnd, FocusForwardSubclassProc, kFocusForwardSubclassId);
      RemoveWindowSubclass(host->hwnd, TransparentHwndSubclassProc, kTransparentHwndSubclassId);
    }
    for (auto &kv : host->virtual_lists) {
      CleanupVirtualListState(*kv.second);
    }
    host->virtual_lists.clear();
    host->dirty_layout_nodes.clear();
    host->nodes.clear();
    host->image_cache.clear();
    host->image_cache_order.clear();
    host->brush_cache.clear();
    host->font_family_cache.clear();
    host->gradient_bitmap_cache.clear();
    host->linear_gradient_cache.clear();
    host->path_mini_cache.clear();
    host->pool_textbox_single.clear();
    host->pool_textbox_multi.clear();
    host->pool_passwordbox.clear();
    host->pool_flat_button.clear();
    host->pool_default_button.clear();
    host->pool_slider.clear();
    host->pool_switch.clear();
    host->pool_checkbox.clear();
    host->pool_combobox.clear();
    host->pool_progress_bar.clear();
    host->pool_progress_ring.clear();
    host->flat_button_template = nullptr;
    host->flat_toggle_button_template = nullptr;
    host->mac_slider_template = nullptr;
    host->plain_textbox_template = nullptr;
    host->plain_multiline_textbox_template = nullptr;
    host->plain_passwordbox_template = nullptr;
    host->transparent_brush = nullptr;
    if (host->xaml_source) {
      host->xaml_source.Content(nullptr);
      host->xaml_source.Close();
      host->xaml_source = nullptr;
    }
  } catch (...) {
  }
  delete host;
}

WINUI_EXPORT void winui_impl_host_resize(SuiWinUIHost *host, int32_t width_px, int32_t height_px) {
  if (!host || !host->xaml_source) return;
  try {
    int32_t w = width_px;
    int32_t h = height_px;
    if (w <= 0 || h <= 0) {
      RECT rc{};
      if (host->hwnd && GetClientRect(host->hwnd, &rc)) {
        w = rc.right - rc.left;
        h = rc.bottom - rc.top;
      }
    }
    winrt::Windows::Graphics::RectInt32 rect{
        0, 0, std::max<int32_t>(1, w), std::max<int32_t>(1, h)};
    host->xaml_source.SiteBridge().MoveAndResize(rect);
    EnsureDirectCompositionHwnd(host->hwnd, host->is_transparent, host->is_dark, host);
    host->site_bridge_raised = false;
    RaiseSiteBridgeToTop(host);
    FlushDirtyLayouts(host);
    ApplyRootContentLayout(host);
    host->root_layout_dirty = false;
    if (host->root_container) host->root_container.UpdateLayout();
    if (g_debug) {
      LONG_PTR st = host->hwnd ? GetWindowLongPtrW(host->hwnd, GWL_STYLE) : 0;
      LONG_PTR ex = host->hwnd ? GetWindowLongPtrW(host->hwnd, GWL_EXSTYLE) : 0;
      HWND bh = nullptr;
      RECT brc{};
      BOOL bvis = FALSE;
      if (auto br = host->xaml_source.SiteBridge()) {
        bh = mui::GetWindowFromWindowId(br.WindowId());
        if (bh) {
          bvis = IsWindowVisible(bh);
          GetWindowRect(bh, &brc);
        }
      }
      char buf[320];
      float site_w = -1, site_h = -1;
      bool site_vis = false;
      if (auto br = host->xaml_source.SiteBridge()) {
        auto sz = br.SiteView().ActualSize();
        site_w = sz.x;
        site_h = sz.y;
        site_vis = br.IsVisible();
      }
      snprintf(buf, sizeof(buf),
               "host_resize: %dx%d nodes=%zu root=%u xr=%d loaded=%d vis=%d siteVis=%d site=%.0fx%.0f actual=%.0fx%.0f",
               rect.Width, rect.Height, host->nodes.size(), host->root_node_id,
               (host->root_container && host->root_container.XamlRoot() != nullptr) ? 1 : 0,
               (host->root_container && host->root_container.IsLoaded()) ? 1 : 0,
               static_cast<int>(bvis),
               site_vis ? 1 : 0, site_w, site_h,
               host->root_container ? host->root_container.ActualWidth() : -1.0,
               host->root_container ? host->root_container.ActualHeight() : -1.0);
      DebugLog(buf);
    }
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_host_set_root(SuiWinUIHost *host, uint32_t root_node_id) {
  if (!host || !host->root_container) return;
  try {
    uint32_t prev_root_id = host->root_node_id;
    if (prev_root_id != 0 && prev_root_id != root_node_id) {
      if (auto prev_el = host->OuterElement(prev_root_id)) {
        DetachFromParentVisual(prev_el);
      }
    }
    host->root_node_id = root_node_id;
    host->site_bridge_raised = false;
    if (auto el = host->OuterElement(root_node_id)) {
      uint32_t existing_idx = 0;
      if (!host->root_container.Children().IndexOf(el, existing_idx)) {
        DetachFromParentVisual(el);
        uint32_t insert_at = host->focus_sink ? 1u : 0u;
        if (insert_at > host->root_container.Children().Size()) {
          insert_at = host->root_container.Children().Size();
        }
        host->root_container.Children().InsertAt(insert_at, el);
      }
      if (auto *root_node = host->FindNode(root_node_id)) {
        root_node->is_attached_visual = true;
        SyncTransparentRootWindowChrome(host, root_node);
      }
      ApplyRootContentLayout(host);
      host->root_layout_dirty = false;
      if (g_debug) {
        char buf[96];
        snprintf(buf, sizeof(buf), "host_set_root(%u): xr=%d",
                 root_node_id, host->root_container.XamlRoot() != nullptr ? 1 : 0);
        DebugLog(buf);
      }
    }
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_host_set_theme(SuiWinUIHost *host, int32_t is_dark) {
  if (!host || !host->root_container) return;
  try {
    host->is_dark = (is_dark > 0);
    if (is_dark < 0) {
      host->root_container.RequestedTheme(mux::ElementTheme::Default);
    } else if (is_dark > 0) {
      host->root_container.RequestedTheme(mux::ElementTheme::Dark);
    } else {
      host->root_container.RequestedTheme(mux::ElementTheme::Light);
    }
    if (host->hwnd && IsWindow(host->hwnd)) {
      BOOL dark_val = host->is_dark ? TRUE : FALSE;
      if (FAILED(DwmSetWindowAttribute(
              host->hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark_val, sizeof(dark_val)))) {
        DwmSetWindowAttribute(host->hwnd, 19, &dark_val, sizeof(dark_val));
      }
      SetWindowPos(host->hwnd, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
      RedrawWindow(host->hwnd, nullptr, nullptr, RDW_FRAME | RDW_INVALIDATE);
    }
    if (auto *root_node = host->FindNode(host->root_node_id)) {
      SyncTransparentRootWindowChrome(host, root_node);
    }
    for (auto &kv : host->nodes) {
      if (kv.second->kind == SUI_WINUI_NODE_PROGRESS) {
        if (kv.second->progress_track) {
          auto fe = kv.second->control.try_as<mux::FrameworkElement>();
          UpdateDeterminateProgressBar(
              host, kv.second.get(), fe ? fe.ActualWidth() : 0.0, fe ? fe.ActualHeight() : 5.0);
        } else if (kv.second->progress_ring && !kv.second->toggle_has_tint) {
          kv.second->progress_ring.Foreground(
              ArgbToBrush(host->is_dark ? 0x88FFFFFFu : 0x7A000000u));
        }
      } else if (kv.second->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        UpdateCustomTextFieldChrome(host, kv.second.get());
      } else if (kv.second->kind == SUI_WINUI_NODE_TOGGLE) {
        UpdateMacSwitchVisual(host, kv.second.get());
      } else if (kv.second->kind == SUI_WINUI_NODE_CHECKBOX) {
        UpdateMacCheckBoxVisual(host, kv.second.get());
      } else if (kv.second->kind == SUI_WINUI_NODE_SLIDER) {
        UpdateMacSliderVisual(host, kv.second.get());
      }
    }
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_host_set_background(SuiWinUIHost *host, int32_t has_bg, uint32_t argb) {
  if (!host || !host->root_container) return;
  try {
    if (g_debug) {
      char buf[96];
      snprintf(buf, sizeof(buf), "host_set_bg(%d): before xr=%d",
               has_bg, host->root_container.XamlRoot() != nullptr ? 1 : 0);
      DebugLog(buf);
    }
    if (has_bg) {
      host->is_transparent = false;
      EnsureDirectCompositionHwnd(host->hwnd, false, host->is_dark, host);
      host->root_container.Background(ArgbToBrush(argb));
    } else {
      host->is_transparent = true;
      EnsureDirectCompositionHwnd(host->hwnd, true, host->is_dark, host);
      host->root_container.Background(nullptr);
    }
    if (auto *root_node = host->FindNode(host->root_node_id)) {
      SyncTransparentRootWindowChrome(host, root_node);
    }
    ApplyRootContentLayout(host);
    host->root_layout_dirty = false;
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_host_set_content_layout(
    SuiWinUIHost *host,
    double offset_x,
    double offset_y,
    double width,
    double height) {
  if (!host) return;
  try {
    host->content_offset_x = std::isfinite(offset_x) ? std::max(0.0, offset_x) : 0.0;
    host->content_offset_y = std::isfinite(offset_y) ? std::max(0.0, offset_y) : 0.0;
    host->content_width = std::isfinite(width) ? width : 0.0;
    host->content_height = std::isfinite(height) ? height : 0.0;
    host->has_content_layout = (host->content_width > 0.5 && host->content_height > 0.5);
    ApplyRootContentLayout(host);
    host->root_layout_dirty = false;
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_host_focus_primary_input(SuiWinUIHost *host) {
  if (!host || !host->xaml_source) return;
  try {
    if (auto br = host->xaml_source.SiteBridge()) {
      HWND bh = mui::GetWindowFromWindowId(br.WindowId());
      if (bh && IsWindow(bh) && IsWindowVisible(bh)) {
        SetFocus(bh);
      }
    }
    NodeRecord *target = host->focused_input_node_id
        ? host->FindNode(host->focused_input_node_id)
        : nullptr;
    if (!target) {
      for (auto &kv : host->nodes) {
        if (kv.second->kind == SUI_WINUI_NODE_TEXT_FIELD) {
          target = kv.second.get();
          break;
        }
      }
    }
    if (target) {
      if (auto ctrl = target->control.try_as<muxc::Control>()) {
        if (ctrl.IsLoaded()) {
          ctrl.Focus(mux::FocusState::Programmatic);
        }
      }
    }
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_node_create(SuiWinUIHost *host, uint32_t id, uint8_t kind) {
  if (!host) return;
  try {
    auto rec = std::make_unique<NodeRecord>();
    rec->id = id;
    rec->kind = kind;

    switch (kind) {
      case SUI_WINUI_NODE_CONTAINER:
      case SUI_WINUI_NODE_SHAPE: {
        muxc::Border border;
        rec->control = border;
        break;
      }
      case SUI_WINUI_NODE_VSTACK:
      case SUI_WINUI_NODE_HSTACK:
      case SUI_WINUI_NODE_ZSTACK:
      case SUI_WINUI_NODE_GRID: {
        muxc::Grid grid;
        rec->control = grid;
        break;
      }
      case SUI_WINUI_NODE_SPACER: {
        muxc::Grid spacer;
        spacer.IsHitTestVisible(false);
        rec->control = spacer;
        break;
      }
      case SUI_WINUI_NODE_SCROLL_VIEW: {
        // Variant (vertical vs horizontal ScrollViewer) is acquired lazily from
        // the matching recycle pool in `winui_impl_node_apply_props` / `insert`.
        break;
      }
      case SUI_WINUI_NODE_VIRTUAL_LIST: {
        // Control (direct StackPanel/Grid for <=32 items vs ItemsRepeater for
        // large virtualized lists) is chosen lazily in `winui_impl_node_apply_props`.
        host->virtual_lists[id] = std::make_unique<VirtualListState>();
        break;
      }
      case SUI_WINUI_NODE_TEXT: {
        muxc::TextBlock tb;
        tb.FontSize(13.0);
        tb.TextWrapping(mux::TextWrapping::Wrap);
        rec->control = tb;
        break;
      }
      case SUI_WINUI_NODE_BUTTON: {
        // Variant (flat styled button vs default Fluent button) is acquired lazily
        // from the matching recycle pool in `winui_impl_node_apply_props` / `insert`.
        break;
      }
      case SUI_WINUI_NODE_TEXT_FIELD: {
        // Variant (single-line TextBox vs multiline TextBox vs PasswordBox) is
        // acquired lazily from the recycle pool once `secure`/`multiline` are known.
        break;
      }
      case SUI_WINUI_NODE_TOGGLE: {
        rec->control = CreateMacSwitch(host, rec.get(), id);
        break;
      }
      case SUI_WINUI_NODE_SLIDER: {
        AcquireSliderControl(host, rec.get());
        break;
      }
      case SUI_WINUI_NODE_PROGRESS: {
        // Variant (determinate bar vs indeterminate ring) is created lazily in
        // `winui_impl_node_apply_props` once `is_indeterminate` is known.
        break;
      }
      case SUI_WINUI_NODE_IMAGE: {
        muxc::Image img;
        rec->control = img;
        break;
      }
      case SUI_WINUI_NODE_CHECKBOX: {
        rec->control = CreateMacCheckBox(host, rec.get(), id);
        break;
      }
      case SUI_WINUI_NODE_PICKER: {
        rec->control = AcquireComboBoxControl(host, rec.get());
        break;
      }
      case SUI_WINUI_NODE_PATH: {
        muxs::Path path;
        rec->control = path;
        break;
      }
      case SUI_WINUI_NODE_GRADIENT: {
        muxc::Border grad_box;
        rec->control = grad_box;
        break;
      }
      default: {
        muxc::Border fallback;
        rec->control = fallback;
        break;
      }
    }

    host->nodes[id] = std::move(rec);
  } catch (winrt::hresult_error const &e) {
    SetLastErrorMessage("node_create failed: " + HStringToUtf8(e.message()));
  }
}

static void RemoveNodeSubtreeInternal(SuiWinUIHost *host, uint32_t id, bool detach_from_parent) {
  auto it = host->nodes.find(id);
  if (it == host->nodes.end()) return;
  auto *rec = it->second.get();
  uint32_t parent_id = rec->parent_id;
  if (detach_from_parent) {
    DetachFromParentVisual(rec->Outer());
  }
  if (rec->has_scroll_geo_wired) {
    if (auto sv = rec->control.try_as<muxc::ScrollViewer>()) {
      sv.ViewChanged(rec->sv_view_changed_token);
      sv.SizeChanged(rec->sv_size_changed_token);
      sv.LayoutUpdated(rec->sv_layout_updated_token);
    }
    rec->has_scroll_geo_wired = false;
  }
  if (rec->has_tooltip) {
    if (auto outer_fe = rec->Outer().try_as<mux::FrameworkElement>()) {
      muxc::ToolTipService::SetToolTip(outer_fe, nullptr);
    }
    rec->has_tooltip = false;
  }
  if (rec->shadow_canvas && rec->shadow_visual) {
    muxh::ElementCompositionPreview::SetElementChildVisual(rec->shadow_canvas, nullptr);
  }
  if (rec->alpha_mask_overlay && rec->alpha_mask_sprite) {
    muxh::ElementCompositionPreview::SetElementChildVisual(rec->alpha_mask_overlay, nullptr);
  }
  if (rec->has_comp_clip) {
    if (auto clip_target = rec->ClipTarget()) {
      if (auto vis = muxh::ElementCompositionPreview::GetElementVisual(clip_target)) {
        vis.Clip(nullptr);
      }
    }
    rec->has_comp_clip = false;
  }
  if (host->focused_input_node_id == id) {
    host->focused_input_node_id = 0;
  }
  if (host->root_node_id == id) {
    host->root_node_id = 0;
  }
  if (detach_from_parent && !host->root_overlays.empty()) {
    auto &ov = host->root_overlays;
    ov.erase(std::remove(ov.begin(), ov.end(), id), ov.end());
  }
  auto v_it = host->virtual_lists.find(id);
  if (v_it != host->virtual_lists.end()) {
    CleanupVirtualListState(*v_it->second);
    host->virtual_lists.erase(v_it);
  }
  // Break internal XAML parent-child & heavy resource references in O(1) per node
  // so WinUI's XAML core releases detached subtrees and GPU surfaces immediately.
  if (rec->shadow_host) {
    rec->shadow_host.Children().Clear();
  }
  if (rec->alpha_mask_host) {
    rec->alpha_mask_host.Children().Clear();
  }
  if (rec->alpha_mask_source_clip) {
    rec->alpha_mask_source_clip.Child(nullptr);
  }
  if (rec->chrome_border) {
    rec->chrome_border.Child(nullptr);
  }
  if (rec->id_slot) {
    *rec->id_slot = 0;
  }
  if (rec->control) {
    const bool can_pool = !rec->control_has_adhoc_events;
    switch (rec->kind) {
      case SUI_WINUI_NODE_VSTACK:
      case SUI_WINUI_NODE_HSTACK:
      case SUI_WINUI_NODE_ZSTACK:
      case SUI_WINUI_NODE_GRID:
        if (auto panel = rec->control.try_as<muxc::Panel>()) {
          panel.Children().Clear();
        }
        break;
      case SUI_WINUI_NODE_CONTAINER:
      case SUI_WINUI_NODE_SHAPE:
      case SUI_WINUI_NODE_GRADIENT:
        if (auto border = rec->control.try_as<muxc::Border>()) {
          border.Child(nullptr);
        }
        break;
      case SUI_WINUI_NODE_SCROLL_VIEW:
        if (auto cc = rec->control.try_as<muxc::ContentControl>()) {
          cc.Content(nullptr);
        }
        break;
      case SUI_WINUI_NODE_BUTTON:
        if (auto btn = rec->control.try_as<muxc::Button>()) {
          btn.Content(nullptr);
          auto &pool = rec->is_styled_button ? host->pool_flat_button : host->pool_default_button;
          const size_t cap = rec->is_styled_button ? 32u : 16u;
          if (can_pool && rec->id_slot && pool.size() < cap) {
            btn.IsEnabled(true);
            btn.ClearValue(muxc::Control::ForegroundProperty());
            btn.ClearValue(muxc::Control::FontSizeProperty());
            btn.ClearValue(muxc::Control::FontWeightProperty());
            btn.ClearValue(muxc::Control::FontStyleProperty());
            btn.ClearValue(muxc::Control::FontFamilyProperty());
            if (!rec->is_styled_button) {
              btn.ClearValue(muxc::Control::BackgroundProperty());
              btn.ClearValue(muxc::Control::CornerRadiusProperty());
              btn.ClearValue(muxc::Control::PaddingProperty());
            }
            ResetPooledFE(btn);
            pool.push_back(SuiWinUIHost::PooledButton{
                btn, std::move(rec->id_slot), rec->is_styled_button, rec->activates_on_press});
          }
        }
        break;
      case SUI_WINUI_NODE_TEXT_FIELD:
        if (can_pool && rec->id_slot && rec->tf_events_wired && rec->tf_applied_template_kind != 0) {
          if (auto pb = rec->control.try_as<muxc::PasswordBox>()) {
            if (host->pool_passwordbox.size() < 6u) {
              if (!rec->tf_cache.text.empty()) {
                pb.Password(L"");
                rec->tf_cache.text.clear();
              }
              ResetPooledFE(pb);
              host->pool_passwordbox.push_back(SuiWinUIHost::PooledTextField{
                  pb, std::move(rec->id_slot), 3, std::move(rec->tf_cache)});
            }
          } else if (auto tb = rec->control.try_as<muxc::TextBox>()) {
            const bool is_multi = (rec->tf_applied_template_kind == 2);
            auto &pool = is_multi ? host->pool_textbox_multi : host->pool_textbox_single;
            const size_t cap = is_multi ? 6u : 12u;
            if (pool.size() < cap) {
              // Defer Text/Placeholder/Font/Foreground updates to the next reuse
              // via `tf_cache` so parking does not trigger redundant RichEdit rebuilds.
              ResetPooledFE(tb);
              pool.push_back(SuiWinUIHost::PooledTextField{
                  tb, std::move(rec->id_slot), rec->tf_applied_template_kind, std::move(rec->tf_cache)});
            }
          }
        }
        break;
      case SUI_WINUI_NODE_TOGGLE:
        if (auto tb = rec->control.try_as<muxc::Primitives::ToggleButton>()) {
          if (can_pool && rec->id_slot && rec->toggle_track && rec->toggle_thumb &&
              host->pool_switch.size() < 12u) {
            tb.IsChecked(false);
            tb.IsEnabled(true);
            ResetPooledFE(tb);
            host->pool_switch.push_back(SuiWinUIHost::PooledSwitch{
                tb, std::move(rec->toggle_track), std::move(rec->toggle_thumb), std::move(rec->id_slot)});
            break;
          }
          if (rec->toggle_track) {
            rec->toggle_track.Child(nullptr);
            rec->toggle_track = nullptr;
          }
          rec->toggle_thumb = nullptr;
          tb.Content(nullptr);
        }
        break;
      case SUI_WINUI_NODE_CHECKBOX:
        if (auto tb = rec->control.try_as<muxc::Primitives::ToggleButton>()) {
          if (can_pool && rec->id_slot && rec->toggle_track && rec->checkbox_mark &&
              host->pool_checkbox.size() < 12u) {
            tb.IsChecked(false);
            tb.IsEnabled(true);
            ResetPooledFE(tb);
            host->pool_checkbox.push_back(SuiWinUIHost::PooledCheckBox{
                tb, std::move(rec->toggle_track), std::move(rec->checkbox_mark), std::move(rec->id_slot)});
            break;
          }
          if (rec->toggle_track) {
            rec->toggle_track.Child(nullptr);
            rec->toggle_track = nullptr;
          }
          if (rec->checkbox_mark) {
            rec->checkbox_mark.Data(nullptr);
            rec->checkbox_mark = nullptr;
          }
          tb.Content(nullptr);
        }
        break;
      case SUI_WINUI_NODE_SLIDER:
        if (auto sl = rec->control.try_as<muxc::Slider>()) {
          if (can_pool && rec->id_slot && host->pool_slider.size() < 8u) {
            sl.IsEnabled(true);
            sl.Minimum(0.0);
            sl.Maximum(1.0);
            sl.StepFrequency(1.0);
            sl.Value(0.0);
            ResetPooledFE(sl);
            sl.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
            sl.VerticalAlignment(mux::VerticalAlignment::Center);
            sl.MinHeight(18.0);
            sl.Height(20.0);
            host->pool_slider.push_back(SuiWinUIHost::PooledSlider{sl, std::move(rec->id_slot)});
          }
        }
        break;
      case SUI_WINUI_NODE_PROGRESS:
        if (rec->progress_ring) {
          rec->progress_ring.IsActive(false);
          if (auto vb = rec->control.try_as<muxc::Viewbox>()) {
            if (can_pool && host->pool_progress_ring.size() < 6u) {
              ResetPooledFE(vb);
              vb.Width(18.0);
              vb.Height(18.0);
              host->pool_progress_ring.push_back(
                  SuiWinUIHost::PooledProgressRing{vb, std::move(rec->progress_ring)});
              break;
            }
            vb.Child(nullptr);
          }
          rec->progress_ring = nullptr;
        } else if (rec->progress_track && rec->progress_fill) {
          if (auto bar = rec->control.try_as<muxc::Grid>()) {
            if (can_pool && rec->id_slot && host->pool_progress_bar.size() < 8u) {
              ResetPooledFE(bar);
              bar.MinHeight(5.0);
              bar.Height(5.0);
              bar.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
              host->pool_progress_bar.push_back(SuiWinUIHost::PooledProgressBar{
                  bar, std::move(rec->progress_track), std::move(rec->progress_fill), std::move(rec->id_slot)});
              break;
            }
            bar.Children().Clear();
          }
          rec->progress_track = nullptr;
          rec->progress_fill = nullptr;
        }
        break;
      case SUI_WINUI_NODE_PICKER:
        if (auto combo = rec->control.try_as<muxc::ComboBox>()) {
          combo.Items().Clear();
          if (can_pool && rec->id_slot && host->pool_combobox.size() < 6u) {
            combo.IsEnabled(true);
            ResetPooledFE(combo);
            combo.MinHeight(24.0);
            host->pool_combobox.push_back(SuiWinUIHost::PooledComboBox{combo, std::move(rec->id_slot)});
          }
        }
        break;
      case SUI_WINUI_NODE_IMAGE:
        if (auto img = rec->control.try_as<muxc::Image>()) {
          img.Source(nullptr);
        }
        break;
      case SUI_WINUI_NODE_PATH:
        if (auto path = rec->control.try_as<muxs::Path>()) {
          path.Data(nullptr);
        }
        break;
      case SUI_WINUI_NODE_TEXT:
        if (rec->tb_has_highlighters || rec->tb_has_runs) {
          if (auto tb = rec->control.try_as<muxc::TextBlock>()) {
            if (rec->tb_has_highlighters) tb.TextHighlighters().Clear();
            if (rec->tb_has_runs) tb.Inlines().Clear();
          }
        }
        break;
      default:
        break;
    }
  }
  auto children = std::move(rec->children);
  host->nodes.erase(it);
  if (detach_from_parent && parent_id != 0) {
    if (auto *parent = host->FindNode(parent_id)) {
      auto &vec = parent->children;
      vec.erase(std::remove(vec.begin(), vec.end(), id), vec.end());
      MarkLayoutDirty(host, parent, true);
    }
  }
  for (uint32_t child_id : children) {
    RemoveNodeSubtreeInternal(host, child_id, false);
  }
}

WINUI_EXPORT void winui_impl_node_remove(SuiWinUIHost *host, uint32_t id) {
  if (!host) return;
  try {
    RemoveNodeSubtreeInternal(host, id, true);
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_node_insert(
    SuiWinUIHost *host,
    uint32_t parent_id,
    uint32_t child_id,
    int32_t index) {
  if (!host) return;
  try {
    auto *child = host->FindNode(child_id);
    if (!child) return;
    if (!child->control) {
      if (child->kind == SUI_WINUI_NODE_BUTTON) {
        child->control = AcquireButtonControl(host, child, false);
      } else if (child->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        child->control = AcquireTextFieldControl(host, child, false, false);
      } else if (child->kind == SUI_WINUI_NODE_SCROLL_VIEW) {
        child->control = AcquireScrollViewer(host, child, 2, true);
      } else if (child->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
        EnsureVirtualListControl(host, child, kDirectVirtualListMaxCount + 1, 1, 0.0, 0, 0.0);
      }
    }

    if (parent_id == 0) {
      if (!host->root_container) return;
      auto child_el = child->Outer();
      if (child->is_attached_visual || child->parent_id != 0) {
        DetachFromParentVisual(child_el);
      }
      if (auto fe = child_el.try_as<mux::FrameworkElement>()) {
        fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
        fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
      }
      auto &ov = host->root_overlays;
      ov.erase(std::remove(ov.begin(), ov.end(), child_id), ov.end());
      int32_t clamped = std::max<int32_t>(
          0, std::min<int32_t>(index, static_cast<int32_t>(ov.size())));
      ov.insert(ov.begin() + clamped, child_id);
      child->parent_id = 0;
      child->is_attached_visual = true;
      host->site_bridge_raised = false;

      uint32_t base_offset = host->focus_sink ? 1u : 0u;
      if (host->root_node_id != 0) {
        if (auto rel = host->OuterElement(host->root_node_id)) {
          uint32_t ridx = 0;
          if (host->root_container.Children().IndexOf(rel, ridx)) {
            base_offset = std::max(base_offset, ridx + 1u);
          }
        }
      }
      uint32_t insert_at = std::min<uint32_t>(
          base_offset + static_cast<uint32_t>(clamped),
          host->root_container.Children().Size());
      host->root_container.Children().InsertAt(insert_at, child_el);
      FocusXamlSink(host);
      return;
    }

    auto *parent = host->FindNode(parent_id);
    if (!parent) return;

    auto child_el = child->Outer();
    if (child->is_attached_visual || child->parent_id != 0) {
      DetachFromParentVisual(child_el);
    }

    int32_t clamped = std::max<int32_t>(
        0, std::min<int32_t>(index, static_cast<int32_t>(parent->children.size())));
    parent->children.insert(parent->children.begin() + clamped, child_id);
    child->parent_id = parent_id;
    child->is_attached_visual = true;

    if (auto panel = parent->control.try_as<muxc::Panel>()) {
      panel.Children().InsertAt(static_cast<uint32_t>(clamped), child_el);
    } else if (auto border = parent->control.try_as<muxc::Border>()) {
      border.Child(child_el);
    } else if (auto cc = parent->control.try_as<muxc::ContentControl>()) {
      cc.Content(child_el);
    }
    MarkLayoutDirty(host, parent, true);
  } catch (winrt::hresult_error const &e) {
    SetLastErrorMessage("node_insert failed: " + HStringToUtf8(e.message()));
  }
}

WINUI_EXPORT void winui_impl_node_move(
    SuiWinUIHost *host,
    uint32_t parent_id,
    uint32_t child_id,
    int32_t index) {
  if (!host) return;
  try {
    auto *child = host->FindNode(child_id);
    if (!child) return;
    if (!child->control) {
      if (child->kind == SUI_WINUI_NODE_BUTTON) {
        child->control = AcquireButtonControl(host, child, false);
      } else if (child->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        child->control = AcquireTextFieldControl(host, child, false, false);
      } else if (child->kind == SUI_WINUI_NODE_SCROLL_VIEW) {
        child->control = AcquireScrollViewer(host, child, 2, true);
      } else if (child->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
        EnsureVirtualListControl(host, child, kDirectVirtualListMaxCount + 1, 1, 0.0, 0, 0.0);
      }
    }

    if (parent_id == 0) {
      if (!host->root_container) return;
      auto &ov = host->root_overlays;
      auto old_it = std::find(ov.begin(), ov.end(), child_id);
      if (old_it != ov.end()) ov.erase(old_it);
      int32_t clamped = std::max<int32_t>(
          0, std::min<int32_t>(index, static_cast<int32_t>(ov.size())));
      ov.insert(ov.begin() + clamped, child_id);

      auto child_el = child->Outer();
      uint32_t old_idx = 0;
      if (host->root_container.Children().IndexOf(child_el, old_idx)) {
        host->root_container.Children().RemoveAt(old_idx);
      }
      uint32_t base_offset = host->focus_sink ? 1u : 0u;
      if (host->root_node_id != 0) {
        if (auto rel = host->OuterElement(host->root_node_id)) {
          uint32_t ridx = 0;
          if (host->root_container.Children().IndexOf(rel, ridx)) {
            base_offset = std::max(base_offset, ridx + 1u);
          }
        }
      }
      uint32_t insert_at = std::min<uint32_t>(
          base_offset + static_cast<uint32_t>(clamped),
          host->root_container.Children().Size());
      host->root_container.Children().InsertAt(insert_at, child_el);
      FocusXamlSink(host);
      return;
    }

    auto *parent = host->FindNode(parent_id);
    if (!parent) return;

    auto &vec = parent->children;
    auto old_it = std::find(vec.begin(), vec.end(), child_id);
    if (old_it != vec.end()) vec.erase(old_it);
    int32_t clamped = std::max<int32_t>(0, std::min<int32_t>(index, static_cast<int32_t>(vec.size())));
    vec.insert(vec.begin() + clamped, child_id);

    if (auto panel = parent->control.try_as<muxc::Panel>()) {
      auto child_el = child->Outer();
      uint32_t old_idx = 0;
      if (panel.Children().IndexOf(child_el, old_idx)) {
        panel.Children().RemoveAt(old_idx);
      }
      panel.Children().InsertAt(static_cast<uint32_t>(clamped), child_el);
    }
    MarkLayoutDirty(host, parent, false);
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_node_apply_props(
    SuiWinUIHost *host,
    uint32_t id,
    uint64_t mask,
    const SuiWinUINodeProps *props) {
  if (!host || !props) return;
  auto *node = host->FindNode(id);
  if (!node) return;

  const char *stage = "start";
  try {
    // Control materialization & upgrades BEFORE chrome wrapping and prop application so initial text/font/tint apply cleanly.
    if (node->kind == SUI_WINUI_NODE_VIRTUAL_LIST && !node->control) {
      stage = "upgrade_virtual_list";
      const int32_t want_count = (mask & SUI_WINUI_PROP_VIRTUAL_LIST) ? props->virtual_list_count : 0;
      const int32_t want_axis = (mask & SUI_WINUI_PROP_VIRTUAL_LIST) ? props->virtual_list_axis : 1;
      const double want_spacing = (mask & SUI_WINUI_PROP_VIRTUAL_LIST) ? props->virtual_list_spacing : 0.0;
      const int32_t want_lanes = (mask & SUI_WINUI_PROP_VIRTUAL_LIST) ? props->virtual_list_grid_lanes : 0;
      const double want_min_ext = (mask & SUI_WINUI_PROP_VIRTUAL_LIST) ? props->virtual_list_grid_min_extent : 0.0;
      EnsureVirtualListControl(host, node, want_count, want_axis, want_spacing, want_lanes, want_min_ext);
    }
    if (node->kind == SUI_WINUI_NODE_SCROLL_VIEW && !node->control) {
      stage = "upgrade_scroll_view";
      const int32_t want_axes = (mask & SUI_WINUI_PROP_SCROLL) ? props->scroll_axes : 2;
      const bool want_ind = (mask & SUI_WINUI_PROP_SCROLL) ? (props->shows_scroll_indicators != 0) : true;
      node->control = AcquireScrollViewer(host, node, want_axes, want_ind);
    }
    if (node->kind == SUI_WINUI_NODE_BUTTON && !node->control) {
      stage = "upgrade_button";
      node->control = AcquireButtonControl(host, node, props->is_styled_button != 0);
    }
    if (node->kind == SUI_WINUI_NODE_TEXT_FIELD && ((mask & SUI_WINUI_PROP_TEXT_FIELD_FLAGS) || !node->control)) {
      stage = "upgrade_text_field";
      const bool want_secure = (mask & SUI_WINUI_PROP_TEXT_FIELD_FLAGS) ? (props->secure != 0) : false;
      const bool want_multi = (mask & SUI_WINUI_PROP_TEXT_FIELD_FLAGS) ? (props->multiline != 0) : false;
      const int32_t want_tf_kind = want_secure ? 3 : (want_multi ? 2 : 1);
      const char *hint_text = (mask & (SUI_WINUI_PROP_TEXT | SUI_WINUI_PROP_TEXT_FIELD_FLAGS)) ? props->text : nullptr;
      if (!node->control) {
        node->control = AcquireTextFieldControl(host, node, want_secure, want_multi, hint_text);
      } else if (node->tf_applied_template_kind != want_tf_kind) {
        if (node->id_slot) *node->id_slot = 0;
        auto next_ctrl = AcquireTextFieldControl(host, node, want_secure, want_multi, hint_text);
        SwapNodeControl(host, node, next_ctrl);
        mask |= SUI_WINUI_PROP_TEXT | SUI_WINUI_PROP_PLACEHOLDER | SUI_WINUI_PROP_TEXT_FIELD_FLAGS |
                SUI_WINUI_PROP_FONT | SUI_WINUI_PROP_FOREGROUND | SUI_WINUI_PROP_ENABLED | SUI_WINUI_PROP_SIZE;
      }
      if (node->tf_from_pool && !node->has_applied_props) {
        node->tf_from_pool = false;
        // Reconcile all cached RichEdit/control props against the pooled instance;
        // `tf_cache` skips unchanged fields with zero COM calls.
        mask |= SUI_WINUI_PROP_TEXT | SUI_WINUI_PROP_PLACEHOLDER | SUI_WINUI_PROP_FONT |
                SUI_WINUI_PROP_FOREGROUND | SUI_WINUI_PROP_ENABLED;
      }
    }
    if (node->kind == SUI_WINUI_NODE_PROGRESS && ((mask & SUI_WINUI_PROP_CONTROL_VALUE) || !node->control)) {
      stage = "upgrade_progress";
      const bool want_ring = (mask & SUI_WINUI_PROP_CONTROL_VALUE) ? (props->is_indeterminate != 0) : false;
      if (want_ring && !node->progress_ring) {
        auto vb = CreateIndeterminateProgressRing(host, node);
        if (node->control) {
          SwapNodeControl(host, node, vb);
        } else {
          node->control = vb;
        }
        mask |= SUI_WINUI_PROP_FOREGROUND | SUI_WINUI_PROP_ENABLED | SUI_WINUI_PROP_SIZE | SUI_WINUI_PROP_CONTROL_VALUE;
      } else if (!want_ring && !node->progress_track) {
        auto bar = CreateDeterminateProgressBar(host, node, id);
        if (node->control) {
          SwapNodeControl(host, node, bar);
        } else {
          node->control = bar;
        }
        mask |= SUI_WINUI_PROP_FOREGROUND | SUI_WINUI_PROP_ENABLED | SUI_WINUI_PROP_SIZE | SUI_WINUI_PROP_CONTROL_VALUE;
      }
    }
    // Wrap non-Border controls in a chrome Border when background/border/cornerRadius/padding is used,
    // or for non-plain TextField controls so CrossSwift owns their custom border/surface/focus ring.
    // Path nodes render their own Fill/Stroke directly on muxs::Path without a chrome Border.
    const bool is_path_node = (node->kind == SUI_WINUI_NODE_PATH);
    const bool has_pad =
        props->pad_top != 0 || props->pad_leading != 0 ||
        props->pad_bottom != 0 || props->pad_trailing != 0;
    const bool is_custom_chrome_tf =
        (node->kind == SUI_WINUI_NODE_TEXT_FIELD) &&
        ((mask & SUI_WINUI_PROP_TEXT_FIELD_FLAGS) ? (props->plain_text_field == 0) : !node->is_plain_text_field);
    const bool needs_chrome =
        is_custom_chrome_tf ||
        (!is_path_node && ((props->has_background != 0) ||
                           (props->has_border != 0 && props->border_width > 0) ||
                           (props->corner_radius > 0) ||
                           (props->is_glass_surface != 0))) ||
        ((node->kind == SUI_WINUI_NODE_TEXT || node->kind == SUI_WINUI_NODE_IMAGE || is_path_node) && has_pad);
    if (needs_chrome && !node->control.try_as<muxc::Border>()) {
      EnsureChromeBorder(host, node);
    }

    auto outer_fe = node->Outer().try_as<mux::FrameworkElement>();
    auto chrome = node->chrome_border
        ? node->chrome_border
        : node->control.try_as<muxc::Border>();

    // Configure multiline TextBox BEFORE setting Text if an existing node's mode flipped.
    if (mask & SUI_WINUI_PROP_TEXT_FIELD_FLAGS) {
      if (auto box = node->control.try_as<muxc::TextBox>()) {
        const bool is_multi = (props->multiline != 0);
        if (box.AcceptsReturn() != is_multi) {
          box.AcceptsReturn(is_multi);
          box.TextWrapping(is_multi ? mux::TextWrapping::Wrap : mux::TextWrapping::NoWrap);
          box.VerticalContentAlignment(
              is_multi ? mux::VerticalAlignment::Top : mux::VerticalAlignment::Center);
          if (is_multi) {
            muxc::ScrollViewer::SetVerticalScrollBarVisibility(box, muxc::ScrollBarVisibility::Auto);
            muxc::ScrollViewer::SetHorizontalScrollBarVisibility(box, muxc::ScrollBarVisibility::Disabled);
            mask |= SUI_WINUI_PROP_TEXT;
          }
        }
      }
    }

    // Font (applied before Text so tracking/lineSpacing use the current font size)
    bool text_height_dirty = false;
    if (mask & SUI_WINUI_PROP_FONT) {
      stage = "font";
      const double resolved_fs = (props->font_size > 0) ? props->font_size : 13.0;
      node->font_size = resolved_fs;
      if (node->kind == SUI_WINUI_NODE_TEXT && node->requested_height >= 0.0) {
        text_height_dirty = true;
      }
      const auto weight = wui::Text::FontWeight{
          static_cast<uint16_t>(std::max<int32_t>(100, std::min<int32_t>(900, props->font_weight)))};
      const auto font_style = props->font_italic
          ? wui::Text::FontStyle::Italic
          : wui::Text::FontStyle::Normal;
      if (auto tb = node->control.try_as<muxc::TextBlock>()) {
        tb.FontSize(resolved_fs);
        tb.FontWeight(weight);
        tb.FontStyle(font_style);
        if (props->font_family && *props->font_family) {
          tb.FontFamily(GetFontFamily(host, props->font_family));
        }
        if (props->text_tracking != 0.0 || props->line_spacing > 0.0 || props->text_run_count > 0) {
          mask |= SUI_WINUI_PROP_TEXT;
        }
      } else if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        if (auto ctrl = node->control.try_as<muxc::Control>()) {
          if (std::abs(node->tf_cache.font_size - resolved_fs) > 1e-4) {
            ctrl.FontSize(resolved_fs);
            node->tf_cache.font_size = resolved_fs;
          }
          if (node->tf_cache.font_weight != weight.Weight) {
            ctrl.FontWeight(weight);
            node->tf_cache.font_weight = weight.Weight;
          }
          const bool want_italic = (props->font_italic != 0);
          if (node->tf_cache.font_italic != want_italic) {
            ctrl.FontStyle(font_style);
            node->tf_cache.font_italic = want_italic;
          }
          std::string_view fam_sv(props->font_family ? props->font_family : "");
          if (node->tf_cache.font_family != fam_sv) {
            if (!fam_sv.empty()) {
              ctrl.FontFamily(GetFontFamily(host, props->font_family));
            } else {
              ctrl.ClearValue(muxc::Control::FontFamilyProperty());
            }
            node->tf_cache.font_family.assign(fam_sv);
          }
        }
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (props->font_size > 0) {
          ctrl.FontSize(resolved_fs);
        }
        ctrl.FontWeight(weight);
        ctrl.FontStyle(font_style);
        if (props->font_family && *props->font_family) {
          ctrl.FontFamily(GetFontFamily(host, props->font_family));
        }
      }
    }

    // Text
    if (mask & SUI_WINUI_PROP_TEXT) {
      stage = "text";
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        std::string_view text_sv(props->text ? props->text : "");
        if (node->tf_cache.text != text_sv) {
          auto hs = Utf8ToHString(props->text);
          if (auto box = node->control.try_as<muxc::TextBox>()) {
            node->updating_from_swift = true;
            box.Text(hs);
            node->updating_from_swift = false;
          } else if (auto pb = node->control.try_as<muxc::PasswordBox>()) {
            node->updating_from_swift = true;
            pb.Password(hs);
            node->updating_from_swift = false;
          }
          node->tf_cache.text.assign(text_sv);
        }
      } else {
      auto hs = Utf8ToHString(props->text);
      if (auto tb = node->control.try_as<muxc::TextBlock>()) {
        auto make_decorations = [](bool ul, bool st) {
          wui::Text::TextDecorations d = wui::Text::TextDecorations::None;
          if (ul) d = d | wui::Text::TextDecorations::Underline;
          if (st) d = d | wui::Text::TextDecorations::Strikethrough;
          return d;
        };
        const double fs = (node->font_size > 0.5) ? node->font_size : 13.0;
        if (node->tb_has_highlighters) {
          tb.TextHighlighters().Clear();
          node->tb_has_highlighters = false;
        }
        if (props->text_run_count > 0 && props->text_runs) {
          tb.Inlines().Clear();
          node->tb_has_runs = true;
          int32_t utf16_offset = 0;
          for (int32_t ri = 0; ri < props->text_run_count; ++ri) {
            const auto &r = props->text_runs[ri];
            auto rhs = Utf8ToHString(r.text);
            int32_t rlen = static_cast<int32_t>(rhs.size());
            if (rlen == 0) continue;
            muxd::Run run;
            run.Text(rhs);
            const double rfs = (r.font_size > 0.5) ? r.font_size : fs;
            if (r.font_size > 0.5) run.FontSize(r.font_size);
            if (r.font_weight >= 100) {
              run.FontWeight(wui::Text::FontWeight{
                  static_cast<uint16_t>(std::max<int32_t>(100, std::min<int32_t>(900, r.font_weight)))});
            }
            if (r.font_italic != 0) {
              run.FontStyle(wui::Text::FontStyle::Italic);
            }
            if (r.font_family && *r.font_family) {
              run.FontFamily(GetFontFamily(host, r.font_family));
            }
            if (r.has_foreground) {
              run.Foreground(GetSolidBrush(host, r.foreground_argb));
            }
            const bool run_ul = (r.underline != 0) || (props->text_underline != 0);
            const bool run_st = (r.strikethrough != 0) || (props->text_strikethrough != 0);
            if (run_ul || run_st) {
              run.TextDecorations(make_decorations(run_ul, run_st));
            }
            if (std::isfinite(r.tracking) && r.tracking != 0.0) {
              run.CharacterSpacing(static_cast<int32_t>(std::lround((r.tracking / rfs) * 1000.0)));
            }
            if (r.has_link) {
              muxd::Hyperlink hl;
              hl.UnderlineStyle(run_ul ? muxd::UnderlineStyle::Single : muxd::UnderlineStyle::None);
              if (r.has_foreground) {
                hl.Foreground(GetSolidBrush(host, r.foreground_argb));
              }
              hl.Inlines().Append(run);
              int32_t lidx = r.link_index;
              auto alive = host->alive;
              hl.Click([host, alive, id, lidx](muxd::Hyperlink const &, muxd::HyperlinkClickEventArgs const &) {
                if (!alive || !*alive) return;
                if (host && host->callbacks.on_link_tap) {
                  host->callbacks.on_link_tap(host->context, id, lidx);
                }
              });
              tb.Inlines().Append(hl);
            } else {
              tb.Inlines().Append(run);
            }
            if (r.has_background && ((r.background_argb >> 24) > 0)) {
              try {
                muxd::TextHighlighter th;
                th.Background(GetSolidBrush(host, r.background_argb));
                if (r.has_foreground) {
                  th.Foreground(GetSolidBrush(host, r.foreground_argb));
                }
                th.Ranges().Append(muxd::TextRange{utf16_offset, rlen});
                tb.TextHighlighters().Append(th);
                node->tb_has_highlighters = true;
              } catch (...) {
              }
            }
            utf16_offset += rlen;
          }
          if (node->tb_decorations != 0) {
            tb.TextDecorations(wui::Text::TextDecorations::None);
            node->tb_decorations = 0;
          }
        } else {
          if (node->tb_has_runs) {
            tb.Inlines().Clear();
            node->tb_has_runs = false;
          }
          tb.Text(hs);
          const uint32_t want_dec =
              (props->text_underline != 0 ? 1u : 0u) | (props->text_strikethrough != 0 ? 2u : 0u);
          if (node->tb_decorations != want_dec) {
            tb.TextDecorations(make_decorations(props->text_underline != 0, props->text_strikethrough != 0));
            node->tb_decorations = want_dec;
          }
        }
        if (node->tb_alignment != props->text_alignment) {
          tb.TextAlignment(MapTextAlign(props->text_alignment));
          node->tb_alignment = props->text_alignment;
        }
        const int32_t char_spacing = (std::isfinite(props->text_tracking) && props->text_tracking != 0.0)
            ? static_cast<int32_t>(std::lround((props->text_tracking / fs) * 1000.0))
            : 0;
        if (node->tb_char_spacing != char_spacing) {
          tb.CharacterSpacing(char_spacing);
          node->tb_char_spacing = char_spacing;
        }
        bool has_wide = HasWideScript(props->text);
        if (!has_wide && props->text_run_count > 0 && props->text_runs) {
          for (int32_t ri = 0; ri < props->text_run_count; ++ri) {
            if (HasWideScript(props->text_runs[ri].text)) {
              has_wide = true;
              break;
            }
          }
        }
        node->text_has_wide_script = has_wide;
        if (std::isfinite(props->line_spacing) && props->line_spacing > 0.0) {
          const double line_mult = node->text_has_wide_script ? 1.52 : 1.35;
          tb.LineHeight(fs * line_mult + props->line_spacing);
          tb.LineStackingStrategy(mux::LineStackingStrategy::MaxHeight);
          node->tb_has_line_height = true;
        } else if (node->tb_has_line_height) {
          tb.ClearValue(muxc::TextBlock::LineHeightProperty());
          tb.ClearValue(muxc::TextBlock::LineStackingStrategyProperty());
          node->tb_has_line_height = false;
        }
        if (node->requested_height >= 0.0) {
          text_height_dirty = true;
        }
        const int32_t prev_limit = node->text_line_limit;
        node->text_line_limit = props->line_limit;
        node->text_fixed_width = (props->fixed_width != 0);
        const int32_t want_wrap_mode =
            (props->line_limit == 1) ? 2 : (props->line_limit > 1) ? 3 : (props->fixed_width ? 0 : 1);
        if (node->tb_wrap_mode != want_wrap_mode || (want_wrap_mode == 3 && prev_limit != props->line_limit)) {
          node->tb_wrap_mode = want_wrap_mode;
          if (want_wrap_mode == 2) {
            tb.TextWrapping(mux::TextWrapping::NoWrap);
            tb.TextTrimming(mux::TextTrimming::CharacterEllipsis);
            tb.MaxLines(1);
          } else if (want_wrap_mode == 3) {
            tb.TextWrapping(mux::TextWrapping::Wrap);
            tb.TextTrimming(mux::TextTrimming::CharacterEllipsis);
            tb.MaxLines(props->line_limit);
          } else {
            tb.TextWrapping(want_wrap_mode == 0 ? mux::TextWrapping::NoWrap : mux::TextWrapping::Wrap);
            tb.TextTrimming(mux::TextTrimming::None);
            tb.MaxLines(0);
          }
        }
      } else if (auto btn = node->control.try_as<muxc::Button>()) {
        if (node->children.empty() && !props->is_styled_button) {
          btn.Content(winrt::box_value(hs));
        }
      } else if (node->kind == SUI_WINUI_NODE_TOGGLE || node->kind == SUI_WINUI_NODE_CHECKBOX) {
        if (props->text && *props->text) {
          muxa::AutomationProperties::SetName(node->control, hs);
        }
      }
      }
    }

    // Placeholder & TextField flags (and focus routing for non-text focusables)
    if (mask & (SUI_WINUI_PROP_PLACEHOLDER | SUI_WINUI_PROP_TEXT_FIELD_FLAGS)) {
      stage = "text_field";
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD && (mask & SUI_WINUI_PROP_TEXT_FIELD_FLAGS)) {
        node->is_plain_text_field = (props->plain_text_field != 0);
        node->tf_is_multiline = (props->multiline != 0);
      }
      if (auto pb = node->control.try_as<muxc::PasswordBox>()) {
        if (mask & SUI_WINUI_PROP_PLACEHOLDER) {
          std::string_view ph_sv(props->placeholder ? props->placeholder : "");
          if (node->tf_cache.placeholder != ph_sv) {
            pb.PlaceholderText(Utf8ToHString(props->placeholder));
            node->tf_cache.placeholder.assign(ph_sv);
          }
        }
        ApplyHeadlessTextFieldStyle(host, node, pb, false);
        if (props->focus_requested) {
          host->focused_input_node_id = id;
          if (pb.IsLoaded()) {
            pb.Focus(mux::FocusState::Programmatic);
          } else {
            node->control_has_adhoc_events = true;
            auto alive = host->alive;
            pb.Loaded([alive](wf::IInspectable const &sender, mux::RoutedEventArgs const &) {
              if (!alive || !*alive) return;
              if (auto ctrl = sender.try_as<muxc::Control>()) {
                ctrl.Focus(mux::FocusState::Programmatic);
              }
            });
          }
        }
      } else if (auto box = node->control.try_as<muxc::TextBox>()) {
        if (mask & SUI_WINUI_PROP_PLACEHOLDER) {
          std::string_view ph_sv(props->placeholder ? props->placeholder : "");
          if (node->tf_cache.placeholder != ph_sv) {
            box.PlaceholderText(Utf8ToHString(props->placeholder));
            node->tf_cache.placeholder.assign(ph_sv);
          }
        }
        const bool is_multi = (props->multiline != 0);
        ApplyHeadlessTextFieldStyle(host, node, box, is_multi);
        if (props->focus_requested) {
          host->focused_input_node_id = id;
          if (box.IsLoaded()) {
            box.Focus(mux::FocusState::Programmatic);
          } else {
            node->control_has_adhoc_events = true;
            auto alive = host->alive;
            box.Loaded([alive](wf::IInspectable const &sender, mux::RoutedEventArgs const &) {
              if (!alive || !*alive) return;
              if (auto ctrl = sender.try_as<muxc::Control>()) {
                ctrl.Focus(mux::FocusState::Programmatic);
              }
            });
          }
        }
      } else if (props->focus_requested) {
        FocusXamlSink(host);
      }
    }

    // Foreground & Tint (also re-evaluated on Enabled changes for Slider/Toggle/CheckBox)
    bool mac_control_visual_dirty = false;
    if (mask & (SUI_WINUI_PROP_FOREGROUND | SUI_WINUI_PROP_ENABLED)) {
      stage = "foreground";
      if (node->kind == SUI_WINUI_NODE_PROGRESS) {
        if (mask & SUI_WINUI_PROP_FOREGROUND) {
          node->toggle_has_tint = (props->has_foreground != 0);
          if (props->has_foreground) node->toggle_tint_argb = props->foreground_argb;
        }
        if (node->progress_ring) {
          if (node->toggle_has_tint) {
            node->progress_ring.Foreground(GetSolidBrush(host, node->toggle_tint_argb));
          } else {
            node->progress_ring.Foreground(
                GetSolidBrush(host, host->is_dark ? 0x88FFFFFFu : 0x7A000000u));
          }
        } else if (node->progress_fill) {
          node->progress_fill.Background(
              node->toggle_has_tint ? GetSolidBrush(host, node->toggle_tint_argb) : GetSolidBrush(host, 0xFF007AFFu));
        }
      } else if (auto tb = node->control.try_as<muxc::TextBlock>()) {
        if (props->has_foreground) {
          tb.Foreground(GetSolidBrush(host, props->foreground_argb));
        } else {
          tb.ClearValue(muxc::TextBlock::ForegroundProperty());
        }
      } else if (node->kind == SUI_WINUI_NODE_TOGGLE || node->kind == SUI_WINUI_NODE_CHECKBOX ||
                 node->kind == SUI_WINUI_NODE_SLIDER) {
        if (mask & SUI_WINUI_PROP_ENABLED) node->toggle_is_enabled = (props->enabled != 0);
        if (mask & SUI_WINUI_PROP_FOREGROUND) {
          node->toggle_has_tint = (props->has_foreground != 0);
          if (props->has_foreground) node->toggle_tint_argb = props->foreground_argb;
        }
        mac_control_visual_dirty = true;
      } else if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        if (auto ctrl = node->control.try_as<muxc::Control>()) {
          const bool want_fg = (props->has_foreground != 0);
          const uint32_t want_argb = want_fg ? props->foreground_argb : 0;
          if (node->tf_cache.has_fg != want_fg || (want_fg && node->tf_cache.fg_argb != want_argb)) {
            if (want_fg) {
              ctrl.Foreground(GetSolidBrush(host, want_argb));
            } else {
              ctrl.ClearValue(muxc::Control::ForegroundProperty());
            }
            node->tf_cache.has_fg = want_fg;
            node->tf_cache.fg_argb = want_argb;
          }
        }
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (props->has_foreground) {
          ctrl.Foreground(GetSolidBrush(host, props->foreground_argb));
        } else {
          ctrl.ClearValue(muxc::Control::ForegroundProperty());
        }
      }
    }

    // Background, Gradient & Glass
    const bool gradient_is_border =
        (props->has_gradient != 0) && (props->has_border != 0) && (props->border_width > 0.0) &&
        (!props->has_background || ((props->background_argb >> 24) == 0));

    if (mask & (SUI_WINUI_PROP_BACKGROUND | SUI_WINUI_PROP_GRADIENT | SUI_WINUI_PROP_GLASS)) {
      stage = "background";
      node->is_glass_surface = (props->is_glass_surface != 0);
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        node->tf_has_explicit_bg =
            (props->has_background != 0 || props->has_gradient != 0 || props->is_glass_surface != 0);
      }
      muxm::Brush bg_brush{nullptr};
      if (props->is_glass_surface != 0) {
        bg_brush = BuildAcrylicBrush(host, props->has_background != 0, props->background_argb);
      } else if (!gradient_is_border && props->has_gradient && props->grad_stop_count > 0 && props->grad_colors_argb) {
        bg_brush = BuildLinearGradientBrush(host, props);
      } else if (props->has_background) {
        if (node->kind == SUI_WINUI_NODE_SHAPE && ((props->background_argb >> 24) == 0) &&
            !props->has_tap_action && !props->has_hover_action &&
            !props->has_drag_action && !props->has_secondary_action &&
            !props->has_double_tap_action) {
          bg_brush = nullptr;
        } else {
          bg_brush = GetSolidBrush(host, props->background_argb);
        }
      }
      if (auto path_shape = node->control.try_as<muxs::Path>()) {
        if (props->has_background) {
          path_shape.Fill(GetSolidBrush(host, props->background_argb));
        } else if (!gradient_is_border && bg_brush && !(props->has_border && props->border_width > 0)) {
          path_shape.Fill(bg_brush);
        } else {
          path_shape.Fill(nullptr);
        }
      } else if (chrome) {
        chrome.Background(bg_brush);
      } else if (auto panel = node->control.try_as<muxc::Panel>()) {
        panel.Background(bg_brush);
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (bg_brush) ctrl.Background(bg_brush);
      }
    }

    // Border & CornerRadius
    if (mask & (SUI_WINUI_PROP_BORDER | SUI_WINUI_PROP_CORNER_RADIUS | SUI_WINUI_PROP_GRADIENT)) {
      stage = "border";
      const bool is_capsule =
          (std::isinf(props->corner_radius) && props->corner_radius > 0) ||
          (std::isfinite(props->corner_radius) && props->corner_radius >= 9000.0);
      node->is_capsule_radius = is_capsule;
      const double actual_w = (chrome && chrome.ActualWidth() > 0.5) ? chrome.ActualWidth()
          : ((outer_fe && outer_fe.ActualWidth() > 0.5) ? outer_fe.ActualWidth() : 0.0);
      const double actual_h = (chrome && chrome.ActualHeight() > 0.5) ? chrome.ActualHeight()
          : ((outer_fe && outer_fe.ActualHeight() > 0.5) ? outer_fe.ActualHeight() : 0.0);
      const double ref_w = (props->width > 0 && std::isfinite(props->width)) ? props->width : actual_w;
      const double ref_h = (props->height > 0 && std::isfinite(props->height)) ? props->height : actual_h;
      double safe_radius = 0.0;
      if (is_capsule) {
        if (ref_w > 0.5 && ref_h > 0.5) {
          safe_radius = std::min(ref_w, ref_h) * 0.5;
        } else if (ref_h > 0.5) {
          safe_radius = ref_h * 0.5;
        } else if (ref_w > 0.5) {
          safe_radius = ref_w * 0.5;
        } else {
          safe_radius = 24.0;
        }
      } else if (std::isfinite(props->corner_radius) && props->corner_radius > 0) {
        safe_radius = props->corner_radius;
        if (ref_w > 0.5 && ref_h > 0.5) {
          safe_radius = std::min(safe_radius, std::min(ref_w, ref_h) * 0.5);
        }
      }
      node->clip_radius = safe_radius;
      const double safe_border_w =
          (std::isfinite(props->border_width) && props->border_width > 0)
              ? props->border_width
              : 0.0;
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        if (mask & SUI_WINUI_PROP_BORDER) {
          node->tf_has_explicit_border = (props->has_border != 0 && safe_border_w > 0);
        }
        if (mask & SUI_WINUI_PROP_CORNER_RADIUS) {
          node->tf_has_explicit_radius = (safe_radius > 0.0 || is_capsule);
        }
      }
      if (chrome) {
        if (props->has_border && safe_border_w > 0) {
          if (gradient_is_border && props->grad_stop_count > 0 && props->grad_colors_argb) {
            chrome.BorderBrush(BuildLinearGradientBrush(host, props));
          } else {
            chrome.BorderBrush(GetSolidBrush(host, props->border_argb));
          }
          chrome.BorderThickness(mux::ThicknessHelper::FromUniformLength(safe_border_w));
        } else {
          chrome.BorderBrush(nullptr);
          chrome.BorderThickness(mux::ThicknessHelper::FromUniformLength(0));
        }
        chrome.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(safe_radius));
        if (is_capsule && !node->has_capsule_size_wired) {
          node->has_capsule_size_wired = true;
          auto alive = host->alive;
          chrome.SizeChanged([host, alive, id](wf::IInspectable const &sender, mux::SizeChangedEventArgs const &e) {
            if (!alive || !*alive) return;
            auto *n = host->FindNode(id);
            if (!n || !n->is_capsule_radius) return;
            double r = std::min(e.NewSize().Width, e.NewSize().Height) * 0.5;
            if (std::isfinite(r) && r >= 0.0) {
              n->clip_radius = r;
              if (auto b = sender.try_as<muxc::Border>()) {
                b.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(r));
              }
            }
          });
        }
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (safe_radius > 0) {
          ctrl.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(safe_radius));
          node->has_custom_ctrl_radius = true;
        } else if (node->has_custom_ctrl_radius) {
          ctrl.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(0.0));
          node->has_custom_ctrl_radius = false;
        }
        if (is_capsule && !node->has_capsule_size_wired) {
          node->has_capsule_size_wired = true;
          node->control_has_adhoc_events = true;
          auto alive = host->alive;
          ctrl.SizeChanged([host, alive, id](wf::IInspectable const &sender, mux::SizeChangedEventArgs const &e) {
            if (!alive || !*alive) return;
            auto *n = host->FindNode(id);
            if (!n || !n->is_capsule_radius) return;
            double r = std::min(e.NewSize().Width, e.NewSize().Height) * 0.5;
            if (std::isfinite(r) && r >= 0.0) {
              n->clip_radius = r;
              if (auto c = sender.try_as<muxc::Control>()) {
                c.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(r));
              }
            }
          });
        }
      }
    }

    // DirectComposition Alpha Mask Gradient (EdgeDissolve)
    if (mask & SUI_WINUI_PROP_ALPHA_MASK) {
      stage = "alpha_mask";
      if (props->has_alpha_mask && props->alpha_mask_stop_count >= 2 && props->alpha_mask_colors_argb) {
        node->has_alpha_mask = true;
        node->alpha_mask_sx = props->alpha_mask_start_x;
        node->alpha_mask_sy = props->alpha_mask_start_y;
        node->alpha_mask_ex = props->alpha_mask_end_x;
        node->alpha_mask_ey = props->alpha_mask_end_y;
        node->alpha_mask_colors.assign(
            props->alpha_mask_colors_argb,
            props->alpha_mask_colors_argb + props->alpha_mask_stop_count);
        if (props->alpha_mask_locations) {
          node->alpha_mask_locs.assign(
              props->alpha_mask_locations,
              props->alpha_mask_locations + props->alpha_mask_stop_count);
        } else {
          node->alpha_mask_locs.clear();
        }
        EnsureAlphaMaskHost(host, node);
        outer_fe = node->Outer().try_as<mux::FrameworkElement>();
        if (node->alpha_mask_overlay && node->alpha_mask_overlay.ActualWidth() > 0.5) {
          UpdateAlphaMask(
              node, node->alpha_mask_overlay.ActualWidth(), node->alpha_mask_overlay.ActualHeight());
        }
      } else {
        node->has_alpha_mask = false;
        node->alpha_mask_colors.clear();
        node->alpha_mask_locs.clear();
        UpdateAlphaMask(node, 0.0, 0.0);
      }
    }

    // DirectComposition DropShadow
    if (mask & (SUI_WINUI_PROP_SHADOW | SUI_WINUI_PROP_CORNER_RADIUS)) {
      stage = "shadow";
      if (props->has_shadow && props->shadow_radius > 0.0 && ((props->shadow_argb >> 24) > 0)) {
        node->has_shadow = true;
        node->is_window_root_shadow = false;
        node->shadow_argb = props->shadow_argb;
        node->shadow_radius = props->shadow_radius;
        node->shadow_offset_x = props->shadow_offset_x;
        node->shadow_offset_y = props->shadow_offset_y;
        EnsureShadowHost(host, node);
        outer_fe = node->Outer().try_as<mux::FrameworkElement>();
        if (node->shadow_canvas && node->shadow_canvas.ActualWidth() > 0.5) {
          UpdateCompositionShadow(
              node, node->shadow_canvas.ActualWidth(), node->shadow_canvas.ActualHeight());
        }
      } else if (!node->is_window_root_shadow) {
        node->has_shadow = false;
        node->shadow_radius = 0.0;
        UpdateCompositionShadow(node, 0.0, 0.0);
      }
    }

    // DirectComposition Rounded Clip
    if (mask & (SUI_WINUI_PROP_CLIP | SUI_WINUI_PROP_CORNER_RADIUS)) {
      stage = "clip";
      node->is_clipped = (props->clipped != 0);
      if (node->kind == SUI_WINUI_NODE_TEXT && node->requested_height >= 0.0) {
        text_height_dirty = true;
      }
      auto clip_target = node->ClipTarget();
      if (auto clip_fe = clip_target.try_as<mux::FrameworkElement>()) {
        if (node->is_clipped && (node->is_capsule_radius || node->clip_radius > 0.0) && !node->has_clip_size_wired) {
          node->has_clip_size_wired = true;
          if (clip_target == node->control) node->control_has_adhoc_events = true;
          auto alive = host->alive;
          clip_fe.SizeChanged([host, alive, id](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
            if (!alive || !*alive) return;
            if (auto *n = host->FindNode(id)) {
              UpdateCompositionRoundedClip(n, e.NewSize().Width, e.NewSize().Height);
            }
          });
        }
        if (clip_fe.ActualWidth() > 0.5 && clip_fe.ActualHeight() > 0.5) {
          UpdateCompositionRoundedClip(node, clip_fe.ActualWidth(), clip_fe.ActualHeight());
        }
      }
      if (host->root_node_id == id) {
        SyncTransparentRootWindowChrome(host, node);
      }
    }

    // Opacity & Visibility & Enabled
    if (mask & SUI_WINUI_PROP_OPACITY) {
      if (outer_fe) outer_fe.Opacity(props->opacity);
    }
    if (mask & SUI_WINUI_PROP_VISIBILITY) {
      if (outer_fe) {
        outer_fe.Visibility(
            props->visible ? mux::Visibility::Visible : mux::Visibility::Collapsed);
      }
    }
    if (mask & SUI_WINUI_PROP_ENABLED) {
      const bool want_en = (props->enabled != 0);
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        node->tf_is_enabled = want_en;
      }
      if (outer_fe) outer_fe.IsHitTestVisible(props->hit_testing != 0);
      if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
          if (node->tf_cache.is_enabled != want_en) {
            ctrl.IsEnabled(want_en);
            node->tf_cache.is_enabled = want_en;
          }
        } else {
          ctrl.IsEnabled(want_en);
        }
      }
    }

    // Padding & Margin
    if (mask & SUI_WINUI_PROP_PADDING) {
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        node->tf_has_explicit_padding = has_pad;
      }
      auto safe_pad = [](double v) { return (std::isfinite(v) && v > 0.0) ? v : 0.0; };
      auto safe_mar = [](double v) { return std::isfinite(v) ? v : 0.0; };
      node->pad_v = safe_pad(props->pad_top) + safe_pad(props->pad_bottom);
      if (node->kind == SUI_WINUI_NODE_TEXT && node->requested_height >= 0.0) {
        text_height_dirty = true;
      }
      auto pad = mux::ThicknessHelper::FromLengths(
          safe_pad(props->pad_leading), safe_pad(props->pad_top),
          safe_pad(props->pad_trailing), safe_pad(props->pad_bottom));
      auto margin = mux::ThicknessHelper::FromLengths(
          safe_mar(props->margin_leading), safe_mar(props->margin_top),
          safe_mar(props->margin_trailing), safe_mar(props->margin_bottom));
      if (chrome) {
        chrome.Padding(pad);
        if (auto inner_grid = node->control.try_as<muxc::Grid>()) {
          auto gp = inner_grid.Padding();
          if (gp.Left != 0.0 || gp.Top != 0.0 || gp.Right != 0.0 || gp.Bottom != 0.0) {
            inner_grid.Padding(mux::ThicknessHelper::FromUniformLength(0.0));
          }
        }
      } else if (auto grid = node->control.try_as<muxc::Grid>()) {
        grid.Padding(pad);
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (props->pad_top != 0 || props->pad_leading != 0 ||
            props->pad_bottom != 0 || props->pad_trailing != 0) {
          ctrl.Padding(pad);
        }
      } else if (node->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
        // ItemsRepeater has no Padding property; fold SwiftUI padding into Margin so
        // lists and emoji grids retain exact horizontal/vertical insets.
        margin = mux::ThicknessHelper::FromLengths(
            safe_mar(props->margin_leading) + safe_pad(props->pad_leading),
            safe_mar(props->margin_top) + safe_pad(props->pad_top),
            safe_mar(props->margin_trailing) + safe_pad(props->pad_trailing),
            safe_mar(props->margin_bottom) + safe_pad(props->pad_bottom));
      }
      if (outer_fe && host->root_node_id != id && node->popup_anchor_id == 0 && props->popup_anchor_id == 0) {
        outer_fe.Margin(margin);
      }
    }

    // Size & Flex
    bool layout_dirty = false;
    if (mask & SUI_WINUI_PROP_SIZE) {
      stage = "size";
      const bool has_w = (props->width >= 0 && std::isfinite(props->width));
      const bool has_h = (props->height >= 0 && std::isfinite(props->height));
      const bool has_max_w = (props->max_width >= 0 && std::isfinite(props->max_width));
      const bool has_max_h = (props->max_height >= 0 && std::isfinite(props->max_height));
      node->has_finite_max_width = has_max_w;
      node->has_finite_max_height = has_max_h;
      node->max_width = has_max_w ? props->max_width : std::numeric_limits<double>::infinity();
      node->requested_height = has_h ? props->height : -1.0;
      node->requested_min_height =
          (props->min_height >= 0 && std::isfinite(props->min_height)) ? props->min_height : 0.0;
      if (outer_fe) {
        double w = has_w ? props->width : std::numeric_limits<double>::quiet_NaN();
        double h = has_h ? props->height : std::numeric_limits<double>::quiet_NaN();
        double max_h = has_max_h ? props->max_height : std::numeric_limits<double>::infinity();
        if (node->kind == SUI_WINUI_NODE_SLIDER) {
          if (std::isfinite(h) && h < 18.0) h = 20.0;
          if (std::isfinite(max_h) && max_h < 18.0) max_h = 20.0;
        } else if (node->kind == SUI_WINUI_NODE_PROGRESS) {
          if (node->progress_ring) {
            if (!has_w) w = 18.0;
            if (!has_h) h = 18.0;
          } else if (node->progress_track && !has_h) {
            h = 5.0;
          }
        }
        outer_fe.Width(w);
        outer_fe.Height(h);
        outer_fe.MinWidth((props->min_width >= 0 && std::isfinite(props->min_width)) ? props->min_width : 0.0);
        outer_fe.MinHeight(node->requested_min_height);
        outer_fe.MaxWidth(node->max_width);
        outer_fe.MaxHeight(max_h);
      }
      node->has_explicit_width = has_w;
      node->has_explicit_height = has_h;
      node->fill_width = (props->fill_width != 0);
      node->fill_height = (props->fill_height != 0);
      node->text_fixed_width = (props->fixed_width != 0);
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD) {
        node->tf_has_explicit_min_height = (has_h || node->requested_min_height > 0.0);
      }
      if (node->kind == SUI_WINUI_NODE_TEXT) {
        SyncTextBlockHeight(node);
        text_height_dirty = false;
      }
      layout_dirty = true;
    }
    if (text_height_dirty) {
      SyncTextBlockHeight(node);
      layout_dirty = true;
    }
    if (node->kind == SUI_WINUI_NODE_TEXT_FIELD &&
        (mask & (SUI_WINUI_PROP_TEXT_FIELD_FLAGS | SUI_WINUI_PROP_BACKGROUND | SUI_WINUI_PROP_BORDER |
                 SUI_WINUI_PROP_CORNER_RADIUS | SUI_WINUI_PROP_PADDING | SUI_WINUI_PROP_SIZE |
                 SUI_WINUI_PROP_ENABLED))) {
      UpdateCustomTextFieldChrome(host, node);
    }

    // Layout (spacing, alignment, grid coords, transforms, geometry size, popup anchoring)
    if (mask & SUI_WINUI_PROP_LAYOUT) {
      stage = "layout";
      node->h_align = props->horizontal_alignment;
      node->v_align = props->vertical_alignment;
      node->non_sizing_layer = (props->non_sizing_layer != 0);
      node->grid_row = props->grid_row;
      node->grid_col = props->grid_column;
      node->grid_col_span = props->grid_column_span;
      node->grid_col_align = props->grid_column_alignment;
      node->col_spacing = props->column_spacing;
      node->reports_size = (props->reports_size != 0);
      node->popup_anchor_id = props->popup_anchor_id;
      node->popup_style = props->popup_style;
      node->popup_edge = props->popup_edge;
      node->has_popup_point = (props->has_popup_point != 0);
      node->popup_point_x = props->popup_point_x;
      node->popup_point_y = props->popup_point_y;

      SyncInnerControlAlignment(node);
      if (node->kind == SUI_WINUI_NODE_VSTACK) {
        if (auto grid = node->control.try_as<muxc::Grid>()) {
          grid.RowSpacing(props->spacing);
        }
      } else if (node->kind == SUI_WINUI_NODE_HSTACK) {
        if (auto grid = node->control.try_as<muxc::Grid>()) {
          grid.ColumnSpacing(props->spacing);
        }
      } else if (node->kind == SUI_WINUI_NODE_GRID) {
        if (auto grid = node->control.try_as<muxc::Grid>()) {
          grid.RowSpacing(props->spacing);
          grid.ColumnSpacing(props->column_spacing);
        }
      } else if (node->kind == SUI_WINUI_NODE_SPACER && outer_fe && props->spacer_min_length > 0) {
        outer_fe.MinWidth(props->spacer_min_length);
        outer_fe.MinHeight(props->spacer_min_length);
      } else if (node->kind == SUI_WINUI_NODE_BUTTON && props->is_styled_button && !node->is_styled_button) {
        node->is_styled_button = true;
        if (auto btn = node->control.try_as<muxc::Button>()) {
          ApplyFlatButtonStyle(host, btn);
        }
      }
      if (outer_fe) {
        const double ox = std::isfinite(props->offset_x) ? props->offset_x : 0.0;
        const double oy = std::isfinite(props->offset_y) ? props->offset_y : 0.0;
        const double sx = std::isfinite(props->scale_x) ? props->scale_x : 1.0;
        const double sy = std::isfinite(props->scale_y) ? props->scale_y : 1.0;
        const double rot = std::isfinite(props->rotation_degrees) ? props->rotation_degrees : 0.0;
        const bool has_xf = (ox != 0.0 || oy != 0.0 || sx != 1.0 || sy != 1.0 || rot != 0.0);
        if (has_xf) {
          muxm::CompositeTransform ct;
          ct.ScaleX(sx);
          ct.ScaleY(sy);
          ct.Rotation(rot);
          ct.TranslateX(ox);
          ct.TranslateY(oy);
          outer_fe.RenderTransformOrigin(wf::Point{0.5f, 0.5f});
          outer_fe.RenderTransform(ct);
        } else if (outer_fe.RenderTransform()) {
          outer_fe.RenderTransform(nullptr);
        }
        if (node->reports_size) {
          if (!node->has_size_report_wired) {
            node->has_size_report_wired = true;
            if (node->Outer() == node->control) node->control_has_adhoc_events = true;
            auto alive = host->alive;
            outer_fe.SizeChanged([host, alive, id](wf::IInspectable const &, mux::SizeChangedEventArgs const &) {
              if (!alive || !*alive) return;
              if (auto *n = host->FindNode(id)) ScheduleNodeSizeReport(host, id, n);
            });
            outer_fe.LayoutUpdated([host, alive, id](wf::IInspectable const &, wf::IInspectable const &) {
              if (!alive || !*alive) return;
              if (auto *n = host->FindNode(id)) ScheduleNodeSizeReport(host, id, n);
            });
          }
          ScheduleNodeSizeReport(host, id, node);
        }
        if (node->popup_anchor_id != 0) {
          if (!node->has_popup_size_wired) {
            node->has_popup_size_wired = true;
            if (node->Outer() == node->control) node->control_has_adhoc_events = true;
            auto alive = host->alive;
            outer_fe.SizeChanged([host, alive, id](wf::IInspectable const &, mux::SizeChangedEventArgs const &) {
              if (!alive || !*alive) return;
              if (auto *n = host->FindNode(id)) UpdateAnchoredPopupPosition(host, n);
            });
          }
          UpdateAnchoredPopupPosition(host, node);
        }
      }
      layout_dirty = true;
    }

    // ScrollView
    if ((mask & SUI_WINUI_PROP_SCROLL) && node->kind == SUI_WINUI_NODE_SCROLL_VIEW) {
      node->scroll_axes = props->scroll_axes;
      node->has_scroll_geo_handler = (props->has_scroll_geometry_handler != 0);
      if (auto sv = node->control.try_as<muxc::ScrollViewer>()) {
        const bool want_ind = (props->shows_scroll_indicators != 0);
        if (node->sv_applied_axes != props->scroll_axes || node->sv_applied_indicators != want_ind) {
          node->sv_applied_axes = props->scroll_axes;
          node->sv_applied_indicators = want_ind;
          const bool horiz = (props->scroll_axes & 1) != 0;
          const bool vert = (props->scroll_axes & 2) != 0;
          const auto vis = want_ind
              ? muxc::ScrollBarVisibility::Auto
              : muxc::ScrollBarVisibility::Hidden;
          sv.HorizontalScrollMode(horiz ? muxc::ScrollMode::Auto : muxc::ScrollMode::Disabled);
          sv.HorizontalScrollBarVisibility(horiz ? vis : muxc::ScrollBarVisibility::Disabled);
          sv.VerticalScrollMode(vert ? muxc::ScrollMode::Auto : muxc::ScrollMode::Disabled);
          sv.VerticalScrollBarVisibility(vert ? vis : muxc::ScrollBarVisibility::Disabled);
        }
        if (node->has_scroll_geo_handler && !node->has_scroll_geo_wired) {
          node->has_scroll_geo_wired = true;
          auto alive = host->alive;
          node->sv_view_changed_token = sv.ViewChanged([host, alive, id](wf::IInspectable const &, muxc::ScrollViewerViewChangedEventArgs const &) {
            if (!alive || !*alive) return;
            if (auto *n = host->FindNode(id)) ScheduleScrollGeometryReport(host, id, n);
          });
          node->sv_size_changed_token = sv.SizeChanged([host, alive, id](wf::IInspectable const &, mux::SizeChangedEventArgs const &) {
            if (!alive || !*alive) return;
            if (auto *n = host->FindNode(id)) ScheduleScrollGeometryReport(host, id, n);
          });
          node->sv_layout_updated_token = sv.LayoutUpdated([host, alive, id](wf::IInspectable const &, wf::IInspectable const &) {
            if (!alive || !*alive) return;
            if (auto *n = host->FindNode(id)) ScheduleScrollGeometryReport(host, id, n);
          });
        }
        if (node->has_scroll_geo_handler) {
          ScheduleScrollGeometryReport(host, id, node);
        }
      }
      layout_dirty = true;
    }

    if (layout_dirty) {
      if (host->root_node_id == id) {
        host->root_layout_dirty = true;
      }
      MarkLayoutDirty(host, node, true);
    }

    // Semantic control values (Toggle, CheckBox, Slider, Progress)
    if (mask & SUI_WINUI_PROP_CONTROL_VALUE) {
      stage = "control_value";
      if (node->kind == SUI_WINUI_NODE_TOGGLE || node->kind == SUI_WINUI_NODE_CHECKBOX) {
        const bool want = props->bool_value != 0;
        node->toggle_is_on = want;
        if (auto tb = node->control.try_as<muxc::Primitives::ToggleButton>()) {
          auto cur = tb.IsChecked();
          if (!cur || cur.Value() != want) {
            node->updating_from_swift = true;
            tb.IsChecked(want);
            node->updating_from_swift = false;
          }
        }
        mac_control_visual_dirty = true;
      } else if (auto sl = node->control.try_as<muxc::Slider>()) {
        node->updating_from_swift = true;
        sl.Minimum(props->min_value);
        sl.Maximum(props->max_value);
        if (props->step_value > 0) sl.StepFrequency(props->step_value);
        sl.Value(props->double_value);
        node->updating_from_swift = false;
      } else if (node->kind == SUI_WINUI_NODE_PROGRESS) {
        if (node->progress_ring) {
          node->progress_ring.IsActive(props->is_indeterminate != 0);
        } else if (node->progress_track && node->progress_fill) {
          node->progress_min = props->min_value;
          node->progress_max = props->max_value;
          node->progress_val = props->double_value;
          auto fe = node->control.try_as<mux::FrameworkElement>();
          UpdateDeterminateProgressBar(
              host, node, fe ? fe.ActualWidth() : 0.0, fe ? fe.ActualHeight() : 6.0);
        }
      }
    }
    if (mac_control_visual_dirty) {
      if (node->kind == SUI_WINUI_NODE_TOGGLE) {
        UpdateMacSwitchVisual(host, node);
      } else if (node->kind == SUI_WINUI_NODE_CHECKBOX) {
        UpdateMacCheckBoxVisual(host, node);
      } else if (node->kind == SUI_WINUI_NODE_SLIDER) {
        UpdateMacSliderVisual(host, node);
      }
    }

    // Picker items (ComboBox)
    if ((mask & SUI_WINUI_PROP_PICKER_ITEMS) && node->kind == SUI_WINUI_NODE_PICKER) {
      stage = "picker";
      if (auto combo = node->control.try_as<muxc::ComboBox>()) {
        node->updating_from_swift = true;
        combo.Items().Clear();
        if (props->picker_items_utf8 && *props->picker_items_utf8) {
          std::string all(props->picker_items_utf8);
          size_t start = 0;
          while (start <= all.size()) {
            size_t nl = all.find('\n', start);
            std::string item = (nl == std::string::npos)
                ? all.substr(start)
                : all.substr(start, nl - start);
            combo.Items().Append(winrt::box_value(Utf8ToHString(item.c_str())));
            if (nl == std::string::npos) break;
            start = nl + 1;
          }
        }
        if (props->picker_selected_index >= 0 &&
            static_cast<uint32_t>(props->picker_selected_index) < combo.Items().Size()) {
          combo.SelectedIndex(props->picker_selected_index);
        }
        node->updating_from_swift = false;
      }
    }

    // Vector Path (SF Symbols & SwiftUI Shapes)
    if (is_path_node &&
        (mask & (SUI_WINUI_PROP_PATH | SUI_WINUI_PROP_FOREGROUND | SUI_WINUI_PROP_BACKGROUND |
                 SUI_WINUI_PROP_BORDER | SUI_WINUI_PROP_GRADIENT))) {
      stage = "path";
      if (auto path_shape = node->control.try_as<muxs::Path>()) {
        if (mask & SUI_WINUI_PROP_PATH) {
          path_shape.Data(
              BuildPathGeometry(host, props->path_commands, props->path_command_count, props->path_fill_rule));
          path_shape.StrokeStartLineCap(muxm::PenLineCap::Round);
          path_shape.StrokeEndLineCap(muxm::PenLineCap::Round);
          path_shape.StrokeDashCap(muxm::PenLineCap::Round);
          path_shape.StrokeLineJoin(muxm::PenLineJoin::Round);
        }
        const bool is_stroked = (props->has_border != 0 && props->border_width > 0.0);
        if (is_stroked) {
          if (gradient_is_border && props->grad_stop_count > 0 && props->grad_colors_argb) {
            path_shape.Stroke(BuildLinearGradientBrush(host, props));
          } else {
            path_shape.Stroke(GetSolidBrush(host, props->border_argb));
          }
          path_shape.StrokeThickness(props->border_width);
        } else {
          path_shape.Stroke(nullptr);
          path_shape.StrokeThickness(0.0);
        }
        if (props->has_background && ((props->background_argb >> 24) > 0)) {
          path_shape.Fill(GetSolidBrush(host, props->background_argb));
        } else if (!is_stroked && props->has_gradient && props->grad_stop_count > 0 && props->grad_colors_argb) {
          path_shape.Fill(BuildLinearGradientBrush(host, props));
        } else if (!is_stroked && props->has_foreground) {
          path_shape.Fill(GetSolidBrush(host, props->foreground_argb));
        } else {
          path_shape.Fill(nullptr);
        }
      }
    }

    // Image
    if ((mask & SUI_WINUI_PROP_IMAGE) && node->kind == SUI_WINUI_NODE_IMAGE) {
      if (auto img = node->control.try_as<muxc::Image>()) {
        img.Stretch(props->aspect_fit ? muxm::Stretch::Uniform : muxm::Stretch::UniformToFill);
        if (props->image_path && *props->image_path) {
          std::string raw_path(props->image_path);
          if (raw_path != node->last_image_path) {
            node->last_image_path = raw_path;
            bool loaded_sync = false;
            try {
              const bool is_remote_uri =
                  (raw_path.rfind("http://", 0) == 0 || raw_path.rfind("https://", 0) == 0);
              if (!is_remote_uri) {
                std::string local_utf8 = raw_path;
                if (local_utf8.rfind("file:///", 0) == 0) {
                  local_utf8 = local_utf8.substr(8);
                } else if (local_utf8.rfind("file://", 0) == 0) {
                  local_utf8 = local_utf8.substr(7);
                }
                for (char &ch : local_utf8) {
                  if (ch == '/') ch = '\\';
                }
                if (local_utf8.size() >= 3 && local_utf8[0] == '\\' &&
                    std::isalpha(static_cast<unsigned char>(local_utf8[1])) && local_utf8[2] == ':') {
                  local_utf8.erase(0, 1);
                }
                winrt::hstring wide_path = Utf8ToHString(local_utf8.c_str());
                WIN32_FILE_ATTRIBUTE_DATA fad{};
                uint64_t fsize = 0;
                uint64_t ftime = 0;
                const bool have_stat = GetFileAttributesExW(
                    wide_path.c_str(), GetFileExInfoStandard, &fad) != 0;
                if (have_stat) {
                  fsize = (static_cast<uint64_t>(fad.nFileSizeHigh) << 32) | fad.nFileSizeLow;
                  ftime = (static_cast<uint64_t>(fad.ftLastWriteTime.dwHighDateTime) << 32) |
                          fad.ftLastWriteTime.dwLowDateTime;
                  auto cit = host->image_cache.find(local_utf8);
                  if (cit != host->image_cache.end() &&
                      cit->second.image &&
                      cit->second.file_size == fsize &&
                      cit->second.write_time == ftime) {
                    img.Source(cit->second.image);
                    loaded_sync = true;
                  }
                }
                if (!loaded_sync) {
                  HANDLE hFile = CreateFileW(
                      wide_path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                      nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
                  if (hFile != INVALID_HANDLE_VALUE) {
                    LARGE_INTEGER fsz{};
                    if (GetFileSizeEx(hFile, &fsz) && fsz.QuadPart > 0 && fsz.QuadPart <= 32 * 1024 * 1024) {
                      std::vector<uint8_t> bytes(static_cast<size_t>(fsz.QuadPart));
                      DWORD total_read = 0;
                      while (total_read < bytes.size()) {
                        DWORD chunk = 0;
                        if (!ReadFile(hFile, bytes.data() + total_read,
                                      static_cast<DWORD>(bytes.size() - total_read), &chunk, nullptr) ||
                            chunk == 0) {
                          break;
                        }
                        total_read += chunk;
                      }
                      if (total_read == bytes.size()) {
                        if (IStream *mem = SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size()))) {
                          wss::IRandomAccessStream ras{nullptr};
                          HRESULT hr = CreateRandomAccessStreamOverStream(
                              mem, BSOS_DEFAULT,
                              winrt::guid_of<wss::IRandomAccessStream>(),
                              winrt::put_abi(ras));
                          mem->Release();
                          if (SUCCEEDED(hr) && ras) {
                            muxmi::BitmapImage bmp;
                            bmp.SetSource(ras);
                            img.Source(bmp);
                            loaded_sync = true;
                            // Cache small local assets/icons (<= 512 KB) to avoid re-reading
                            // and re-decoding PNGs on every tab switch.
                            if (have_stat && fsize <= 512 * 1024) {
                              constexpr size_t kMaxCachedImages = 128;
                              if (host->image_cache.find(local_utf8) == host->image_cache.end()) {
                                if (host->image_cache_order.size() >= kMaxCachedImages) {
                                  host->image_cache.erase(host->image_cache_order.front());
                                  host->image_cache_order.erase(host->image_cache_order.begin());
                                }
                                host->image_cache_order.push_back(local_utf8);
                              }
                              host->image_cache[local_utf8] = SuiWinUIHost::CachedBitmap{bmp, fsize, ftime};
                            }
                          }
                        }
                      }
                    }
                    CloseHandle(hFile);
                  }
                }
              }
              if (!loaded_sync) {
                if (raw_path.find("://") == std::string::npos) {
                  for (char &ch : raw_path) {
                    if (ch == '\\') ch = '/';
                  }
                  if (!raw_path.empty() && raw_path[0] != '/') {
                    raw_path = "file:///" + raw_path;
                  } else {
                    raw_path = "file://" + raw_path;
                  }
                }
                wf::Uri uri(Utf8ToHString(raw_path.c_str()));
                img.Source(muxmi::BitmapImage(uri));
              }
            } catch (...) {
              img.Source(nullptr);
            }
          }
        } else {
          node->last_image_path.clear();
          img.Source(nullptr);
        }
      }
    }

    // Accessibility & Tooltip
    if (mask & SUI_WINUI_PROP_ACCESSIBILITY) {
      if (outer_fe) {
        if (props->accessibility_label && *props->accessibility_label) {
          muxa::AutomationProperties::SetName(outer_fe, Utf8ToHString(props->accessibility_label));
        }
        if (props->tooltip && *props->tooltip) {
          muxc::ToolTipService::SetToolTip(outer_fe, winrt::box_value(Utf8ToHString(props->tooltip)));
          node->has_tooltip = true;
        } else if (node->has_tooltip) {
          muxc::ToolTipService::SetToolTip(outer_fe, nullptr);
          node->has_tooltip = false;
        }
      }
    }

    // VirtualList (ItemsRepeater)
    if ((mask & SUI_WINUI_PROP_VIRTUAL_LIST) && node->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
      stage = "virtual_list";
      UpdateVirtualList(host, id, props);
    }

    // Interactions
    if (mask & SUI_WINUI_PROP_INTERACTION) {
      stage = "interaction";
      if (node->kind == SUI_WINUI_NODE_BUTTON) {
        const bool press_mode = (props->activates_on_press != 0);
        if (node->activates_on_press != press_mode) {
          node->activates_on_press = press_mode;
          if (auto btn = node->control.try_as<muxc::Button>()) {
            btn.ClickMode(press_mode ? muxc::ClickMode::Press : muxc::ClickMode::Release);
          }
        }
      }
      WirePointerInteractions(host, node, props);
    }
    node->has_applied_props = true;
  } catch (winrt::hresult_error const &e) {
    char prefix[96];
    snprintf(prefix, sizeof(prefix), "node_apply_props(id=%u kind=%u stage=%s) failed: ",
             id, static_cast<unsigned>(node->kind), stage);
    SetLastErrorMessage(std::string(prefix) + HStringToUtf8(e.message()));
  }
}

WINUI_EXPORT void winui_impl_virtual_list_scroll_to(
    SuiWinUIHost *host,
    uint32_t list_id,
    int32_t index) {
  if (!host || index < 0) return;
  auto it = host->virtual_lists.find(list_id);
  if (it == host->virtual_lists.end()) return;
  try {
    auto &state = *it->second;
    if (state.is_direct) {
      if (index < static_cast<int32_t>(state.direct_slots.size())) {
        if (auto el = state.direct_slots[static_cast<size_t>(index)].border) {
          el.StartBringIntoView();
        }
      }
    } else if (state.repeater) {
      if (auto el = state.repeater.GetOrCreateElement(index)) {
        el.StartBringIntoView();
      }
    }
  } catch (...) {
  }
}

WINUI_EXPORT void winui_impl_scroll_to_offset(
    SuiWinUIHost *host,
    uint32_t scroll_id,
    double offset_x,
    double offset_y,
    int32_t animated) {
  if (!host) return;
  auto *node = host->FindNode(scroll_id);
  if (!node) return;
  try {
    FlushDirtyLayouts(host);
    if (auto sv = node->control.try_as<muxc::ScrollViewer>()) {
      sv.ChangeView(
          winrt::box_value(offset_x).as<wf::IReference<double>>(),
          winrt::box_value(offset_y).as<wf::IReference<double>>(),
          nullptr,
          animated == 0);
      if (animated == 0) {
        sv.UpdateLayout();
      }
    }
  } catch (...) {
  }
}

static void PositionAnchoredPopupsInSubtree(SuiWinUIHost *host, uint32_t node_id, bool &did_position, int depth = 0) {
  if (!host || depth > 8) return;
  auto *n = host->FindNode(node_id);
  if (!n) return;
  if (n->popup_anchor_id != 0) {
    UpdateAnchoredPopupPosition(host, n);
    did_position = true;
  }
  for (uint32_t cid : n->children) {
    PositionAnchoredPopupsInSubtree(host, cid, did_position, depth + 1);
  }
}

WINUI_EXPORT void winui_impl_host_commit(SuiWinUIHost *host) {
  if (!host || !host->root_container) return;
  try {
    if (host->in_element_prepared > 0) {
      return;
    }
    FlushDirtyLayouts(host);
    if (host->hwnd && (GetWindowLongPtrW(host->hwnd, GWL_EXSTYLE) & WS_EX_LAYERED)) {
      EnsureDirectCompositionHwnd(host->hwnd, host->is_transparent, host->is_dark, host);
    }
    RaiseSiteBridgeToTop(host);
    if (host->root_layout_dirty) {
      ApplyRootContentLayout(host);
      host->root_layout_dirty = false;
    }
    if (!host->root_overlays.empty()) {
      host->root_container.UpdateLayout();
      bool did_position = false;
      for (uint32_t ov_id : host->root_overlays) {
        PositionAnchoredPopupsInSubtree(host, ov_id, did_position);
      }
      if (did_position) {
        host->root_container.UpdateLayout();
      }
    }
  } catch (...) {
  }
}
