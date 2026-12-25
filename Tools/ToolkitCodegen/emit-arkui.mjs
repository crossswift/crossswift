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

function emitSwiftComponent(comp) {
  const lines = []
  const props = comp.props ?? []
  const slots = comp.slots ?? []
  const hasChildren = Boolean(comp.hasChildren)
  const optionalChildren = hasChildren && slots.length > 0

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

  // Convenience builder init for ArkListItem { ... }
  if (optionalChildren) {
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
        const invokeBody =
          p.wireType === 'handlerVoid'
            ? `handler()`
            : p.wireType === 'handlerBool'
              ? `if case .bool(let v) = event.value { handler(v) }`
              : p.wireType === 'handlerInt'
                ? `if case .int(let v) = event.value { handler(v) }`
                : `if case .string(let v) = event.value { handler(v) }`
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

// Pure strict-nominal JSON parser: zero JSON.parse/Object/any/unknown/index-signatures.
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

  dispatchControlledBool(
    node: WireNode,
    propId: number,
    handlerToken: number,
    newValue: boolean,
    onEventJson: (json: string) => void
  ): void {
    if (this.terminated || this.suppressingOnChange) {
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
    if (this.terminated || this.suppressingOnChange) {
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

  dispatchAction(
    nodeId: number,
    propId: number,
    handlerToken: number,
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
    ev.value = null;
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

function getBoolProp(node: WireNode, propId: number, fallback: boolean): boolean {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'bool') ? v.b : fallback;
}

function getIntProp(node: WireNode, propId: number, fallback: number): number {
  const v: WireValue | null = findPropValue(node, propId);
  return (v !== null && v.t === 'int') ? v.i : fallback;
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

class WireCommonModifier implements AttributeModifier<CommonAttribute> {
  private readonly ops: WireMod[];
  private readonly nodeId: number;
  private readonly store: ArkUIWireStore;
  private readonly onEventJson: (json: string) => void;

  constructor(
    ops: WireMod[],
    nodeId: number,
    store: ArkUIWireStore,
    onEventJson: (json: string) => void
  ) {
    this.ops = ops;
    this.nodeId = nodeId;
    this.store = store;
    this.onEventJson = onEventJson;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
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
          instance.borderRadius(radius);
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
  }
}

function makeModifier(
  node: WireNode,
  store: ArkUIWireStore,
  onEventJson: (json: string) => void
): WireCommonModifier {
  return new WireCommonModifier(node.modifiers, node.nodeId, store, onEventJson);
}

@Component
export struct ArkUIToolkitRoot {
  store: ArkUIWireStore = new ArkUIWireStore();
  @Prop @Watch('onRevisionChange') revision: number = 0;
  @Provide('arkuiRevision') providedRevision: number = 0;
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
          onEventJson: this.onEventJson
        })
      }
    }
    .width('100%')
    .height('100%')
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
          contentColor: this.selected ? '#FF0A59F7' : '#99182431',
          onEventJson: this.onEventJson
        })
      }
      Text(this.labelText)
        .fontSize(12)
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.selected ? '#FF0A59F7' : '#99182431')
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
  @State private node: WireNode | null = null;
  @State private nodeKind: number = 0;
  @State private nodeChildren: WireNode[] = [];
  @State private hasNavMenus: boolean = false;
  @State private navTitle: string = '';
  @State private navTitleMode: number = 2;
  @State private tabsBarPosition: number = 1;
  @State private effectiveIntVal: number = 0;
  @State private buttonLabel: string = '';
  @State private buttonType: number = 0;
  @State private buttonStyle: number = 0;
  @State private controlEnabled: boolean = true;
  @State private toggleType: number = 0;
  @State private effectiveBoolVal: boolean = false;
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
  @Prop isRTL: boolean = false;
  @Prop contentColor: string = '#FF182431';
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
      case KIND_NAVIGATION:
        this.navTitle = getStringProp(found, PROP_TITLE, '');
        this.navTitleMode = getEnumProp(found, PROP_TITLE_MODE, 2);
        this.hasNavMenus = getSlotChildren(found, SLOT_MENUS).length > 0;
        break;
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
      case KIND_TOGGLE:
        this.toggleType = getEnumProp(found, PROP_TYPE, 0);
        this.effectiveBoolVal = this.store.effectiveBool(found, PROP_IS_ON, false);
        this.controlEnabled = getBoolProp(found, PROP_ENABLED, true);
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
  renderNavigationMenus(ownerNodeId: number) {
    Row({ space: 8 }) {
      ArkWireSlotHost({
        store: this.store,
        targetNodeId: ownerNodeId,
        slotId: SLOT_MENUS,
        isRTL: this.isRTL,
        contentColor: this.contentColor,
        onEventJson: this.onEventJson
      })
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
      onEventJson: this.onEventJson
    })
  }

  @Builder
  renderGroupHeader(headerText: string) {
    Text(headerText)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor('#99182431')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .width('100%')
  }

  build() {
    if (this.node !== null) {
      if (this.nodeKind === KIND_NAVIGATION) {
        if (this.hasNavMenus) {
          Navigation() {
            ArkWireSlotHost({
              store: this.store,
              targetNodeId: this.targetNodeId,
              slotId: SLOT_CONTENT,
              isRTL: this.isRTL,
              contentColor: this.contentColor,
              onEventJson: this.onEventJson
            })
          }
          .title(this.navTitle)
          .titleMode(mapTitleMode(this.navTitleMode))
          .hideBackButton(true)
          .menus(this.renderNavigationMenus(this.targetNodeId))
          .width('100%')
          .height('100%')
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        } else {
          Navigation() {
            ArkWireSlotHost({
              store: this.store,
              targetNodeId: this.targetNodeId,
              slotId: SLOT_CONTENT,
              isRTL: this.isRTL,
              contentColor: this.contentColor,
              onEventJson: this.onEventJson
            })
          }
          .title(this.navTitle)
          .titleMode(mapTitleMode(this.navTitleMode))
          .hideBackButton(true)
          .width('100%')
          .height('100%')
          .attributeModifier(makeModifier(this.node as WireNode, this.store, this.onEventJson))
        }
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
                        ListItem() {
                          ArkWireNodeHost({
                            store: this.store,
                            targetNodeId: itemChild.nodeId,
                            isRTL: this.isRTL,
                            contentColor: this.contentColor,
                            onEventJson: this.onEventJson
                          })
                        }
                        .attributeModifier(makeModifier(itemChild, this.store, this.onEventJson))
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
                        ListItem() {
                          ArkWireNodeHost({
                            store: this.store,
                            targetNodeId: itemChild.nodeId,
                            isRTL: this.isRTL,
                            contentColor: this.contentColor,
                            onEventJson: this.onEventJson
                          })
                        }
                        .attributeModifier(makeModifier(itemChild, this.store, this.onEventJson))
                      },
                      (itemChild: WireNode): string => itemChild.nodeId.toString()
                    )
                  }
                  .attributeModifier(makeModifier(listChild, this.store, this.onEventJson))
                }
              } else if (listChild.kindId === KIND_LIST_ITEM) {
                ListItem() {
                  ArkWireNodeHost({
                    store: this.store,
                    targetNodeId: listChild.nodeId,
                    isRTL: this.isRTL,
                    contentColor: this.contentColor,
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
                  .fontColor('#FF182431')
              }
              if (this.listItemSubtitle.length > 0) {
                Text(this.listItemSubtitle)
                  .fontSize(13)
                  .fontColor('#99182431')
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
                idx.toString() + ':' + this.contentColor + ':' + layer.svgPath.length.toString()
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
