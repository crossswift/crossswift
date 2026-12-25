// Paired emitter for SwiftArkUI (Swift DSL) + HarmonyOS Strict Nominal ArkTS Dispatcher.

const SWIFT_KEYWORDS = new Set([
  'switch', 'default', 'repeat', 'class', 'struct', 'enum', 'func', 'let', 'var',
  'in', 'for', 'while', 'if', 'else', 'return', 'case', 'break', 'continue',
  'protocol', 'extension', 'import', 'init', 'self', 'Self', 'true', 'false', 'nil',
  'as', 'is', 'try', 'throw', 'throws', 'rethrows', 'do', 'catch', 'where', 'guard',
  'defer', 'typealias', 'associatedtype', 'operator', 'static', 'public', 'private',
  'internal', 'fileprivate', 'open',
])

function swiftIdent(name) {
  return SWIFT_KEYWORDS.has(name) ? `\`${name}\`` : name
}

function toScreamingSnake(name) {
  return name.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase()
}

function swiftTypeForProp(prop) {
  switch (prop.wireType) {
    case 'bool':
      return 'Bool'
    case 'int':
      return 'Int'
    case 'double':
      return 'Double'
    case 'string':
      return 'String'
    case 'stringList':
      return '[String]'
    case 'color':
      return 'UInt32'
    case 'enum':
      return prop.enumType
    case 'handlerVoid':
      return '() -> Void'
    case 'handlerBool':
      return '(Bool) -> Void'
    case 'handlerInt':
      return '(Int) -> Void'
    case 'handlerDouble':
      return '(Double) -> Void'
    case 'handlerString':
      return '(String) -> Void'
    case 'vector':
      return 'VectorLeafPayload'
    default:
      throw new Error(`Unsupported ArkUI wireType: ${prop.wireType}`)
  }
}

function swiftNativeValueExpr(prop, varName) {
  switch (prop.wireType) {
    case 'bool':
      return `.bool(${varName})`
    case 'int':
      return `.int(${varName})`
    case 'double':
      return `.double(${varName})`
    case 'string':
      return `.string(${varName})`
    case 'stringList':
      return `.stringList(${varName})`
    case 'color':
      return `.color(${varName})`
    case 'enum':
      return `.enumCode(${varName}.rawValue)`
    case 'vector':
      return `.vector(${varName})`
    default:
      throw new Error(`Unsupported scalar wireType: ${prop.wireType}`)
  }
}

function isHandlerProp(prop) {
  return prop.wireType.startsWith('handler')
}

function swiftHandlerInvokeBody(wireType) {
  switch (wireType) {
    case 'handlerVoid':
      return 'handler()'
    case 'handlerBool':
      return 'if case .bool(let v) = event.value { handler(v) }'
    case 'handlerInt':
      return 'if case .int(let v) = event.value { handler(v) }'
    case 'handlerDouble':
      return 'if case .double(let v) = event.value { handler(v) }'
    case 'handlerString':
      return 'if case .string(let v) = event.value { handler(v) }'
    default:
      throw new Error(`Unsupported ArkUI handler wireType: ${wireType}`)
  }
}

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

  // Convenience builder init for ArkListItem { ... } when all props are optional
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
  const lines = []
  lines.push(`// AUTO-GENERATED BY Tools/ToolkitCodegen/generate.mjs. DO NOT EDIT.`)
  lines.push(`// Upstream: ${schema.upstream.name} ${schema.upstream.version} (sha256: ${schema.upstream.snapshotSha256})`)
  lines.push(`// SchemaHash: ${schema.schemaHash}`)
  lines.push('')
  lines.push(`import CrossNativeToolkitCore`)
  lines.push('')
  lines.push(`public enum ArkUISchema {`)
  lines.push(`  public static let toolkitId: String = "${schema.toolkitId}"`)
  lines.push(`  public static let schemaVersion: Int = ${schema.schemaVersion}`)
  lines.push(`  public static let schemaHash: String = "${schema.schemaHash}"`)
  lines.push(`  public static let schema = ToolkitSchema(`)
  lines.push(`    toolkitId: toolkitId,`)
  lines.push(`    schemaVersion: schemaVersion,`)
  lines.push(`    schemaHash: schemaHash`)
  lines.push(`  )`)
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ArkUIKindID {`)
  for (const comp of schema.components) {
    lines.push(`  public static let ${swiftIdent(comp.key)}: UInt16 = ${comp.id}`)
  }
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ArkUIPropID {`)
  for (const prop of schema.props) {
    lines.push(`  public static let ${swiftIdent(prop.key)}: UInt16 = ${prop.id}`)
  }
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ArkUIModifierID {`)
  for (const mod of schema.modifiers) {
    lines.push(`  public static let ${swiftIdent(mod.key)}: UInt16 = ${mod.id}`)
  }
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ArkUISlotID {`)
  for (const slot of schema.slots) {
    lines.push(`  public static let ${swiftIdent(slot.key)}: UInt16 = ${slot.id}`)
  }
  lines.push(`}`)
  lines.push('')

  for (const en of schema.enums) {
    lines.push(`public enum ${en.name}: Int, Equatable, Hashable, Sendable, CaseIterable {`)
    for (const c of en.cases) {
      lines.push(`  case ${swiftIdent(c.name)} = ${c.code}`)
    }
    lines.push(`}`)
    lines.push('')
  }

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
  lines.push(`  func weight(_ value: Double) -> ModifiedArkUIElement<Self> {`)
  lines.push(`    modifier(ArkUIModifier.empty.weight(value))`)
  lines.push(`  }`)
  lines.push(`}`)
  lines.push('')

  for (const comp of schema.components) {
    if (comp.manualOverride) continue
    lines.push(emitSwiftComponent(comp))
    lines.push('')
  }

  return lines.join('\n')
}

export function emitArkUIEts(schema) {
  const kindConsts = schema.components
    .map(c => `export const KIND_${toScreamingSnake(c.key)}: number = ${c.id};`)
    .join('\n')
  const propConsts = schema.props
    .map(p => `export const PROP_${toScreamingSnake(p.key)}: number = ${p.id};`)
    .join('\n')
  const modConsts = schema.modifiers
    .map(m => `export const MOD_${toScreamingSnake(m.key)}: number = ${m.id};`)
    .join('\n')
  const slotConsts = schema.slots
    .map(s => `export const SLOT_${toScreamingSnake(s.key)}: number = ${s.id};`)
    .join('\n')
  const kindSwitchCases = schema.components
    .map(c => `    case KIND_${toScreamingSnake(c.key)}:\n      return '${c.swiftName}';`)
    .join('\n')

  return `// AUTO-GENERATED BY Tools/ToolkitCodegen/generate.mjs. DO NOT EDIT.
// Upstream: ${schema.upstream.name} ${schema.upstream.version} (sha256: ${schema.upstream.snapshotSha256})
// SchemaHash: ${schema.schemaHash}
// Strict Nominal ArkTS: zero any, zero unknown, zero index signatures, zero Object.keys.

import { common } from '@kit.AbilityKit';
import {
  Chip,
  CustomColors,
  CustomTheme,
  ItemRestriction,
  SegmentButton,
  SegmentButtonOptions,
  SegmentButtonTextItem,
  window
} from '@kit.ArkUI';

export const ARKUI_TOOLKIT_ID: string = '${schema.toolkitId}';
export const ARKUI_SCHEMA_VERSION: number = ${schema.schemaVersion};
export const ARKUI_SCHEMA_HASH: string = '${schema.schemaHash}';

${kindConsts}

${propConsts}

${modConsts}

${slotConsts}

export class WireSchema {
  toolkitId: string = '';
  schemaVersion: number = 0;
  schemaHash: string = '';

  matchesHost(): boolean {
    return this.toolkitId === ARKUI_TOOLKIT_ID &&
      this.schemaVersion === ARKUI_SCHEMA_VERSION &&
      this.schemaHash === ARKUI_SCHEMA_HASH;
  }
}

export class WireVectorLayer {
  svgPath: string = '';
  fillRule: string = 'nonzero';
  hasFillColor: boolean = false;
  fillColor: number = 0;
  fillCurrentContent: boolean = true;
  hasStrokeColor: boolean = false;
  strokeColor: number = 0;
  strokeCurrentContent: boolean = false;
  strokeWidth: number = 0;
}

export class WireVector {
  viewBoxWidth: number = 24;
  viewBoxHeight: number = 24;
  autoMirrorInRTL: boolean = false;
  layers: WireVectorLayer[] = [];
}

export class WireValue {
  t: string = '';
  b: boolean = false;
  i: number = 0;
  d: number = 0;
  s: string = '';
  sl: string[] = [];
  c: number = 0;
  e: number = 0;
  h: number = 0;
  v: WireVector | null = null;

  static makeBool(value: boolean): WireValue {
    const out: WireValue = new WireValue();
    out.t = 'bool';
    out.b = value;
    return out;
  }

  static makeInt(value: number): WireValue {
    const out: WireValue = new WireValue();
    out.t = 'int';
    out.i = value;
    return out;
  }

  static makeDouble(value: number): WireValue {
    const out: WireValue = new WireValue();
    out.t = 'double';
    out.d = value;
    return out;
  }

  static makeString(value: string): WireValue {
    const out: WireValue = new WireValue();
    out.t = 'string';
    out.s = value;
    return out;
  }

  static makeStringList(value: string[]): WireValue {
    const out: WireValue = new WireValue();
    out.t = 'stringList';
    out.sl = value;
    return out;
  }
}

export class WireProp {
  propId: number = 0;
  value: WireValue = new WireValue();
}

export class WireMod {
  modifierId: number = 0;
  args: WireValue[] = [];
}

export class WireSlot {
  slotId: number = 0;
  children: WireNode[] = [];
}

export class WireNode {
  nodeId: number = 0;
  kindId: number = 0;
  props: WireProp[] = [];
  modifiers: WireMod[] = [];
  slots: WireSlot[] = [];
  children: WireNode[] = [];
}

export class WireNodePatch {
  nodeId: number = 0;
  kindId: number = 0;
  props: WireProp[] = [];
  modifiers: WireMod[] = [];
  slots: WireSlot[] = [];
  children: WireNode[] = [];
}

export class WireControlledAck {
  sessionEpoch: number = 0;
  nodeId: number = 0;
  propId: number = 0;
  ackEditSeq: number = 0;
  stateRev: number = 0;
  forceOverride: boolean = false;
}

export class WireBatch {
  schema: WireSchema = new WireSchema();
  sessionEpoch: number = 0;
  mode: string = 'noop';
  root: WireNode | null = null;
  patches: WireNodePatch[] = [];
  ackEdits: WireControlledAck[] = [];
}

export class WireHostEvent {
  sessionEpoch: number = 0;
  nodeId: number = 0;
  propId: number = 0;
  handlerToken: number = 0;
  localEditSeq: number = 0;
  isComposing: boolean = false;
  value: WireValue | null = null;
}

class ControlledEntry {
  localValue: WireValue;
  localEditSeq: number = 0;
  lastAppliedOverrideRev: number = 0;
  isComposing: boolean = false;

  constructor(initialValue: WireValue) {
    this.localValue = initialValue;
  }
}

class WireThemeColors implements CustomColors {
  brand: ResourceColor = '#FF0A59F7';
  warning: ResourceColor = '#FFED6F21';
  alert: ResourceColor = '#FFE84026';
  confirm: ResourceColor = '#FF64BB5C';
  fontPrimary: ResourceColor = '#FF182431';
  fontSecondary: ResourceColor = '#99182431';
  fontTertiary: ResourceColor = '#66182431';
  fontEmphasize: ResourceColor = '#FF0A59F7';
  fontOnPrimary: ResourceColor = '#FFFFFFFF';
  iconPrimary: ResourceColor = '#FF182431';
  iconSecondary: ResourceColor = '#99182431';
  iconEmphasize: ResourceColor = '#FF0A59F7';
  iconOnPrimary: ResourceColor = '#FFFFFFFF';
  backgroundPrimary: ResourceColor = '#FFFFFFFF';
  backgroundSecondary: ResourceColor = '#FFF1F3F5';
  backgroundTertiary: ResourceColor = '#FFE5E5EA';
  compBackgroundPrimary: ResourceColor = '#FFFFFFFF';
  compBackgroundSecondary: ResourceColor = '#0D182431';
  compBackgroundTertiary: ResourceColor = '#19182431';
  compDivider: ResourceColor = '#1F182431';
}

class WireCustomTheme implements CustomTheme {
  colors?: CustomColors;
  darkColors?: CustomColors;

  constructor(palette: CustomColors) {
    this.colors = palette;
    this.darkColors = palette;
  }
}

class WireActiveTheme {
  darkMode: boolean = false;
  revision: number = 0;
  brand: string = '#FF0A59F7';
  warning: string = '#FFED6F21';
  alert: string = '#FFE84026';
  fontPrimary: string = '#FF182431';
  fontSecondary: string = '#99182431';
  fontTertiary: string = '#66182431';
  fontOnPrimary: string = '#FFFFFFFF';
  backgroundPrimary: string = '#FFFFFFFF';
  backgroundSecondary: string = '#FFF1F3F5';
  backgroundTertiary: string = '#FFE5E5EA';
  compBackgroundPrimary: string = '#FFFFFFFF';
  compBackgroundSecondary: string = '#0D182431';
  compBackgroundTertiary: string = '#19182431';
  compDivider: string = '#1F182431';
  themeObject: CustomTheme = new WireCustomTheme(new WireThemeColors());
}

export function getArkUIHostSchemaJson(): string {
  return '{"toolkitId":"' + ARKUI_TOOLKIT_ID +
    '","schemaVersion":' + ARKUI_SCHEMA_VERSION.toString() +
    ',"schemaHash":"' + ARKUI_SCHEMA_HASH + '"}';
}

export function describeArkUIKind(kindId: number): string {
  switch (kindId) {
${kindSwitchCases}
    default:
      return 'Unknown(' + kindId.toString() + ')';
  }
}

export function argbToHex(color: number): string {
  const unsigned: number = color >>> 0;
  let hex: string = unsigned.toString(16);
  while (hex.length < 8) {
    hex = '0' + hex;
  }
  return '#' + hex;
}

function escapeJsonString(input: string): string {
  let out: string = '"';
  for (let i: number = 0; i < input.length; i++) {
    const ch: string = input.charAt(i);
    if (ch === '"') {
      out += '\\\\"';
    } else if (ch === '\\\\') {
      out += '\\\\\\\\';
    } else if (ch === '\\n') {
      out += '\\\\n';
    } else if (ch === '\\r') {
      out += '\\\\r';
    } else if (ch === '\\t') {
      out += '\\\\t';
    } else {
      out += ch;
    }
  }
  return out + '"';
}

function encodeWireValueJson(v: WireValue): string {
  switch (v.t) {
    case 'bool':
      return '{"t":"bool","b":' + (v.b ? 'true' : 'false') + '}';
    case 'int':
      return '{"t":"int","i":' + Math.trunc(v.i).toString() + '}';
    case 'double':
      return '{"t":"double","d":' + v.d.toString() + '}';
    case 'string':
      return '{"t":"string","s":' + escapeJsonString(v.s) + '}';
    case 'stringList': {
      let arr: string = '[';
      for (let i: number = 0; i < v.sl.length; i++) {
        if (i > 0) {
          arr += ',';
        }
        arr += escapeJsonString(v.sl[i]);
      }
      arr += ']';
      return '{"t":"stringList","sl":' + arr + '}';
    }
    case 'color':
      return '{"t":"color","c":' + Math.trunc(v.c).toString() + '}';
    case 'enum':
      return '{"t":"enum","e":' + Math.trunc(v.e).toString() + '}';
    case 'handler':
      return '{"t":"handler","h":' + Math.trunc(v.h).toString() + '}';
    default:
      return '{"t":"int","i":0}';
  }
}

export function encodeWireHostEventJson(ev: WireHostEvent): string {
  const valueJson: string = ev.value === null ? 'null' : encodeWireValueJson(ev.value);
  return '{"sessionEpoch":' + Math.trunc(ev.sessionEpoch).toString() +
    ',"nodeId":' + Math.trunc(ev.nodeId).toString() +
    ',"propId":' + Math.trunc(ev.propId).toString() +
    ',"handlerToken":' + Math.trunc(ev.handlerToken).toString() +
    ',"localEditSeq":' + Math.trunc(ev.localEditSeq).toString() +
    ',"isComposing":' + (ev.isComposing ? 'true' : 'false') +
    ',"value":' + valueJson + '}';
}

// Pure strict-nominal JSON parser: zero JSON.parse/Object/index-signatures.
class StrictWireJsonParser {
  private readonly text: string;
  private pos: number = 0;

  constructor(text: string) {
    this.text = text;
  }

  parseSchema(): WireSchema {
    const schema: WireSchema = new WireSchema();
    this.expectChar('{');
    if (this.peekChar() === '}') {
      this.pos++;
      return schema;
    }
    while (true) {
      const key: string = this.readString();
      this.expectChar(':');
      if (key === 'toolkitId') {
        schema.toolkitId = this.readString();
      } else if (key === 'schemaVersion') {
        schema.schemaVersion = Math.trunc(this.readNumber());
      } else if (key === 'schemaHash') {
        schema.schemaHash = this.readString();
      } else {
        this.skipValue();
      }
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar('}');
    return schema;
  }

  parseBatch(): WireBatch {
    const batch: WireBatch = new WireBatch();
    this.expectChar('{');
    if (this.peekChar() === '}') {
      this.pos++;
      return batch;
    }
    while (true) {
      const key: string = this.readString();
      this.expectChar(':');
      if (key === 'schema') {
        batch.schema = this.parseSchema();
      } else if (key === 'sessionEpoch') {
        batch.sessionEpoch = this.readNumber();
      } else if (key === 'mode') {
        batch.mode = this.readString();
      } else if (key === 'root') {
        if (this.tryReadNull()) {
          batch.root = null;
        } else {
          batch.root = this.parseNode();
        }
      } else if (key === 'patches') {
        batch.patches = this.parsePatchArray();
      } else if (key === 'ackEdits') {
        batch.ackEdits = this.parseAckArray();
      } else {
        this.skipValue();
      }
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar('}');
    return batch;
  }

  private parseNode(): WireNode {
    const node: WireNode = new WireNode();
    this.expectChar('{');
    if (this.peekChar() === '}') {
      this.pos++;
      return node;
    }
    while (true) {
      const key: string = this.readString();
      this.expectChar(':');
      if (key === 'nodeId') {
        node.nodeId = this.readNumber();
      } else if (key === 'kindId') {
        node.kindId = Math.trunc(this.readNumber());
      } else if (key === 'props') {
        node.props = this.parsePropArray();
      } else if (key === 'modifiers') {
        node.modifiers = this.parseModArray();
      } else if (key === 'slots') {
        node.slots = this.parseSlotArray();
      } else if (key === 'children') {
        node.children = this.parseNodeArray();
      } else {
        this.skipValue();
      }
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar('}');
    return node;
  }

  private parsePatchArray(): WireNodePatch[] {
    const list: WireNodePatch[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      const n: WireNode = this.parseNode();
      const patch: WireNodePatch = new WireNodePatch();
      patch.nodeId = n.nodeId;
      patch.kindId = n.kindId;
      patch.props = n.props;
      patch.modifiers = n.modifiers;
      patch.slots = n.slots;
      patch.children = n.children;
      list.push(patch);
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseAckArray(): WireControlledAck[] {
    const list: WireControlledAck[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      list.push(this.parseAck());
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseAck(): WireControlledAck {
    const ack: WireControlledAck = new WireControlledAck();
    this.expectChar('{');
    if (this.peekChar() === '}') {
      this.pos++;
      return ack;
    }
    while (true) {
      const key: string = this.readString();
      this.expectChar(':');
      if (key === 'sessionEpoch') {
        ack.sessionEpoch = this.readNumber();
      } else if (key === 'nodeId') {
        ack.nodeId = this.readNumber();
      } else if (key === 'propId') {
        ack.propId = Math.trunc(this.readNumber());
      } else if (key === 'ackEditSeq') {
        ack.ackEditSeq = this.readNumber();
      } else if (key === 'stateRev') {
        ack.stateRev = this.readNumber();
      } else if (key === 'forceOverride') {
        ack.forceOverride = this.readBoolean();
      } else {
        this.skipValue();
      }
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar('}');
    return ack;
  }

  private parseNodeArray(): WireNode[] {
    const list: WireNode[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      list.push(this.parseNode());
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseStringArray(): string[] {
    const list: string[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      list.push(this.readString());
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parsePropArray(): WireProp[] {
    const list: WireProp[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      const prop: WireProp = new WireProp();
      this.expectChar('{');
      if (this.peekChar() !== '}') {
        while (true) {
          const key: string = this.readString();
          this.expectChar(':');
          if (key === 'propId') {
            prop.propId = Math.trunc(this.readNumber());
          } else if (key === 'value') {
            prop.value = this.parseWireValue();
          } else {
            this.skipValue();
          }
          if (!this.consumeComma()) {
            break;
          }
        }
      }
      this.expectChar('}');
      list.push(prop);
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseModArray(): WireMod[] {
    const list: WireMod[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      const mod: WireMod = new WireMod();
      this.expectChar('{');
      if (this.peekChar() !== '}') {
        while (true) {
          const key: string = this.readString();
          this.expectChar(':');
          if (key === 'modifierId') {
            mod.modifierId = Math.trunc(this.readNumber());
          } else if (key === 'args') {
            mod.args = this.parseWireValueArray();
          } else {
            this.skipValue();
          }
          if (!this.consumeComma()) {
            break;
          }
        }
      }
      this.expectChar('}');
      list.push(mod);
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseSlotArray(): WireSlot[] {
    const list: WireSlot[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      const slot: WireSlot = new WireSlot();
      this.expectChar('{');
      if (this.peekChar() !== '}') {
        while (true) {
          const key: string = this.readString();
          this.expectChar(':');
          if (key === 'slotId') {
            slot.slotId = Math.trunc(this.readNumber());
          } else if (key === 'children') {
            slot.children = this.parseNodeArray();
          } else {
            this.skipValue();
          }
          if (!this.consumeComma()) {
            break;
          }
        }
      }
      this.expectChar('}');
      list.push(slot);
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseWireValueArray(): WireValue[] {
    const list: WireValue[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      list.push(this.parseWireValue());
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private parseWireValue(): WireValue {
    const val: WireValue = new WireValue();
    this.expectChar('{');
    if (this.peekChar() === '}') {
      this.pos++;
      return val;
    }
    while (true) {
      const key: string = this.readString();
      this.expectChar(':');
      if (key === 't') {
        val.t = this.readString();
      } else if (key === 'b') {
        val.b = this.readBoolean();
      } else if (key === 'i') {
        val.i = Math.trunc(this.readNumber());
      } else if (key === 'd') {
        val.d = this.readNumber();
      } else if (key === 's') {
        val.s = this.readString();
      } else if (key === 'sl') {
        val.sl = this.parseStringArray();
      } else if (key === 'c') {
        val.c = this.readNumber();
      } else if (key === 'e') {
        val.e = Math.trunc(this.readNumber());
      } else if (key === 'h') {
        val.h = this.readNumber();
      } else if (key === 'v') {
        if (this.tryReadNull()) {
          val.v = null;
        } else {
          val.v = this.parseVector();
        }
      } else {
        this.skipValue();
      }
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar('}');
    return val;
  }

  private parseVector(): WireVector {
    const vec: WireVector = new WireVector();
    this.expectChar('{');
    if (this.peekChar() === '}') {
      this.pos++;
      return vec;
    }
    while (true) {
      const key: string = this.readString();
      this.expectChar(':');
      if (key === 'viewBoxWidth') {
        vec.viewBoxWidth = this.readNumber();
      } else if (key === 'viewBoxHeight') {
        vec.viewBoxHeight = this.readNumber();
      } else if (key === 'autoMirrorInRTL') {
        vec.autoMirrorInRTL = this.readBoolean();
      } else if (key === 'layers') {
        vec.layers = this.parseVectorLayerArray();
      } else {
        this.skipValue();
      }
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar('}');
    return vec;
  }

  private parseVectorLayerArray(): WireVectorLayer[] {
    const list: WireVectorLayer[] = [];
    this.expectChar('[');
    if (this.peekChar() === ']') {
      this.pos++;
      return list;
    }
    while (true) {
      const layer: WireVectorLayer = new WireVectorLayer();
      this.expectChar('{');
      if (this.peekChar() !== '}') {
        while (true) {
          const key: string = this.readString();
          this.expectChar(':');
          if (key === 'svgPath') {
            layer.svgPath = this.readString();
          } else if (key === 'fillRule') {
            layer.fillRule = this.readString();
          } else if (key === 'fillColor') {
            if (this.tryReadNull()) {
              layer.hasFillColor = false;
            } else {
              layer.hasFillColor = true;
              layer.fillColor = this.readNumber();
            }
          } else if (key === 'fillCurrentContent') {
            layer.fillCurrentContent = this.readBoolean();
          } else if (key === 'strokeColor') {
            if (this.tryReadNull()) {
              layer.hasStrokeColor = false;
            } else {
              layer.hasStrokeColor = true;
              layer.strokeColor = this.readNumber();
            }
          } else if (key === 'strokeCurrentContent') {
            layer.strokeCurrentContent = this.readBoolean();
          } else if (key === 'strokeWidth') {
            layer.strokeWidth = this.readNumber();
          } else {
            this.skipValue();
          }
          if (!this.consumeComma()) {
            break;
          }
        }
      }
      this.expectChar('}');
      list.push(layer);
      if (!this.consumeComma()) {
        break;
      }
    }
    this.expectChar(']');
    return list;
  }

  private skipWhitespace(): void {
    while (this.pos < this.text.length) {
      const code: number = this.text.charCodeAt(this.pos);
      if (code === 32 || code === 9 || code === 10 || code === 13) {
        this.pos++;
      } else {
        break;
      }
    }
  }

  private peekChar(): string {
    this.skipWhitespace();
    return this.pos < this.text.length ? this.text.charAt(this.pos) : '';
  }

  private expectChar(expected: string): void {
    this.skipWhitespace();
    if (this.pos >= this.text.length || this.text.charAt(this.pos) !== expected) {
      throw new Error('Wire JSON expected "' + expected + '" at ' + this.pos.toString());
    }
    this.pos++;
  }

  private consumeComma(): boolean {
    this.skipWhitespace();
    if (this.pos < this.text.length && this.text.charAt(this.pos) === ',') {
      this.pos++;
      return true;
    }
    return false;
  }

  private tryReadNull(): boolean {
    this.skipWhitespace();
    if (this.text.substring(this.pos, this.pos + 4) === 'null') {
      this.pos += 4;
      return true;
    }
    return false;
  }

  private readBoolean(): boolean {
    this.skipWhitespace();
    if (this.text.substring(this.pos, this.pos + 4) === 'true') {
      this.pos += 4;
      return true;
    }
    if (this.text.substring(this.pos, this.pos + 5) === 'false') {
      this.pos += 5;
      return false;
    }
    throw new Error('Wire JSON expected boolean at ' + this.pos.toString());
  }

  private readNumber(): number {
    this.skipWhitespace();
    const start: number = this.pos;
    if (this.pos < this.text.length && this.text.charAt(this.pos) === '-') {
      this.pos++;
    }
    while (this.pos < this.text.length) {
      const ch: string = this.text.charAt(this.pos);
      if ((ch >= '0' && ch <= '9') || ch === '.' || ch === 'e' || ch === 'E' || ch === '+' || ch === '-') {
        if ((ch === '+' || ch === '-') && this.pos === start) {
          this.pos++;
          continue;
        }
        if ((ch === '+' || ch === '-') && this.pos > start) {
          const prev: string = this.text.charAt(this.pos - 1);
          if (prev !== 'e' && prev !== 'E') {
            break;
          }
        }
        this.pos++;
      } else {
        break;
      }
    }
    const raw: string = this.text.substring(start, this.pos);
    const parsed: number = Number(raw);
    if (Number.isNaN(parsed)) {
      throw new Error('Wire JSON invalid number "' + raw + '"');
    }
    return parsed;
  }

  private readString(): string {
    this.expectChar('"');
    let out: string = '';
    while (this.pos < this.text.length) {
      const ch: string = this.text.charAt(this.pos);
      this.pos++;
      if (ch === '"') {
        return out;
      }
      if (ch === '\\\\') {
        if (this.pos >= this.text.length) {
          throw new Error('Unterminated escape in Wire JSON string');
        }
        const esc: string = this.text.charAt(this.pos);
        this.pos++;
        if (esc === '"' || esc === '\\\\' || esc === '/') {
          out += esc;
        } else if (esc === 'n') {
          out += '\\n';
        } else if (esc === 'r') {
          out += '\\r';
        } else if (esc === 't') {
          out += '\\t';
        } else if (esc === 'b') {
          out += '\\b';
        } else if (esc === 'f') {
          out += '\\f';
        } else if (esc === 'u') {
          const hex: string = this.text.substring(this.pos, this.pos + 4);
          this.pos += 4;
          out += String.fromCharCode(Number.parseInt(hex, 16));
        } else {
          out += esc;
        }
      } else {
        out += ch;
      }
    }
    throw new Error('Unterminated Wire JSON string');
  }

  private skipValue(): void {
    const ch: string = this.peekChar();
    if (ch === '"') {
      this.readString();
    } else if (ch === '{') {
      this.pos++;
      if (this.peekChar() === '}') {
        this.pos++;
        return;
      }
      while (true) {
        this.readString();
        this.expectChar(':');
        this.skipValue();
        if (!this.consumeComma()) {
          break;
        }
      }
      this.expectChar('}');
    } else if (ch === '[') {
      this.pos++;
      if (this.peekChar() === ']') {
        this.pos++;
        return;
      }
      while (true) {
        this.skipValue();
        if (!this.consumeComma()) {
          break;
        }
      }
      this.expectChar(']');
    } else if (ch === 't' || ch === 'f') {
      this.readBoolean();
    } else if (ch === 'n') {
      this.tryReadNull();
    } else {
      this.readNumber();
    }
  }
}

export function decodeWireSchemaJson(json: string): WireSchema {
  return new StrictWireJsonParser(json).parseSchema();
}

export function decodeWireBatchJson(json: string): WireBatch {
  return new StrictWireJsonParser(json).parseBatch();
}

export class ArkUIWireStore {
  root: WireNode | null = null;
  sessionEpoch: number = 0;
  terminated: boolean = false;
  terminationError: string = '';
  revision: number = 0;
  private controlledStates: Map<string, ControlledEntry> = new Map<string, ControlledEntry>();
  private suppressingOnChange: boolean = false;

  private controlledKey(epoch: number, nodeId: number, propId: number): string {
    return epoch.toString() + ':' + nodeId.toString() + ':' + propId.toString();
  }

  validateHandshake(swiftSchemaJson: string): boolean {
    if (this.terminated) {
      return false;
    }
    let remote: WireSchema;
    try {
      remote = decodeWireSchemaJson(swiftSchemaJson);
    } catch (err) {
      this.abort('Invalid Swift schema JSON');
      return false;
    }
    if (!remote.matchesHost()) {
      this.abort(
        'Schema mismatch: host=(' + ARKUI_TOOLKIT_ID + ', v' + ARKUI_SCHEMA_VERSION.toString() + ', ' + ARKUI_SCHEMA_HASH +
        ') remote=(' + remote.toolkitId + ', v' + remote.schemaVersion.toString() + ', ' + remote.schemaHash + ')'
      );
      return false;
    }
    return true;
  }

  applyBatchJson(json: string): boolean {
    if (this.terminated) {
      return false;
    }
    let batch: WireBatch;
    try {
      batch = decodeWireBatchJson(json);
    } catch (err) {
      this.abort('Failed to decode commit batch JSON');
      return false;
    }
    return this.applyBatch(batch);
  }

  applyBatch(batch: WireBatch): boolean {
    if (this.terminated) {
      return false;
    }
    if (!batch.schema.matchesHost()) {
      this.abort(
        'Schema mismatch on commit: host=(' + ARKUI_TOOLKIT_ID + ', v' + ARKUI_SCHEMA_VERSION.toString() + ', ' + ARKUI_SCHEMA_HASH +
        ') batch=(' + batch.schema.toolkitId + ', v' + batch.schema.schemaVersion.toString() + ', ' + batch.schema.schemaHash + ')'
      );
      return false;
    }
    if (batch.mode === 'noop') {
      return this.root !== null && batch.sessionEpoch === this.sessionEpoch;
    }
    if (batch.mode === 'full') {
      if (batch.root === null) {
        this.abort('Full commit batch missing root node');
        return false;
      }
      if (batch.sessionEpoch !== this.sessionEpoch) {
        this.controlledStates.clear();
      }
      this.sessionEpoch = batch.sessionEpoch;
      this.root = batch.root;
      this.applyControlledAcks(batch.root, batch.ackEdits);
      this.revision += 1;
      return true;
    }
    if (batch.mode === 'delta') {
      if (this.root === null || batch.sessionEpoch !== this.sessionEpoch) {
        return false;
      }
      const patchMap: Map<number, WireNodePatch> = new Map<number, WireNodePatch>();
      for (let i: number = 0; i < batch.patches.length; i++) {
        patchMap.set(batch.patches[i].nodeId, batch.patches[i]);
      }
      const updated: WireNode = this.applyPatches(this.root, patchMap);
      this.root = updated;
      this.applyControlledAcks(updated, batch.ackEdits);
      this.revision += 1;
      return true;
    }
    this.abort('Unknown commit batch mode: ' + batch.mode);
    return false;
  }

  findNode(nodeId: number): WireNode | null {
    if (this.root === null) {
      return null;
    }
    return this.findNodeIn(this.root, nodeId);
  }

  effectiveBool(node: WireNode, propId: number, defaultValue: boolean): boolean {
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    const local: ControlledEntry | undefined = this.controlledStates.get(key);
    if (local !== undefined && local.localValue.t === 'bool') {
      return local.localValue.b;
    }
    return getBoolProp(node, propId, defaultValue);
  }

  effectiveInt(node: WireNode, propId: number, defaultValue: number): number {
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    const local: ControlledEntry | undefined = this.controlledStates.get(key);
    if (local !== undefined && local.localValue.t === 'int') {
      return local.localValue.i;
    }
    return getIntProp(node, propId, defaultValue);
  }

  effectiveDouble(node: WireNode, propId: number, defaultValue: number): number {
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    const local: ControlledEntry | undefined = this.controlledStates.get(key);
    if (local !== undefined && local.localValue.t === 'double') {
      return local.localValue.d;
    }
    return getDoubleProp(node, propId, defaultValue);
  }

  effectiveString(node: WireNode, propId: number, defaultValue: string): string {
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    const local: ControlledEntry | undefined = this.controlledStates.get(key);
    if (local !== undefined && local.localValue.t === 'string') {
      return local.localValue.s;
    }
    return getStringProp(node, propId, defaultValue);
  }

  dispatchControlledBool(
    node: WireNode,
    propId: number,
    handlerToken: number,
    newValue: boolean,
    onEventJson: (json: string) => void
  ): void {
    if (this.terminated || this.suppressingOnChange || handlerToken === 0) {
      return;
    }
    const current: boolean = this.effectiveBool(node, propId, false);
    if (current === newValue) {
      return;
    }
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    let entry: ControlledEntry | undefined = this.controlledStates.get(key);
    if (entry === undefined) {
      entry = new ControlledEntry(WireValue.makeBool(newValue));
      this.controlledStates.set(key, entry);
    }
    entry.localEditSeq += 1;
    entry.localValue = WireValue.makeBool(newValue);
    entry.isComposing = false;
    const ev: WireHostEvent = new WireHostEvent();
    ev.sessionEpoch = this.sessionEpoch;
    ev.nodeId = node.nodeId;
    ev.propId = propId;
    ev.handlerToken = handlerToken;
    ev.localEditSeq = entry.localEditSeq;
    ev.isComposing = false;
    ev.value = WireValue.makeBool(newValue);
    onEventJson(encodeWireHostEventJson(ev));
  }

  dispatchControlledInt(
    node: WireNode,
    propId: number,
    handlerToken: number,
    newValue: number,
    onEventJson: (json: string) => void
  ): void {
    if (this.terminated || this.suppressingOnChange || handlerToken === 0) {
      return;
    }
    const current: number = this.effectiveInt(node, propId, 0);
    if (current === newValue) {
      return;
    }
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    let entry: ControlledEntry | undefined = this.controlledStates.get(key);
    if (entry === undefined) {
      entry = new ControlledEntry(WireValue.makeInt(newValue));
      this.controlledStates.set(key, entry);
    }
    entry.localEditSeq += 1;
    entry.localValue = WireValue.makeInt(newValue);
    entry.isComposing = false;
    const ev: WireHostEvent = new WireHostEvent();
    ev.sessionEpoch = this.sessionEpoch;
    ev.nodeId = node.nodeId;
    ev.propId = propId;
    ev.handlerToken = handlerToken;
    ev.localEditSeq = entry.localEditSeq;
    ev.isComposing = false;
    ev.value = WireValue.makeInt(newValue);
    onEventJson(encodeWireHostEventJson(ev));
  }

  dispatchControlledDouble(
    node: WireNode,
    propId: number,
    handlerToken: number,
    newValue: number,
    onEventJson: (json: string) => void
  ): void {
    if (this.terminated || this.suppressingOnChange || handlerToken === 0) {
      return;
    }
    const current: number = this.effectiveDouble(node, propId, 0);
    if (current === newValue) {
      return;
    }
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    let entry: ControlledEntry | undefined = this.controlledStates.get(key);
    if (entry === undefined) {
      entry = new ControlledEntry(WireValue.makeDouble(newValue));
      this.controlledStates.set(key, entry);
    }
    entry.localEditSeq += 1;
    entry.localValue = WireValue.makeDouble(newValue);
    entry.isComposing = false;
    const ev: WireHostEvent = new WireHostEvent();
    ev.sessionEpoch = this.sessionEpoch;
    ev.nodeId = node.nodeId;
    ev.propId = propId;
    ev.handlerToken = handlerToken;
    ev.localEditSeq = entry.localEditSeq;
    ev.isComposing = false;
    ev.value = WireValue.makeDouble(newValue);
    onEventJson(encodeWireHostEventJson(ev));
  }

  dispatchControlledString(
    node: WireNode,
    propId: number,
    handlerToken: number,
    newValue: string,
    isComposing: boolean,
    onEventJson: (json: string) => void
  ): void {
    if (this.terminated || this.suppressingOnChange || handlerToken === 0) {
      return;
    }
    const key: string = this.controlledKey(this.sessionEpoch, node.nodeId, propId);
    let entry: ControlledEntry | undefined = this.controlledStates.get(key);
    if (entry !== undefined && entry.localValue.t === 'string' && entry.localValue.s === newValue && entry.isComposing === isComposing) {
      return;
    }
    if (entry === undefined) {
      entry = new ControlledEntry(WireValue.makeString(newValue));
      this.controlledStates.set(key, entry);
    }
    entry.localEditSeq += 1;
    entry.localValue = WireValue.makeString(newValue);
    entry.isComposing = isComposing;
    const ev: WireHostEvent = new WireHostEvent();
    ev.sessionEpoch = this.sessionEpoch;
    ev.nodeId = node.nodeId;
    ev.propId = propId;
    ev.handlerToken = handlerToken;
    ev.localEditSeq = entry.localEditSeq;
    ev.isComposing = isComposing;
    ev.value = WireValue.makeString(newValue);
    onEventJson(encodeWireHostEventJson(ev));
  }

  dispatchAction(
    nodeId: number,
    propId: number,
    handlerToken: number,
    onEventJson: (json: string) => void
  ): void {
    this.dispatchActionWithValue(nodeId, propId, handlerToken, null, onEventJson);
  }

  dispatchActionWithValue(
    nodeId: number,
    propId: number,
    handlerToken: number,
    value: WireValue | null,
    onEventJson: (json: string) => void
  ): void {
    if (this.terminated || handlerToken === 0) {
      return;
    }
    const ev: WireHostEvent = new WireHostEvent();
    ev.sessionEpoch = this.sessionEpoch;
    ev.nodeId = nodeId;
    ev.propId = propId;
    ev.handlerToken = handlerToken;
    ev.localEditSeq = 0;
    ev.isComposing = false;
    ev.value = value;
    onEventJson(encodeWireHostEventJson(ev));
  }

  private abort(message: string): void {
    this.terminated = true;
    this.terminationError = message;
    this.root = null;
    this.controlledStates.clear();
    this.revision += 1;
  }

  private applyControlledAcks(treeRoot: WireNode, ackEdits: WireControlledAck[]): void {
    const ackMap: Map<string, WireControlledAck> = new Map<string, WireControlledAck>();
    for (let i: number = 0; i < ackEdits.length; i++) {
      const ack: WireControlledAck = ackEdits[i];
      ackMap.set(this.controlledKey(ack.sessionEpoch, ack.nodeId, ack.propId), ack);
    }
    this.suppressingOnChange = true;
    const keysToDelete: string[] = [];
    this.controlledStates.forEach((state: ControlledEntry, key: string) => {
      const parts: string[] = key.split(':');
      if (parts.length !== 3) {
        keysToDelete.push(key);
        return;
      }
      const epoch: number = Number(parts[0]);
      const nodeId: number = Number(parts[1]);
      const propId: number = Number(parts[2]);
      if (epoch !== this.sessionEpoch) {
        keysToDelete.push(key);
        return;
      }
      const node: WireNode | null = this.findNodeIn(treeRoot, nodeId);
      if (node === null) {
        keysToDelete.push(key);
        return;
      }
      const incoming: WireValue | null = findPropValue(node, propId);
      if (incoming === null) {
        return;
      }
      const ack: WireControlledAck | undefined = ackMap.get(key);
      if (ack !== undefined) {
        if (ack.forceOverride) {
          if (ack.stateRev > state.lastAppliedOverrideRev) {
            state.lastAppliedOverrideRev = ack.stateRev;
            state.isComposing = false;
            state.localValue = incoming;
          }
        } else if (!state.isComposing && ack.ackEditSeq >= state.localEditSeq) {
          state.localValue = incoming;
        }
      } else if (!state.isComposing && state.localEditSeq === 0) {
        state.localValue = incoming;
      }
    });
    for (let i: number = 0; i < keysToDelete.length; i++) {
      this.controlledStates.delete(keysToDelete[i]);
    }
    this.suppressingOnChange = false;
  }

  private applyPatches(node: WireNode, patchMap: Map<number, WireNodePatch>): WireNode {
    const patch: WireNodePatch | undefined = patchMap.get(node.nodeId);
    if (patch !== undefined) {
      const replaced: WireNode = new WireNode();
      replaced.nodeId = patch.nodeId;
      replaced.kindId = patch.kindId;
      replaced.props = patch.props;
      replaced.modifiers = patch.modifiers;
      replaced.slots = patch.slots;
      replaced.children = patch.children;
      return replaced;
    }
    const next: WireNode = new WireNode();
    next.nodeId = node.nodeId;
    next.kindId = node.kindId;
    next.props = node.props;
    next.modifiers = node.modifiers;
    next.slots = [];
    for (let i: number = 0; i < node.slots.length; i++) {
      const s: WireSlot = node.slots[i];
      const ns: WireSlot = new WireSlot();
      ns.slotId = s.slotId;
      ns.children = [];
      for (let j: number = 0; j < s.children.length; j++) {
        ns.children.push(this.applyPatches(s.children[j], patchMap));
      }
      next.slots.push(ns);
    }
    next.children = [];
    for (let i: number = 0; i < node.children.length; i++) {
      next.children.push(this.applyPatches(node.children[i], patchMap));
    }
    return next;
  }

  private findNodeIn(node: WireNode, nodeId: number): WireNode | null {
    if (node.nodeId === nodeId) {
      return node;
    }
    for (let i: number = 0; i < node.slots.length; i++) {
      const s: WireSlot = node.slots[i];
      for (let j: number = 0; j < s.children.length; j++) {
        const found: WireNode | null = this.findNodeIn(s.children[j], nodeId);
        if (found !== null) {
          return found;
        }
      }
    }
    for (let i: number = 0; i < node.children.length; i++) {
      const found: WireNode | null = this.findNodeIn(node.children[i], nodeId);
      if (found !== null) {
        return found;
      }
    }
    return null;
  }
}

function findPropValue(node: WireNode, propId: number): WireValue | null {
  for (let i: number = 0; i < node.props.length; i++) {
    if (node.props[i].propId === propId) {
      return node.props[i].value;
    }
  }
  return null;
}

function getStringProp(node: WireNode, propId: number, fallback: string): string {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'string') ? v.s : fallback;
}

function hasStringProp(node: WireNode, propId: number): boolean {
  const v: WireValue | null = findPropValue(node, propId);
  return v !== null && v.t === 'string' && v.s.length > 0;
}

function getStringListProp(node: WireNode, propId: number): string[] {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'stringList') ? v.sl : [];
}

function getBoolProp(node: WireNode, propId: number, fallback: boolean): boolean {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'bool') ? v.b : fallback;
}

function hasIntProp(node: WireNode, propId: number): boolean {
  const v: WireValue | null = findPropValue(node, propId);
  return v !== null && v.t === 'int';
}

function getIntProp(node: WireNode, propId: number, fallback: number): number {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'int') ? v.i : fallback;
}

function hasDoubleProp(node: WireNode, propId: number): boolean {
  const v: WireValue | null = findPropValue(node, propId);
  return v !== null && v.t === 'double';
}

function getDoubleProp(node: WireNode, propId: number, fallback: number): number {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'double') ? v.d : fallback;
}

function getEnumProp(node: WireNode, propId: number, fallback: number): number {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'enum') ? v.e : fallback;
}

function getColorPropHex(node: WireNode, propId: number, fallback: string): string {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'color') ? argbToHex(v.c) : fallback;
}

function getHandlerProp(node: WireNode, propId: number): number {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'handler') ? v.h : 0;
}

function getVectorProp(node: WireNode, propId: number): WireVector | null {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'vector') ? v.v : null;
}

function getSlotChildren(node: WireNode, slotId: number): WireNode[] {
  for (let i: number = 0; i < node.slots.length; i++) {
    if (node.slots[i].slotId === slotId) {
      return node.slots[i].children;
    }
  }
  return [];
}

function buildColumnsTemplate(columns: number): string {
  const count: number = columns > 0 ? Math.trunc(columns) : 1;
  let out: string = '';
  for (let i: number = 0; i < count; i++) {
    if (i > 0) {
      out += ' ';
    }
    out += '1fr';
  }
  return out;
}

function buildSelectOptions(items: string[]): SelectOption[] {
  const result: SelectOption[] = [];
  for (let i: number = 0; i < items.length; i++) {
    const opt: SelectOption = { value: items[i] };
    result.push(opt);
  }
  return result;
}

function buildSegmentTuple(items: string[]): ItemRestriction<SegmentButtonTextItem> {
  if (items.length >= 5) {
    return [
      { text: items[0] },
      { text: items[1] },
      { text: items[2] },
      { text: items[3] },
      { text: items[4] }
    ];
  }
  if (items.length === 4) {
    return [
      { text: items[0] },
      { text: items[1] },
      { text: items[2] },
      { text: items[3] }
    ];
  }
  if (items.length === 3) {
    return [
      { text: items[0] },
      { text: items[1] },
      { text: items[2] }
    ];
  }
  const first: string = items.length > 0 ? items[0] : '';
  const second: string = items.length > 1 ? items[1] : '';
  return [
    { text: first },
    { text: second }
  ];
}

function mapBarPosition(code: number): BarPosition {
  switch (code) {
    case 0:
      return BarPosition.Start;
    default:
      return BarPosition.End;
  }
}

function mapButtonType(code: number): ButtonType {
  switch (code) {
    case 1:
      return ButtonType.Normal;
    case 2:
      return ButtonType.Circle;
    default:
      return ButtonType.Capsule;
  }
}

function mapButtonStyle(code: number): ButtonStyleMode {
  switch (code) {
    case 1:
      return ButtonStyleMode.NORMAL;
    case 2:
      return ButtonStyleMode.TEXTUAL;
    default:
      return ButtonStyleMode.EMPHASIZED;
  }
}

function mapToggleType(code: number): ToggleType {
  switch (code) {
    case 1:
      return ToggleType.Checkbox;
    default:
      return ToggleType.Switch;
  }
}

function mapTitleMode(code: number): NavigationTitleMode {
  switch (code) {
    case 0:
      return NavigationTitleMode.Free;
    case 1:
      return NavigationTitleMode.Full;
    default:
      return NavigationTitleMode.Mini;
  }
}

function mapHorizontalAlign(code: number): HorizontalAlign {
  switch (code) {
    case 1:
      return HorizontalAlign.Center;
    case 2:
      return HorizontalAlign.End;
    default:
      return HorizontalAlign.Start;
  }
}

function mapVerticalAlign(code: number): VerticalAlign {
  switch (code) {
    case 0:
      return VerticalAlign.Top;
    case 2:
      return VerticalAlign.Bottom;
    default:
      return VerticalAlign.Center;
  }
}

function mapAlignment(code: number): Alignment {
  switch (code) {
    case 1:
      return Alignment.Top;
    case 2:
      return Alignment.TopEnd;
    case 3:
      return Alignment.Start;
    case 4:
      return Alignment.Center;
    case 5:
      return Alignment.End;
    case 6:
      return Alignment.BottomStart;
    case 7:
      return Alignment.Bottom;
    case 8:
      return Alignment.BottomEnd;
    default:
      return Alignment.TopStart;
  }
}

function mapFontWeight(code: number): FontWeight {
  switch (code) {
    case 1:
      return FontWeight.Medium;
    case 2:
      return FontWeight.Bold;
    default:
      return FontWeight.Normal;
  }
}

function mapProgressType(code: number): ProgressType {
  switch (code) {
    case 1:
      return ProgressType.Ring;
    case 2:
      return ProgressType.Eclipse;
    case 3:
      return ProgressType.ScaleRing;
    case 4:
      return ProgressType.Capsule;
    default:
      return ProgressType.Linear;
  }
}

function mapBadgePosition(code: number): BadgePosition {
  switch (code) {
    case 1:
      return BadgePosition.Right;
    case 2:
      return BadgePosition.Left;
    default:
      return BadgePosition.RightTop;
  }
}

function mapSheetSize(code: number): SheetSize {
  switch (code) {
    case 1:
      return SheetSize.LARGE;
    case 2:
      return SheetSize.FIT_CONTENT;
    default:
      return SheetSize.MEDIUM;
  }
}

function mapEnterKeyType(code: number): EnterKeyType {
  switch (code) {
    case 1:
      return EnterKeyType.Next;
    case 2:
      return EnterKeyType.Search;
    case 3:
      return EnterKeyType.Send;
    default:
      return EnterKeyType.Done;
  }
}

// Scales SVG path commands from logical viewBox coordinates into ArkUI Path pixel coordinates (via UIContext.vp2px(1)).
export function scaleSvgPathForArkUI(
  svgPath: string,
  viewBoxWidth: number,
  viewBoxHeight: number,
  targetSizeVp: number,
  pxPerVp: number
): string {
  const vbW: number = viewBoxWidth > 0 ? viewBoxWidth : 24;
  const vbH: number = viewBoxHeight > 0 ? viewBoxHeight : 24;
  const effectivePxPerVp: number = pxPerVp > 0 ? pxPerVp : 1;
  const targetPx: number = targetSizeVp * effectivePxPerVp;
  const scale: number = Math.min(targetPx / vbW, targetPx / vbH);
  const offsetX: number = (targetPx - vbW * scale) / 2;
  const offsetY: number = (targetPx - vbH * scale) / 2;

  const tokens: string[] = tokenizeSvgPath(svgPath);
  const out: string[] = [];
  let idx: number = 0;
  let cmd: string = '';

  while (idx < tokens.length) {
    const tok: string = tokens[idx];
    if (isSvgCommand(tok)) {
      cmd = tok;
      out.push(cmd);
      idx++;
      if (cmd === 'Z' || cmd === 'z') {
        continue;
      }
    }
    if (cmd === 'M' || cmd === 'L' || cmd === 'T') {
      if (idx + 1 >= tokens.length) {
        break;
      }
      out.push(formatNum(Number(tokens[idx]) * scale + offsetX));
      out.push(formatNum(Number(tokens[idx + 1]) * scale + offsetY));
      idx += 2;
      if (cmd === 'M') {
        cmd = 'L';
      }
    } else if (cmd === 'm' || cmd === 'l' || cmd === 't') {
      if (idx + 1 >= tokens.length) {
        break;
      }
      out.push(formatNum(Number(tokens[idx]) * scale));
      out.push(formatNum(Number(tokens[idx + 1]) * scale));
      idx += 2;
      if (cmd === 'm') {
        cmd = 'l';
      }
    } else if (cmd === 'H') {
      out.push(formatNum(Number(tokens[idx]) * scale + offsetX));
      idx += 1;
    } else if (cmd === 'h') {
      out.push(formatNum(Number(tokens[idx]) * scale));
      idx += 1;
    } else if (cmd === 'V') {
      out.push(formatNum(Number(tokens[idx]) * scale + offsetY));
      idx += 1;
    } else if (cmd === 'v') {
      out.push(formatNum(Number(tokens[idx]) * scale));
      idx += 1;
    } else if (cmd === 'C') {
      if (idx + 5 >= tokens.length) {
        break;
      }
      out.push(formatNum(Number(tokens[idx]) * scale + offsetX));
      out.push(formatNum(Number(tokens[idx + 1]) * scale + offsetY));
      out.push(formatNum(Number(tokens[idx + 2]) * scale + offsetX));
      out.push(formatNum(Number(tokens[idx + 3]) * scale + offsetY));
      out.push(formatNum(Number(tokens[idx + 4]) * scale + offsetX));
      out.push(formatNum(Number(tokens[idx + 5]) * scale + offsetY));
      idx += 6;
    } else if (cmd === 'c') {
      if (idx + 5 >= tokens.length) {
        break;
      }
      for (let k: number = 0; k < 6; k++) {
        out.push(formatNum(Number(tokens[idx + k]) * scale));
      }
      idx += 6;
    } else if (cmd === 'S' || cmd === 'Q') {
      if (idx + 3 >= tokens.length) {
        break;
      }
      out.push(formatNum(Number(tokens[idx]) * scale + offsetX));
      out.push(formatNum(Number(tokens[idx + 1]) * scale + offsetY));
      out.push(formatNum(Number(tokens[idx + 2]) * scale + offsetX));
      out.push(formatNum(Number(tokens[idx + 3]) * scale + offsetY));
      idx += 4;
    } else if (cmd === 's' || cmd === 'q') {
      if (idx + 3 >= tokens.length) {
        break;
      }
      for (let k: number = 0; k < 4; k++) {
        out.push(formatNum(Number(tokens[idx + k]) * scale));
      }
      idx += 4;
    } else if (cmd === 'A' || cmd === 'a') {
      if (idx + 6 >= tokens.length) {
        break;
      }
      out.push(formatNum(Number(tokens[idx]) * scale));
      out.push(formatNum(Number(tokens[idx + 1]) * scale));
      out.push(tokens[idx + 2]);
      out.push(tokens[idx + 3]);
      out.push(tokens[idx + 4]);
      if (cmd === 'A') {
        out.push(formatNum(Number(tokens[idx + 5]) * scale + offsetX));
        out.push(formatNum(Number(tokens[idx + 6]) * scale + offsetY));
      } else {
        out.push(formatNum(Number(tokens[idx + 5]) * scale));
        out.push(formatNum(Number(tokens[idx + 6]) * scale));
      }
      idx += 7;
    } else {
      idx++;
    }
  }
  return out.join(' ');
}

function isSvgCommand(token: string): boolean {
  if (token.length !== 1) {
    return false;
  }
  const c: string = token.charAt(0);
  return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

function formatNum(value: number): string {
  const rounded: number = Math.round(value * 100) / 100;
  return rounded.toString();
}

function tokenizeSvgPath(path: string): string[] {
  const tokens: string[] = [];
  let i: number = 0;
  while (i < path.length) {
    const ch: string = path.charAt(i);
    if (ch === ' ' || ch === ',' || ch === '\\n' || ch === '\\r' || ch === '\\t') {
      i++;
      continue;
    }
    if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')) {
      tokens.push(ch);
      i++;
      continue;
    }
    const start: number = i;
    if (ch === '-' || ch === '+') {
      i++;
    }
    let hasDot: boolean = false;
    while (i < path.length) {
      const c: string = path.charAt(i);
      if (c >= '0' && c <= '9') {
        i++;
      } else if (c === '.' && !hasDot) {
        hasDot = true;
        i++;
      } else if ((c === 'e' || c === 'E') && i > start) {
        i++;
        if (i < path.length && (path.charAt(i) === '+' || path.charAt(i) === '-')) {
          i++;
        }
      } else {
        break;
      }
    }
    if (i > start) {
      tokens.push(path.substring(start, i));
    } else {
      i++;
    }
  }
  return tokens;
}

function vectorLayerKey(
  layer: WireVectorLayer,
  idx: number,
  vec: WireVector | null,
  size: number,
  contentColor: string
): string {
  const vbW: number = vec !== null ? vec.viewBoxWidth : 24;
  const vbH: number = vec !== null ? vec.viewBoxHeight : 24;
  const fillKey: string = layer.fillCurrentContent
    ? 'cc:' + contentColor
    : (layer.hasFillColor ? argbToHex(layer.fillColor) : 'none');
  const strokeKey: string = layer.strokeCurrentContent
    ? 'cc:' + contentColor
    : (layer.hasStrokeColor ? argbToHex(layer.strokeColor) : 'none');
  return idx.toString() +
    '|' + vbW.toString() + 'x' + vbH.toString() +
    '|' + size.toString() +
    '|' + fillKey +
    '|' + strokeKey +
    '|' + layer.strokeWidth.toString() +
    '|' + layer.fillRule +
    '|' + layer.svgPath;
}

class WireCommonModifier implements AttributeModifier<CommonAttribute> {
  private readonly ops: WireMod[];
  private readonly nodeId: number;
  private readonly store: ArkUIWireStore;
  private readonly onEventJson: (json: string) => void;
  private readonly defaultBorderRadius: number;
  private readonly defaultBorderWidth: number;
  private readonly defaultBorderColor: string;

  constructor(
    ops: WireMod[],
    nodeId: number,
    store: ArkUIWireStore,
    onEventJson: (json: string) => void,
    defaultBorderRadius: number = -1,
    defaultBorderWidth: number = -1,
    defaultBorderColor: string = ''
  ) {
    this.ops = ops;
    this.nodeId = nodeId;
    this.store = store;
    this.onEventJson = onEventJson;
    this.defaultBorderRadius = defaultBorderRadius;
    this.defaultBorderWidth = defaultBorderWidth;
    this.defaultBorderColor = defaultBorderColor;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    let effectiveRadius: number = this.defaultBorderRadius;
    let hasBorderOp: boolean = false;
    for (let i: number = 0; i < this.ops.length; i++) {
      const op: WireMod = this.ops[i];
      switch (op.modifierId) {
        case MOD_PADDING_ALL: {
          const all: number = op.args.length > 0 ? op.args[0].d : 0;
          instance.padding(all);
          break;
        }
        case MOD_PADDING_SYMMETRIC: {
          const h: number = op.args.length > 0 ? op.args[0].d : 0;
          const v: number = op.args.length > 1 ? op.args[1].d : 0;
          instance.padding({ left: h, right: h, top: v, bottom: v });
          break;
        }
        case MOD_WIDTH_PERCENT: {
          const pct: number = op.args.length > 0 ? op.args[0].d : 100;
          instance.width(pct.toString() + '%');
          break;
        }
        case MOD_HEIGHT: {
          const h: number = op.args.length > 0 ? op.args[0].d : 0;
          instance.height(h);
          break;
        }
        case MOD_BACKGROUND_COLOR: {
          const col: number = op.args.length > 0 ? op.args[0].c : 0;
          instance.backgroundColor(argbToHex(col));
          break;
        }
        case MOD_BORDER_RADIUS: {
          const radius: number = op.args.length > 0 ? op.args[0].d : 0;
          effectiveRadius = radius;
          instance.borderRadius(radius);
          break;
        }
        case MOD_BORDER: {
          const w: number = op.args.length > 0 ? op.args[0].d : 1;
          const col: number = op.args.length > 1 ? op.args[1].c : 0;
          hasBorderOp = true;
          instance.borderWidth(w);
          instance.borderColor(argbToHex(col));
          if (effectiveRadius >= 0) {
            instance.borderRadius(effectiveRadius);
          }
          break;
        }
        case MOD_OPACITY: {
          const alpha: number = op.args.length > 0 ? op.args[0].d : 1;
          instance.opacity(alpha);
          break;
        }
        case MOD_WEIGHT: {
          const w: number = op.args.length > 0 ? op.args[0].d : 1;
          instance.layoutWeight(w);
          break;
        }
        case MOD_ON_CLICK: {
          const token: number = op.args.length > 0 ? op.args[0].h : 0;
          const nodeId: number = this.nodeId;
          const store: ArkUIWireStore = this.store;
          const cb: (json: string) => void = this.onEventJson;
          instance.onClick(() => {
            store.dispatchAction(nodeId, 0, token, cb);
          });
          break;
        }
        default:
          break;
      }
    }
    if (!hasBorderOp && this.defaultBorderWidth >= 0) {
      instance.borderWidth(this.defaultBorderWidth);
      instance.borderColor(this.defaultBorderColor.length > 0 ? this.defaultBorderColor : '#00000000');
    }
    if (effectiveRadius >= 0) {
      instance.borderRadius(effectiveRadius);
    }
  }
}

function makeModifier(
  node: WireNode,
  store: ArkUIWireStore,
  onEventJson: (json: string) => void
): WireCommonModifier {
  return new WireCommonModifier(node.modifiers, node.nodeId, store, onEventJson);
}

function makeBorderedModifier(
  node: WireNode,
  store: ArkUIWireStore,
  onEventJson: (json: string) => void,
  defaultBorderRadius: number,
  defaultBorderWidth: number,
  defaultBorderColor: string
): WireCommonModifier {
  return new WireCommonModifier(
    node.modifiers,
    node.nodeId,
    store,
    onEventJson,
    defaultBorderRadius,
    defaultBorderWidth,
    defaultBorderColor
  );
}

@Component
export struct ArkUIToolkitRoot {
  store: ArkUIWireStore = new ArkUIWireStore();
  @Prop @Watch('onRevisionChange') revision: number = 0;
  @Provide('arkuiRevision') providedRevision: number = 0;
  @Provide({ allowOverride: 'arkuiTheme' }) providedTheme: WireActiveTheme = new WireActiveTheme();
  @State private rootNodeId: number = 0;
  @State private isTerminated: boolean = false;
  @State private errorText: string = '';
  @Prop isRTL: boolean = false;
  @Prop contentColor: string = '#FF182431';
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncRoot();
  }

  private onRevisionChange(): void {
    this.syncRoot();
  }

  private syncRoot(): void {
    this.providedRevision = this.revision;
    this.isTerminated = this.store.terminated;
    this.errorText = this.store.terminationError;
    this.rootNodeId = this.store.root !== null ? this.store.root.nodeId : 0;
  }

  build() {
    Column() {
      if (this.isTerminated) {
        Text(this.errorText.length > 0 ? this.errorText : 'SwiftArkUI session terminated')
          .fontColor('#FFB3261E')
          .fontSize(14)
          .padding(16)
      } else if (this.rootNodeId !== 0) {
        ArkWireNodeHost({
          store: this.store,
          targetNodeId: this.rootNodeId,
          isRTL: this.isRTL,
          contentColor: this.contentColor,
          surfaceColor: '#FFFFFFFF',
          dividerColor: '#1F182431',
          brandColor: '#FF0A59F7',
          onEventJson: this.onEventJson
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}

@Component
struct ArkWireThemeHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @Provide({ allowOverride: 'arkuiTheme' }) providedTheme: WireActiveTheme = new WireActiveTheme();
  @State private darkMode: boolean = false;
  @State private themeObject: CustomTheme = new WireCustomTheme(new WireThemeColors());
  @State private themeBgColor: string = '#FFFFFFFF';
  @State private themeContentColor: string = '#FF182431';
  @State private themeSurfaceColor: string = '#FFFFFFFF';
  @State private themeDividerColor: string = '#1F182431';
  @State private themeBrandColor: string = '#FF0A59F7';
  @State private childrenNodes: WireNode[] = [];
  @State private hostNode: WireNode | null = null;
  @Prop isRTL: boolean = false;
  private lastSyncedDarkMode: number = -1;
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private syncSystemBars(dark: boolean): void {
    const modeCode: number = dark ? 1 : 0;
    if (this.lastSyncedDarkMode === modeCode) {
      return;
    }
    this.lastSyncedDarkMode = modeCode;
    try {
      if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
        const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
        if (hostCtx !== undefined) {
          window.getLastWindow(hostCtx).then((win: window.Window) => {
            const barContent: string = dark ? '#FFFFFFFF' : '#FF000000';
            win.setWindowSystemBarProperties({
              statusBarContentColor: barContent,
              navigationBarContentColor: barContent
            }).catch(() => {});
          }).catch(() => {});
        }
      }
    } catch (_err) {
      // System bar synchronization is best-effort when running headless.
    }
  }

  private syncState(): void {
    if (this.providedRevision < 0) {
      return;
    }
    const found: WireNode | null = this.store.findNode(this.targetNodeId);
    this.hostNode = found;
    if (found === null) {
      this.childrenNodes = [];
      return;
    }
    const dark: boolean = getBoolProp(found, PROP_DARK_MODE, false);
    const brandHex: string = getColorPropHex(found, PROP_BRAND, '#FF0A59F7');
    const warningHex: string = getColorPropHex(found, PROP_WARNING, '#FFED6F21');
    const alertHex: string = getColorPropHex(found, PROP_ALERT, '#FFE84026');
    const confirmHex: string = getColorPropHex(found, PROP_CONFIRM, '#FF64BB5C');
    const fontPrimaryHex: string = getColorPropHex(found, PROP_FONT_PRIMARY, dark ? '#E5FFFFFF' : '#FF182431');
    const fontSecondaryHex: string = getColorPropHex(found, PROP_FONT_SECONDARY, dark ? '#99FFFFFF' : '#99182431');
    const fontTertiaryHex: string = getColorPropHex(found, PROP_FONT_TERTIARY, dark ? '#66FFFFFF' : '#66182431');
    const fontEmphasizeHex: string = getColorPropHex(found, PROP_FONT_EMPHASIZE, brandHex);
    const fontOnPrimaryHex: string = getColorPropHex(found, PROP_FONT_ON_PRIMARY, '#FFFFFFFF');
    const iconPrimaryHex: string = getColorPropHex(found, PROP_ICON_PRIMARY, fontPrimaryHex);
    const iconSecondaryHex: string = getColorPropHex(found, PROP_ICON_SECONDARY, fontSecondaryHex);
    const iconEmphasizeHex: string = getColorPropHex(found, PROP_ICON_EMPHASIZE, brandHex);
    const iconOnPrimaryHex: string = getColorPropHex(found, PROP_ICON_ON_PRIMARY, fontOnPrimaryHex);
    const bgPrimaryHex: string = getColorPropHex(found, PROP_BACKGROUND_PRIMARY, dark ? '#FF000000' : '#FFFFFFFF');
    const bgSecondaryHex: string = getColorPropHex(found, PROP_BACKGROUND_SECONDARY, dark ? '#FF191A1C' : '#FFF1F3F5');
    const compBgPrimaryHex: string = getColorPropHex(found, PROP_COMP_BACKGROUND_PRIMARY, dark ? '#FF191A1C' : '#FFFFFFFF');
    const bgTertiaryHex: string = getColorPropHex(found, PROP_BACKGROUND_TERTIARY, dark ? compBgPrimaryHex : '#FFE5E5EA');
    const compBgSecondaryHex: string = getColorPropHex(found, PROP_COMP_BACKGROUND_SECONDARY, dark ? '#1AFFFFFF' : '#0D182431');
    const compBgTertiaryHex: string = getColorPropHex(found, PROP_COMP_BACKGROUND_TERTIARY, dark ? '#26FFFFFF' : '#19182431');
    const compDividerHex: string = getColorPropHex(found, PROP_COMP_DIVIDER, dark ? '#33FFFFFF' : '#1F182431');

    const palette: WireThemeColors = new WireThemeColors();
    palette.brand = brandHex;
    palette.warning = warningHex;
    palette.alert = alertHex;
    palette.confirm = confirmHex;
    palette.fontPrimary = fontPrimaryHex;
    palette.fontSecondary = fontSecondaryHex;
    palette.fontTertiary = fontTertiaryHex;
    palette.fontEmphasize = fontEmphasizeHex;
    palette.fontOnPrimary = fontOnPrimaryHex;
    palette.iconPrimary = iconPrimaryHex;
    palette.iconSecondary = iconSecondaryHex;
    palette.iconEmphasize = iconEmphasizeHex;
    palette.iconOnPrimary = iconOnPrimaryHex;
    palette.backgroundPrimary = bgPrimaryHex;
    palette.backgroundSecondary = bgSecondaryHex;
    palette.backgroundTertiary = bgTertiaryHex;
    palette.compBackgroundPrimary = compBgPrimaryHex;
    palette.compBackgroundSecondary = compBgSecondaryHex;
    palette.compBackgroundTertiary = compBgTertiaryHex;
    palette.compDivider = compDividerHex;

    const customTheme: CustomTheme = new WireCustomTheme(palette);
    const nextTheme: WireActiveTheme = new WireActiveTheme();
    nextTheme.darkMode = dark;
    nextTheme.revision = this.providedRevision;
    nextTheme.brand = brandHex;
    nextTheme.warning = warningHex;
    nextTheme.alert = alertHex;
    nextTheme.fontPrimary = fontPrimaryHex;
    nextTheme.fontSecondary = fontSecondaryHex;
    nextTheme.fontTertiary = fontTertiaryHex;
    nextTheme.fontOnPrimary = fontOnPrimaryHex;
    nextTheme.backgroundPrimary = bgPrimaryHex;
    nextTheme.backgroundSecondary = bgSecondaryHex;
    nextTheme.backgroundTertiary = bgTertiaryHex;
    nextTheme.compBackgroundPrimary = compBgPrimaryHex;
    nextTheme.compBackgroundSecondary = compBgSecondaryHex;
    nextTheme.compBackgroundTertiary = compBgTertiaryHex;
    nextTheme.compDivider = compDividerHex;
    nextTheme.themeObject = customTheme;

    this.darkMode = dark;
    this.themeObject = customTheme;
    this.themeBgColor = bgPrimaryHex;
    this.themeContentColor = fontPrimaryHex;
    this.themeSurfaceColor = compBgPrimaryHex;
    this.themeDividerColor = compDividerHex;
    this.themeBrandColor = brandHex;
    this.providedTheme = nextTheme;
    this.childrenNodes = found.children;
    this.syncSystemBars(dark);
  }

  build() {
    WithTheme({
      theme: this.themeObject,
      colorMode: this.darkMode ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
    }) {
      Column() {
        ForEach(
          this.childrenNodes,
          (child: WireNode) => {
            ArkWireNodeHost({
              store: this.store,
              targetNodeId: child.nodeId,
              isRTL: this.isRTL,
              contentColor: this.themeContentColor,
              surfaceColor: this.themeSurfaceColor,
              dividerColor: this.themeDividerColor,
              brandColor: this.themeBrandColor,
              onEventJson: this.onEventJson
            })
          },
          (child: WireNode): string => child.nodeId.toString()
        )
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.themeBgColor)
      .attributeModifier(
        this.hostNode !== null
          ? makeModifier(this.hostNode as WireNode, this.store, this.onEventJson)
          : new WireCommonModifier([], this.targetNodeId, this.store, this.onEventJson)
      )
    }
  }
}

@Component
struct ArkWireSegmentButtonHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @Consume('arkuiTheme') @Watch('syncState') activeTheme: WireActiveTheme;
  @State private optionLabels: string[] = [];
  @State private segmentOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: '' }, { text: '' }]
  });
  @State private selectedIndexes: number[] = [0];
  @State private hostNode: WireNode | null = null;
  private lastOptionsKey: string = '';
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private syncState(): void {
    if (this.providedRevision < 0) {
      return;
    }
    const found: WireNode | null = this.store.findNode(this.targetNodeId);
    this.hostNode = found;
    if (found === null) {
      return;
    }
    const labels: string[] = getStringListProp(found, PROP_OPTIONS);
    const idx: number = this.store.effectiveInt(found, PROP_SELECTED_INDEX, 0);
    this.optionLabels = labels;
    if (labels.length >= 2) {
      const nextKey: string = labels.join('\\u001f') +
        '|' + this.activeTheme.revision.toString() +
        '|' + (this.activeTheme.darkMode ? '1' : '0') +
        '|' + this.activeTheme.fontSecondary +
        '|' + this.activeTheme.fontPrimary +
        '|' + this.activeTheme.compBackgroundSecondary +
        '|' + this.activeTheme.compBackgroundPrimary;
      if (nextKey !== this.lastOptionsKey) {
        this.lastOptionsKey = nextKey;
        this.segmentOptions = SegmentButtonOptions.tab({
          buttons: buildSegmentTuple(labels),
          fontColor: this.activeTheme.fontSecondary,
          selectedFontColor: this.activeTheme.fontPrimary,
          backgroundColor: this.activeTheme.compBackgroundSecondary,
          selectedBackgroundColor: this.activeTheme.compBackgroundPrimary
        });
      }
    }
    if (this.selectedIndexes.length !== 1 || this.selectedIndexes[0] !== idx) {
      this.selectedIndexes = [idx];
    }
  }

  build() {
    if (this.optionLabels.length >= 2 && this.hostNode !== null) {
      SegmentButton({
        options: this.segmentOptions,
        selectedIndexes: $selectedIndexes,
        onItemClicked: (index: number) => {
          if (this.hostNode !== null) {
            this.store.dispatchControlledInt(
              this.hostNode as WireNode,
              PROP_SELECTED_INDEX,
              getHandlerProp(this.hostNode as WireNode, PROP_ON_SELECT),
              index,
              this.onEventJson
            );
          }
        }
      })
        .attributeModifier(makeModifier(this.hostNode as WireNode, this.store, this.onEventJson))
    } else if (this.hostNode !== null) {
      Row({ space: 8 }) {
        ForEach(
          this.optionLabels,
          (label: string, idx: number) => {
            Button(label, {
              type: ButtonType.Capsule,
              buttonStyle: (this.selectedIndexes.length > 0 && this.selectedIndexes[0] === idx)
                ? ButtonStyleMode.EMPHASIZED
                : ButtonStyleMode.NORMAL
            })
              .onClick(() => {
                if (this.hostNode !== null) {
                  this.store.dispatchControlledInt(
                    this.hostNode as WireNode,
                    PROP_SELECTED_INDEX,
                    getHandlerProp(this.hostNode as WireNode, PROP_ON_SELECT),
                    idx,
                    this.onEventJson
                  );
                }
              })
          },
          (label: string, idx: number): string => idx.toString() + ':' + label
        )
      }
      .attributeModifier(makeModifier(this.hostNode as WireNode, this.store, this.onEventJson))
    }
  }
}

@Component
struct ArkWireSheetHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @Consume('arkuiTheme') activeTheme: WireActiveTheme;
  @State private sheetVisible: boolean = false;
  @State private sheetDetent: number = 0;
  @State private sheetTitle: string = '';
  @State private anchorChildren: WireNode[] = [];
  @State private hostNode: WireNode | null = null;
  @Prop isRTL: boolean = false;
  @Prop contentColor: string = '#FF182431';
  @Prop surfaceColor: string = '#FFFFFFFF';
  @Prop dividerColor: string = '#1F182431';
  @Prop brandColor: string = '#FF0A59F7';
  private lastPresentationToken: number = -1;
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private sheetSurfaceHex(): string {
    return this.activeTheme.darkMode
      ? this.activeTheme.backgroundTertiary
      : this.activeTheme.compBackgroundPrimary;
  }

  private syncState(): void {
    if (this.providedRevision < 0) {
      return;
    }
    const found: WireNode | null = this.store.findNode(this.targetNodeId);
    this.hostNode = found;
    if (found === null) {
      this.sheetVisible = false;
      this.anchorChildren = [];
      return;
    }
    const presented: boolean = getBoolProp(found, PROP_IS_PRESENTED, false);
    const token: number = getIntProp(found, PROP_PRESENTATION_TOKEN, 0);
    this.sheetDetent = getEnumProp(found, PROP_DETENT, 0);
    this.sheetTitle = getStringProp(found, PROP_TITLE, '');
    this.anchorChildren = found.children;
    if (presented) {
      if (!this.sheetVisible || token !== this.lastPresentationToken) {
        this.lastPresentationToken = token;
        this.sheetVisible = true;
      }
    } else {
      this.sheetVisible = false;
    }
  }

  @Builder
  renderSheetBody() {
    WithTheme({
      theme: this.activeTheme.themeObject,
      colorMode: this.activeTheme.darkMode ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
    }) {
      Column({ space: 12 }) {
        if (this.sheetTitle.length > 0) {
          Text(this.sheetTitle)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.activeTheme.fontPrimary)
            .width('100%')
            .padding({ right: 44 })
        }
        ArkWireSlotHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          slotId: SLOT_SHEET_CONTENT,
          isRTL: this.isRTL,
          contentColor: this.activeTheme.fontPrimary,
          surfaceColor: this.activeTheme.compBackgroundPrimary,
          dividerColor: this.activeTheme.compDivider,
          brandColor: this.activeTheme.brand,
          onEventJson: this.onEventJson
        })
      }
      .width('100%')
      .padding(16)
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(this.sheetSurfaceHex())
    }
  }

  build() {
    Stack() {
      ForEach(
        this.anchorChildren,
        (child: WireNode) => {
          ArkWireNodeHost({
            store: this.store,
            targetNodeId: child.nodeId,
            isRTL: this.isRTL,
            contentColor: this.contentColor,
            surfaceColor: this.surfaceColor,
            dividerColor: this.dividerColor,
            brandColor: this.brandColor,
            onEventJson: this.onEventJson
          })
        },
        (child: WireNode): string => child.nodeId.toString()
      )
    }
    .bindSheet(this.sheetVisible, this.renderSheetBody(), {
      detents: [mapSheetSize(this.sheetDetent)],
      dragBar: true,
      backgroundColor: this.sheetSurfaceHex(),
      onDisappear: () => {
        const wasVisible: boolean = this.sheetVisible;
        this.sheetVisible = false;
        if (wasVisible && this.hostNode !== null) {
          this.store.dispatchAction(
            this.targetNodeId,
            PROP_ON_DISMISS,
            getHandlerProp(this.hostNode as WireNode, PROP_ON_DISMISS),
            this.onEventJson
          );
        }
      }
    })
    .attributeModifier(
      this.hostNode !== null
        ? makeModifier(this.hostNode as WireNode, this.store, this.onEventJson)
        : new WireCommonModifier([], this.targetNodeId, this.store, this.onEventJson)
    )
  }
}

@Component
struct ArkWireNavigationHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @Consume('arkuiTheme') activeTheme: WireActiveTheme;
  @State private hostNode: WireNode | null = null;
  @State private navTitle: string = '';
  @State private navTitleMode: number = 2;
  @State private showBack: boolean = false;
  @State private hasNavMenus: boolean = false;
  @State private toastMessage: string = '';
  @State @Watch('onToastRevisionChange') private toastRevision: number = 0;
  private lastShownToastRevision: number = 0;
  @Prop isRTL: boolean = false;
  @Prop contentColor: string = '#FF182431';
  @Prop surfaceColor: string = '#FFFFFFFF';
  @Prop dividerColor: string = '#1F182431';
  @Prop brandColor: string = '#FF0A59F7';
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private onToastRevisionChange(): void {
    if (this.toastRevision > 0 && this.toastMessage.length > 0 && this.toastRevision !== this.lastShownToastRevision) {
      this.lastShownToastRevision = this.toastRevision;
      try {
        this.getUIContext().getPromptAction().showToast({
          message: this.toastMessage,
          duration: 2000
        });
      } catch (_err) {
        // Toast presentation is best-effort when running headless.
      }
    }
  }

  private syncState(): void {
    if (this.providedRevision < 0) {
      return;
    }
    const found: WireNode | null = this.store.findNode(this.targetNodeId);
    this.hostNode = found;
    if (found === null) {
      return;
    }
    this.navTitle = getStringProp(found, PROP_TITLE, '');
    this.navTitleMode = getEnumProp(found, PROP_TITLE_MODE, 2);
    this.showBack = getBoolProp(found, PROP_SHOW_BACK, false);
    this.hasNavMenus = getSlotChildren(found, SLOT_MENUS).length > 0;
    this.toastMessage = getStringProp(found, PROP_TOAST_MESSAGE, '');
    const nextToastRev: number = getIntProp(found, PROP_TOAST_REVISION, 0);
    if (nextToastRev !== this.toastRevision) {
      this.toastRevision = nextToastRev;
    }
  }

  @Builder
  renderNavigationMenus() {
    Row({ space: 8 }) {
      ArkWireSlotHost({
        store: this.store,
        targetNodeId: this.targetNodeId,
        slotId: SLOT_MENUS,
        isRTL: this.isRTL,
        contentColor: this.contentColor,
        surfaceColor: this.surfaceColor,
        dividerColor: this.dividerColor,
        brandColor: this.brandColor,
        onEventJson: this.onEventJson
      })
    }
  }

  @Builder
  renderBackHeaderTitle() {
    Row({ space: 10 }) {
      Button({
        type: ButtonType.Circle,
        buttonStyle: ButtonStyleMode.NORMAL
      }) {
        Path()
          .width(20)
          .height(20)
          .commands(
            scaleSvgPathForArkUI(
              'M15.41,7.41L14,6l-6,6l6,6l1.41-1.41L10.83,12Z',
              24,
              24,
              20,
              this.getUIContext().vp2px(1)
            )
          )
          .fill(this.activeTheme.fontPrimary)
      }
      .width(36)
      .height(36)
      .backgroundColor(this.activeTheme.compBackgroundSecondary)
      .onClick(() => {
        if (this.hostNode !== null) {
          const backTok: number = getHandlerProp(this.hostNode as WireNode, PROP_ON_BACK);
          if (backTok !== 0) {
            this.store.dispatchAction(this.targetNodeId, PROP_ON_BACK, backTok, this.onEventJson);
          }
        }
      })

      Text(this.navTitle)
        .fontSize(this.navTitleMode === 1 ? 24 : 20)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.activeTheme.fontPrimary)
        .maxLines(1)
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 12 })
    .height('100%')
  }

  build() {
    if (this.hostNode !== null) {
      if (this.showBack && this.hasNavMenus) {
        Navigation() {
          ArkWireSlotHost({
            store: this.store,
            targetNodeId: this.targetNodeId,
            slotId: SLOT_CONTENT,
            isRTL: this.isRTL,
            contentColor: this.contentColor,
            surfaceColor: this.surfaceColor,
            dividerColor: this.dividerColor,
            brandColor: this.brandColor,
            onEventJson: this.onEventJson
          })
        }
        .title(this.renderBackHeaderTitle())
        .titleMode(mapTitleMode(this.navTitleMode))
        .hideBackButton(true)
        .menus(this.renderNavigationMenus())
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.hostNode as WireNode, this.store, this.onEventJson))
      } else if (this.showBack) {
        Navigation() {
          ArkWireSlotHost({
            store: this.store,
            targetNodeId: this.targetNodeId,
            slotId: SLOT_CONTENT,
            isRTL: this.isRTL,
            contentColor: this.contentColor,
            surfaceColor: this.surfaceColor,
            dividerColor: this.dividerColor,
            brandColor: this.brandColor,
            onEventJson: this.onEventJson
          })
        }
        .title(this.renderBackHeaderTitle())
        .titleMode(mapTitleMode(this.navTitleMode))
        .hideBackButton(true)
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.hostNode as WireNode, this.store, this.onEventJson))
      } else if (this.hasNavMenus) {
        Navigation() {
          ArkWireSlotHost({
            store: this.store,
            targetNodeId: this.targetNodeId,
            slotId: SLOT_CONTENT,
            isRTL: this.isRTL,
            contentColor: this.contentColor,
            surfaceColor: this.surfaceColor,
            dividerColor: this.dividerColor,
            brandColor: this.brandColor,
            onEventJson: this.onEventJson
          })
        }
        .title(this.navTitle)
        .titleMode(mapTitleMode(this.navTitleMode))
        .hideBackButton(true)
        .menus(this.renderNavigationMenus())
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.hostNode as WireNode, this.store, this.onEventJson))
      } else {
        Navigation() {
          ArkWireSlotHost({
            store: this.store,
            targetNodeId: this.targetNodeId,
            slotId: SLOT_CONTENT,
            isRTL: this.isRTL,
            contentColor: this.contentColor,
            surfaceColor: this.surfaceColor,
            dividerColor: this.dividerColor,
            brandColor: this.brandColor,
            onEventJson: this.onEventJson
          })
        }
        .title(this.navTitle)
        .titleMode(mapTitleMode(this.navTitleMode))
        .hideBackButton(true)
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.hostNode as WireNode, this.store, this.onEventJson))
      }
    }
  }
}

@Component
struct ArkWireModalHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @Consume('arkuiTheme') activeTheme: WireActiveTheme;
  private wasPresented: boolean = false;
  private lastToken: number = -1;
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private syncState(): void {
    if (this.providedRevision < 0) {
      return;
    }
    const found: WireNode | null = this.store.findNode(this.targetNodeId);
    if (found === null) {
      this.wasPresented = false;
      return;
    }
    const isPresented: boolean = getBoolProp(found, PROP_IS_PRESENTED, false);
    const token: number = getIntProp(found, PROP_PRESENTATION_TOKEN, 0);
    if (!isPresented) {
      this.wasPresented = false;
      return;
    }
    if (this.wasPresented && token === this.lastToken) {
      return;
    }
    this.wasPresented = true;
    this.lastToken = token;

    if (found.kindId === KIND_ALERT_DIALOG) {
      this.presentAlertDialog(found);
    } else if (found.kindId === KIND_ACTION_SHEET) {
      this.presentActionSheet(found);
    }
  }

  private presentAlertDialog(node: WireNode): void {
    const title: string = getStringProp(node, PROP_TITLE, '');
    const message: string = getStringProp(node, PROP_MESSAGE, '');
    const confirmLabel: string = getStringProp(node, PROP_CONFIRM_LABEL, 'OK');
    const dismissLabel: string = getStringProp(node, PROP_DISMISS_LABEL, '');
    const isDestructive: boolean = getBoolProp(node, PROP_IS_DESTRUCTIVE, false);
    const confirmToken: number = getHandlerProp(node, PROP_ON_CONFIRM);
    const dismissToken: number = getHandlerProp(node, PROP_ON_DISMISS);
    const nodeId: number = node.nodeId;
    const store: ArkUIWireStore = this.store;
    const cb: (json: string) => void = this.onEventJson;

    const dialogBg: string = this.activeTheme.darkMode
      ? this.activeTheme.backgroundTertiary
      : this.activeTheme.compBackgroundPrimary;

    if (dismissLabel.length > 0) {
      this.getUIContext().showAlertDialog({
        title: title,
        message: message,
        autoCancel: true,
        backgroundColor: dialogBg,
        backgroundBlurStyle: BlurStyle.NONE,
        primaryButton: {
          value: dismissLabel,
          fontColor: this.activeTheme.fontSecondary,
          action: () => {
            store.dispatchAction(nodeId, PROP_ON_DISMISS, dismissToken, cb);
          }
        },
        secondaryButton: {
          value: confirmLabel,
          fontColor: isDestructive ? this.activeTheme.alert : this.activeTheme.brand,
          action: () => {
            store.dispatchAction(nodeId, PROP_ON_CONFIRM, confirmToken, cb);
          }
        },
        cancel: () => {
          store.dispatchAction(nodeId, PROP_ON_DISMISS, dismissToken, cb);
        }
      });
    } else {
      this.getUIContext().showAlertDialog({
        title: title,
        message: message,
        autoCancel: true,
        backgroundColor: dialogBg,
        backgroundBlurStyle: BlurStyle.NONE,
        confirm: {
          value: confirmLabel,
          fontColor: isDestructive ? this.activeTheme.alert : this.activeTheme.brand,
          action: () => {
            store.dispatchAction(nodeId, PROP_ON_CONFIRM, confirmToken, cb);
          }
        },
        cancel: () => {
          store.dispatchAction(nodeId, PROP_ON_DISMISS, dismissToken, cb);
        }
      });
    }
  }

  private presentActionSheet(node: WireNode): void {
    const title: string = getStringProp(node, PROP_TITLE, '');
    const message: string = getStringProp(node, PROP_MESSAGE, '');
    const items: string[] = getStringListProp(node, PROP_ITEMS);
    const cancelLabel: string = getStringProp(node, PROP_CANCEL_LABEL, 'Cancel');
    const selectToken: number = getHandlerProp(node, PROP_ON_SELECT);
    const dismissToken: number = getHandlerProp(node, PROP_ON_DISMISS);
    const nodeId: number = node.nodeId;
    const store: ArkUIWireStore = this.store;
    const cb: (json: string) => void = this.onEventJson;

    const sheets: SheetInfo[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const idx: number = i;
      const itemTitle: string = items[i];
      const info: SheetInfo = {
        title: itemTitle,
        action: () => {
          store.dispatchActionWithValue(
            nodeId,
            PROP_ON_SELECT,
            selectToken,
            WireValue.makeInt(idx),
            cb
          );
        }
      };
      sheets.push(info);
    }

    const sheetBg: string = this.activeTheme.darkMode
      ? this.activeTheme.backgroundTertiary
      : this.activeTheme.compBackgroundPrimary;

    this.getUIContext().showActionSheet({
      title: title,
      message: message,
      autoCancel: true,
      backgroundColor: sheetBg,
      backgroundBlurStyle: BlurStyle.NONE,
      sheets: sheets,
      confirm: cancelLabel.length > 0 ? {
        value: cancelLabel,
        action: () => {
          store.dispatchAction(nodeId, PROP_ON_DISMISS, dismissToken, cb);
        }
      } : undefined,
      cancel: () => {
        store.dispatchAction(nodeId, PROP_ON_DISMISS, dismissToken, cb);
      }
    });
  }

  build() {
    Column()
      .width(0)
      .height(0)
  }
}

@Component
struct ArkWireSlotHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  slotId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @State private slotChildren: WireNode[] = [];
  @Prop isRTL: boolean = false;
  @Prop contentColor: string = '#FF182431';
  @Prop surfaceColor: string = '#FFFFFFFF';
  @Prop dividerColor: string = '#1F182431';
  @Prop brandColor: string = '#FF0A59F7';
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private syncState(): void {
    const owner: WireNode | null = this.store.findNode(this.targetNodeId);
    if (owner === null || this.providedRevision < 0) {
      this.slotChildren = [];
      return;
    }
    this.slotChildren = getSlotChildren(owner, this.slotId);
  }

  build() {
    if (this.slotId === SLOT_CONTENT) {
      Column() {
        ForEach(
          this.slotChildren,
          (child: WireNode) => {
            ArkWireNodeHost({
              store: this.store,
              targetNodeId: child.nodeId,
              isRTL: this.isRTL,
              contentColor: this.contentColor,
              surfaceColor: this.surfaceColor,
              dividerColor: this.dividerColor,
              brandColor: this.brandColor,
              onEventJson: this.onEventJson
            })
          },
          (child: WireNode): string => child.nodeId.toString()
        )
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Start)
    } else {
      Column() {
        ForEach(
          this.slotChildren,
          (child: WireNode) => {
            ArkWireNodeHost({
              store: this.store,
              targetNodeId: child.nodeId,
              isRTL: this.isRTL,
              contentColor: this.contentColor,
              surfaceColor: this.surfaceColor,
              dividerColor: this.dividerColor,
              brandColor: this.brandColor,
              onEventJson: this.onEventJson
            })
          },
          (child: WireNode): string => child.nodeId.toString()
        )
      }
      .width('100%')
    }
  }
}

@Component
struct ArkWireTabBarHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  tabNodeId: number = 0;
  tabsOwnerId: number = 0;
  tabPosition: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @State private selected: boolean = false;
  @State private labelText: string = '';
  @State private firstIconNodeId: number = 0;
  @Prop isRTL: boolean = false;
  @Prop brandColor: string = '#FF0A59F7';
  @Prop inactiveColor: string = '#99182431';
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private syncState(): void {
    const tabsNode: WireNode | null = this.store.findNode(this.tabsOwnerId);
    if (tabsNode === null || this.providedRevision < 0) {
      this.selected = this.tabPosition === 0;
    } else {
      this.selected = this.store.effectiveInt(tabsNode, PROP_INDEX, 0) === this.tabPosition;
    }
    const tabNode: WireNode | null = this.store.findNode(this.tabNodeId);
    if (tabNode === null) {
      this.labelText = '';
      this.firstIconNodeId = 0;
    } else {
      this.labelText = getStringProp(tabNode, PROP_TAB_LABEL, '');
      const icons: WireNode[] = getSlotChildren(tabNode, SLOT_TAB_ICON);
      this.firstIconNodeId = icons.length > 0 ? icons[0].nodeId : 0;
    }
  }

  build() {
    Column({ space: 4 }) {
      if (this.firstIconNodeId !== 0) {
        ArkWireNodeHost({
          store: this.store,
          targetNodeId: this.firstIconNodeId,
          isRTL: this.isRTL,
          contentColor: this.selected ? this.brandColor : this.inactiveColor,
          surfaceColor: '#FFFFFFFF',
          dividerColor: '#1F182431',
          brandColor: this.brandColor,
          onEventJson: this.onEventJson
        })
      }
      Text(this.labelText)
        .fontSize(12)
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.selected ? this.brandColor : this.inactiveColor)
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .height('100%')
  }
}

@Component
struct ArkWireNodeHost {
  store: ArkUIWireStore = new ArkUIWireStore();
  targetNodeId: number = 0;
  @Consume('arkuiRevision') @Watch('syncState') providedRevision: number;
  @Consume('arkuiTheme') activeTheme: WireActiveTheme;
  @State private node: WireNode | null = null;
  @State private nodeKind: number = 0;
  @State private nodeChildren: WireNode[] = [];
  @State private navTitle: string = '';
  @State private tabsBarPosition: number = 1;
  @State private effectiveIntVal: number = 0;
  @State private effectiveBoolVal: boolean = false;
  @State private effectiveDoubleVal: number = 0;
  @State private effectiveStringVal: string = '';
  @State private buttonLabel: string = '';
  @State private buttonType: number = 0;
  @State private buttonStyle: number = 0;
  @State private controlEnabled: boolean = true;
  @State private toggleType: number = 0;
  @State private spaceVal: number = 0;
  @State private alignItemsVal: number = 0;
  @State private textContent: string = '';
  @State private textFontSize: number = 16;
  @State private textFontWeight: number = 0;
  @State private textColorHex: string = '';
  @State private textMaxLines: number = 1000;
  @State private listItemTitle: string = '';
  @State private listItemSubtitle: string = '';
  @State private listItemLeading: WireNode[] = [];
  @State private listItemTrailing: WireNode[] = [];
  @State private vectorData: WireVector | null = null;
  @State private vectorLayers: WireVectorLayer[] = [];
  @State private vectorSize: number = 24;
  @State private stackAlign: number = 0;
  @State private blankMin: number = 0;
  @State private hasBlankMin: boolean = false;
  @State private cardVariant: number = 0;
  @State private cardRadius: number = 16;
  @State private dividerVertical: boolean = false;
  @State private dividerStroke: number = 1;
  @State private dividerColorHex: string = '';
  @State private progressValue: number = 0;
  @State private progressTotal: number = 100;
  @State private progressType: number = 0;
  @State private progressColorHex: string = '';
  @State private loadingEnabled: boolean = true;
  @State private hasBadgeCount: boolean = false;
  @State private badgeCount: number = 0;
  @State private badgeMaxCount: number = 99;
  @State private badgeValue: string = '';
  @State private badgeColorHex: string = '';
  @State private badgeTextColorHex: string = '';
  @State private badgePosition: number = 0;
  @State private chipLabel: string = '';
  @State private chipActivated: boolean = false;
  @State private chipAllowClose: boolean = false;
  @State private gridColumns: number = 2;
  @State private gridMinColumnWidth: number = 0;
  @State private gridAdaptiveColumns: number = 0;
  @State private gridColumnsGap: number = 0;
  @State private gridRowsGap: number = 0;
  @State private refreshActive: boolean = false;
  @State private checkboxName: string = '';
  @State private checkboxGroup: string = '';
  @State private radioValue: string = '';
  @State private radioGroup: string = '';
  @State private sliderMin: number = 0;
  @State private sliderMax: number = 100;
  @State private sliderStep: number = 1;
  @State private inputPlaceholder: string = '';
  @State private inputErrorText: string = '';
  @State private inputSupportingText: string = '';
  @State private inputEnterKeyType: number = 0;
  @State private inputSecure: boolean = false;
  @State private selectOptions: SelectOption[] = [];
  @State private selectLabels: string[] = [];
  @State private dateEpochSeconds: number = 0;
  @Prop insideSwipeListItem: boolean = false;
  @Prop isRTL: boolean = false;
  @Prop contentColor: string = '#FF182431';
  @Prop surfaceColor: string = '#FFFFFFFF';
  @Prop dividerColor: string = '#1F182431';
  @Prop brandColor: string = '#FF0A59F7';
  onEventJson: (json: string) => void = (_json: string) => {};

  aboutToAppear(): void {
    this.syncState();
  }

  private syncState(): void {
    if (this.providedRevision < 0) {
      this.node = null;
      this.nodeKind = 0;
      return;
    }
    const found: WireNode | null = this.store.findNode(this.targetNodeId);
    this.node = found;
    if (found === null) {
      this.nodeKind = 0;
      this.nodeChildren = [];
      return;
    }
    this.nodeKind = found.kindId;
    this.nodeChildren = found.children;
    switch (found.kindId) {
      case KIND_TABS:
        this.tabsBarPosition = getEnumProp(found, PROP_BAR_POSITION, 1);
        this.effectiveIntVal = this.store.effectiveInt(found, PROP_INDEX, 0);
        break;
      case KIND_BUTTON:
        this.buttonLabel = getStringProp(found, PROP_LABEL, '');
        this.buttonType = getEnumProp(found, PROP_TYPE, 0);
        this.buttonStyle = getEnumProp(found, PROP_BUTTON_STYLE, 0);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_ICON_BUTTON:
        this.buttonStyle = getEnumProp(found, PROP_BUTTON_STYLE, 1);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_TOGGLE:
        this.toggleType = getEnumProp(found, PROP_TYPE, 0);
        this.effectiveBoolVal = this.store.effectiveBool(found, PROP_IS_ON, false);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_CHECKBOX:
        this.effectiveBoolVal = this.store.effectiveBool(found, PROP_SELECTED, false);
        this.checkboxName = getStringProp(found, PROP_NAME, '');
        this.checkboxGroup = getStringProp(found, PROP_GROUP, '');
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_RADIO:
        this.effectiveBoolVal = getBoolProp(found, PROP_CHECKED, false);
        this.radioValue = getStringProp(found, PROP_VALUE, '');
        this.radioGroup = getStringProp(found, PROP_GROUP, '');
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_SLIDER:
        this.effectiveDoubleVal = this.store.effectiveDouble(found, PROP_VALUE, 0);
        this.sliderMin = getDoubleProp(found, PROP_MIN, 0);
        this.sliderMax = getDoubleProp(found, PROP_MAX, 100);
        this.sliderStep = getDoubleProp(found, PROP_STEP, 1);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_TEXT_INPUT:
        this.effectiveStringVal = this.store.effectiveString(found, PROP_TEXT, '');
        this.inputPlaceholder = getStringProp(found, PROP_PLACEHOLDER, '');
        this.inputErrorText = getStringProp(found, PROP_ERROR_TEXT, '');
        this.inputSupportingText = getStringProp(found, PROP_SUPPORTING_TEXT, '');
        this.inputEnterKeyType = getEnumProp(found, PROP_ENTER_KEY_TYPE, 0);
        this.inputSecure = getBoolProp(found, PROP_IS_SECURE, false);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_SEARCH:
        this.effectiveStringVal = this.store.effectiveString(found, PROP_VALUE, '');
        this.inputPlaceholder = getStringProp(found, PROP_PLACEHOLDER, '');
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      case KIND_SELECT: {
        const labels: string[] = getStringListProp(found, PROP_OPTIONS);
        this.selectLabels = labels;
        this.selectOptions = buildSelectOptions(labels);
        this.effectiveIntVal = this.store.effectiveInt(found, PROP_SELECTED_INDEX, 0);
        this.inputPlaceholder = getStringProp(found, PROP_PLACEHOLDER, '');
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        break;
      }
      case KIND_DATE_PICKER:
        this.dateEpochSeconds = getDoubleProp(found, PROP_EPOCH_SECONDS, 0);
        break;
      case KIND_STACK:
        this.stackAlign = getEnumProp(found, PROP_ALIGN_CONTENT, 0);
        break;
      case KIND_BLANK:
        this.hasBlankMin = hasDoubleProp(found, PROP_MIN);
        this.blankMin = getDoubleProp(found, PROP_MIN, 0);
        break;
      case KIND_CARD:
        this.cardVariant = getEnumProp(found, PROP_VARIANT, 0);
        this.cardRadius = getDoubleProp(found, PROP_CORNER_RADIUS, 16);
        break;
      case KIND_DIVIDER:
        this.dividerVertical = getBoolProp(found, PROP_VERTICAL, false);
        this.dividerStroke = getDoubleProp(found, PROP_STROKE_WIDTH, 1);
        this.dividerColorHex = getColorPropHex(found, PROP_COLOR, '');
        break;
      case KIND_PROGRESS:
        this.progressValue = getDoubleProp(found, PROP_VALUE, 0);
        this.progressTotal = getDoubleProp(found, PROP_TOTAL, 100);
        this.progressType = getEnumProp(found, PROP_TYPE, 0);
        this.progressColorHex = getColorPropHex(found, PROP_COLOR, '');
        break;
      case KIND_LOADING_PROGRESS:
        this.progressColorHex = getColorPropHex(found, PROP_COLOR, '');
        this.loadingEnabled = getBoolProp(found, PROP_ENABLE_LOADING, true);
        break;
      case KIND_BADGE:
        this.hasBadgeCount = hasIntProp(found, PROP_COUNT);
        this.badgeCount = getIntProp(found, PROP_COUNT, 0);
        this.badgeMaxCount = getIntProp(found, PROP_MAX_COUNT, 99);
        this.badgeValue = getStringProp(found, PROP_VALUE, '');
        this.badgeColorHex = getColorPropHex(found, PROP_BADGE_COLOR, '#FFE84026');
        this.badgeTextColorHex = getColorPropHex(found, PROP_TEXT_COLOR, '#FFFFFFFF');
        this.badgePosition = getEnumProp(found, PROP_POSITION, 0);
        break;
      case KIND_CHIP:
        this.chipLabel = getStringProp(found, PROP_LABEL, '');
        this.chipActivated = getBoolProp(found, PROP_ACTIVATED, false);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
        this.chipAllowClose = getBoolProp(found, PROP_ALLOW_CLOSE, false);
        break;
      case KIND_GRID:
        this.gridColumns = getIntProp(found, PROP_COLUMNS, 2);
        this.gridMinColumnWidth = getDoubleProp(found, PROP_MIN_COLUMN_WIDTH, 0);
        if (this.gridAdaptiveColumns <= 0) {
          this.gridAdaptiveColumns = this.gridColumns > 0 ? this.gridColumns : 2;
        }
        this.gridColumnsGap = getDoubleProp(found, PROP_COLUMNS_GAP, 0);
        this.gridRowsGap = getDoubleProp(found, PROP_ROWS_GAP, 0);
        break;
      case KIND_REFRESH:
        this.refreshActive = getBoolProp(found, PROP_IS_REFRESHING, false);
        break;
      case KIND_SWIPE_ROW:
        break;
      case KIND_LIST:
      case KIND_LIST_ITEM_GROUP:
        this.spaceVal = getDoubleProp(found, PROP_SPACE, 0);
        this.navTitle = getStringProp(found, PROP_HEADER, '');
        break;
      case KIND_LIST_ITEM:
        this.listItemTitle = getStringProp(found, PROP_TITLE, '');
        this.listItemSubtitle = getStringProp(found, PROP_SUBTITLE, '');
        this.listItemLeading = getSlotChildren(found, SLOT_LEADING);
        this.listItemTrailing = getSlotChildren(found, SLOT_TRAILING);
        break;
      case KIND_COLUMN:
        this.spaceVal = getDoubleProp(found, PROP_SPACE, 0);
        this.alignItemsVal = getEnumProp(found, PROP_ALIGN_ITEMS, 0);
        break;
      case KIND_ROW:
        this.spaceVal = getDoubleProp(found, PROP_SPACE, 0);
        this.alignItemsVal = getEnumProp(found, PROP_ALIGN_ITEMS, 1);
        break;
      case KIND_TEXT:
        this.textContent = getStringProp(found, PROP_CONTENT, '');
        this.textFontSize = getDoubleProp(found, PROP_FONT_SIZE, 16);
        this.textFontWeight = getEnumProp(found, PROP_FONT_WEIGHT, 0);
        this.textColorHex = getColorPropHex(found, PROP_FONT_COLOR, '');
        this.textMaxLines = getIntProp(found, PROP_MAX_LINES, 1000);
        break;
      case KIND_VECTOR_ICON: {
        const vec: WireVector | null = getVectorProp(found, PROP_VECTOR_PAYLOAD);
        this.vectorData = vec;
        this.vectorLayers = vec !== null ? vec.layers : [];
        this.vectorSize = getDoubleProp(found, PROP_SIZE, 24);
        break;
      }
      default:
        break;
    }
  }

  @Builder
  renderTabBarBuilder(tabNodeId: number, tabsOwnerId: number, tabPosition: number) {
    ArkWireTabBarHost({
      store: this.store,
      tabNodeId: tabNodeId,
      tabsOwnerId: tabsOwnerId,
      tabPosition: tabPosition,
      isRTL: this.isRTL,
      brandColor: this.activeTheme.brand,
      inactiveColor: this.activeTheme.fontSecondary,
      onEventJson: this.onEventJson
    })
  }

  @Builder
  renderGroupHeader(headerText: string) {
    Text(headerText)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.contentColor)
      .opacity(0.65)
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .width('100%')
  }

  @Builder
  renderSwipeActionButton(swipeNode: WireNode, isStart: boolean) {
    Button(
      isStart
        ? getStringProp(swipeNode, PROP_START_LABEL, 'Action')
        : getStringProp(swipeNode, PROP_END_LABEL, 'Delete'),
      {
        type: ButtonType.Normal,
        buttonStyle: ButtonStyleMode.EMPHASIZED
      }
    )
      .fontColor('#FFFFFFFF')
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .backgroundColor(
        isStart
          ? getColorPropHex(swipeNode, PROP_START_COLOR, this.activeTheme.brand)
          : getColorPropHex(swipeNode, PROP_END_COLOR, this.activeTheme.alert)
      )
      .height('100%')
      .padding({ left: 16, right: 16 })
      .onClick(() => {
        const propId: number = isStart ? PROP_ON_START_ACTION : PROP_ON_END_ACTION;
        const tok: number = getHandlerProp(swipeNode, propId);
        if (tok !== 0) {
          this.store.dispatchAction(swipeNode.nodeId, propId, tok, this.onEventJson);
        }
      })
  }

  private hasSwipeStart(swipeNode: WireNode): boolean {
    return hasStringProp(swipeNode, PROP_START_LABEL) || getHandlerProp(swipeNode, PROP_ON_START_ACTION) !== 0;
  }

  private hasSwipeEnd(swipeNode: WireNode): boolean {
    return hasStringProp(swipeNode, PROP_END_LABEL) || getHandlerProp(swipeNode, PROP_ON_END_ACTION) !== 0;
  }

  private makeSwipeOptions(swipeNode: WireNode): SwipeActionOptions {
    const hasStart: boolean = this.hasSwipeStart(swipeNode);
    const hasEnd: boolean = this.hasSwipeEnd(swipeNode);
    if (hasStart && hasEnd) {
      return {
        start: () => {
          this.renderSwipeActionButton(swipeNode, true);
        },
        end: () => {
          this.renderSwipeActionButton(swipeNode, false);
        }
      };
    }
    if (hasStart) {
      return {
        start: () => {
          this.renderSwipeActionButton(swipeNode, true);
        }
      };
    }
    if (hasEnd) {
      return {
        end: () => {
          this.renderSwipeActionButton(swipeNode, false);
        }
      };
    }
    return {};
  }

  build() {
    if (this.node !== null) {
      if (this.nodeKind === KIND_THEME) {
        ArkWireThemeHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          isRTL: this.isRTL,
          onEventJson: this.onEventJson
        })
      } else if (this.nodeKind === KIND_SEGMENT_BUTTON) {
        ArkWireSegmentButtonHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          onEventJson: this.onEventJson
        })
      } else if (this.nodeKind === KIND_SHEET) {
        ArkWireSheetHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          isRTL: this.isRTL,
          contentColor: this.contentColor,
          surfaceColor: this.surfaceColor,
          dividerColor: this.dividerColor,
          brandColor: this.brandColor,
          onEventJson: this.onEventJson
        })
      } else if (this.nodeKind === KIND_ALERT_DIALOG || this.nodeKind === KIND_ACTION_SHEET) {
        ArkWireModalHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          onEventJson: this.onEventJson
        })
      } else if (this.nodeKind === KIND_NAVIGATION) {
        ArkWireNavigationHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          isRTL: this.isRTL,
          contentColor: this.contentColor,
          surfaceColor: this.surfaceColor,
          dividerColor: this.dividerColor,
          brandColor: this.brandColor,
          onEventJson: this.onEventJson
        })
      } else if (this.nodeKind === KIND_TABS) {
        Tabs({
          barPosition: mapBarPosition(this.tabsBarPosition),
          index: this.effectiveIntVal
        }) {
          ForEach(
            this.nodeChildren,
            (tabChild: WireNode, tabIdx: number) => {
              if (tabChild.kindId === KIND_TAB_CONTENT) {
                TabContent() {
                  ArkWireSlotHost({
                    store: this.store,
                    targetNodeId: tabChild.nodeId,
                    slotId: SLOT_CONTENT,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                }
                .tabBar(this.renderTabBarBuilder(tabChild.nodeId, this.targetNodeId, tabIdx))
                .attributeModifier(makeModifier(tabChild, this.store, this.onEventJson))
              }
            },
            (tabChild: WireNode): string => tabChild.nodeId.toString()
          )
        }
        .onChange((nextIndex: number) => {
          if (this.node !== null) {
            this.store.dispatchControlledInt(
              this.node as WireNode,
              PROP_INDEX,
              getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
              nextIndex,
              this.onEventJson
            );
          }
        })
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_TAB_CONTENT) {
        ArkWireSlotHost({
          store: this.store,
          targetNodeId: this.targetNodeId,
          slotId: SLOT_CONTENT,
          isRTL: this.isRTL,
          contentColor: this.contentColor,
          surfaceColor: this.surfaceColor,
          dividerColor: this.dividerColor,
          brandColor: this.brandColor,
          onEventJson: this.onEventJson
        })
      } else if (this.nodeKind === KIND_BUTTON) {
        Button(this.buttonLabel, {
          type: mapButtonType(this.buttonType),
          buttonStyle: mapButtonStyle(this.buttonStyle)
        })
          .enabled(this.controlEnabled)
          .onClick(() => {
            if (this.node !== null) {
              this.store.dispatchAction(
                this.targetNodeId,
                PROP_ON_CLICK,
                getHandlerProp(this.node as WireNode, PROP_ON_CLICK),
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_ICON_BUTTON) {
        Button({
          type: ButtonType.Circle,
          buttonStyle: mapButtonStyle(this.buttonStyle)
        }) {
          Stack({ alignContent: Alignment.Center }) {
            ForEach(
              this.nodeChildren,
              (child: WireNode) => {
                ArkWireNodeHost({
                  store: this.store,
                  targetNodeId: child.nodeId,
                  isRTL: this.isRTL,
                  contentColor: this.contentColor,
                  surfaceColor: this.surfaceColor,
                  dividerColor: this.dividerColor,
                  brandColor: this.brandColor,
                  onEventJson: this.onEventJson
                })
              },
              (child: WireNode): string => child.nodeId.toString()
            )
          }
        }
        .width(40)
        .height(40)
        .enabled(this.controlEnabled)
        .onClick(() => {
          if (this.node !== null) {
            this.store.dispatchAction(
              this.targetNodeId,
              PROP_ON_CLICK,
              getHandlerProp(this.node as WireNode, PROP_ON_CLICK),
              this.onEventJson
            );
          }
        })
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_TOGGLE) {
        Toggle({
          type: mapToggleType(this.toggleType),
          isOn: this.effectiveBoolVal
        })
          .enabled(this.controlEnabled)
          .onChange((isOn: boolean) => {
            if (this.node !== null) {
              this.store.dispatchControlledBool(
                this.node as WireNode,
                PROP_IS_ON,
                getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
                isOn,
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_CHECKBOX) {
        Checkbox({
          name: this.checkboxName.length > 0 ? this.checkboxName : undefined,
          group: this.checkboxGroup.length > 0 ? this.checkboxGroup : undefined
        })
          .select(this.effectiveBoolVal)
          .enabled(this.controlEnabled)
          .onChange((selected: boolean) => {
            if (this.node !== null) {
              this.store.dispatchControlledBool(
                this.node as WireNode,
                PROP_SELECTED,
                getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
                selected,
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_RADIO) {
        Radio({
          value: this.radioValue,
          group: this.radioGroup
        })
          .checked(this.effectiveBoolVal)
          .radioStyle({
            checkedBackgroundColor: this.activeTheme.brand,
            uncheckedBorderColor: this.activeTheme.fontSecondary,
            indicatorColor: this.activeTheme.fontOnPrimary
          })
          .enabled(this.controlEnabled)
          .onChange((isChecked: boolean) => {
            if (this.node !== null) {
              this.store.dispatchActionWithValue(
                this.targetNodeId,
                PROP_ON_CHANGE,
                getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
                WireValue.makeBool(isChecked),
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_SLIDER) {
        Slider({
          value: this.effectiveDoubleVal,
          min: this.sliderMin,
          max: this.sliderMax,
          step: this.sliderStep > 0 ? this.sliderStep : 1
        })
          .blockColor(this.activeTheme.darkMode ? this.activeTheme.fontPrimary : '#FFFFFFFF')
          .trackColor(this.activeTheme.compBackgroundTertiary)
          .selectedColor(this.activeTheme.brand)
          .enabled(this.controlEnabled)
          .onChange((val: number, _mode: SliderChangeMode) => {
            if (this.node !== null) {
              this.store.dispatchControlledDouble(
                this.node as WireNode,
                PROP_VALUE,
                getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
                val,
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_TEXT_INPUT) {
        Column({ space: 4 }) {
          TextInput({
            text: this.effectiveStringVal,
            placeholder: this.inputPlaceholder
          })
            .type(this.inputSecure ? InputType.Password : InputType.Normal)
            .enterKeyType(mapEnterKeyType(this.inputEnterKeyType))
            .fontColor(this.activeTheme.fontPrimary)
            .placeholderColor(this.activeTheme.fontSecondary)
            .backgroundColor(this.activeTheme.compBackgroundSecondary)
            .borderWidth(this.inputErrorText.length > 0 ? 1.5 : 0)
            .borderColor(this.inputErrorText.length > 0 ? this.activeTheme.alert : '#00000000')
            .enabled(this.controlEnabled)
            .onChange((value: string, previewText?: PreviewText) => {
              if (this.node !== null) {
                const composing: boolean = previewText !== undefined && previewText.value.length > 0;
                this.store.dispatchControlledString(
                  this.node as WireNode,
                  PROP_TEXT,
                  getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
                  value,
                  composing,
                  this.onEventJson
                );
              }
            })
            .onSubmit((_enterKey: EnterKeyType, event: SubmitEvent) => {
              if (this.node !== null) {
                const submitToken: number = getHandlerProp(this.node as WireNode, PROP_ON_SUBMIT);
                if (submitToken !== 0) {
                  this.store.dispatchActionWithValue(
                    this.targetNodeId,
                    PROP_ON_SUBMIT,
                    submitToken,
                    WireValue.makeString(event.text),
                    this.onEventJson
                  );
                }
              }
            })
            .width('100%')
          if (this.inputErrorText.length > 0) {
            Text(this.inputErrorText)
              .fontSize(12)
              .fontColor(this.activeTheme.alert)
              .padding({ left: 4 })
              .width('100%')
          } else if (this.inputSupportingText.length > 0) {
            Text(this.inputSupportingText)
              .fontSize(12)
              .fontColor(this.activeTheme.fontSecondary)
              .padding({ left: 4 })
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_SEARCH) {
        Search({
          value: this.effectiveStringVal,
          placeholder: this.inputPlaceholder
        })
          .enabled(this.controlEnabled)
          .onChange((value: string, previewText?: PreviewText) => {
            if (this.node !== null) {
              const composing: boolean = previewText !== undefined && previewText.value.length > 0;
              this.store.dispatchControlledString(
                this.node as WireNode,
                PROP_VALUE,
                getHandlerProp(this.node as WireNode, PROP_ON_CHANGE),
                value,
                composing,
                this.onEventJson
              );
            }
          })
          .onSubmit((submitted: string) => {
            if (this.node !== null) {
              const submitToken: number = getHandlerProp(this.node as WireNode, PROP_ON_SUBMIT);
              if (submitToken !== 0) {
                this.store.dispatchActionWithValue(
                  this.targetNodeId,
                  PROP_ON_SUBMIT,
                  submitToken,
                  WireValue.makeString(submitted),
                  this.onEventJson
                );
              }
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_SELECT) {
        Select(this.selectOptions)
          .selected(this.effectiveIntVal)
          .value(
            (this.effectiveIntVal >= 0 && this.effectiveIntVal < this.selectLabels.length)
              ? this.selectLabels[this.effectiveIntVal]
              : this.inputPlaceholder
          )
          .fontColor(this.activeTheme.fontPrimary)
          .backgroundColor(this.activeTheme.compBackgroundPrimary)
          .selectedOptionFontColor(this.activeTheme.brand)
          .selectedOptionBgColor(this.activeTheme.compBackgroundSecondary)
          .optionFontColor(this.activeTheme.fontPrimary)
          .optionBgColor(this.activeTheme.compBackgroundPrimary)
          .menuBackgroundColor(
            this.activeTheme.darkMode
              ? this.activeTheme.backgroundTertiary
              : this.activeTheme.compBackgroundPrimary
          )
          .menuBackgroundBlurStyle(BlurStyle.NONE)
          .enabled(this.controlEnabled)
          .onSelect((index: number, _val: string) => {
            if (this.node !== null) {
              this.store.dispatchControlledInt(
                this.node as WireNode,
                PROP_SELECTED_INDEX,
                getHandlerProp(this.node as WireNode, PROP_ON_SELECT),
                index,
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_DATE_PICKER) {
        DatePicker({
          selected: this.dateEpochSeconds > 0 ? new Date(this.dateEpochSeconds * 1000) : new Date()
        })
          .disappearTextStyle({
            color: this.activeTheme.fontTertiary,
            font: { size: 14, weight: FontWeight.Regular }
          })
          .textStyle({
            color: this.activeTheme.fontSecondary,
            font: { size: 16, weight: FontWeight.Normal }
          })
          .selectedTextStyle({
            color: this.activeTheme.brand,
            font: { size: 20, weight: FontWeight.Bold }
          })
          .backgroundColor(this.activeTheme.compBackgroundPrimary)
          .onDateChange((date: Date) => {
            if (this.node !== null) {
              this.store.dispatchActionWithValue(
                this.targetNodeId,
                PROP_ON_DATE_SELECTED,
                getHandlerProp(this.node as WireNode, PROP_ON_DATE_SELECTED),
                WireValue.makeDouble(date.getTime() / 1000),
                this.onEventJson
              );
            }
          })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_STACK) {
        Stack({ alignContent: mapAlignment(this.stackAlign) }) {
          ForEach(
            this.nodeChildren,
            (child: WireNode) => {
              ArkWireNodeHost({
                store: this.store,
                targetNodeId: child.nodeId,
                isRTL: this.isRTL,
                contentColor: this.contentColor,
                surfaceColor: this.surfaceColor,
                dividerColor: this.dividerColor,
                brandColor: this.brandColor,
                onEventJson: this.onEventJson
              })
            },
            (child: WireNode): string => child.nodeId.toString()
          )
        }
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_BLANK) {
        if (this.hasBlankMin) {
          Blank(this.blankMin)
            .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        } else {
          Blank()
            .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        }
      } else if (this.nodeKind === KIND_CARD) {
        Column() {
          ForEach(
            this.nodeChildren,
            (child: WireNode) => {
              ArkWireNodeHost({
                store: this.store,
                targetNodeId: child.nodeId,
                isRTL: this.isRTL,
                contentColor: this.contentColor,
                surfaceColor: this.surfaceColor,
                dividerColor: this.dividerColor,
                brandColor: this.brandColor,
                onEventJson: this.onEventJson
              })
            },
            (child: WireNode): string => child.nodeId.toString()
          )
        }
        .backgroundColor(this.surfaceColor)
        .borderWidth(this.cardVariant === 2 ? 1 : 0)
        .borderColor(this.cardVariant === 2 ? this.dividerColor : '#00000000')
        .borderRadius(this.cardRadius)
        .shadow(
          this.cardVariant === 0
            ? { radius: 12, color: '#1A000000', offsetX: 0, offsetY: 2 }
            : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
        )
        .onClick(() => {
          if (this.node !== null) {
            const clickTok: number = getHandlerProp(this.node as WireNode, PROP_ON_CLICK);
            if (clickTok !== 0) {
              this.store.dispatchAction(this.targetNodeId, PROP_ON_CLICK, clickTok, this.onEventJson);
            }
          }
        })
        .attributeModifier(
          makeBorderedModifier(
            this.node as WireNode,
            this.store,
            this.onEventJson,
            this.cardRadius,
            this.cardVariant === 2 ? 1 : 0,
            this.cardVariant === 2 ? this.dividerColor : '#00000000'
          )
        )
      } else if (this.nodeKind === KIND_DIVIDER) {
        Divider()
          .vertical(this.dividerVertical)
          .strokeWidth(this.dividerStroke)
          .color(this.dividerColorHex.length > 0 ? this.dividerColorHex : this.dividerColor)
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_PROGRESS) {
        Progress({
          value: this.progressValue,
          total: this.progressTotal > 0 ? this.progressTotal : 100,
          type: mapProgressType(this.progressType)
        })
          .color(this.progressColorHex.length > 0 ? this.progressColorHex : this.brandColor)
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_LOADING_PROGRESS) {
        LoadingProgress()
          .color(this.progressColorHex.length > 0 ? this.progressColorHex : this.activeTheme.brand)
          .enableLoading(this.loadingEnabled)
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_BADGE) {
        if (this.hasBadgeCount) {
          Badge({
            count: this.badgeCount,
            maxCount: this.badgeMaxCount,
            position: mapBadgePosition(this.badgePosition),
            style: {
              badgeColor: this.badgeColorHex,
              color: this.badgeTextColorHex
            }
          }) {
            Stack({ alignContent: Alignment.Center }) {
              ForEach(
                this.nodeChildren,
                (child: WireNode) => {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: child.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                },
                (child: WireNode): string => child.nodeId.toString()
              )
            }
          }
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        } else {
          Badge({
            value: this.badgeValue,
            position: mapBadgePosition(this.badgePosition),
            style: {
              badgeColor: this.badgeColorHex,
              color: this.badgeTextColorHex
            }
          }) {
            Stack({ alignContent: Alignment.Center }) {
              ForEach(
                this.nodeChildren,
                (child: WireNode) => {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: child.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                },
                (child: WireNode): string => child.nodeId.toString()
              )
            }
          }
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        }
      } else if (this.nodeKind === KIND_CHIP) {
        Column() {
          Chip({
            label: {
              text: this.chipLabel,
              fontColor: this.activeTheme.fontPrimary,
              activatedFontColor: this.activeTheme.fontOnPrimary
            },
            activated: this.chipActivated,
            enabled: this.controlEnabled,
            allowClose: this.chipAllowClose,
            backgroundColor: this.activeTheme.darkMode
              ? this.activeTheme.compBackgroundPrimary
              : this.activeTheme.compBackgroundSecondary,
            activatedBackgroundColor: this.activeTheme.brand,
            onClicked: () => {
              if (this.node !== null) {
                this.store.dispatchAction(
                  this.targetNodeId,
                  PROP_ON_CLICK,
                  getHandlerProp(this.node as WireNode, PROP_ON_CLICK),
                  this.onEventJson
                );
              }
            },
            onClose: () => {
              if (this.node !== null) {
                const closeTok: number = getHandlerProp(this.node as WireNode, PROP_ON_CLOSE);
                if (closeTok !== 0) {
                  this.store.dispatchAction(this.targetNodeId, PROP_ON_CLOSE, closeTok, this.onEventJson);
                }
              }
            }
          })
        }
        .borderWidth(this.chipActivated ? 0 : 1)
        .borderColor(this.chipActivated ? '#00000000' : this.activeTheme.compDivider)
        .borderRadius(999)
        .attributeModifier(
          makeBorderedModifier(
            this.node as WireNode,
            this.store,
            this.onEventJson,
            999,
            this.chipActivated ? 0 : 1,
            this.chipActivated ? '#00000000' : this.activeTheme.compDivider
          )
        )
      } else if (this.nodeKind === KIND_GRID) {
        Grid() {
          ForEach(
            this.nodeChildren,
            (gridChild: WireNode) => {
              if (gridChild.kindId === KIND_GRID_ITEM) {
                GridItem() {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: gridChild.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                }
                .rowStart(hasIntProp(gridChild, PROP_ROW_START) ? getIntProp(gridChild, PROP_ROW_START, 0) : undefined)
                .rowEnd(hasIntProp(gridChild, PROP_ROW_END) ? getIntProp(gridChild, PROP_ROW_END, 0) : undefined)
                .columnStart(hasIntProp(gridChild, PROP_COLUMN_START) ? getIntProp(gridChild, PROP_COLUMN_START, 0) : undefined)
                .columnEnd(hasIntProp(gridChild, PROP_COLUMN_END) ? getIntProp(gridChild, PROP_COLUMN_END, 0) : undefined)
                .attributeModifier(makeModifier(gridChild, this.store, this.onEventJson))
              } else {
                GridItem() {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: gridChild.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                }
              }
            },
            (gridChild: WireNode): string => gridChild.nodeId.toString()
          )
        }
        .columnsTemplate(
          buildColumnsTemplate(
            this.gridMinColumnWidth > 0 ? this.gridAdaptiveColumns : this.gridColumns
          )
        )
        .columnsGap(this.gridColumnsGap)
        .rowsGap(this.gridRowsGap)
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          if (this.gridMinColumnWidth > 0) {
            const rawWidth: Length = newValue.width;
            const widthVp: number = typeof rawWidth === 'number' ? rawWidth : Number(rawWidth);
            if (widthVp > 0) {
              const computedCols: number = Math.max(1, Math.floor(widthVp / this.gridMinColumnWidth));
              if (computedCols !== this.gridAdaptiveColumns) {
                this.gridAdaptiveColumns = computedCols;
              }
            }
          }
        })
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_REFRESH) {
        Refresh({ refreshing: this.refreshActive }) {
          Column() {
            ForEach(
              this.nodeChildren,
              (child: WireNode) => {
                ArkWireNodeHost({
                  store: this.store,
                  targetNodeId: child.nodeId,
                  isRTL: this.isRTL,
                  contentColor: this.contentColor,
                  surfaceColor: this.surfaceColor,
                  dividerColor: this.dividerColor,
                  brandColor: this.brandColor,
                  onEventJson: this.onEventJson
                })
              },
              (child: WireNode): string => child.nodeId.toString()
            )
          }
          .width('100%')
          .height('100%')
        }
        .onRefreshing(() => {
          if (this.node !== null) {
            const refreshTok: number = getHandlerProp(this.node as WireNode, PROP_ON_REFRESH);
            if (refreshTok !== 0) {
              this.store.dispatchAction(this.targetNodeId, PROP_ON_REFRESH, refreshTok, this.onEventJson);
            }
          }
        })
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_SWIPE_ROW) {
        if (this.insideSwipeListItem) {
          Column() {
            ForEach(
              this.nodeChildren,
              (child: WireNode) => {
                ArkWireNodeHost({
                  store: this.store,
                  targetNodeId: child.nodeId,
                  isRTL: this.isRTL,
                  contentColor: this.contentColor,
                  surfaceColor: this.surfaceColor,
                  dividerColor: this.dividerColor,
                  brandColor: this.brandColor,
                  onEventJson: this.onEventJson
                })
              },
              (child: WireNode): string => child.nodeId.toString()
            )
          }
          .width('100%')
        } else {
          List() {
            ListItem() {
              Column() {
                ForEach(
                  this.nodeChildren,
                  (child: WireNode) => {
                    ArkWireNodeHost({
                      store: this.store,
                      targetNodeId: child.nodeId,
                      isRTL: this.isRTL,
                      contentColor: this.contentColor,
                      surfaceColor: this.surfaceColor,
                      dividerColor: this.dividerColor,
                      brandColor: this.brandColor,
                      onEventJson: this.onEventJson
                    })
                  },
                  (child: WireNode): string => child.nodeId.toString()
                )
              }
              .width('100%')
            }
            .swipeAction(this.makeSwipeOptions(this.node as WireNode))
          }
          .width('100%')
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        }
      } else if (this.nodeKind === KIND_GRID_ITEM) {
        Column() {
          ForEach(
            this.nodeChildren,
            (child: WireNode) => {
              ArkWireNodeHost({
                store: this.store,
                targetNodeId: child.nodeId,
                isRTL: this.isRTL,
                contentColor: this.contentColor,
                surfaceColor: this.surfaceColor,
                dividerColor: this.dividerColor,
                brandColor: this.brandColor,
                onEventJson: this.onEventJson
              })
            },
            (child: WireNode): string => child.nodeId.toString()
          )
        }
        .width('100%')
      } else if (this.nodeKind === KIND_LIST) {
        List({ space: this.spaceVal }) {
          ForEach(
            this.nodeChildren,
            (listChild: WireNode) => {
              if (listChild.kindId === KIND_LIST_ITEM_GROUP) {
                if (hasStringProp(listChild, PROP_HEADER)) {
                  ListItemGroup({
                    header: this.renderGroupHeader(getStringProp(listChild, PROP_HEADER, '')),
                    space: getDoubleProp(listChild, PROP_SPACE, 0)
                  }) {
                    ForEach(
                      listChild.children,
                      (itemChild: WireNode) => {
                        if (itemChild.kindId === KIND_SWIPE_ROW) {
                          ListItem() {
                            ArkWireNodeHost({
                              store: this.store,
                              targetNodeId: itemChild.nodeId,
                              insideSwipeListItem: true,
                              isRTL: this.isRTL,
                              contentColor: this.contentColor,
                              surfaceColor: this.surfaceColor,
                              dividerColor: this.dividerColor,
                              brandColor: this.brandColor,
                              onEventJson: this.onEventJson
                            })
                          }
                          .swipeAction(this.makeSwipeOptions(itemChild))
                          .attributeModifier(makeModifier(itemChild, this.store, this.onEventJson))
                        } else {
                          ListItem() {
                            ArkWireNodeHost({
                              store: this.store,
                              targetNodeId: itemChild.nodeId,
                              isRTL: this.isRTL,
                              contentColor: this.contentColor,
                              surfaceColor: this.surfaceColor,
                              dividerColor: this.dividerColor,
                              brandColor: this.brandColor,
                              onEventJson: this.onEventJson
                            })
                          }
                          .attributeModifier(makeModifier(itemChild, this.store, this.onEventJson))
                        }
                      },
                      (itemChild: WireNode): string => itemChild.nodeId.toString()
                    )
                  }
                  .attributeModifier(makeModifier(listChild, this.store, this.onEventJson))
                } else {
                  ListItemGroup({
                    space: getDoubleProp(listChild, PROP_SPACE, 0)
                  }) {
                    ForEach(
                      listChild.children,
                      (itemChild: WireNode) => {
                        if (itemChild.kindId === KIND_SWIPE_ROW) {
                          ListItem() {
                            ArkWireNodeHost({
                              store: this.store,
                              targetNodeId: itemChild.nodeId,
                              insideSwipeListItem: true,
                              isRTL: this.isRTL,
                              contentColor: this.contentColor,
                              surfaceColor: this.surfaceColor,
                              dividerColor: this.dividerColor,
                              brandColor: this.brandColor,
                              onEventJson: this.onEventJson
                            })
                          }
                          .swipeAction(this.makeSwipeOptions(itemChild))
                          .attributeModifier(makeModifier(itemChild, this.store, this.onEventJson))
                        } else {
                          ListItem() {
                            ArkWireNodeHost({
                              store: this.store,
                              targetNodeId: itemChild.nodeId,
                              isRTL: this.isRTL,
                              contentColor: this.contentColor,
                              surfaceColor: this.surfaceColor,
                              dividerColor: this.dividerColor,
                              brandColor: this.brandColor,
                              onEventJson: this.onEventJson
                            })
                          }
                          .attributeModifier(makeModifier(itemChild, this.store, this.onEventJson))
                        }
                      },
                      (itemChild: WireNode): string => itemChild.nodeId.toString()
                    )
                  }
                  .attributeModifier(makeModifier(listChild, this.store, this.onEventJson))
                }
              } else if (listChild.kindId === KIND_SWIPE_ROW) {
                ListItem() {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: listChild.nodeId,
                    insideSwipeListItem: true,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                }
                .swipeAction(this.makeSwipeOptions(listChild))
                .attributeModifier(makeModifier(listChild, this.store, this.onEventJson))
              } else if (listChild.kindId === KIND_LIST_ITEM) {
                ListItem() {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: listChild.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                }
                .attributeModifier(makeModifier(listChild, this.store, this.onEventJson))
              }
            },
            (listChild: WireNode): string => listChild.nodeId.toString()
          )
        }
        .width('100%')
        .height('100%')
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_LIST_ITEM_GROUP) {
        Column({ space: this.spaceVal }) {
          if (this.navTitle.length > 0) {
            this.renderGroupHeader(this.navTitle)
          }
          ForEach(
            this.nodeChildren,
            (child: WireNode) => {
              ArkWireNodeHost({
                store: this.store,
                targetNodeId: child.nodeId,
                isRTL: this.isRTL,
                contentColor: this.contentColor,
                surfaceColor: this.surfaceColor,
                dividerColor: this.dividerColor,
                brandColor: this.brandColor,
                onEventJson: this.onEventJson
              })
            },
            (child: WireNode): string => child.nodeId.toString()
          )
        }
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_LIST_ITEM) {
        if (this.nodeChildren.length > 0) {
          Column() {
            ForEach(
              this.nodeChildren,
              (child: WireNode) => {
                ArkWireNodeHost({
                  store: this.store,
                  targetNodeId: child.nodeId,
                  isRTL: this.isRTL,
                  contentColor: this.contentColor,
                  surfaceColor: this.surfaceColor,
                  dividerColor: this.dividerColor,
                  brandColor: this.brandColor,
                  onEventJson: this.onEventJson
                })
              },
              (child: WireNode): string => child.nodeId.toString()
            )
          }
          .width('100%')
        } else {
          Row({ space: 12 }) {
            if (this.listItemLeading.length > 0) {
              ForEach(
                this.listItemLeading,
                (lead: WireNode) => {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: lead.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                },
                (lead: WireNode): string => lead.nodeId.toString()
              )
            }
            Column({ space: 2 }) {
              if (this.listItemTitle.length > 0) {
                Text(this.listItemTitle)
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.contentColor)
              }
              if (this.listItemSubtitle.length > 0) {
                Text(this.listItemSubtitle)
                  .fontSize(13)
                  .fontColor(this.contentColor)
                  .opacity(0.65)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            if (this.listItemTrailing.length > 0) {
              ForEach(
                this.listItemTrailing,
                (trail: WireNode) => {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: trail.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
                    surfaceColor: this.surfaceColor,
                    dividerColor: this.dividerColor,
                    brandColor: this.brandColor,
                    onEventJson: this.onEventJson
                  })
                },
                (trail: WireNode): string => trail.nodeId.toString()
              )
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          .alignItems(VerticalAlign.Center)
        }
      } else if (this.nodeKind === KIND_COLUMN) {
        Column({ space: this.spaceVal }) {
          ForEach(
            this.nodeChildren,
            (child: WireNode) => {
              ArkWireNodeHost({
                store: this.store,
                targetNodeId: child.nodeId,
                isRTL: this.isRTL,
                contentColor: this.contentColor,
                surfaceColor: this.surfaceColor,
                dividerColor: this.dividerColor,
                brandColor: this.brandColor,
                onEventJson: this.onEventJson
              })
            },
            (child: WireNode): string => child.nodeId.toString()
          )
        }
        .alignItems(mapHorizontalAlign(this.alignItemsVal))
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_ROW) {
        Row({ space: this.spaceVal }) {
          ForEach(
            this.nodeChildren,
            (child: WireNode) => {
              ArkWireNodeHost({
                store: this.store,
                targetNodeId: child.nodeId,
                isRTL: this.isRTL,
                contentColor: this.contentColor,
                surfaceColor: this.surfaceColor,
                dividerColor: this.dividerColor,
                brandColor: this.brandColor,
                onEventJson: this.onEventJson
              })
            },
            (child: WireNode): string => child.nodeId.toString()
          )
        }
        .alignItems(mapVerticalAlign(this.alignItemsVal))
        .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_TEXT) {
        Text(this.textContent)
          .fontSize(this.textFontSize)
          .fontWeight(mapFontWeight(this.textFontWeight))
          .fontColor(this.textColorHex.length > 0 ? this.textColorHex : this.contentColor)
          .maxLines(this.textMaxLines)
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
      } else if (this.nodeKind === KIND_VECTOR_ICON) {
        if (this.vectorData !== null) {
          Stack() {
            ForEach(
              this.vectorLayers,
              (layer: WireVectorLayer) => {
                Path()
                  .width(this.vectorSize)
                  .height(this.vectorSize)
                  .commands(
                    scaleSvgPathForArkUI(
                      layer.svgPath,
                      (this.vectorData as WireVector).viewBoxWidth,
                      (this.vectorData as WireVector).viewBoxHeight,
                      this.vectorSize,
                      this.getUIContext().vp2px(1)
                    )
                  )
                  .fill(
                    layer.fillCurrentContent
                      ? this.contentColor
                      : (layer.hasFillColor ? argbToHex(layer.fillColor) : Color.Transparent)
                  )
                  .stroke(
                    layer.strokeCurrentContent
                      ? this.contentColor
                      : (layer.hasStrokeColor ? argbToHex(layer.strokeColor) : Color.Transparent)
                  )
                  .strokeWidth(layer.strokeWidth)
              },
              (layer: WireVectorLayer, idx: number): string =>
                vectorLayerKey(layer, idx, this.vectorData, this.vectorSize, this.contentColor)
            )
          }
          .width(this.vectorSize)
          .height(this.vectorSize)
          .scale({ x: (this.isRTL && (this.vectorData as WireVector).autoMirrorInRTL) ? -1 : 1, y: 1 })
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        }
      } else {
        Text('Unsupported ArkUI kind: ' + describeArkUIKind(this.nodeKind))
          .fontColor('#FFB3261E')
      }
    }
  }
}
`
}
