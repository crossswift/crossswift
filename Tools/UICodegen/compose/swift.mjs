import { swiftIdent } from '../shared/naming.mjs'
import { swiftSections, swiftTypeForProp, swiftNativeValueExpr, isHandlerProp, swiftHandlerInvokeBody } from '../shared/swift.mjs'

function emitSwiftComponent(comp) {
  const lines = []
  const props = comp.props ?? []
  const slots = comp.slots ?? []
  const hasChildren = Boolean(comp.hasChildren)
  const optionalChildren = Boolean(comp.optionalChildren)

  lines.push(`public struct ${comp.swiftName}: ComposeElement {`)

  for (const p of props) {
    const baseType = swiftTypeForProp(p)
    const isOptional = !p.required && !p.defaultSwift
    const fieldType = isOptional ? (isHandlerProp(p) ? `(${baseType})?` : `${baseType}?`) : baseType
    lines.push(`  public let ${p.key}: ${fieldType}`)
  }
  lines.push(`  public let modifier: ComposeModifier`)
  for (const s of slots) {
    lines.push(`  public let ${s.key}: () -> any ComposeElement`)
  }
  if (hasChildren) {
    lines.push(`  public let content: () -> any ComposeElement`)
  }

  lines.push('')

  // Primary initializer
  const initParams = []
  props.forEach((p, idx) => {
    const label = comp.unlabeledFirstProp && idx === 0 ? `_ ${p.key}` : p.key
    const baseType = swiftTypeForProp(p)
    const isOptional = !p.required && !p.defaultSwift
    if (isHandlerProp(p)) {
      if (isOptional) {
        initParams.push(`    ${label}: (${baseType})? = nil`)
      } else {
        initParams.push(`    ${label}: @escaping ${baseType}`)
      }
    } else if (p.defaultSwift) {
      initParams.push(`    ${label}: ${baseType} = ${p.defaultSwift}`)
    } else if (isOptional) {
      initParams.push(`    ${label}: ${baseType}? = nil`)
    } else {
      initParams.push(`    ${label}: ${baseType}`)
    }
  })

  // Put required trailing slot / children last; keep modifier before trailing builder(s)
  const nonTrailingSlots = slots.filter((s, idx) => !(idx === slots.length - 1 && s.required && !hasChildren))
  const trailingSlot = !hasChildren && slots.length > 0 && slots[slots.length - 1].required ? slots[slots.length - 1] : null

  // For components with no trailing content builder (like Switch), place modifier before trailing handler if single handler
  const handlerOnlyTrailing =
    !hasChildren &&
    slots.length === 0 &&
    props.length > 0 &&
    isHandlerProp(props[props.length - 1])

  if (handlerOnlyTrailing) {
    const lastHandler = initParams.pop()
    initParams.push(`    modifier: ComposeModifier = .empty`)
    initParams.push(lastHandler)
  } else {
    initParams.push(`    modifier: ComposeModifier = .empty`)
  }

  for (const s of nonTrailingSlots) {
    if (s.required) {
      initParams.push(`    @ComposeBuilder ${s.key}: @escaping () -> any ComposeElement`)
    } else {
      initParams.push(`    @ComposeBuilder ${s.key}: @escaping () -> any ComposeElement = { EmptyComposeElement() }`)
    }
  }
  if (trailingSlot) {
    initParams.push(`    @ComposeBuilder ${trailingSlot.key}: @escaping () -> any ComposeElement`)
  }
  if (hasChildren) {
    if (optionalChildren) {
      initParams.push(`    @ComposeBuilder content: @escaping () -> any ComposeElement = { EmptyComposeElement() }`)
    } else {
      initParams.push(`    @ComposeBuilder content: @escaping () -> any ComposeElement`)
    }
  }

  lines.push(`  public init(`)
  lines.push(initParams.join(',\n'))
  lines.push(`  ) {`)
  for (const p of props) {
    lines.push(`    self.${p.key} = ${p.key}`)
  }
  lines.push(`    self.modifier = modifier`)
  for (const s of slots) {
    lines.push(`    self.${s.key} = ${s.key}`)
  }
  if (hasChildren) {
    lines.push(`    self.content = content`)
  }
  lines.push(`  }`)

  // Convenience label initializer for Button("Title", variant: .filled) { ... }
  if (comp.labelConvenienceInit) {
    lines.push('')
    lines.push(`  public init(`)
    lines.push(`    _ label: String,`)
    lines.push(`    variant: ButtonVariant = .filled,`)
    lines.push(`    enabled: Bool = true,`)
    lines.push(`    modifier: ComposeModifier = .empty,`)
    lines.push(`    onClick: @escaping () -> Void`)
    lines.push(`  ) {`)
    lines.push(`    self.variant = variant`)
    lines.push(`    self.enabled = enabled`)
    lines.push(`    self.onClick = onClick`)
    lines.push(`    self.modifier = modifier`)
    lines.push(`    self.content = { Text(label) }`)
    lines.push(`  }`)
  }

  // emit(into:)
  lines.push('')
  lines.push(`  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {`)
  lines.push(`    let node = builder.emitNode(`)
  lines.push(`      kindId: ComposeKindID.${swiftIdent(comp.key)},`)
  lines.push(`      modifiers: modifier.chain,`)
  lines.push(`      buildProps: { nodeId, b in`)
  if (props.length === 0) {
    lines.push(`        _ = (nodeId, b)`)
    lines.push(`        return []`)
  } else {
    const usesNodeId = props.some(isHandlerProp)
    if (!usesNodeId) {
      lines.push(`        _ = (nodeId, b)`)
    }
    lines.push(`        var out: [NativeProp] = []`)
    for (const p of props) {
      const isOptional = !p.required && !p.defaultSwift
      if (isHandlerProp(p)) {
        const invokeBody = swiftHandlerInvokeBody(p.wireType)
        if (isOptional) {
          lines.push(`        if let handler = ${p.key} {`)
          lines.push(`          let token = b.registerHandler(nodeId: nodeId, propId: ComposePropID.${p.key}) { event in`)
          lines.push(`            _ = event`)
          lines.push(`            ${invokeBody}`)
          lines.push(`          }`)
          lines.push(`          out.append(NativeProp(propId: ComposePropID.${p.key}, value: .handler(token)))`)
          lines.push(`        }`)
        } else {
          lines.push(`        let ${p.key}Handler = ${p.key}`)
          lines.push(`        let ${p.key}Token = b.registerHandler(nodeId: nodeId, propId: ComposePropID.${p.key}) { event in`)
          lines.push(`          _ = event`)
          lines.push(`          let handler = ${p.key}Handler`)
          lines.push(`          ${invokeBody}`)
          lines.push(`        }`)
          lines.push(`        out.append(NativeProp(propId: ComposePropID.${p.key}, value: .handler(${p.key}Token)))`)
        }
      } else if (isOptional) {
        lines.push(`        if let value = ${p.key} {`)
        lines.push(`          out.append(NativeProp(propId: ComposePropID.${p.key}, value: ${swiftNativeValueExpr(p, 'value')}))`)
        lines.push(`        }`)
      } else {
        lines.push(`        out.append(NativeProp(propId: ComposePropID.${p.key}, value: ${swiftNativeValueExpr(p, p.key)}))`)
      }
    }
    lines.push(`        return out`)
  }
  lines.push(`      },`)
  if (slots.length > 0) {
    lines.push(`      buildSlots: {`)
    lines.push(`        var builtSlots: [NativeSlot] = []`)
    for (const s of slots) {
      if (s.required) {
        lines.push(`        builtSlots.append(builder.withSlot(ComposeSlotID.${s.key}) { ${s.key}().emit(into: builder) })`)
      } else {
        lines.push(`        let ${s.key}Slot = builder.withSlot(ComposeSlotID.${s.key}) { ${s.key}().emit(into: builder) }`)
        lines.push(`        if !${s.key}Slot.children.isEmpty {`)
        lines.push(`          builtSlots.append(${s.key}Slot)`)
        lines.push(`        }`)
      }
    }
    lines.push(`        return builtSlots`)
    lines.push(`      }${hasChildren ? ',' : ''}`)
  } else {
    lines.push(`      buildSlots: { [] }${hasChildren ? ',' : ''}`)
  }
  if (hasChildren) {
    lines.push(`      buildChildren: { content().emit(into: builder) }`)
  }
  lines.push(`    )`)
  lines.push(`    return [node]`)
  lines.push(`  }`)
  lines.push(`}`)
  return lines.join('\n')
}

export function emitComposeSwift(schema) {
  const { header, sections } = swiftSections(schema, 'Compose')
  const lines = [...header]
  lines.push(`public extension ComposeModifier {`)
  lines.push(`  func padding(_ all: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.paddingAll, args: [.double(all)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func padding(horizontal: Double = 0, vertical: Double = 0) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.paddingSymmetric, args: [.double(horizontal), .double(vertical)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func fillMaxWidth(_ fraction: Double = 1.0) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.fillMaxWidth, args: [.double(fraction)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func fillMaxSize(_ fraction: Double = 1.0) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.fillMaxSize, args: [.double(fraction)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func background(_ color: UInt32) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.background, args: [.color(color)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func clipRounded(_ radius: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.clipRounded, args: [.double(radius)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func clickable(_ onClick: @escaping () -> Void) -> ComposeModifier {`)
  lines.push(`    appendingHandler(modifierId: ComposeModifierID.clickable) { _ in onClick() }`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func border(width: Double, color: UInt32, cornerRadius: Double = 0) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.border, args: [.double(width), .color(color), .double(cornerRadius)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func opacity(_ alpha: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.opacity, args: [.double(alpha)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func width(_ width: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.width, args: [.double(width)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func height(_ height: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.height, args: [.double(height)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func aspectRatio(_ ratio: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.aspectRatio, args: [.double(ratio)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func weight(_ weight: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.weight, args: [.double(weight)])`)
  lines.push(`  }`)
  lines.push(`}`)
  lines.push('')

  lines.push(`public extension ComposeElement {`)
  lines.push(`  func padding(_ all: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.padding(all))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func padding(horizontal: Double = 0, vertical: Double = 0) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.padding(horizontal: horizontal, vertical: vertical))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func fillMaxWidth(_ fraction: Double = 1.0) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.fillMaxWidth(fraction))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func fillMaxSize(_ fraction: Double = 1.0) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.fillMaxSize(fraction))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func background(_ color: UInt32) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.background(color))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func clipRounded(_ radius: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.clipRounded(radius))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func clickable(_ onClick: @escaping () -> Void) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.clickable(onClick))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func border(width: Double, color: UInt32, cornerRadius: Double = 0) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.border(width: width, color: color, cornerRadius: cornerRadius))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func opacity(_ alpha: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.opacity(alpha))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func width(_ width: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.width(width))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func height(_ height: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.height(height))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func aspectRatio(_ ratio: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.aspectRatio(ratio))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func weight(_ weight: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.weight(weight))`)
  lines.push(`  }`)
  lines.push(`}`)
  lines.push('')

  sections.Modifiers = lines.join('\n')
  lines.length = 0
  lines.push(...header)
  for (const comp of schema.components) {
    if (comp.manualOverride) continue
    lines.push(emitSwiftComponent(comp))
    lines.push('')
  }

  sections.Components = lines.join('\n')
  return sections
}
