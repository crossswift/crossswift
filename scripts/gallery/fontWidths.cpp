// GTK companion to fontWidths.swift. Each row reports the nominal weight, size,
// reference width and 17 measured widths in 1/8 pt steps from -1 to +1 pt.
#include <gtk/gtk.h>

#include <iostream>

#include "application.h"
#include "view.h"

int main(int argc, char** argv) {
  gtk_init();
  nativeapi::Application::GetInstance();
  nativeapi::TextMeasureOptions o{};
  o.line_limit = 1;
  if (argc > 1) o.font_family = argv[1];
  double point, target;
  std::string text;
  while (std::cin >> o.font_weight >> point >> target &&
         std::getline(std::cin, text)) {
    std::cout << o.font_weight << " " << point << " " << target;
    for (int i = -8; i <= 8; i++) {
      o.font_size = point + i / 8.;
      auto measured = nativeapi::View::MeasureText(text.substr(1), o);
      std::cout << " " << measured.width;
    }
    std::cout << "\n";
  }
}
