import CrossSwiftUIRuntime
import XCTest

// Verifies that downstream consumers importing only `CrossSwiftUIRuntime`
// (without `import CrossUICore`) can:
// 1. Define primitive `View` types with `Body = Never` without Swift 6 missing-import errors.
// 2. Use `@State`, `@Binding`, `Binding.constant` in default arguments, `Binding`
//    collection/dynamic-member conformances, and qualified `CrossSwiftUIRuntime.Binding`/`State`.
// 3. Avoid name collisions with `CrossUICore.ElementFamily`, `CrossUICore.View`,
//    or generic `CrossUICore.ViewBuilder<Family>`.

private protocol ElementFamily {}
private struct DownstreamElementFamily: ElementFamily {}

private struct DownstreamModel: Equatable {
  var title: String
  var items: [String]
}

private struct DownstreamPrimitiveLeaf: View {
  typealias Body = Never
  var body: Never { fatalError("DownstreamPrimitiveLeaf is a compile-time conformance fixture") }
}

private struct DownstreamCompositeView: View {
  @State public var count = 0
  @Binding public var enabled: Bool
  @CrossSwiftUIRuntime.State public var qualifiedCount = 1
  @CrossSwiftUIRuntime.Binding public var qualifiedFlag: Bool

  init(
    enabled: Binding<Bool> = .constant(false),
    qualifiedFlag: CrossSwiftUIRuntime.Binding<Bool> = .constant(true)
  ) {
    self._enabled = enabled
    self._qualifiedFlag = qualifiedFlag
  }

  @ViewBuilder
  var body: some View {
    VStack {
      Text("\(count):\(qualifiedCount)").downstreamRuntimePadding()
      if enabled && qualifiedFlag {
        Text("Active")
      } else {
        EmptyView()
      }
    }
  }
}

private extension View {
  func downstreamRuntimePadding() -> some View {
    self.padding(4)
  }
}

private extension CrossSwiftUIRuntime.Binding {
  func downstreamPeek() -> Value { wrappedValue }
}

private extension CrossSwiftUIRuntime.State {
  func downstreamStatePeek() -> Value { wrappedValue }
}

final class CrossUICoreBoundaryTests: XCTestCase {
  func testDownstreamBindingAndStateWithoutCrossUICoreImport() {
    let family: any ElementFamily = DownstreamElementFamily()
    XCTAssertTrue(family is DownstreamElementFamily)

    var model = DownstreamModel(title: "Hello", items: ["A", "B"])
    let binding: CrossSwiftUIRuntime.Binding<DownstreamModel> = Binding(
      get: { model },
      set: { model = $0 }
    )
    XCTAssertEqual(binding.title.downstreamPeek(), "Hello")
    binding.title.wrappedValue = "Updated"
    XCTAssertEqual(model.title, "Updated")

    let itemsBinding = binding.items
    XCTAssertEqual(itemsBinding.count, 2)
    itemsBinding[1].wrappedValue = "B2"
    XCTAssertEqual(model.items, ["A", "B2"])

    let constantFlag: Binding<Bool> = .constant(true)
    constantFlag.wrappedValue = false
    XCTAssertTrue(constantFlag.wrappedValue)

    let state: CrossSwiftUIRuntime.State<Int> = State(wrappedValue: 5)
    XCTAssertEqual(state.downstreamStatePeek(), 5)
    state.wrappedValue = 9
    XCTAssertEqual(state.projectedValue.wrappedValue, 9)
  }

  @MainActor
  func testDownstreamPrimitiveAndCompositeViewsCompileWithoutCrossUICoreImport() async {
    let view = DownstreamCompositeView()
    XCTAssertFalse(view.enabled)
    XCTAssertTrue(view.qualifiedFlag)
    let _ = DownstreamPrimitiveLeaf.self
    let _ = view.body
  }
}
