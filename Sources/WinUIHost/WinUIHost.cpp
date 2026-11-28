#include "pch.h"
#include "SwiftUIWinUI.h"
#include <dwmapi.h>
#pragma comment(lib, "dwmapi.lib")

namespace wf = winrt::Windows::Foundation;
namespace wfc = winrt::Windows::Foundation::Collections;
namespace wui = winrt::Windows::UI;
namespace mui = winrt::Microsoft::UI;
namespace muid = winrt::Microsoft::UI::Dispatching;
namespace mux = winrt::Microsoft::UI::Xaml;
namespace muxa = winrt::Microsoft::UI::Xaml::Automation;
namespace muxc = winrt::Microsoft::UI::Xaml::Controls;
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

  std::unordered_map<uint32_t, std::unique_ptr<NodeRecord>> nodes;
  std::unordered_map<uint32_t, std::unique_ptr<VirtualListState>> virtual_lists;
  uint32_t root_node_id = 0;
  bool is_dark = false;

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

struct VirtualListState {
  muxc::ItemsRepeater repeater{nullptr};
  winrt::com_ptr<SwiftRowElementFactory> factory;
  int32_t count = -1;
  int32_t axis = 1;
  double spacing = 0;
  int32_t grid_lanes = 0;
  uint64_t revision = 0;
  std::unordered_map<uint64_t, uint32_t> slot_root_nodes;
  winrt::event_token prepared_token{};
  winrt::event_token clearing_token{};
};

struct NodeRecord {
  uint32_t id = 0;
  uint8_t kind = 0;

  /// Outer visual element inserted into the parent panel. For controls like
  /// TextBlock that lack Background/CornerRadius/Padding, `chrome_border` wraps
  /// `control` on demand so simple TextBlocks pay zero wrapper overhead.
  muxc::Border chrome_border{nullptr};
  mux::UIElement control{nullptr};

  std::vector<uint32_t> children;
  uint32_t parent_id = 0;
  bool fill_width = false;
  bool fill_height = false;
  bool has_explicit_width = false;
  bool has_explicit_height = false;
  int32_t h_align = 1; // 0=left, 1=center, 2=right
  int32_t v_align = 1; // 0=top, 1=center, 2=bottom
  int32_t scroll_axes = 2; // 1=horizontal, 2=vertical
  bool updating_from_swift = false;
  bool is_styled_button = false;
  bool is_plain_text_field = false;
  bool is_capsule_radius = false;
  bool has_capsule_size_wired = false;
  bool has_tap_wired = false;
  bool has_hover_wired = false;
  bool has_chrome = false;

  mux::UIElement Outer() const {
    return chrome_border ? chrome_border.as<mux::UIElement>() : control;
  }
};

bool NodeWantsFillWidth(SuiWinUIHost *host, const NodeRecord *n, int depth = 0) {
  if (!n || n->has_explicit_width) return false;
  if (n->fill_width ||
      n->kind == SUI_WINUI_NODE_SCROLL_VIEW ||
      n->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
    return true;
  }
  if (n->kind == SUI_WINUI_NODE_SPACER) {
    auto *p = n->parent_id ? host->FindNode(n->parent_id) : nullptr;
    return !p || p->kind == SUI_WINUI_NODE_HSTACK;
  }
  if (depth < 16 && (n->kind == SUI_WINUI_NODE_HSTACK || n->kind == SUI_WINUI_NODE_VSTACK ||
                     n->kind == SUI_WINUI_NODE_ZSTACK || n->kind == SUI_WINUI_NODE_CONTAINER)) {
    for (uint32_t cid : n->children) {
      auto *c = host->FindNode(cid);
      if (c && c->kind == SUI_WINUI_NODE_SPACER &&
          (n->kind == SUI_WINUI_NODE_VSTACK || n->kind == SUI_WINUI_NODE_ZSTACK)) continue;
      if (NodeWantsFillWidth(host, c, depth + 1)) return true;
    }
  }
  return false;
}

bool NodeWantsFillHeight(SuiWinUIHost *host, const NodeRecord *n, int depth = 0) {
  if (!n || n->has_explicit_height) return false;
  if (n->fill_height ||
      n->kind == SUI_WINUI_NODE_SCROLL_VIEW ||
      n->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
    return true;
  }
  if (n->kind == SUI_WINUI_NODE_SPACER) {
    auto *p = n->parent_id ? host->FindNode(n->parent_id) : nullptr;
    return !p || p->kind == SUI_WINUI_NODE_VSTACK;
  }
  if (depth < 16 && (n->kind == SUI_WINUI_NODE_VSTACK || n->kind == SUI_WINUI_NODE_HSTACK ||
                     n->kind == SUI_WINUI_NODE_ZSTACK || n->kind == SUI_WINUI_NODE_CONTAINER)) {
    for (uint32_t cid : n->children) {
      auto *c = host->FindNode(cid);
      if (c && c->kind == SUI_WINUI_NODE_SPACER &&
          (n->kind == SUI_WINUI_NODE_HSTACK || n->kind == SUI_WINUI_NODE_ZSTACK)) continue;
      if (NodeWantsFillHeight(host, c, depth + 1)) return true;
    }
  }
  return false;
}

/// Synchronizes a parent container's Grid tracks and children's alignment to match
/// SwiftUI VStack / HStack / ZStack / ScrollView / Container layout semantics.
void SyncParentLayout(SuiWinUIHost *host, NodeRecord *parent) {
  if (!host || !parent) return;

  if (parent->kind == SUI_WINUI_NODE_VSTACK || parent->kind == SUI_WINUI_NODE_HSTACK) {
    auto grid = parent->control.try_as<muxc::Grid>();
    if (!grid) return;
    const bool vertical = (parent->kind == SUI_WINUI_NODE_VSTACK);
    if (vertical) {
      grid.RowDefinitions().Clear();
      for (uint32_t i = 0; i < parent->children.size(); ++i) {
        auto *child = host->FindNode(parent->children[i]);
        const bool star = child && NodeWantsFillHeight(host, child);
        muxc::RowDefinition rd;
        rd.Height(star
            ? mux::GridLengthHelper::FromValueAndType(1.0, mux::GridUnitType::Star)
            : mux::GridLengthHelper::Auto());
        grid.RowDefinitions().Append(rd);
        if (child) {
          if (auto fe = child->Outer().try_as<mux::FrameworkElement>()) {
            muxc::Grid::SetRow(fe, static_cast<int32_t>(i));
            muxc::Grid::SetColumn(fe, 0);
            const bool stretch_h = NodeWantsFillWidth(host, child);
            fe.HorizontalAlignment(MapHAlign(parent->h_align, stretch_h));
            fe.VerticalAlignment(star ? mux::VerticalAlignment::Stretch : mux::VerticalAlignment::Top);
          }
        }
      }
    } else {
      grid.ColumnDefinitions().Clear();
      for (uint32_t i = 0; i < parent->children.size(); ++i) {
        auto *child = host->FindNode(parent->children[i]);
        const bool star = child && NodeWantsFillWidth(host, child);
        muxc::ColumnDefinition cd;
        cd.Width(star
            ? mux::GridLengthHelper::FromValueAndType(1.0, mux::GridUnitType::Star)
            : mux::GridLengthHelper::Auto());
        grid.ColumnDefinitions().Append(cd);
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

  if (parent->kind == SUI_WINUI_NODE_ZSTACK) {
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

void EnsureChromeBorder(SuiWinUIHost *host, NodeRecord *node) {
  if (node->chrome_border) return;
  // Border/Container/Shape already ARE a Border.
  if (node->control.try_as<muxc::Border>()) return;

  muxc::Border wrapper;
  auto inner = node->control;

  // Swap `wrapper` into whatever parent currently holds `inner`.
  if (auto fe = inner.try_as<mux::FrameworkElement>()) {
    auto parent = fe.Parent();
    wrapper.HorizontalAlignment(fe.HorizontalAlignment());
    wrapper.VerticalAlignment(fe.VerticalAlignment());
    if (node->kind == SUI_WINUI_NODE_VSTACK || node->kind == SUI_WINUI_NODE_HSTACK ||
        node->kind == SUI_WINUI_NODE_ZSTACK || node->kind == SUI_WINUI_NODE_SCROLL_VIEW ||
        node->kind == SUI_WINUI_NODE_VIRTUAL_LIST) {
      fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
      fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
    }
    if (auto panel = parent.try_as<muxc::Panel>()) {
      uint32_t idx = 0;
      if (panel.Children().IndexOf(inner, idx)) {
        int32_t row = muxc::Grid::GetRow(fe);
        int32_t col = muxc::Grid::GetColumn(fe);
        panel.Children().RemoveAt(idx);
        wrapper.Child(inner);
        muxc::Grid::SetRow(wrapper, row);
        muxc::Grid::SetColumn(wrapper, col);
        panel.Children().InsertAt(idx, wrapper);
        node->chrome_border = wrapper;
        return;
      }
    } else if (auto border = parent.try_as<muxc::Border>()) {
      if (border.Child() == inner) {
        border.Child(nullptr);
        wrapper.Child(inner);
        border.Child(wrapper);
        node->chrome_border = wrapper;
        return;
      }
    } else if (auto cc = parent.try_as<muxc::ContentControl>()) {
      if (cc.Content() == inner) {
        cc.Content(nullptr);
        wrapper.Child(inner);
        cc.Content(wrapper);
        node->chrome_border = wrapper;
        return;
      }
    }
  }
  wrapper.Child(inner);
  node->chrome_border = wrapper;
  if (host->root_node_id == node->id && host->root_container) {
    host->root_container.Children().Clear();
    host->root_container.Children().Append(wrapper);
  }
}

void ApplyPlainTextFieldStyle(muxc::Control const &ctrl) {
  auto transparent = muxm::SolidColorBrush(wui::Colors::Transparent());
  auto zero_thick = mux::ThicknessHelper::FromUniformLength(0);
  ctrl.Background(transparent);
  ctrl.BorderBrush(transparent);
  ctrl.BorderThickness(zero_thick);
  ctrl.Padding(zero_thick);
  ctrl.MinWidth(0);
  ctrl.MinHeight(0);
  ctrl.VerticalContentAlignment(mux::VerticalAlignment::Center);
  ctrl.UseSystemFocusVisuals(false);
  ctrl.FocusVisualPrimaryThickness(zero_thick);
  ctrl.FocusVisualSecondaryThickness(zero_thick);
  try {
    auto res = ctrl.Resources();
    const wchar_t *brush_keys[] = {
        L"TextControlBackground",
        L"TextControlBackgroundPointerOver",
        L"TextControlBackgroundFocused",
        L"TextControlBackgroundDisabled",
        L"TextControlBorderBrush",
        L"TextControlBorderBrushPointerOver",
        L"TextControlBorderBrushFocused",
        L"TextControlBorderBrushDisabled",
        L"TextControlElevationBorderBrush",
        L"TextControlElevationBorderBrushFocused",
    };
    for (const wchar_t *key : brush_keys) {
      res.Insert(winrt::box_value(key), transparent);
    }
    res.Insert(winrt::box_value(L"TextControlBorderThemeThickness"), winrt::box_value(zero_thick));
    res.Insert(winrt::box_value(L"TextControlBorderThemeThicknessFocused"), winrt::box_value(zero_thick));
  } catch (...) {
  }
}

void ApplyFlatButtonStyle(muxc::Button const &btn) {
  btn.Background(muxm::SolidColorBrush(wui::Colors::Transparent()));
  btn.BorderThickness(mux::ThicknessHelper::FromUniformLength(0));
  btn.Padding(mux::ThicknessHelper::FromUniformLength(0));
  btn.MinWidth(0);
  btn.MinHeight(0);
  btn.HorizontalContentAlignment(mux::HorizontalAlignment::Stretch);
  btn.VerticalContentAlignment(mux::VerticalAlignment::Stretch);
  try {
    static const wchar_t *kFlatTemplate =
        L"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Button'>"
        L"<ContentPresenter Content='{TemplateBinding Content}' "
        L"HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' "
        L"VerticalAlignment='{TemplateBinding VerticalContentAlignment}'/>"
        L"</ControlTemplate>";
    if (auto tmpl = muxmk::XamlReader::Load(kFlatTemplate).try_as<muxc::ControlTemplate>()) {
      btn.Template(tmpl);
    }
  } catch (...) {
  }
}

muxm::Brush BuildLinearGradientBrush(const SuiWinUINodeProps *props) {
  muxm::LinearGradientBrush brush;
  brush.StartPoint(wf::Point{static_cast<float>(props->grad_start_x), static_cast<float>(props->grad_start_y)});
  brush.EndPoint(wf::Point{static_cast<float>(props->grad_end_x), static_cast<float>(props->grad_end_y)});
  const int32_t n = props->grad_stop_count;
  for (int32_t i = 0; i < n; ++i) {
    muxm::GradientStop stop;
    stop.Color(ArgbToColor(props->grad_colors_argb[i]));
    double loc = (props->grad_locations && i < n)
        ? props->grad_locations[i]
        : (n > 1 ? static_cast<double>(i) / static_cast<double>(n - 1) : 0.0);
    stop.Offset(loc);
    brush.GradientStops().Append(stop);
  }
  return brush;
}

muxm::PathGeometry BuildPathGeometry(const double *cmds, int32_t count) {
  muxm::PathGeometry geom;
  if (!cmds || count <= 0) return geom;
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

void WirePointerInteractions(SuiWinUIHost *host, NodeRecord *node, const SuiWinUINodeProps *props) {
  auto target = node->Outer();
  if (!target) return;
  uint32_t id = node->id;

  if (props->has_tap_action && !node->has_tap_wired && node->kind != SUI_WINUI_NODE_BUTTON) {
    node->has_tap_wired = true;
    target.PointerPressed([host, id](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &args) {
      if (host && host->callbacks.on_tap) {
        args.Handled(true);
        host->callbacks.on_tap(host->context, id);
      }
    });
  }
  if (props->has_hover_action && !node->has_hover_wired) {
    node->has_hover_wired = true;
    target.PointerEntered([host, id](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &) {
      if (host && host->callbacks.on_hover) {
        host->callbacks.on_hover(host->context, id, 1);
      }
    });
    target.PointerExited([host, id](wf::IInspectable const &, muxi::PointerRoutedEventArgs const &) {
      if (host && host->callbacks.on_hover) {
        host->callbacks.on_hover(host->context, id, 0);
      }
    });
  }
}

void UpdateVirtualList(SuiWinUIHost *host, uint32_t list_id, const SuiWinUINodeProps *props) {
  auto it = host->virtual_lists.find(list_id);
  if (it == host->virtual_lists.end()) return;
  auto &state = *it->second;

  bool layout_changed =
      state.axis != props->virtual_list_axis ||
      state.spacing != props->virtual_list_spacing ||
      state.grid_lanes != props->virtual_list_grid_lanes;

  if (layout_changed || !state.repeater.Layout()) {
    state.axis = props->virtual_list_axis;
    state.spacing = props->virtual_list_spacing;
    state.grid_lanes = props->virtual_list_grid_lanes;
    if (state.grid_lanes > 0) {
      muxc::UniformGridLayout grid_layout;
      grid_layout.Orientation(
          state.axis == 0 ? muxc::Orientation::Vertical : muxc::Orientation::Horizontal);
      grid_layout.MinRowSpacing(state.spacing);
      grid_layout.MinColumnSpacing(state.spacing);
      grid_layout.MaximumRowsOrColumns(state.grid_lanes);
      state.repeater.Layout(grid_layout);
    } else {
      muxc::StackLayout stack_layout;
      stack_layout.Orientation(
          state.axis == 0 ? muxc::Orientation::Horizontal : muxc::Orientation::Vertical);
      stack_layout.Spacing(state.spacing);
      state.repeater.Layout(stack_layout);
    }
  }

  if (state.count != props->virtual_list_count) {
    state.count = props->virtual_list_count;
    auto range_vec = winrt::make<SwiftRangeVector>(
        static_cast<uint32_t>(state.count > 0 ? state.count : 0));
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

void EnsureDirectCompositionHwnd(HWND hwnd, bool frameless_rounded, bool is_dark) {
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
  if (frameless_rounded) {
    MARGINS m{0, 0, 0, 0};
    DwmExtendFrameIntoClientArea(hwnd, &m);
    DWORD corner = 2; /* DWMWCP_ROUND */
    DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &corner, sizeof(corner));
    COLORREF border_col = is_dark ? RGB(58, 58, 64) : RGB(212, 212, 218);
    DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &border_col, sizeof(border_col));
  }
}

void RaiseSiteBridgeToTop(SuiWinUIHost *host) {
  if (!host || !host->xaml_source) return;
  try {
    auto bridge = host->xaml_source.SiteBridge();
    if (!bridge) return;
    bridge.Show();
    HWND bridge_hwnd = mui::GetWindowFromWindowId(bridge.WindowId());
    if (bridge_hwnd && IsWindow(bridge_hwnd)) {
      SetWindowPos(bridge_hwnd, HWND_TOP, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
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
    host->root_container = root_grid;
    SuiWinUIHost *host_raw = host.get();
    root_grid.PreviewKeyDown([host_raw](wf::IInspectable const &, muxi::KeyRoutedEventArgs const &args) {
      if (!host_raw || !host_raw->callbacks.on_key_down) return;
      int32_t vk = static_cast<int32_t>(args.Key());
      int32_t mods = 0;
      if (GetKeyState(VK_SHIFT) & 0x8000) mods |= 1;
      if (GetKeyState(VK_CONTROL) & 0x8000) mods |= 2;
      if (GetKeyState(VK_MENU) & 0x8000) mods |= 4;
      if ((GetKeyState(VK_LWIN) & 0x8000) || (GetKeyState(VK_RWIN) & 0x8000)) mods |= 8;
      if (host_raw->callbacks.on_key_down(host_raw->context, vk, mods) != 0) {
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
  DebugLog("host_destroy: enter");
  try {
    for (auto &kv : host->virtual_lists) {
      if (kv.second->repeater) {
        kv.second->repeater.ElementPrepared(kv.second->prepared_token);
        kv.second->repeater.ElementClearing(kv.second->clearing_token);
      }
    }
    host->virtual_lists.clear();
    host->nodes.clear();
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
    EnsureDirectCompositionHwnd(host->hwnd, true, host->is_dark);
    RaiseSiteBridgeToTop(host);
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
    host->root_node_id = root_node_id;
    host->root_container.Children().Clear();
    if (auto el = host->OuterElement(root_node_id)) {
      DetachFromParentVisual(el);
      if (auto fe = el.try_as<mux::FrameworkElement>()) {
        fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
        fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
      }
      host->root_container.Children().Append(el);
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
      EnsureDirectCompositionHwnd(host->hwnd, false, host->is_dark);
      host->root_container.Background(ArgbToBrush(argb));
    } else {
      EnsureDirectCompositionHwnd(host->hwnd, true, host->is_dark);
      host->root_container.Background(
          ArgbToBrush(host->is_dark ? 0xFF1C1C1Eu : 0xFFF5F5F7u));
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
      case SUI_WINUI_NODE_ZSTACK: {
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
        muxc::ScrollViewer sv;
        sv.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
        sv.VerticalAlignment(mux::VerticalAlignment::Stretch);
        sv.VerticalScrollMode(muxc::ScrollMode::Auto);
        sv.VerticalScrollBarVisibility(muxc::ScrollBarVisibility::Auto);
        sv.HorizontalScrollMode(muxc::ScrollMode::Disabled);
        sv.HorizontalScrollBarVisibility(muxc::ScrollBarVisibility::Disabled);
        rec->control = sv;
        break;
      }
      case SUI_WINUI_NODE_VIRTUAL_LIST: {
        muxc::ItemsRepeater repeater;
        repeater.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
        auto vstate = std::make_unique<VirtualListState>();
        vstate->repeater = repeater;
        vstate->factory = winrt::make_self<SwiftRowElementFactory>(host, id);
        repeater.ItemTemplate(vstate->factory.as<mux::IElementFactory>());

        VirtualListState *vstate_raw = vstate.get();
        vstate->prepared_token = repeater.ElementPrepared(
            [host, id, vstate_raw](
                muxc::ItemsRepeater const &,
                muxc::ItemsRepeaterElementPreparedEventArgs const &args) {
              if (!host || !host->callbacks.on_bind_row) return;
              auto slot_border = args.Element().try_as<muxc::Border>();
              if (!slot_border) return;
              uint64_t slot_id = winrt::unbox_value<uint64_t>(slot_border.Tag());
              int32_t row_index = args.Index();
              uint32_t bound_root =
                  host->callbacks.on_bind_row(host->context, id, slot_id, row_index);
              if (bound_root == 0) return;
              auto prev_it = vstate_raw->slot_root_nodes.find(slot_id);
              if (prev_it == vstate_raw->slot_root_nodes.end() || prev_it->second != bound_root) {
                if (auto row_el = host->OuterElement(bound_root)) {
                  DetachFromParentVisual(row_el);
                  slot_border.Child(row_el);
                }
                vstate_raw->slot_root_nodes[slot_id] = bound_root;
              }
            });

        vstate->clearing_token = repeater.ElementClearing(
            [host, id](
                muxc::ItemsRepeater const &,
                muxc::ItemsRepeaterElementClearingEventArgs const &args) {
              if (!host || !host->callbacks.on_recycle_row) return;
              auto slot_border = args.Element().try_as<muxc::Border>();
              if (!slot_border) return;
              uint64_t slot_id = winrt::unbox_value<uint64_t>(slot_border.Tag());
              host->callbacks.on_recycle_row(host->context, id, slot_id);
            });

        host->virtual_lists[id] = std::move(vstate);
        rec->control = repeater;
        break;
      }
      case SUI_WINUI_NODE_TEXT: {
        muxc::TextBlock tb;
        tb.TextWrapping(mux::TextWrapping::Wrap);
        rec->control = tb;
        break;
      }
      case SUI_WINUI_NODE_BUTTON: {
        muxc::Button btn;
        btn.Click([host, id](wf::IInspectable const &, mux::RoutedEventArgs const &) {
          if (host && host->callbacks.on_tap) {
            host->callbacks.on_tap(host->context, id);
          }
        });
        rec->control = btn;
        break;
      }
      case SUI_WINUI_NODE_TEXT_FIELD: {
        muxc::TextBox tb;
        NodeRecord *rec_raw = rec.get();
        tb.TextChanged([host, id, rec_raw](wf::IInspectable const &sender, muxc::TextChangedEventArgs const &) {
          if (!host || !host->callbacks.on_text_changed || rec_raw->updating_from_swift) return;
          if (auto box = sender.try_as<muxc::TextBox>()) {
            std::string utf8 = HStringToUtf8(box.Text());
            host->callbacks.on_text_changed(host->context, id, utf8.c_str());
          }
        });
        rec->control = tb;
        break;
      }
      case SUI_WINUI_NODE_TOGGLE: {
        muxc::ToggleSwitch ts;
        ts.OnContent(winrt::box_value(L""));
        ts.OffContent(winrt::box_value(L""));
        ts.MinWidth(0);
        NodeRecord *rec_raw = rec.get();
        ts.Toggled([host, id, rec_raw](wf::IInspectable const &sender, mux::RoutedEventArgs const &) {
          if (!host || !host->callbacks.on_bool_changed || rec_raw->updating_from_swift) return;
          if (auto sw = sender.try_as<muxc::ToggleSwitch>()) {
            host->callbacks.on_bool_changed(host->context, id, sw.IsOn() ? 1 : 0);
          }
        });
        rec->control = ts;
        break;
      }
      case SUI_WINUI_NODE_SLIDER: {
        muxc::Slider slider;
        NodeRecord *rec_raw = rec.get();
        slider.ValueChanged([host, id, rec_raw](
            wf::IInspectable const &,
            muxc::Primitives::RangeBaseValueChangedEventArgs const &args) {
          if (!host || !host->callbacks.on_double_changed || rec_raw->updating_from_swift) return;
          host->callbacks.on_double_changed(host->context, id, args.NewValue());
        });
        rec->control = slider;
        break;
      }
      case SUI_WINUI_NODE_PROGRESS: {
        muxc::ProgressBar pb;
        rec->control = pb;
        break;
      }
      case SUI_WINUI_NODE_IMAGE: {
        muxc::Image img;
        rec->control = img;
        break;
      }
      case SUI_WINUI_NODE_CHECKBOX: {
        muxc::CheckBox cb;
        NodeRecord *rec_raw = rec.get();
        cb.Checked([host, id, rec_raw](wf::IInspectable const &, mux::RoutedEventArgs const &) {
          if (!host || !host->callbacks.on_bool_changed || rec_raw->updating_from_swift) return;
          host->callbacks.on_bool_changed(host->context, id, 1);
        });
        cb.Unchecked([host, id, rec_raw](wf::IInspectable const &, mux::RoutedEventArgs const &) {
          if (!host || !host->callbacks.on_bool_changed || rec_raw->updating_from_swift) return;
          host->callbacks.on_bool_changed(host->context, id, 0);
        });
        rec->control = cb;
        break;
      }
      case SUI_WINUI_NODE_PICKER: {
        muxc::ComboBox combo;
        NodeRecord *rec_raw = rec.get();
        combo.SelectionChanged([host, id, rec_raw](wf::IInspectable const &sender, muxc::SelectionChangedEventArgs const &) {
          if (!host || !host->callbacks.on_int_changed || rec_raw->updating_from_swift) return;
          if (auto box = sender.try_as<muxc::ComboBox>()) {
            int32_t idx = box.SelectedIndex();
            if (idx >= 0) {
              host->callbacks.on_int_changed(host->context, id, idx);
            }
          }
        });
        rec->control = combo;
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

WINUI_EXPORT void winui_impl_node_remove(SuiWinUIHost *host, uint32_t id) {
  if (!host) return;
  try {
    auto it = host->nodes.find(id);
    if (it == host->nodes.end()) return;
    DetachFromParentVisual(it->second->Outer());
    auto v_it = host->virtual_lists.find(id);
    if (v_it != host->virtual_lists.end()) {
      if (v_it->second->repeater) {
        v_it->second->repeater.ElementPrepared(v_it->second->prepared_token);
        v_it->second->repeater.ElementClearing(v_it->second->clearing_token);
      }
      host->virtual_lists.erase(v_it);
    }
    // Recursively drop descendants owned by this node.
    auto children = std::move(it->second->children);
    host->nodes.erase(it);
    for (uint32_t child_id : children) {
      winui_impl_node_remove(host, child_id);
    }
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
    auto *parent = host->FindNode(parent_id);
    auto *child = host->FindNode(child_id);
    if (!parent || !child) return;

    auto child_el = child->Outer();
    DetachFromParentVisual(child_el);

    int32_t clamped = std::max<int32_t>(
        0, std::min<int32_t>(index, static_cast<int32_t>(parent->children.size())));
    parent->children.insert(parent->children.begin() + clamped, child_id);
    child->parent_id = parent_id;

    if (auto panel = parent->control.try_as<muxc::Panel>()) {
      panel.Children().InsertAt(static_cast<uint32_t>(clamped), child_el);
    } else if (auto border = parent->control.try_as<muxc::Border>()) {
      border.Child(child_el);
    } else if (auto cc = parent->control.try_as<muxc::ContentControl>()) {
      cc.Content(child_el);
    }
    SyncParentLayout(host, parent);
    NodeRecord *anc = parent->parent_id ? host->FindNode(parent->parent_id) : nullptr;
    for (int up = 0; up < 16 && anc; ++up) {
      SyncParentLayout(host, anc);
      anc = anc->parent_id ? host->FindNode(anc->parent_id) : nullptr;
    }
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
    auto *parent = host->FindNode(parent_id);
    auto *child = host->FindNode(child_id);
    if (!parent || !child) return;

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
    SyncParentLayout(host, parent);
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
    // Wrap non-Border controls in a chrome Border only when background/border/cornerRadius/padding is used.
    // Path nodes render their own Fill/Stroke directly on muxs::Path without a chrome Border.
    const bool is_path_node = (node->kind == SUI_WINUI_NODE_PATH);
    const bool has_pad =
        props->pad_top != 0 || props->pad_leading != 0 ||
        props->pad_bottom != 0 || props->pad_trailing != 0;
    const bool needs_chrome =
        (!is_path_node && ((props->has_background != 0) ||
                           (props->has_border != 0 && props->border_width > 0) ||
                           (props->corner_radius > 0))) ||
        ((node->kind == SUI_WINUI_NODE_TEXT || node->kind == SUI_WINUI_NODE_IMAGE || is_path_node) && has_pad);
    if (needs_chrome && !node->control.try_as<muxc::Border>()) {
      EnsureChromeBorder(host, node);
    }

    auto outer_fe = node->Outer().try_as<mux::FrameworkElement>();
    auto chrome = node->chrome_border
        ? node->chrome_border
        : node->control.try_as<muxc::Border>();

    // Text
    if (mask & SUI_WINUI_PROP_TEXT) {
      auto hs = Utf8ToHString(props->text);
      if (auto tb = node->control.try_as<muxc::TextBlock>()) {
        tb.Text(hs);
        tb.TextAlignment(MapTextAlign(props->text_alignment));
        tb.MaxLines(props->line_limit > 0 ? props->line_limit : 0);
      } else if (auto btn = node->control.try_as<muxc::Button>()) {
        if (node->children.empty() && !props->is_styled_button) {
          btn.Content(winrt::box_value(hs));
        }
      } else if (auto box = node->control.try_as<muxc::TextBox>()) {
        if (box.Text() != hs) {
          node->updating_from_swift = true;
          box.Text(hs);
          node->updating_from_swift = false;
        }
      } else if (auto pb = node->control.try_as<muxc::PasswordBox>()) {
        if (pb.Password() != hs) {
          node->updating_from_swift = true;
          pb.Password(hs);
          node->updating_from_swift = false;
        }
      } else if (auto sw = node->control.try_as<muxc::ToggleSwitch>()) {
        sw.Header(winrt::box_value(hs));
      } else if (auto cb = node->control.try_as<muxc::CheckBox>()) {
        cb.Content(winrt::box_value(hs));
      }
    }

    // Placeholder & TextField flags (including SecureField -> PasswordBox)
    if (mask & (SUI_WINUI_PROP_PLACEHOLDER | SUI_WINUI_PROP_TEXT_FIELD_FLAGS)) {
      stage = "text_field";
      if (node->kind == SUI_WINUI_NODE_TEXT_FIELD && props->secure != 0 &&
          !node->control.try_as<muxc::PasswordBox>()) {
        muxc::PasswordBox pb;
        pb.PasswordChanged([host, id, node](wf::IInspectable const &sender, mux::RoutedEventArgs const &) {
          if (!host || !host->callbacks.on_text_changed || node->updating_from_swift) return;
          if (auto box = sender.try_as<muxc::PasswordBox>()) {
            std::string utf8 = HStringToUtf8(box.Password());
            host->callbacks.on_text_changed(host->context, id, utf8.c_str());
          }
        });
        auto old_el = node->control;
        if (node->chrome_border) {
          node->chrome_border.Child(pb);
        } else if (auto fe = old_el.try_as<mux::FrameworkElement>()) {
          if (auto panel = fe.Parent().try_as<muxc::Panel>()) {
            uint32_t idx = 0;
            if (panel.Children().IndexOf(old_el, idx)) {
              int32_t row = muxc::Grid::GetRow(fe);
              int32_t col = muxc::Grid::GetColumn(fe);
              panel.Children().RemoveAt(idx);
              muxc::Grid::SetRow(pb, row);
              muxc::Grid::SetColumn(pb, col);
              panel.Children().InsertAt(idx, pb);
            }
          }
        }
        node->control = pb;
      }
      if (auto pb = node->control.try_as<muxc::PasswordBox>()) {
        pb.PlaceholderText(Utf8ToHString(props->placeholder));
        pb.VerticalContentAlignment(mux::VerticalAlignment::Center);
        if (props->plain_text_field && !node->is_plain_text_field) {
          node->is_plain_text_field = true;
          ApplyPlainTextFieldStyle(pb);
        }
        if (props->focus_requested) {
          if (pb.IsLoaded()) {
            pb.Focus(mux::FocusState::Programmatic);
          } else {
            pb.Loaded([pb](wf::IInspectable const &, mux::RoutedEventArgs const &) {
              pb.Focus(mux::FocusState::Programmatic);
            });
          }
        }
      } else if (auto box = node->control.try_as<muxc::TextBox>()) {
        box.PlaceholderText(Utf8ToHString(props->placeholder));
        box.AcceptsReturn(props->multiline != 0);
        box.TextWrapping(props->multiline ? mux::TextWrapping::Wrap : mux::TextWrapping::NoWrap);
        box.VerticalContentAlignment(mux::VerticalAlignment::Center);
        if (props->plain_text_field && !node->is_plain_text_field) {
          node->is_plain_text_field = true;
          ApplyPlainTextFieldStyle(box);
        }
        if (props->focus_requested) {
          if (box.IsLoaded()) {
            box.Focus(mux::FocusState::Programmatic);
          } else {
            box.Loaded([box](wf::IInspectable const &, mux::RoutedEventArgs const &) {
              box.Focus(mux::FocusState::Programmatic);
            });
          }
        }
      }
    }

    // Font
    if (mask & SUI_WINUI_PROP_FONT) {
      if (props->font_size > 0) {
        auto weight = wui::Text::FontWeight{
            static_cast<uint16_t>(std::max<int32_t>(100, std::min<int32_t>(900, props->font_weight)))};
        if (auto tb = node->control.try_as<muxc::TextBlock>()) {
          tb.FontSize(props->font_size);
          tb.FontWeight(weight);
          if (props->font_family && *props->font_family) {
            tb.FontFamily(muxm::FontFamily(Utf8ToHString(props->font_family)));
          }
        } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
          ctrl.FontSize(props->font_size);
          ctrl.FontWeight(weight);
          if (props->font_family && *props->font_family) {
            ctrl.FontFamily(muxm::FontFamily(Utf8ToHString(props->font_family)));
          }
        }
      }
    }

    // Foreground
    if (mask & SUI_WINUI_PROP_FOREGROUND) {
      if (props->has_foreground) {
        auto brush = ArgbToBrush(props->foreground_argb);
        if (auto tb = node->control.try_as<muxc::TextBlock>()) {
          tb.Foreground(brush);
        } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
          ctrl.Foreground(brush);
        }
      }
    }

    // Background & Gradient
    if (mask & (SUI_WINUI_PROP_BACKGROUND | SUI_WINUI_PROP_GRADIENT)) {
      stage = "background";
      muxm::Brush bg_brush{nullptr};
      if (props->has_gradient && props->grad_stop_count > 0 && props->grad_colors_argb) {
        bg_brush = BuildLinearGradientBrush(props);
      } else if (props->has_background) {
        bg_brush = ArgbToBrush(props->background_argb);
      }
      if (auto path_shape = node->control.try_as<muxs::Path>()) {
        if (bg_brush) path_shape.Fill(bg_brush);
      } else if (chrome) {
        chrome.Background(bg_brush);
      } else if (auto panel = node->control.try_as<muxc::Panel>()) {
        panel.Background(bg_brush);
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (bg_brush) ctrl.Background(bg_brush);
      }
    }

    // Border & CornerRadius
    if (mask & (SUI_WINUI_PROP_BORDER | SUI_WINUI_PROP_CORNER_RADIUS)) {
      stage = "border";
      const bool is_capsule =
          (std::isinf(props->corner_radius) && props->corner_radius > 0) ||
          (std::isfinite(props->corner_radius) && props->corner_radius >= 9000.0);
      node->is_capsule_radius = is_capsule;
      double safe_radius = 0.0;
      if (is_capsule) {
        if (props->width > 0 && std::isfinite(props->width) &&
            props->height > 0 && std::isfinite(props->height)) {
          safe_radius = std::min(props->width, props->height) * 0.5;
        } else if (props->height > 0 && std::isfinite(props->height)) {
          safe_radius = props->height * 0.5;
        } else if (props->width > 0 && std::isfinite(props->width)) {
          safe_radius = props->width * 0.5;
        } else {
          safe_radius = 24.0;
        }
      } else if (std::isfinite(props->corner_radius) && props->corner_radius > 0) {
        safe_radius = props->corner_radius;
      }
      const double safe_border_w =
          (std::isfinite(props->border_width) && props->border_width > 0)
              ? props->border_width
              : 0.0;
      if (chrome) {
        if (props->has_border && safe_border_w > 0) {
          chrome.BorderBrush(ArgbToBrush(props->border_argb));
          chrome.BorderThickness(mux::ThicknessHelper::FromUniformLength(safe_border_w));
        } else {
          chrome.BorderBrush(nullptr);
          chrome.BorderThickness(mux::ThicknessHelper::FromUniformLength(0));
        }
        chrome.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(safe_radius));
        if (is_capsule && !node->has_capsule_size_wired) {
          node->has_capsule_size_wired = true;
          chrome.SizeChanged([chrome, node](wf::IInspectable const &, mux::SizeChangedEventArgs const &e) {
            if (!node->is_capsule_radius) return;
            double r = std::min(e.NewSize().Width, e.NewSize().Height) * 0.5;
            if (std::isfinite(r) && r >= 0.0) {
              chrome.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(r));
            }
          });
        }
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (safe_radius > 0) {
          ctrl.CornerRadius(mux::CornerRadiusHelper::FromUniformRadius(safe_radius));
        }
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
      if (outer_fe) outer_fe.IsHitTestVisible(props->hit_testing != 0);
      if (auto ctrl = node->control.try_as<muxc::Control>()) {
        ctrl.IsEnabled(props->enabled != 0);
      }
    }

    // Padding & Margin
    if (mask & SUI_WINUI_PROP_PADDING) {
      auto safe_pad = [](double v) { return (std::isfinite(v) && v > 0.0) ? v : 0.0; };
      auto safe_mar = [](double v) { return std::isfinite(v) ? v : 0.0; };
      auto pad = mux::ThicknessHelper::FromLengths(
          safe_pad(props->pad_leading), safe_pad(props->pad_top),
          safe_pad(props->pad_trailing), safe_pad(props->pad_bottom));
      auto margin = mux::ThicknessHelper::FromLengths(
          safe_mar(props->margin_leading), safe_mar(props->margin_top),
          safe_mar(props->margin_trailing), safe_mar(props->margin_bottom));
      if (chrome) {
        chrome.Padding(pad);
      } else if (auto grid = node->control.try_as<muxc::Grid>()) {
        grid.Padding(pad);
      } else if (auto ctrl = node->control.try_as<muxc::Control>()) {
        if (props->pad_top != 0 || props->pad_leading != 0 ||
            props->pad_bottom != 0 || props->pad_trailing != 0) {
          ctrl.Padding(pad);
        }
      }
      if (outer_fe) outer_fe.Margin(margin);
    }

    // Size & Flex
    bool layout_dirty = false;
    if (mask & SUI_WINUI_PROP_SIZE) {
      stage = "size";
      const bool has_w = (props->width >= 0 && std::isfinite(props->width));
      const bool has_h = (props->height >= 0 && std::isfinite(props->height));
      if (outer_fe) {
        const double w = has_w ? props->width : std::numeric_limits<double>::quiet_NaN();
        const double h = has_h ? props->height : std::numeric_limits<double>::quiet_NaN();
        outer_fe.Width(w);
        outer_fe.Height(h);
        if (props->min_width >= 0 && std::isfinite(props->min_width)) outer_fe.MinWidth(props->min_width);
        if (props->min_height >= 0 && std::isfinite(props->min_height)) outer_fe.MinHeight(props->min_height);
        if (props->max_width >= 0 && std::isfinite(props->max_width)) outer_fe.MaxWidth(props->max_width);
        if (props->max_height >= 0 && std::isfinite(props->max_height)) outer_fe.MaxHeight(props->max_height);
      }
      node->has_explicit_width = has_w;
      node->has_explicit_height = has_h;
      node->fill_width = (props->fill_width != 0);
      node->fill_height = (props->fill_height != 0);
      layout_dirty = true;
    }

    // Layout (spacing, alignment, styled button)
    if (mask & SUI_WINUI_PROP_LAYOUT) {
      stage = "layout";
      node->h_align = props->horizontal_alignment;
      node->v_align = props->vertical_alignment;
      if (node->kind == SUI_WINUI_NODE_VSTACK) {
        if (auto grid = node->control.try_as<muxc::Grid>()) {
          grid.RowSpacing(props->spacing);
        }
      } else if (node->kind == SUI_WINUI_NODE_HSTACK) {
        if (auto grid = node->control.try_as<muxc::Grid>()) {
          grid.ColumnSpacing(props->spacing);
        }
      } else if (node->kind == SUI_WINUI_NODE_SPACER && outer_fe && props->spacer_min_length > 0) {
        outer_fe.MinWidth(props->spacer_min_length);
        outer_fe.MinHeight(props->spacer_min_length);
      } else if (node->kind == SUI_WINUI_NODE_BUTTON && props->is_styled_button && !node->is_styled_button) {
        node->is_styled_button = true;
        if (auto btn = node->control.try_as<muxc::Button>()) {
          ApplyFlatButtonStyle(btn);
        }
      }
      if (outer_fe) {
        if ((std::isfinite(props->offset_x) && props->offset_x != 0.0) ||
            (std::isfinite(props->offset_y) && props->offset_y != 0.0)) {
          muxm::TranslateTransform tt;
          tt.X(std::isfinite(props->offset_x) ? props->offset_x : 0.0);
          tt.Y(std::isfinite(props->offset_y) ? props->offset_y : 0.0);
          outer_fe.RenderTransform(tt);
        } else if (outer_fe.RenderTransform()) {
          outer_fe.RenderTransform(nullptr);
        }
      }
      layout_dirty = true;
    }

    // ScrollView
    if (mask & SUI_WINUI_PROP_SCROLL) {
      node->scroll_axes = props->scroll_axes;
      if (auto sv = node->control.try_as<muxc::ScrollViewer>()) {
        const bool horiz = (props->scroll_axes & 1) != 0;
        const bool vert = (props->scroll_axes & 2) != 0;
        const auto vis = props->shows_scroll_indicators
            ? muxc::ScrollBarVisibility::Auto
            : muxc::ScrollBarVisibility::Hidden;
        sv.HorizontalScrollMode(horiz ? muxc::ScrollMode::Auto : muxc::ScrollMode::Disabled);
        sv.HorizontalScrollBarVisibility(horiz ? vis : muxc::ScrollBarVisibility::Disabled);
        sv.VerticalScrollMode(vert ? muxc::ScrollMode::Auto : muxc::ScrollMode::Disabled);
        sv.VerticalScrollBarVisibility(vert ? vis : muxc::ScrollBarVisibility::Disabled);
      }
      layout_dirty = true;
    }

    if (layout_dirty) {
      if (host->root_node_id == id && outer_fe) {
        outer_fe.HorizontalAlignment(mux::HorizontalAlignment::Stretch);
        outer_fe.VerticalAlignment(mux::VerticalAlignment::Stretch);
      }
      SyncParentLayout(host, node);
      NodeRecord *anc = node->parent_id ? host->FindNode(node->parent_id) : nullptr;
      for (int up = 0; up < 16 && anc; ++up) {
        SyncParentLayout(host, anc);
        anc = anc->parent_id ? host->FindNode(anc->parent_id) : nullptr;
      }
    }

    // Semantic control values (Toggle, CheckBox, Slider, Progress)
    if (mask & SUI_WINUI_PROP_CONTROL_VALUE) {
      stage = "control_value";
      if (auto sw = node->control.try_as<muxc::ToggleSwitch>()) {
        if (sw.IsOn() != (props->bool_value != 0)) {
          node->updating_from_swift = true;
          sw.IsOn(props->bool_value != 0);
          node->updating_from_swift = false;
        }
      } else if (auto cb = node->control.try_as<muxc::CheckBox>()) {
        const bool want = props->bool_value != 0;
        auto cur = cb.IsChecked();
        if (!cur || cur.Value() != want) {
          node->updating_from_swift = true;
          cb.IsChecked(want);
          node->updating_from_swift = false;
        }
      } else if (auto sl = node->control.try_as<muxc::Slider>()) {
        node->updating_from_swift = true;
        sl.Minimum(props->min_value);
        sl.Maximum(props->max_value);
        if (props->step_value > 0) sl.StepFrequency(props->step_value);
        sl.Value(props->double_value);
        node->updating_from_swift = false;
      } else if (node->kind == SUI_WINUI_NODE_PROGRESS) {
        if (props->is_indeterminate != 0 && !node->control.try_as<muxc::ProgressRing>()) {
          muxc::ProgressRing ring;
          ring.IsActive(true);
          auto old_el = node->control;
          if (node->chrome_border) {
            node->chrome_border.Child(ring);
          } else if (auto fe = old_el.try_as<mux::FrameworkElement>()) {
            if (auto panel = fe.Parent().try_as<muxc::Panel>()) {
              uint32_t idx = 0;
              if (panel.Children().IndexOf(old_el, idx)) {
                int32_t row = muxc::Grid::GetRow(fe);
                int32_t col = muxc::Grid::GetColumn(fe);
                panel.Children().RemoveAt(idx);
                muxc::Grid::SetRow(ring, row);
                muxc::Grid::SetColumn(ring, col);
                panel.Children().InsertAt(idx, ring);
              }
            }
          }
          node->control = ring;
        } else if (auto ring = node->control.try_as<muxc::ProgressRing>()) {
          ring.IsActive(props->is_indeterminate != 0);
        } else if (auto pb = node->control.try_as<muxc::ProgressBar>()) {
          pb.IsIndeterminate(props->is_indeterminate != 0);
          if (!props->is_indeterminate) {
            pb.Minimum(props->min_value);
            pb.Maximum(props->max_value);
            pb.Value(props->double_value);
          }
        }
      }
    }

    // Picker items (ComboBox)
    if (mask & SUI_WINUI_PROP_PICKER_ITEMS) {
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
    if (mask & SUI_WINUI_PROP_PATH) {
      stage = "path";
      if (auto path_shape = node->control.try_as<muxs::Path>()) {
        path_shape.Data(BuildPathGeometry(props->path_commands, props->path_command_count));
        if (props->has_foreground && !props->has_background && !props->has_gradient) {
          path_shape.Fill(ArgbToBrush(props->foreground_argb));
        }
        if (props->has_border && props->border_width > 0) {
          path_shape.Stroke(ArgbToBrush(props->border_argb));
          path_shape.StrokeThickness(props->border_width);
        }
      }
    }

    // Image
    if (mask & SUI_WINUI_PROP_IMAGE) {
      if (auto img = node->control.try_as<muxc::Image>()) {
        img.Stretch(props->aspect_fit ? muxm::Stretch::Uniform : muxm::Stretch::UniformToFill);
        if (props->image_path && *props->image_path) {
          try {
            std::string raw_path(props->image_path);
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
          } catch (...) {
          }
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
      WirePointerInteractions(host, node, props);
    }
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
    if (auto el = it->second->repeater.GetOrCreateElement(index)) {
      el.StartBringIntoView();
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

WINUI_EXPORT void winui_impl_host_commit(SuiWinUIHost *host) {
  if (!host || !host->root_container) return;
  try {
    if (host->hwnd && (GetWindowLongPtrW(host->hwnd, GWL_EXSTYLE) & WS_EX_LAYERED)) {
      EnsureDirectCompositionHwnd(host->hwnd, true, host->is_dark);
    }
    RaiseSiteBridgeToTop(host);
    host->root_container.UpdateLayout();
  } catch (...) {
  }
}
