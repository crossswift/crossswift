// Apple-side hosting for `CrossHostedWindow`: full-bleed `NSHostingView`
// subclasses. Apple platforms keep system SwiftUI (specs/swiftui.md); these
// are the only AppKit subclasses an app needs on top of NativeAPI to host a
// SwiftUI hierarchy in a custom-chrome window, so apps stop carrying their
// own copies.

#if os(macOS)
  import AppKit
  import SwiftUI

  /// An `NSHostingView` that reports no safe-area insets and, optionally,
  /// accepts the first mouse down without a focusing click.
  ///
  /// AppKit otherwise reports the title-bar band of a `fullSizeContentView`
  /// window as a safe-area inset, which pushes custom chrome below the
  /// traffic lights and leaves the band unclickable (a macOS 26 regression
  /// that the apps worked around with local subclasses).
  open class FullBleedHostingView<Content: SwiftUI.View>: NSHostingView<Content> {
    /// Whether a click on an unfocused window acts immediately instead of
    /// only focusing the window.
    public var acceptsFirstMouse: Bool

    public init(rootView: Content, acceptsFirstMouse: Bool = false) {
      self.acceptsFirstMouse = acceptsFirstMouse
      super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required public init?(coder: NSCoder) {
      fatalError("FullBleedHostingView is created in code, not from a nib")
    }

    override open var safeAreaInsets: NSEdgeInsets {
      NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    }

    override open func acceptsFirstMouse(for event: NSEvent?) -> Bool {
      acceptsFirstMouse ? true : super.acceptsFirstMouse(for: event)
    }
  }
#endif
