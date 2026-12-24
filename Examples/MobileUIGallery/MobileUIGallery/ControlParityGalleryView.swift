import SwiftUI

/// Side-by-side verification surface for core SwiftUI input and slider
/// controls. Run the same view on iOS, Android (Material 3 and iOS styles),
/// and HarmonyOS to compare field chrome, placeholder contrast, multiline
/// growth, slider flex layout, and thumb styling on a single screen.
struct ControlParityGalleryView: View {
  @State private var isDark = true
  @State private var singleLine = ""
  @State private var multiline = ""
  @State private var defaultStyled = ""
  @State private var inlineSliderValue = 72.0
  @State private var standaloneSliderValue = 40.0

  private var canvasColor: Color {
    isDark ? Color(white: 0.08) : Color(red: 0.95, green: 0.95, blue: 0.97)
  }

  private var cardColor: Color {
    isDark ? Color(white: 0.13) : Color.white
  }

  private var fieldInsetColor: Color {
    isDark ? Color(white: 0.18) : Color(red: 0.94, green: 0.94, blue: 0.96)
  }

  private var primaryTextColor: Color {
    isDark ? Color.white : Color(white: 0.10)
  }

  private var secondaryTextColor: Color {
    isDark ? Color.white.opacity(0.60) : Color(white: 0.42)
  }

  private var dividerColor: Color {
    isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Host Comparison")
              .font(.system(size: 13, weight: .semibold))
              .foregroundColor(primaryTextColor)
            Text("Same SwiftUI view on iOS, Android, and HarmonyOS.")
              .font(.system(size: 11))
              .foregroundColor(secondaryTextColor)
          }
          Spacer()
          appearanceToggle
        }

        sectionCard("TEXT FIELDS") {
          item("Plain Single-Line") {
            TextField("Enter text", text: $singleLine)
              .textFieldStyle(.plain)
              .font(.system(size: 14))
              .padding(.horizontal, 10)
              .padding(.vertical, 8)
              .background(fieldInsetColor)
              .clipShape(RoundedRectangle(cornerRadius: 8))
          } note: {
            "Borderless single-line field; container supplies the fill."
          }

          separator

          item("Plain Multiline (1–2 Lines)") {
            TextField("Type multiple lines", text: $multiline, axis: .vertical)
              .textFieldStyle(.plain)
              .font(.system(size: 14))
              .lineLimit(1...2)
              .padding(.horizontal, 10)
              .padding(.vertical, 8)
              .background(fieldInsetColor)
              .clipShape(RoundedRectangle(cornerRadius: 8))
          } note: {
            "Starts at 1 line and grows up to 2 lines without stretching."
          }

          separator

          item("Default Style (40pt Frame)") {
            TextField("Default style", text: $defaultStyled)
              .font(.system(size: 14))
              .padding(.horizontal, 10)
              .padding(.vertical, 8)
              // Pinned to one 40pt height across hosts so Material, iOS, and
              // HarmonyOS default field chrome align directly.
              .frame(height: 40)
              .background(fieldInsetColor)
              .clipShape(RoundedRectangle(cornerRadius: 8))
          } note: {
            "Material outline on Android M3; inset on iOS and HarmonyOS."
          }
        }

        sectionCard("SLIDERS") {
          item("Inline Row") {
            HStack(spacing: 8) {
              Text("Size")
                .font(.system(size: 12))
                .foregroundColor(primaryTextColor)
                .frame(width: 44, alignment: .leading)
              Slider(value: $inlineSliderValue, in: 12...240, step: 1)
              Text("\(Int(inlineSliderValue)) pt")
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(secondaryTextColor)
                .frame(width: 52, alignment: .trailing)
            }
          } note: {
            "Track fills the gap between fixed-width label and readout."
          }

          separator

          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text("Standalone")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(primaryTextColor)
              Spacer()
              Text("\(Int(standaloneSliderValue))%")
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(secondaryTextColor)
            }
            Slider(value: $standaloneSliderValue, in: 0...100)
            Text("Full-width track without an HStack, styled per host.")
              .font(.system(size: 11))
              .foregroundColor(secondaryTextColor)
          }
        }
      }
      .padding(14)
    }
    .background(canvasColor)
    .environment(\.colorScheme, isDark ? .dark : .light)
    .preferredColorScheme(isDark ? .dark : .light)
    .navigationTitle("Control Parity")
  }

  private var appearanceToggle: some View {
    HStack(spacing: 2) {
      appearanceButton("Dark", active: isDark) { isDark = true }
      appearanceButton("Light", active: !isDark) { isDark = false }
    }
    .padding(2)
    .background(cardColor)
    .clipShape(RoundedRectangle(cornerRadius: 8))
  }

  private func appearanceButton(
    _ title: String,
    active: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 11, weight: active ? .semibold : .regular))
        .foregroundColor(active ? primaryTextColor : secondaryTextColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(active ? fieldInsetColor : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
    .buttonStyle(.plain)
  }

  private func sectionCard<Content: View>(
    _ title: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(secondaryTextColor)
        .padding(.leading, 4)
      VStack(alignment: .leading, spacing: 11) {
        content()
      }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(cardColor)
      .clipShape(RoundedRectangle(cornerRadius: 14))
    }
  }

  private func item<Content: View>(
    _ title: String,
    @ViewBuilder content: () -> Content,
    note: () -> String
  ) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title)
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(primaryTextColor)
      content()
      Text(note())
        .font(.system(size: 11))
        .foregroundColor(secondaryTextColor)
    }
  }

  private var separator: some View {
    Rectangle()
      .fill(dividerColor)
      .frame(height: 1)
  }
}
