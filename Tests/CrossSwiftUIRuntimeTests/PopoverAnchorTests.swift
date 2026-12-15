import Foundation
import Testing

@testable import CrossSwiftUIRuntime

@Suite("Popover Anchor & Popup Metadata", .serialized)
@MainActor
struct PopoverAnchorTests {
  @Test("Small host window preserves full ideal popover content size in popup metadata")
  func smallHostWindowPreservesIdealPopoverSize() throws {
    struct CompactHost: View {
      @State var open = true
      var body: some View {
        Button("Icon") { open.toggle() }
          .frame(width: 80, height: 28)
          .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack {
              Text("Icon Picker")
            }
            .frame(width: 260, height: 200)
          }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(CompactHost()),
      size: Size(width: 160, height: 80)
    )
    renderer.mount()

    let tree = try #require(renderer.tree)
    #expect(tree.hasActivePresentation)
    #expect(tree.popupPresentations.count == 1)
    let meta = try #require(tree.popupPresentations.first)
    #expect(meta.style == .popover)
    #expect(meta.drawsPopoverChrome)
    #expect(meta.preferredEdge == .bottom)
    #expect(abs(meta.contentSize.width - 260.0) < 1.0)
    #expect(abs(meta.contentSize.height - 200.0) < 1.0)
  }

  @Test("A menu can cross the window edge and flip at the screen edge")
  func menuUsesScreenBounds() throws {
    final class WindowBackend: RenderBackend, PopupViewport {
      var tapHandler: ((NodeID) -> Void)?
      var popupBounds: Rect?
      func perform(_ commands: [RenderCommand]) {}
    }
    struct Host: View {
      @State var open = true
      var body: some View {
        Text("Trigger").frame(width: 80, height: 28)
          ._menuPopover(isPresented: $open) {
            Text("Menu").frame(width: 240, height: 200)
          }
      }
    }

    for nearBottom in [false, true] {
      let backend = WindowBackend()
      backend.popupBounds = Rect(x: -500, y: nearBottom ? -500 : -100, width: 670, height: 600)
      let size = Size(width: 160, height: 80)
      let renderer = Renderer(backend: backend, root: AnyView(Host()), size: size)
      renderer.mount()
      let tree = try #require(renderer.tree)
      let anchor = try #require(tree.popupPresentations.first?.anchorRect)
      let menu = try #require(tree.children.first { $0.popupPresentationRole == .content })
      let backdrop = try #require(tree.children.first { $0.popupPresentationRole == .backdrop })
      #expect(menu.frame.minX < 0)
      #expect(menu.frame.maxX <= 166)
      #expect(backdrop.frame == Rect(origin: .zero, size: size))
      if nearBottom {
        #expect(menu.frame.maxY == anchor.minY - 4)
      } else {
        #expect(menu.frame.minY == anchor.maxY + 4)
      }
    }
  }

  @Test("Popups populate popupPresentations while modal sheets and alerts stay in-window")
  func popupVsModalSeparation() throws {
    struct SheetHost: View {
      @State var showSheet = true
      var body: some View {
        Text("Base")
          .sheet(isPresented: $showSheet) {
            Text("Modal Sheet").frame(width: 240, height: 160)
          }
      }
    }
    let sheetRenderer = Renderer(
      backend: FakeBackend(), root: AnyView(SheetHost()), size: Size(width: 400, height: 300))
    sheetRenderer.mount()
    let sheetTree = try #require(sheetRenderer.tree)
    #expect(sheetTree.hasActivePresentation)
    #expect(sheetTree.popupPresentations.isEmpty)
    #expect(sheetTree.children.allSatisfy { $0.popupPresentationIndex == nil })

    struct AlertHost: View {
      @State var showAlert = true
      var body: some View {
        Text("Base")
          .alert("Confirm", isPresented: $showAlert) {
            Button("OK") {}
          }
      }
    }
    let alertRenderer = Renderer(
      backend: FakeBackend(), root: AnyView(AlertHost()), size: Size(width: 400, height: 300))
    alertRenderer.mount()
    let alertTree = try #require(alertRenderer.tree)
    #expect(alertTree.hasActivePresentation)
    #expect(alertTree.popupPresentations.isEmpty)
    #expect(alertTree.children.allSatisfy { $0.popupPresentationIndex == nil })

    struct ContextHost: View {
      var body: some View {
        Text("Target")
          .frame(width: 120, height: 40)
          .contextMenu {
            Button("Copy") {}
            Button("Delete") {}
          }
      }
    }
    let ctxRenderer = Renderer(
      backend: FakeBackend(), root: AnyView(ContextHost()), size: Size(width: 400, height: 300))
    ctxRenderer.mount()
    let ctxBase = try #require(ctxRenderer.tree)
    _ = ctxRenderer.input(event: 9, point: CGPoint(x: ctxBase.frame.minX + 12, y: ctxBase.frame.minY + 12))
    ctxRenderer.renderIfNeeded()
    let ctxTree = try #require(ctxRenderer.tree)
    #expect(ctxTree.popupPresentations.count == 1)
    #expect(ctxTree.popupPresentations[0].style == .contextMenu)
    #expect(ctxTree.popupPresentations[0].dismissOnAction)
  }

  @Test("Nested popup orders outer beneath inner with relative parent anchor")
  func nestedPopupOrderingAndRelativeAnchor() throws {
    struct NestedHost: View {
      @State var outerOpen = true
      @State var innerOpen = true
      var body: some View {
        Button("Outer") { outerOpen = true }
          .frame(width: 80, height: 28)
          .popover(isPresented: $outerOpen, arrowEdge: .top) {
            VStack(spacing: 8) {
              Text("Outer Content")
              Button("Inner") { innerOpen = true }
                .frame(width: 70, height: 24)
                ._menuPopover(isPresented: $innerOpen, arrowEdge: .top) {
                  Text("Inner Menu Item").frame(width: 140, height: 40)
                }
            }
            .padding(12)
            .frame(width: 220, height: 120)
          }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(NestedHost()), size: Size(width: 400, height: 300))
    renderer.mount()

    let tree = try #require(renderer.tree)
    #expect(tree.popupPresentations.count == 2)
    #expect(tree.popupPresentations[0].style == .popover)
    #expect(tree.popupPresentations[0].parentPresentationIndex == nil)
    #expect(tree.popupPresentations[1].style == .menuPopover)
    #expect(tree.popupPresentations[1].parentPresentationIndex == 0)
    // Inner anchor rect is expressed relative to the outer popover panel's origin.
    #expect(tree.popupPresentations[1].anchorRect.minX >= 0)
    #expect(tree.popupPresentations[1].anchorRect.minY >= 0)
    #expect(tree.popupPresentations[1].anchorRect.maxX <= 220.5)
    #expect(tree.popupPresentations[1].anchorRect.maxY <= 120.5)
  }

  @Test("Clear presentationBackground removes popover arrow chrome and keeps cascading submenu hoverable")
  func clearPresentationBackgroundAndCascadingSubmenu() throws {
    struct CascadingMenuHost: View {
      @State var outerOpen = true
      @State var innerOpen = true
      var body: some View {
        Button("Menu") { outerOpen = true }
          .frame(width: 80, height: 28)
          .popover(isPresented: $outerOpen, arrowEdge: .top) {
            VStack(spacing: 4) {
              Button("Submenu") { innerOpen = true }
                .frame(width: 140, height: 28)
                .popover(isPresented: $innerOpen, arrowEdge: .leading) {
                  Text("Leaf").frame(width: 120, height: 28)
                    .presentationBackground(.clear)
                }
            }
            .frame(width: 160, height: 60)
            .presentationBackground(.clear)
          }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(CascadingMenuHost()), size: Size(width: 480, height: 300))
    renderer.mount()

    let tree = try #require(renderer.tree)
    #expect(tree.popupPresentations.count == 2)
    #expect(tree.popupPresentations[0].style == .menuPopover)
    #expect(tree.popupPresentations[0].drawsPopoverChrome == false)
    #expect(tree.popupPresentations[0].dismissOnAction == false)
    #expect(tree.popupPresentations[1].style == .menuPopover)
    #expect(tree.popupPresentations[1].drawsPopoverChrome == false)
    #expect(tree.popupPresentations[1].parentPresentationIndex == 0)

    // No popover arrow/bubble chrome elements should be emitted.
    let chromeNodes = tree.children.filter { $0.popupPresentationRole == .chrome }
    #expect(chromeNodes.isEmpty)

    // Nested submenu backdrop must not cover the parent menu so sibling rows remain hoverable.
    let innerBackdrop = try #require(
      tree.children.first { $0.popupPresentationIndex == 1 && $0.popupPresentationRole == .backdrop })
    #expect(innerBackdrop.frame == .zero)
  }

  @Test("Non-interactive tooltip popover preserves allowsHitTesting(false) and trailing edge placement")
  func nonInteractiveTooltipPopoverCoalescing() throws {
    struct TooltipHost: View {
      @State var open = true
      var body: some View {
        Button("Icon") {}
          .frame(width: 32, height: 32)
          .popover(isPresented: $open, arrowEdge: .leading) {
            Text("Translate")
              .padding(6)
              .allowsHitTesting(false)
              .presentationBackground(.clear)
              .presentationBackgroundInteraction(.enabled)
          }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(TooltipHost()))
    renderer.resize(to: Size(width: 320, height: 240))
    renderer.mount()

    let overlay = try #require(backend.liveNodes.values.first { $0.props.popupStyle > 0 })
    #expect(overlay.props.popupStyle == 2)
    #expect(overlay.props.popupEdge == 2)  // arrowEdge .leading -> placed to the right (.trailing)
    #expect(overlay.props.hitTesting == false)
  }

  @Test("Multi-node popover anchor preserves node identity and hover state across presentation")
  func multiNodePopoverAnchorPreservesHoverState() throws {
    final class Tracker {
      var hoverEvents: [Bool] = []
      var triggerOpen: (() -> Void)?
    }
    let tracker = Tracker()

    struct HoverTooltipHost: View {
      let tracker: Tracker
      @State var hovered = false
      @State var open = false

      var body: some View {
        let measured =
          Button("Nav") {}
          .frame(width: 32, height: 32)
          .onHover { inside in
            tracker.hoverEvents.append(inside)
            hovered = inside
          }
          .background {
            GeometryReader { _ in
              Color.clear
            }
          }
        measured
          .popover(isPresented: $open, arrowEdge: .leading) {
            Text("History")
              .padding(6)
              .allowsHitTesting(false)
              .fixedSize()
              .presentationBackground(.clear)
              .presentationBackgroundInteraction(.enabled)
          }
          .onAppear {
            tracker.triggerOpen = { open = true }
          }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(HoverTooltipHost(tracker: tracker)))
    renderer.resize(to: Size(width: 320, height: 240))
    renderer.mount()

    let hoverEntryBefore = try #require(backend.liveNodes.first { $0.value.props.hasHoverAction })
    // Root view is centered in 320x240, so compute absolute origin via the parent chain.
    let hoverFrame = try #require(backend.nodeFrames[hoverEntryBefore.key])
    var absX = hoverFrame.minX
    var absY = hoverFrame.minY
    var cursor = hoverEntryBefore.key
    while let parentEntry = backend.childrenByParent.first(where: { $0.value.contains(cursor) }) {
      if let pf = backend.nodeFrames[parentEntry.key] {
        absX += pf.minX
        absY += pf.minY
      }
      cursor = parentEntry.key
    }
    let hoverPoint = Point(x: absX + 16, y: absY + 16)
    _ = renderer.dispatchPointer(PointerEvent(kind: .hover, location: hoverPoint))
    renderer.renderIfNeeded()
    #expect(tracker.hoverEvents == [true])

    tracker.triggerOpen?()
    renderer.renderIfNeeded()

    let hoverEntryAfter = try #require(backend.liveNodes.first { $0.value.props.hasHoverAction })
    #expect(hoverEntryAfter.key == hoverEntryBefore.key)
    // Presenting the popover must not synthesize a spurious hover-exit on the anchor.
    #expect(tracker.hoverEvents == [true])
    let overlay = try #require(backend.liveNodes.values.first { $0.props.popupStyle > 0 })
    #expect(overlay.props.popupEdge == 2)
    #expect(overlay.props.hitTesting == false)
  }
}
