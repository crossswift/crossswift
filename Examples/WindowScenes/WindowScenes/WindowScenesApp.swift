import SwiftUI

@main
struct WindowScenesApp: App {
  var body: some Scene {
    WindowGroup("Workspace") {
      Workspace()
    }
    Window("Inspector", id: "inspector") {
      CounterPanel(title: "Inspector")
    }
    .defaultSize(width: 320, height: 240)

    WindowGroup("Document", id: "document", for: Int.self) { number in
      CounterPanel(title: "Document \(number.wrappedValue ?? 0)")
    }
    .defaultSize(width: 360, height: 280)

    Settings {
      CounterPanel(title: "Preferences")
    }
  }
}

private struct Workspace: View {
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismissWindow) private var dismissWindow
  @State private var nextDocument = 1

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Window scenes").font(.title)
      Text("Each document keeps its own count.").foregroundColor(.secondary)
      Button("New document") {
        openWindow(id: "document", value: nextDocument)
        nextDocument += 1
      }
      Text("Documents opened: \(nextDocument - 1)").font(.caption)
      Divider().frame(width: 210)
      Button("Open inspector") { openWindow(id: "inspector") }
      Button("Dismiss inspector") { dismissWindow(id: "inspector") }
      #if os(WASI)
        Button("Open settings") { openWindow(id: Settings<EmptyView>.windowID) }
      #endif
    }
    .padding(32)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

private struct CounterPanel: View {
  let title: String
  @Environment(\.dismissWindow) private var dismissWindow
  @State private var count = 0

  var body: some View {
    VStack(spacing: 18) {
      Text(title).font(.headline)
      Text("Count: \(count)").font(.title)
      Button("Increment") { count += 1 }
      Button("Close panel") { dismissWindow() }
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
