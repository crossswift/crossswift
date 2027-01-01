// Right-click gesture: reports a secondary-button press inside a view in the
// view's own coordinates, so clients never hit-test `clientRect` by hand.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Locates a secondary click relative to a view.
  public enum SecondaryClickHitTest {
    /// The point of a secondary-button press at window coordinates
    /// (`rootX`, `rootY`) inside `bounds`, in the coordinate space of
    /// `bounds`, or `nil` when the press lies outside.
    public static func location(rootX: Double, rootY: Double, in bounds: CGRect) -> CGPoint? {
      guard bounds.contains(CGPoint(x: rootX, y: rootY)) else { return nil }
      return CGPoint(x: rootX - bounds.minX, y: rootY - bounds.minY)
    }
  }
#endif

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  private struct SecondaryClickCatcher: CrossSwiftUIRuntime.View {
    let onSecondaryClick: (CGPoint) -> Void

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.State private var listener: (view: NativeAPI.View, id: ListenerId)?

    var body: some CrossSwiftUIRuntime.View {
      CrossSwiftUIRuntime.GeometryReader { proxy in
        let frame = proxy.frame(in: .global)
        let target = anchor.window ?? window
        CrossSwiftUIRuntime.Color.clear
          .nativeWindowAnchor(anchor)
          .onAppear { listen(in: target, frame: frame) }
          .onChange(of: target?.id) { _ in listen(in: target, frame: frame) }
          .onChange(of: frame) { listen(in: target, frame: $0) }
          .onDisappear { stop() }
      }
    }

    private func listen(in target: NativeAPI.Window?, frame: CGRect) {
      stop()
      guard let view = target?.contentView else { return }
      let id = view.addListener { [anchor] event in
        guard case .pointer(_, .secondaryDown, let x, let y, _, _) = event else { return }
        let bounds = anchor.clientRect().map {
          CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
        } ?? frame
        guard let point = SecondaryClickHitTest.location(rootX: x, rootY: y, in: bounds) else { return }
        onSecondaryClick(point)
      }
      listener = (view, id)
    }

    private func stop() {
      guard let listener else { return }
      _ = listener.view.removeListener(listener.id)
      listener.view.dispose()
      self.listener = nil
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Runs `perform` with the location, in this view's coordinate space, of
    /// a secondary-button press inside the view.
    public func onSecondaryClick(perform: @escaping (CGPoint) -> Void) -> some CrossSwiftUIRuntime.View {
      background { SecondaryClickCatcher(onSecondaryClick: perform) }
    }
  }
#endif
