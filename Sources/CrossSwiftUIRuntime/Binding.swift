import CrossUICore

extension CrossUICore.Binding {
  /// Specifies an animation to perform when the binding value changes.
  public func animation(_ animation: Animation? = .default) -> Binding<Value> {
    Binding(
      get: getter,
      set: { newValue in
        withAnimation(animation) {
          setter(newValue)
        }
      }
    )
  }
}

extension EvaluationGraph: ReadTracker {
  func trackBinding<T>(_ read: () -> T) -> T {
    trackObservation { read() }
  }
}
