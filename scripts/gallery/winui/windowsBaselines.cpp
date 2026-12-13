// Standalone WinUI 3 probe. Use a real XAML Island so layout rounding
// and the reported baseline include the active monitor's scale.
#include <windows.h>
#undef GetCurrentTime
#include <winrt/Windows.Foundation.h>
#include <winrt/Microsoft.UI.Xaml.h>
#include <winrt/Microsoft.UI.Xaml.Controls.h>
#include <winrt/Microsoft.UI.Xaml.Documents.h>
#include <winrt/Microsoft.UI.Xaml.Media.h>
#include <algorithm>
#include <cmath>
#include <string>
#include <fstream>
#include <iostream>
#include <vector>
#include "application.h"
#include "platform/windows/winui3_runtime_windows.h"
#include "view.h"
#include "window.h"

namespace Controls = winrt::Microsoft::UI::Xaml::Controls;
using namespace nativeapi;

static int MeasureLabels(bool useLineHeight, bool center) {
  Application::GetInstance();
  auto window = std::make_shared<Window>();
  window->SetContentSize({800, 560});
  auto root = window->GetContentView();
  std::vector<std::shared_ptr<Label>> labels;
  for (int weight : {400, 600, 700}) {
    for (auto [size, height] : std::vector<std::pair<int, int>>{{11, 14},
                                                                {12, 15},
                                                                {13, 16},
                                                                {14, 17},
                                                                {15, 19},
                                                                {16, 19},
                                                                {20, 24}}) {
      for (int limit : {0, 1}) {
        auto item = std::make_shared<Label>("Hgj Winter rain");
        if (item->GetBackend() != ViewBackend::WinUI3) return 2;
        item->SetFontFamily("Segoe UI");
        item->SetFontWeight(weight);
        item->SetFontSize(size);
        item->SetLineLimit(limit);
        if (useLineHeight) item->SetLineSpacing(height - size * 1.25);
        auto i = labels.size();
        TextMeasureOptions options{};
        options.font_family = "Segoe UI";
        options.font_size = size;
        options.font_weight = weight;
        options.line_limit = 1;
        const double line = View::MeasureText("Hgj", options).height;
        const double shift =
            center ? std::max(0., std::round((line - height) / 2)) : 0.;
        item->SetFrame(
            {(i % 4) * 190., 8. + (i / 4) * 45. - shift, 180., double(height)});
        root->AddSubview(item);
        labels.push_back(item);
      }
    }
  }
  window->Show();
  for (int i = 0; i < 80; i++) {
    MSG msg;
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
    Sleep(5);
  }
  // Index parity identifies the line limit. The remaining columns are
  // weight, points, outer height, text height, top, ascent and baseline.
  int i = 0;
  for (auto& item : labels) {
    winrt::Windows::Foundation::IInspectable inspectable{nullptr};
    winrt::copy_from_abi(inspectable, item->GetNativeObject());
    auto border = inspectable.as<Controls::Border>();
    auto text = border.Child().as<Controls::TextBlock>();
    auto top = text.TransformToVisual(border).TransformPoint({0, 0}).Y +
               item->GetBoundsInRoot().y - (8. + (i / 4) * 45.);
    std::cout << "METRIC " << i++ << " " << text.FontWeight().Weight << " "
              << text.FontSize() << " " << border.ActualHeight() << " "
              << text.ActualHeight() << " " << top << " "
              << text.BaselineOffset() << " " << top + text.BaselineOffset()
              << std::endl;
  }
  window->Close();
  return 0;
}

// Measure the same aggregate-width samples as fontWidths.cpp. WinUI
// CharacterSpacing is expressed in thousandths of the font size.
static int MeasureAdvances(const char* path, bool paired) {
  Application::GetInstance();
  std::ifstream input(path);
  TextMeasureOptions options{};
  options.font_family = "Segoe UI";
  options.line_limit = 1;
  double target;
  std::string text;
  size_t count = 0;
  while (input >> options.font_weight >> options.font_size >> target) {
    double oldSpacing = 0, newSpacing = 0;
    if (paired && !(input >> oldSpacing >> newSpacing)) return 2;
    if (!std::getline(input, text) || text.size() <= 1) return 2;
    std::cout << "WIDTH " << options.font_weight << " " << options.font_size
              << " " << target;
    // Paired rows carry the two unrounded tracking values in points.
    for (int i = 0; i < (paired ? 2 : 21); ++i) {
      options.tracking = paired ? (i ? newSpacing : oldSpacing)
                                : i * 3 * options.font_size / 1000;
      std::cout << " " << View::MeasureText(text.substr(1), options).width;
    }
    std::cout << "\n";
    ++count;
  }
  return count && input.eof() ? 0 : 1;
}

// Compare the sum of detached run widths with the measured inline
// TextBlock. Verify the candidate width fits without an extra line.
static int MeasureRuns() {
  Application::GetInstance();
  for (int points : {11, 12, 13, 14, 15, 16, 20}) {
    TextMeasureOptions o{};
    o.font_size = points;
    o.font_family = "Segoe UI";
    o.line_limit = 1;
    auto measure = [&](const std::string& s) {
      return View::MeasureText(s, o).width;
    };
    auto item = std::make_shared<Label>("");
    item->SetFontFamily(o.font_family);
    item->SetFontSize(points);
    item->SetLineLimit(1);
    std::vector<TextRun> runs;
    double sum = 0, guarded = 0;
    for (std::string s : {"Morning ", "Bold", " + ", "Italic", " + ", "Sunlight"}) {
      TextRun run;
      run.text = s;
      run.font_size = points;
      run.font_weight = o.font_weight = s == "Bold" ? 700 : 400;
      run.italic = o.italic = s == "Italic";
      runs.push_back(run);
      sum += measure(s);
      guarded += s.back() == ' ' ? measure(s + "|") - measure("|") : measure(s);
    }
    item->SetTextRuns(runs);
    winrt::Windows::Foundation::IInspectable inspectable{nullptr};
    winrt::copy_from_abi(inspectable, item->GetNativeObject());
    auto text = inspectable.as<Controls::Border>().Child().as<Controls::TextBlock>();
    text.Measure({10000, 500});
    double natural = text.DesiredSize().Width;
    double line = text.DesiredSize().Height;
    text.TextWrapping(winrt::Microsoft::UI::Xaml::TextWrapping::Wrap);
    text.MaxLines(0);
    text.Measure({float(sum), 500});
    auto proposed = text.DesiredSize().Height;
    text.Measure({float(guarded), 500});
    std::cout << "RUNS " << points << " " << measure("Word") << " " << measure("Word ")
              << " " << sum << " " << guarded << " " << natural << " " << proposed << " "
              << text.DesiredSize().Height << std::endl;
    if (text.DesiredSize().Height > line || guarded < natural) return 1;
  }
  return 0;
}

// Match lineSpacing.swift with the same proposals and words. Measure the
// first baseline in the attached TextBlock, then use the caret positions to
// find the distance from the first line to the last one.
static int MeasureWrappedLabels(const char* path) {
  Application::GetInstance();
  auto window = std::make_shared<Window>();
  window->SetContentSize({840, 820});
  auto root = window->GetContentView();
  struct Sample {
    int size, count;
    double extra;
    double height, first, last;
    std::shared_ptr<Label> label;
    double y;
  };
  std::ifstream input(path);
  std::vector<Sample> rows;
  Sample row{};
  while (input >> row.size >> row.count >> row.extra >> row.height >> row.first >> row.last) {
    std::string content = "Morning";
    for (int i = 1; i < row.count; ++i) content += " Morning";
    auto item = std::make_shared<Label>(content);
    if (item->GetBackend() != ViewBackend::WinUI3) return 2;
    item->SetFontFamily("Segoe UI");
    item->SetFontSize(row.size);
    item->SetLineLimit(0);
    const double line = (row.height + row.extra) / row.count - row.extra;
    const double nominal = row.size * 1.25;
    const double target = line + row.extra;
    const double spacing = target == nominal ? std::nextafter(target, target + 1) - nominal
                                             : target - nominal;
    item->SetLineSpacing(spacing);
    TextMeasureOptions options{};
    options.font_size = row.size;
    options.font_family = "Segoe UI";
    options.line_limit = 1;
    const double natural = View::MeasureText("Hgj", options).height;
    const double shift = std::max(0., std::round((natural - line) / 2));
    row.y = 6. + (rows.size() % 9) * 89.;
    row.label = item;
    item->SetFrame({(rows.size() / 9) * 118., row.y - shift, row.size * 5., row.height});
    root->AddSubview(item);
    rows.push_back(row);
  }
  if (rows.size() != 63) return 3;
  window->Show();
  for (int i = 0; i < 80; ++i) {
    MSG msg;
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
    Sleep(5);
  }
  bool matched = true;
  using Direction = winrt::Microsoft::UI::Xaml::Documents::LogicalDirection;
  for (auto& sample : rows) {
    winrt::Windows::Foundation::IInspectable object{nullptr};
    winrt::copy_from_abi(object, sample.label->GetNativeObject());
    auto border = object.as<Controls::Border>();
    auto text = border.Child().as<Controls::TextBlock>();
    auto origin = text.TransformToVisual(border).TransformPoint({0, 0}).Y +
                  sample.label->GetBoundsInRoot().y - sample.y;
    auto start = text.ContentStart().GetCharacterRect(Direction::Forward);
    auto end = text.ContentEnd().GetCharacterRect(Direction::Backward);
    const double first = origin + text.BaselineOffset();
    const double last = first + end.Y - start.Y;
    matched &= std::abs(first - sample.first) <= 1.0 && std::abs(last - sample.last) <= 1.0;
    std::cout << "WRAPPED " << sample.size << " " << sample.count << " " << sample.extra
              << " " << sample.height << " " << sample.first << " " << sample.last
              << " " << origin << " " << text.ActualHeight() << " " << first << " "
              << last << " " << start.Height << " " << end.Height << std::endl;
  }
  window->Close();
  return matched ? 0 : 4;
}

int main(int argc, char** argv) {
  const std::string mode = argc > 1 ? argv[1] : "";
  int result = 1;
  if (argc == 3 && mode == "--wrapped") {
    result = MeasureWrappedLabels(argv[2]);
  } else if (argc == 3 && (mode == "--advances" || mode == "--paired")) {
    result = MeasureAdvances(argv[2], mode == "--paired");
  } else if (argc == 2 && mode == "--runs") {
    result = MeasureRuns();
  } else if (argc == 1 || (argc == 2 && (mode == "--line-height" || mode == "--center"))) {
    result = MeasureLabels(mode == "--line-height", mode == "--center");
  }
  ShutdownWinUI3();
  return result;
}
