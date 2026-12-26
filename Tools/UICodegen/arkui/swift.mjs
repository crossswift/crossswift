import { swiftIdent } from '../shared/naming.mjs'
import { swiftSections, swiftTypeForProp, swiftNativeValueExpr, isHandlerProp, swiftHandlerInvokeBody } from '../shared/swift.mjs'

function emitSwiftComponent(comp) {
  const lines = []
  const props = comp.props ?? []
  const slots = comp.slots ?? []
  const hasChildren = Boolean(comp.hasChildren)
  const optionalChildren = Boolean(comp.optionalChildren) || (hasChildren && slots.length > 0)
  const allPropsOptionalNil = props.length > 0 && props.every(p => !p.required && !p.defaultSwift)

  lines.push(`public struct ${comp.swiftName}: ArkUIElement {`)

  for (const p of props) {
    const baseType = swiftTypeForProp(p)
    const isOptional = !p.required && !p.defaultSwift
    const fieldType = isOptional ? (isHandlerProp(p) ? `(${baseType})?` : `${baseType}?`) : baseType
    lines.push(`  public let ${p.key}: ${fieldType}`)
  }
  lines.push(`  public let modifier: ArkUIModifier`)
  for (const s of slots) {
    lines.push(`  public let ${s.key}: () -> any ArkUIElement`)
  }
  if (hasChildren) {
    lines.push(`  public let content: () -> any ArkUIElement`)
  }

  lines.push('')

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

  const nonTrailingSlots = slots.filter((s, idx) => !(idx === slots.length - 1 && s.required && !hasChildren))
  const trailingSlot = !hasChildren && slots.length > 0 && slots[slots.length - 1].required ? slots[slots.length - 1] : null

  const handlerOnlyTrailing =
    !hasChildren &&
    slots.length === 0 &&
    props.length > 0 &&
    isHandlerProp(props[props.length - 1])

  if (handlerOnlyTrailing) {
    const lastHandler = initParams.pop()
    initParams.push(`    modifier: ArkUIModifier = .empty`)
    initParams.push(lastHandler)
  } else {
    initParams.push(`    modifier: ArkUIModifier = .empty`)
  }

  for (const s of nonTrailingSlots) {
    if (s.required) {
      initParams.push(`    @ArkUIBuilder ${s.key}: @escaping () -> any ArkUIElement`)
    } else {
      initParams.push(`    @ArkUIBuilder ${s.key}: @escaping () -> any ArkUIElement = { EmptyArkUIElement() }`)
    }
  }
  if (trailingSlot) {
    initParams.push(`    @ArkUIBuilder ${trailingSlot.key}: @escaping () -> any ArkUIElement`)
  }
  if (hasChildren) {
    if (optionalChildren) {
      initParams.push(`    @ArkUIBuilder content: @escaping () -> any ArkUIElement = { EmptyArkUIElement() }`)
    } else {
      initParams.push(`    @ArkUIBuilder content: @escaping () -> any ArkUIElement`)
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

  // Convenience builder init for ListItem { ... } when all props are optional
  if (optionalChildren && slots.length > 0 && allPropsOptionalNil) {
    lines.push('')
    lines.push(`  public init(`)
    lines.push(`    modifier: ArkUIModifier = .empty,`)
    lines.push(`    @ArkUIBuilder content: @escaping () -> any ArkUIElement`)
    lines.push(`  ) {`)
    for (const p of props) {
      lines.push(`    self.${p.key} = nil`)
    }
    lines.push(`    self.modifier = modifier`)
    for (const s of slots) {
      lines.push(`    self.${s.key} = { EmptyArkUIElement() }`)
    }
    lines.push(`    self.content = content`)
    lines.push(`  }`)
  }

  lines.push('')
  lines.push(`  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {`)
  lines.push(`    let node = builder.emitNode(`)
  lines.push(`      kindId: ArkUIKindID.${swiftIdent(comp.key)},`)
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
          lines.push(`          let token = b.registerHandler(nodeId: nodeId, propId: ArkUIPropID.${p.key}) { event in`)
          lines.push(`            _ = event`)
          lines.push(`            ${invokeBody}`)
          lines.push(`          }`)
          lines.push(`          out.append(NativeProp(propId: ArkUIPropID.${p.key}, value: .handler(token)))`)
          lines.push(`        }`)
        } else {
          lines.push(`        let ${p.key}Handler = ${p.key}`)
          lines.push(`        let ${p.key}Token = b.registerHandler(nodeId: nodeId, propId: ArkUIPropID.${p.key}) { event in`)
          lines.push(`          _ = event`)
          lines.push(`          let handler = ${p.key}Handler`)
          lines.push(`          ${invokeBody}`)
          lines.push(`        }`)
          lines.push(`        out.append(NativeProp(propId: ArkUIPropID.${p.key}, value: .handler(${p.key}Token)))`)
        }
      } else if (isOptional) {
        lines.push(`        if let value = ${p.key} {`)
        lines.push(`          out.append(NativeProp(propId: ArkUIPropID.${p.key}, value: ${swiftNativeValueExpr(p, 'value')}))`)
        lines.push(`        }`)
      } else {
        lines.push(`        out.append(NativeProp(propId: ArkUIPropID.${p.key}, value: ${swiftNativeValueExpr(p, p.key)}))`)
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
        lines.push(`        builtSlots.append(builder.withSlot(ArkUISlotID.${s.key}) { ${s.key}().emit(into: builder) })`)
      } else {
        lines.push(`        let ${s.key}Slot = builder.withSlot(ArkUISlotID.${s.key}) { ${s.key}().emit(into: builder) }`)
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

export function emitArkUISwift(schema) {
  const { header, sections } = swiftSections(schema, 'ArkUI')
  const lines = [...header]
  lines.push(`public extension ArkUIModifier {`)
  lines.push(`  func padding(_ all: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.paddingAll, args: [.double(all)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func padding(horizontal: Double = 0, vertical: Double = 0) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.paddingSymmetric, args: [.double(horizontal), .double(vertical)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func widthPercent(_ percent: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.widthPercent, args: [.double(percent)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func height(_ value: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.height, args: [.double(value)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func backgroundColor(_ color: UInt32) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.backgroundColor, args: [.color(color)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func borderRadius(_ radius: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.borderRadius, args: [.double(radius)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func onClick(_ action: @escaping () -> Void) -> ArkUIModifier {`)
  lines.push(`    appendingHandler(modifierId: ArkUIModifierID.onClick) { _ in action() }`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func border(width: Double, color: UInt32) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.border, args: [.double(width), .color(color)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func opacity(_ value: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.opacity, args: [.double(value)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func width(_ value: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.width, args: [.double(value)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func aspectRatio(_ value: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.aspectRatio, args: [.double(value)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func weight(_ value: Double) -> ArkUIModifier {`)
  lines.push(`    appending(modifierId: ArkUIModifierID.weight, args: [.double(value)])`)
  lines.push(`  }`)
  lines.push(`}`)
  lines.push('')

  lines.push(`public extension ArkUIElement {`)
  lines.push(`  func padding(_ all: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.padding(all))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func padding(horizontal: Double = 0, vertical: Double = 0) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.padding(horizontal: horizontal, vertical: vertical))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func widthPercent(_ percent: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.widthPercent(percent))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func height(_ value: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.height(value))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func backgroundColor(_ color: UInt32) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.backgroundColor(color))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func borderRadius(_ radius: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.borderRadius(radius))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func onClick(_ action: @escaping () -> Void) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.onClick(action))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func border(width: Double, color: UInt32) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.border(width: width, color: color))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func opacity(_ value: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.opacity(value))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func width(_ value: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.width(value))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func aspectRatio(_ value: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.aspectRatio(value))`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func weight(_ value: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.weight(value))`)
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
