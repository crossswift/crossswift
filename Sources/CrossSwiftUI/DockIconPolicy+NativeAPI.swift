#if canImport(NativeAPI)
  import CrossSwiftUIRuntime
  import NativeAPI

  public typealias DockIconPolicy = CrossSwiftUIRuntime.DockIconPolicy

  extension CrossSwiftUIRuntime.DockIconPolicy {
    /// Creates a `DockIconPolicy` backed by `NativeAPI.Application.setDockIconVisible(_:)`.
    public convenience init(
      application: NativeAPI.Application = .shared,
      hasVisibleWindow: Bool = false,
      isTrayVisible: Bool = false,
      applyInitial: Bool = false
    ) {
      self.init(
        hasVisibleWindow: hasVisibleWindow,
        isTrayVisible: isTrayVisible,
        applyInitial: applyInitial
      ) { visible in
        application.setDockIconVisible(visible)
      }
    }
  }
#endif
