#if NATIVEAPI_WASI_WEB || NATIVEAPI_ANDROID || ((os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android))
  #if CROSS_SWIFTUI_ZERO_FOUNDATION
  #elseif CROSS_SWIFTUI_ESSENTIALS
    import FoundationEssentials
  #else
    import Foundation
  #endif
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Thin CrossSwiftUI presenter backed by `NativePanelSession`, `NativeOverlay`, and
  /// `WindowShortcutRecorder`.
  @MainActor
  public final class NativePanelPresenter {
    private let modalKeys = WindowShortcutRecorder()
    private var session: NativePanelSession<NativeOverlay, CrossSwiftUIRuntime.AnyView>!

    /// Whether the panel overlay is currently presented.
    public var isPresented: Bool { session.isPresented }

    public init(shouldBypassModalKeyBlocking: @escaping () -> Bool = { false }) {
      let modalKeys = self.modalKeys
      self.session = NativePanelSession(
        adapter: .init(
          presentShield: { parent, configuration, dismiss in
            NativeOverlay.present(
              parent: parent,
              configuration: configuration,
              content: {
                CrossSwiftUIRuntime.Color.clear
                  .contentShape(CrossSwiftUIRuntime.Rectangle())
                  .onTapGesture(perform: dismiss)
              }
            )
          },
          presentPanel: { parent, configuration, content, onClose in
            NativeOverlay.present(
              parent: parent,
              configuration: configuration,
              onClose: onClose
            ) {
              content
            }
          },
          updateContent: { overlay, content in
            overlay.updateContent { content }
          },
          configuration: { $0.configuration },
          updateConfiguration: { overlay, configuration in
            overlay.update(configuration: configuration)
          },
          window: { $0.window },
          isPresented: { $0.isPresented },
          close: { $0.close() },
          startModalKeyBlocking: { [weak modalKeys] parent in
            // The non-activating shield leaves the editor focused. Block typing
            // there while allowing system shortcuts and NativeAPI's Escape handler.
            modalKeys?.start(in: parent, stopOnBlur: false) { action in
              if shouldBypassModalKeyBlocking() { return .passThrough }
              switch action {
              case .cancel, .other(_, false, _, _): return .passThrough
              case .recorded(let key) where key.modifiers.contains(.meta): return .passThrough
              default: return .consume
              }
            }
          },
          stopModalKeyBlocking: { [weak modalKeys] in
            modalKeys?.stop()
          }
        )
      )
    }

    public func update<Content: CrossSwiftUIRuntime.View>(
      parent: NativeAPI.Window,
      anchor: NativeAPI.Rectangle,
      placement: NativeAPI.Placement,
      gap: CGFloat,
      inset: CGFloat,
      tooltip: Bool,
      modal: Bool,
      dismiss: @escaping () -> Void,
      fallback: () -> Void,
      panel: Content
    ) {
      let content = CrossSwiftUIRuntime.AnyView(
        panel.fixedSize()
          .background {
            CrossSwiftUIRuntime.GeometryReader { [weak self] proxy in
              CrossSwiftUIRuntime.Color.clear
                .onAppear {
                  self?.session.updateMeasuredSize(
                    NativeAPI.Size(width: Double(proxy.size.width), height: Double(proxy.size.height))
                  )
                }
                .onChange(of: proxy.size) { size in
                  self?.session.updateMeasuredSize(
                    NativeAPI.Size(width: Double(size.width), height: Double(size.height))
                  )
                }
            }
          }
          .padding(inset)
      )
      session.update(
        parent: parent,
        anchor: anchor,
        placement: placement,
        gap: Double(gap),
        inset: Double(inset),
        tooltip: tooltip,
        modal: modal,
        dismiss: dismiss,
        fallback: fallback,
        content: content
      )
    }

    public func close() {
      session.close()
    }
  }
#endif
