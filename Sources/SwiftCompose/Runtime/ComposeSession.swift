import CrossUICore
import CrossUIBridge

/// Convenience session binding a `SwiftCompose` root closure to `ComposeSchema.schema`.
public final class ComposeSession: SessionBinding {
  private final class ThemeStore {
    let lock = CoreLock()
    var value: ComposeSystemTheme?
  }

  private let theme = ThemeStore()
  public let core: BridgeSession

  public init(@ComposeBuilder root: @escaping () -> any ComposeElement) {
    let theme = self.theme
    self.core = BridgeSession(schema: ComposeSchema.schema, rootElementsBuilder: { builder in
      let snapshot = theme.lock.withLock { theme.value }
      return ComposeSystemTheme.$current.withValue(snapshot) {
        root().emit(into: builder)
      }
    })
  }

  package func updateSystemTheme(_ next: ComposeSystemTheme) {
    let changed = theme.lock.withLock {
      guard theme.value != next else { return false }
      theme.value = next
      return true
    }
    if changed { core.markDirty() }
  }
}
