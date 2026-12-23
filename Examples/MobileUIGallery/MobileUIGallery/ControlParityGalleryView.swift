import SwiftUI

/// The constructs PhotoCraft's panels depend on, on one screen. Run the same
/// Swift source on iOS, Android in both host styles and Harmony and compare
/// what each host draws: field chrome, placeholder, multiline growth, slider
/// flex and thumb.
struct ControlParityGalleryView: View {
  @State private var single = ""
  @State private var multiline = ""
  @State private var plainValue = 72.0
  @State private var defaultValue = 40.0
  @State private var materialName = ""

  private let inset = Color(red: 0.13, green: 0.13, blue: 0.14)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        caption("同一份 SwiftUI 源码；每台设备截图一张。")

        group("1 · .plain 单行输入框") {
          TextField("输入文字", text: $single)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } note: {
          "应为一行高、无外框，占位符由字段自身绘制；容器只提供底色。"
        }

        group("2 · .plain 多行输入（lineLimit 1...2）") {
          TextField("输入文字", text: $multiline, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .lineLimit(1...2)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } note: {
          "空框一行高，输入到换行后长到两行；不应占满整个面板。"
        }

        group("3 · 默认样式输入框（对照 Material 外框）") {
          TextField("默认样式", text: $materialName)
            .font(.system(size: 14))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            // One 40pt box on every host: Material no longer keeps its 56dp
            // floor, and iOS is pinned to the same frame.
            .frame(height: 40)
            .background(inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } note: {
          "不写 .plain 时由宿主的默认样式绘制：Android 系统风格是 Material 外框，iOS 风格与 Harmony 是透明内嵌。"
        }

        group("4 · Slider 行（PhotoCraft 面板写法）") {
          HStack(spacing: 8) {
            Text("字号")
              .font(.system(size: 10.5))
              .frame(width: 44, alignment: .leading)
            Slider(value: $plainValue, in: 12...240, step: 1)
            Text("\(Int(plainValue))")
              .font(.system(size: 11).monospacedDigit())
              .frame(width: 52, alignment: .trailing)
          }
        } note: {
          "滑轨应从左侧标签一直铺到右侧读数，两端不留 idealWidth 空隙。"
        }

        group("5 · Slider 单控件（无外层 HStack）") {
          Slider(value: $defaultValue, in: 0...100)
        } note: {
          "单控件同样撑满可用宽度；Android 系统风格画 Material 滑块，iOS 风格画 6pt 轨道和胶囊拇指。"
        }
      }
      .padding(16)
    }
    .background(Color(white: 0.09))
    .environment(\.colorScheme, .dark)
    .preferredColorScheme(.dark)
    .navigationTitle("控件对照")
  }

  private func group<Content: View>(
    _ title: String,
    @ViewBuilder content: () -> Content,
    note: () -> String
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(.white)
      content()
      Text(note())
        .font(.system(size: 11))
        .foregroundColor(Color.white.opacity(0.55))
    }
  }

  private func caption(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 11))
      .foregroundColor(Color.white.opacity(0.55))
  }
}
