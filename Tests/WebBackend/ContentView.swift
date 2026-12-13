import SwiftUI

struct Actions: View {
  @State private var count = 0
  @State private var order = [1, 2, 3]
  @State private var show = false
  @State private var text = "Edit here"
  var body: some View {
    VStack {
      Button("Count \(count)") { count += 1 }
      Button("Reverse") {
        order.reverse()
        text = "Updated"
      }
      Button("Remove") {
        if !order.isEmpty { order.removeLast() }
      }
      Button("Show") { show.toggle() }
        .popover(isPresented: $show) { Button("Dismiss") { show = false } }
      TextField("Input", text: $text)
      ForEach(order, id: \.self) { item in
        VStack {
          Text("Item \(item)")
          Text("Detail \(item)")
        }
      }
    }
  }
}

struct ContentView: View {
  var body: some View {
    VStack {
      Actions()
      Text("Wrapped text must stay inside its measured bounds.").frame(width: 140)
      ScrollView {
        VStack {
          ForEach(0..<1000, id: \.self) { item in Text("Static \(item)") }
        }
      }
    }
  }
}
