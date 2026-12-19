#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

public struct Anchor<Value> {
  let value: Value
  init(_ value: Value) { self.value = value }

  public struct Source {
    let resolve: (CGRect) -> Value
    init(_ resolve: @escaping (CGRect) -> Value) { self.resolve = resolve }
  }
}

extension Anchor: Equatable where Value: Equatable {
  public static func == (lhs: Anchor<Value>, rhs: Anchor<Value>) -> Bool {
    lhs.value == rhs.value
  }
}

extension Anchor: @unchecked Sendable where Value: Sendable {}

extension Anchor.Source where Value == CGRect {
  public static var bounds: Anchor<CGRect>.Source { Anchor.Source { $0 } }
  public static func rect(_ r: CGRect) -> Anchor<CGRect>.Source {
    Anchor.Source { base in
      CGRect(x: base.minX + r.minX, y: base.minY + r.minY, width: r.width, height: r.height)
    }
  }
}

extension Anchor.Source where Value == CGPoint {
  public static var topLeading: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.minX, y: $0.minY) } }
  public static var top: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.midX, y: $0.minY) } }
  public static var topTrailing: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.maxX, y: $0.minY) } }
  public static var leading: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.minX, y: $0.midY) } }
  public static var center: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.midX, y: $0.midY) } }
  public static var trailing: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.maxX, y: $0.midY) } }
  public static var bottomLeading: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.minX, y: $0.maxY) } }
  public static var bottom: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.midX, y: $0.maxY) } }
  public static var bottomTrailing: Anchor<CGPoint>.Source { Anchor.Source { CGPoint(x: $0.maxX, y: $0.maxY) } }
  public static func point(_ p: CGPoint) -> Anchor<CGPoint>.Source {
    Anchor.Source { CGPoint(x: $0.minX + p.x, y: $0.minY + p.y) }
  }
}

extension GeometryProxy {
  public subscript<T>(_ anchor: Anchor<T>) -> T {
    if let rect = anchor.value as? CGRect {
      snapshot.dependsOnPosition = true
      let local = CGRect(
        x: rect.minX - snapshot.rect.minX,
        y: rect.minY - snapshot.rect.minY,
        width: rect.width,
        height: rect.height
      )
      return local as! T
    }
    if let pt = anchor.value as? CGPoint {
      snapshot.dependsOnPosition = true
      let local = CGPoint(x: pt.x - snapshot.rect.minX, y: pt.y - snapshot.rect.minY)
      return local as! T
    }
    return anchor.value
  }
}

public protocol PreferenceKey {
  associatedtype Value
  static var defaultValue: Value { get }
  static func reduce(value: inout Value, nextValue: () -> Value)
}
struct PreferenceValue {
  var value: Any
  let reduce: (Any, Any) -> Any
}
private struct _PreferenceStateBox<Value: Equatable>: Equatable {
  let value: Value
}

struct PreferenceReader<Content: View, Key: PreferenceKey>: View, _PrimitiveView
where Key.Value: Equatable {
  typealias Body = Never
  let content: Content
  let action: (Key.Value) -> Void
  @State private var previous = _PreferenceStateBox(value: Key.defaultValue)
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    var element = _render(content, path: path)
    let old = element.preferenceAction
    element.preferenceAction = { values in
      old?(values)
      let next = values[ObjectIdentifier(Key.self)]?.value as? Key.Value ?? Key.defaultValue
      let boxed = _PreferenceStateBox(value: next)
      if previous != boxed {
        previous = boxed
        action(next)
      }
    }
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}
extension View {
  public func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> some View {
    TransformView(content: self) { node in
      node.preferences[ObjectIdentifier(K.self)] = PreferenceValue(
        value: value,
        reduce: { old, new in
          var value = old as! K.Value
          K.reduce(value: &value, nextValue: { new as! K.Value })
          return value
        })
    }
  }
  public func onPreferenceChange<K: PreferenceKey>(
    _ key: K.Type = K.self, perform action: @escaping (K.Value) -> Void
  ) -> some View where K.Value: Equatable {
    PreferenceReader<Self, K>(content: self, action: action)
  }
  public func transformPreference<K: PreferenceKey>(
    _ key: K.Type, _ transform: @escaping (inout K.Value) -> Void
  ) -> some View {
    TransformView(content: self) { node in
      node.preferenceTransforms.append { preferences in
        let identifier = ObjectIdentifier(K.self)
        var value = preferences[identifier]?.value as? K.Value ?? K.defaultValue
        transform(&value)
        preferences[identifier] = PreferenceValue(
          value: value,
          reduce: { old, new in
            var result = old as! K.Value
            K.reduce(value: &result) { new as! K.Value }
            return result
          })
      }
    }
  }

  public func overlayPreferenceValue<K: PreferenceKey, Overlay: View>(
    _ key: K.Type = K.self,
    alignment: Alignment = .center,
    @ViewBuilder _ content: @escaping (K.Value) -> Overlay
  ) -> some View {
    PreferenceOverlay<Overlay, Self, K>(
      content: self, alignment: alignment, behind: false, overlay: content)
  }

  public func backgroundPreferenceValue<K: PreferenceKey, Background: View>(
    _ key: K.Type = K.self,
    alignment: Alignment = .center,
    @ViewBuilder _ content: @escaping (K.Value) -> Background
  ) -> some View {
    PreferenceOverlay<Background, Self, K>(
      content: self, alignment: alignment, behind: true, overlay: content)
  }

  public func anchorPreference<A, K: PreferenceKey>(
    key: K.Type = K.self,
    value source: Anchor<A>.Source,
    transform: @escaping (Anchor<A>) -> K.Value
  ) -> some View {
    TransformView(content: self) { node in
      node.anchorPreferences.append { rect, preferences in
        let next = transform(Anchor(source.resolve(rect)))
        let identifier = ObjectIdentifier(K.self)
        let reduceFn: (Any, Any) -> Any = { old, new in
          var value = old as! K.Value
          K.reduce(value: &value, nextValue: { new as! K.Value })
          return value
        }
        if let existing = preferences[identifier] {
          preferences[identifier] = PreferenceValue(
            value: reduceFn(existing.value, next), reduce: reduceFn)
        } else {
          preferences[identifier] = PreferenceValue(value: next, reduce: reduceFn)
        }
      }
    }
  }

  public func transformAnchorPreference<A, K: PreferenceKey>(
    key: K.Type = K.self,
    value source: Anchor<A>.Source,
    transform: @escaping (inout K.Value, Anchor<A>) -> Void
  ) -> some View {
    TransformView(content: self) { node in
      node.anchorPreferences.append { rect, preferences in
        let identifier = ObjectIdentifier(K.self)
        var value = preferences[identifier]?.value as? K.Value ?? K.defaultValue
        transform(&value, Anchor(source.resolve(rect)))
        preferences[identifier] = PreferenceValue(
          value: value,
          reduce: { old, new in
            var result = old as! K.Value
            K.reduce(value: &result) { new as! K.Value }
            return result
          })
      }
    }
  }

}
@discardableResult
func markHasPreferences(_ node: inout Element) -> Bool {
  var has =
    !node.preferences.isEmpty
    || !node.anchorPreferences.isEmpty
    || node.preferenceAction != nil
    || !node.preferenceTransforms.isEmpty
  for i in node.children.indices {
    if markHasPreferences(&node.children[i]) {
      has = true
    }
  }
  node.hasPreferences = has
  return has
}

func resolvePreferences(_ node: Element) -> [ObjectIdentifier: PreferenceValue] {
  if !node.hasPreferences { return [:] }
  var result = node.preferences
  for child in node.children {
    for (key, value) in resolvePreferences(child) {
      if let old = result[key] {
        result[key] = PreferenceValue(
          value: value.reduce(old.value, value.value), reduce: value.reduce)
      } else {
        result[key] = value
      }
    }
  }
  if !node.anchorPreferences.isEmpty {
    let rect = CGRect(
      x: node.frame.minX, y: node.frame.minY,
      width: node.frame.width, height: node.frame.height)
    for anchorPref in node.anchorPreferences {
      anchorPref(rect, &result)
    }
  }
  for transform in node.preferenceTransforms { transform(&result) }
  if let action = node.preferenceAction {
    let values = result
    LifecycleRegistry.shared.enqueue { action(values) }
  }
  return result
}
private func preferenceValueFingerprint(_ value: Any, depth: Int = 0) -> String {
  if depth > 6 { return "..." }
  if type(of: value) is AnyClass { return "<ref>" }
  let mirror = Mirror(reflecting: value)
  if mirror.children.isEmpty {
    return String(describing: value)
  }
  var parts: [String] = []
  for child in mirror.children {
    if type(of: child.value) is AnyClass { continue }
    let label = child.label ?? ""
    parts.append("\(label)=\(preferenceValueFingerprint(child.value, depth: depth + 1))")
  }
  if mirror.displayStyle == .dictionary || mirror.displayStyle == .set {
    parts.sort()
  }
  return "{\(parts.joined(separator: ","))}"
}

private func preferenceValuesEqual(_ lhs: Any, _ rhs: Any) -> Bool {
  if lhs is any Equatable {
    return existentialEquals(lhs, rhs)
  }
  return preferenceValueFingerprint(lhs) == preferenceValueFingerprint(rhs)
}

private struct AnyPreferenceReader<Content: View, Key: PreferenceKey>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let action: (Key.Value) -> Void
  @State private var previous: Key.Value?
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    var element = _render(content, path: path)
    let old = element.preferenceAction
    element.preferenceAction = { values in
      old?(values)
      let next = values[ObjectIdentifier(Key.self)]?.value as? Key.Value ?? Key.defaultValue
      if let prev = previous, preferenceValuesEqual(prev, next) {
        return
      }
      previous = next
      action(next)
    }
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

private struct PreferenceOverlay<Overlay: View, Content: View, Key: PreferenceKey>: View {
  let content: Content
  let alignment: Alignment
  let behind: Bool
  let overlay: (Key.Value) -> Overlay
  @State private var value = Key.defaultValue

  var body: some View {
    LayerView(
      content: AnyPreferenceReader<Content, Key>(content: content) { value = $0 },
      layer: overlay(value),
      behind: behind,
      alignment: alignment)
  }
}
