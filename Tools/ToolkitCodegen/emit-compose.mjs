// Paired emitter for SwiftCompose (Swift DSL) + Android Jetpack Compose (Kotlin Dispatcher).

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
      throw new Error(`Unsupported Compose wireType: ${prop.wireType}`)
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

  // For components with no trailing content builder (like M3Switch), place modifier before trailing handler if single handler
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
    initParams.push(`    @ComposeBuilder content: @escaping () -> any ComposeElement`)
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

  // Convenience label initializer for M3Button("Title", variant: .filled) { ... }
  if (comp.labelConvenienceInit) {
    lines.push('')
    lines.push(`  public init(`)
    lines.push(`    _ label: String,`)
    lines.push(`    variant: M3ButtonVariant = .filled,`)
    lines.push(`    enabled: Bool = true,`)
    lines.push(`    modifier: ComposeModifier = .empty,`)
    lines.push(`    onClick: @escaping () -> Void`)
    lines.push(`  ) {`)
    lines.push(`    self.variant = variant`)
    lines.push(`    self.enabled = enabled`)
    lines.push(`    self.onClick = onClick`)
    lines.push(`    self.modifier = modifier`)
    lines.push(`    self.content = { M3Text(label) }`)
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
  const lines = []
  lines.push(`// AUTO-GENERATED BY Tools/ToolkitCodegen/generate.mjs. DO NOT EDIT.`)
  lines.push(`// Upstream: ${schema.upstream.name} ${schema.upstream.version} (sha256: ${schema.upstream.snapshotSha256})`)
  lines.push(`// SchemaHash: ${schema.schemaHash}`)
  lines.push('')
  lines.push(`import CrossNativeToolkitCore`)
  lines.push('')
  lines.push(`public enum ComposeSchema {`)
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

  lines.push(`public enum ComposeKindID {`)
  for (const comp of schema.components) {
    lines.push(`  public static let ${swiftIdent(comp.key)}: UInt16 = ${comp.id}`)
  }
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ComposePropID {`)
  for (const prop of schema.props) {
    lines.push(`  public static let ${swiftIdent(prop.key)}: UInt16 = ${prop.id}`)
  }
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ComposeModifierID {`)
  for (const mod of schema.modifiers) {
    lines.push(`  public static let ${swiftIdent(mod.key)}: UInt16 = ${mod.id}`)
  }
  lines.push(`}`)
  lines.push('')

  lines.push(`public enum ComposeSlotID {`)
  for (const slot of schema.slots) {
    lines.push(`  public static let ${swiftIdent(slot.key)}: UInt16 = ${slot.id}`)
  }
  lines.push(`}`)
  lines.push('')

  // Enums
  for (const en of schema.enums) {
    lines.push(`public enum ${en.name}: Int, Equatable, Hashable, Sendable, CaseIterable {`)
    for (const c of en.cases) {
      lines.push(`  case ${swiftIdent(c.name)} = ${c.code}`)
    }
    lines.push(`}`)
    lines.push('')
  }

  // Ordered modifier extensions on ComposeModifier & ComposeElement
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
  lines.push(`}`)
  lines.push('')

  for (const comp of schema.components) {
    if (comp.manualOverride) continue
    lines.push(emitSwiftComponent(comp))
    lines.push('')
  }

  return lines.join('\n')
}

export function emitComposeKotlin(schema) {
  const kindConsts = schema.components
    .map(c => `    const val ${toScreamingSnake(c.key)}: Int = ${c.id}`)
    .join('\n')
  const propConsts = schema.props
    .map(p => `    const val ${toScreamingSnake(p.key)}: Int = ${p.id}`)
    .join('\n')
  const modConsts = schema.modifiers
    .map(m => `    const val ${toScreamingSnake(m.key)}: Int = ${m.id}`)
    .join('\n')
  const slotConsts = schema.slots
    .map(s => `    const val ${toScreamingSnake(s.key)}: Int = ${s.id}`)
    .join('\n')

  return `// AUTO-GENERATED BY Tools/ToolkitCodegen/generate.mjs. DO NOT EDIT.
// Upstream: ${schema.upstream.name} ${schema.upstream.version} (sha256: ${schema.upstream.snapshotSha256})
// SchemaHash: ${schema.schemaHash}

@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package dev.crossswiftui.compose

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject

object ComposeSchema {
    const val TOOLKIT_ID: String = "${schema.toolkitId}"
    const val SCHEMA_VERSION: Int = ${schema.schemaVersion}
    const val SCHEMA_HASH: String = "${schema.schemaHash}"

    fun hostSchemaJson(): String {
        return JSONObject()
            .put("toolkitId", TOOLKIT_ID)
            .put("schemaVersion", SCHEMA_VERSION)
            .put("schemaHash", SCHEMA_HASH)
            .toString()
    }
}

object ComposeKindID {
${kindConsts}
}

object ComposePropID {
${propConsts}
}

object ComposeModifierID {
${modConsts}
}

object ComposeSlotID {
${slotConsts}
}

data class WireSchema(
    val toolkitId: String,
    val schemaVersion: Int,
    val schemaHash: String,
) {
    fun matchesHost(): Boolean {
        return toolkitId == ComposeSchema.TOOLKIT_ID &&
            schemaVersion == ComposeSchema.SCHEMA_VERSION &&
            schemaHash == ComposeSchema.SCHEMA_HASH
    }
}

data class WireVectorLayer(
    val svgPath: String,
    val fillRule: String,
    val fillColor: Long?,
    val fillCurrentContent: Boolean,
    val strokeColor: Long?,
    val strokeCurrentContent: Boolean,
    val strokeWidth: Double,
)

data class WireVectorLeaf(
    val viewBoxWidth: Double,
    val viewBoxHeight: Double,
    val autoMirrorInRTL: Boolean,
    val layers: List<WireVectorLayer>,
)

data class WireValue(
    val tag: String,
    val b: Boolean = false,
    val i: Int = 0,
    val d: Double = 0.0,
    val s: String = "",
    val c: Long = 0L,
    val e: Int = 0,
    val h: Long = 0L,
    val v: WireVectorLeaf? = null,
) {
    fun toJsonObject(): JSONObject {
        val obj = JSONObject().put("t", tag)
        when (tag) {
            "bool" -> obj.put("b", b)
            "int" -> obj.put("i", i)
            "double" -> obj.put("d", d)
            "string" -> obj.put("s", s)
            "color" -> obj.put("c", c)
            "enum" -> obj.put("e", e)
            "handler" -> obj.put("h", h)
        }
        return obj
    }

    companion object {
        fun boolVal(value: Boolean): WireValue = WireValue(tag = "bool", b = value)
        fun intVal(value: Int): WireValue = WireValue(tag = "int", i = value)
        fun doubleVal(value: Double): WireValue = WireValue(tag = "double", d = value)
        fun stringVal(value: String): WireValue = WireValue(tag = "string", s = value)
    }
}

data class WireProp(
    val propId: Int,
    val value: WireValue,
)

data class WireModifierOp(
    val modifierId: Int,
    val args: List<WireValue>,
)

data class WireSlot(
    val slotId: Int,
    val children: List<WireNode>,
)

data class WireNode(
    val nodeId: Long,
    val kindId: Int,
    val props: List<WireProp>,
    val modifiers: List<WireModifierOp>,
    val slots: List<WireSlot>,
    val children: List<WireNode>,
)

data class WireNodePatch(
    val nodeId: Long,
    val kindId: Int,
    val props: List<WireProp>,
    val modifiers: List<WireModifierOp>,
    val slots: List<WireSlot>,
    val children: List<WireNode>,
)

data class WireControlledAck(
    val sessionEpoch: Long,
    val nodeId: Long,
    val propId: Int,
    val ackEditSeq: Long,
    val stateRev: Long,
    val forceOverride: Boolean,
)

data class WireCommitBatch(
    val schema: WireSchema,
    val sessionEpoch: Long,
    val mode: String,
    val root: WireNode?,
    val patches: List<WireNodePatch>,
    val ackEdits: List<WireControlledAck>,
)

private data class ControlledKey(
    val sessionEpoch: Long,
    val nodeId: Long,
    val propId: Int,
)

private data class ControlledState(
    var localValue: WireValue,
    var localEditSeq: Long = 0L,
    var lastAppliedOverrideRev: Long = 0L,
    var isComposing: Boolean = false,
)

object ComposeWireDecoder {
    fun decodeSchema(json: String): WireSchema {
        return parseSchema(JSONObject(json))
    }

    fun decodeBatch(json: String): WireCommitBatch {
        val obj = JSONObject(json)
        val schema = parseSchema(obj.getJSONObject("schema"))
        val sessionEpoch = obj.getLong("sessionEpoch")
        val mode = obj.getString("mode")
        val root = if (obj.isNull("root")) null else parseNode(obj.getJSONObject("root"))
        val patchesArr = obj.optJSONArray("patches") ?: JSONArray()
        val patches = ArrayList<WireNodePatch>(patchesArr.length())
        for (idx in 0 until patchesArr.length()) {
            patches.add(parsePatch(patchesArr.getJSONObject(idx)))
        }
        val acksArr = obj.optJSONArray("ackEdits") ?: JSONArray()
        val ackEdits = ArrayList<WireControlledAck>(acksArr.length())
        for (idx in 0 until acksArr.length()) {
            val a = acksArr.getJSONObject(idx)
            ackEdits.add(
                WireControlledAck(
                    sessionEpoch = a.getLong("sessionEpoch"),
                    nodeId = a.getLong("nodeId"),
                    propId = a.getInt("propId"),
                    ackEditSeq = a.getLong("ackEditSeq"),
                    stateRev = a.getLong("stateRev"),
                    forceOverride = a.getBoolean("forceOverride"),
                )
            )
        }
        return WireCommitBatch(
            schema = schema,
            sessionEpoch = sessionEpoch,
            mode = mode,
            root = root,
            patches = patches,
            ackEdits = ackEdits,
        )
    }

    private fun parseSchema(obj: JSONObject): WireSchema {
        return WireSchema(
            toolkitId = obj.getString("toolkitId"),
            schemaVersion = obj.getInt("schemaVersion"),
            schemaHash = obj.getString("schemaHash"),
        )
    }

    private fun parseNode(obj: JSONObject): WireNode {
        val propsArr = obj.optJSONArray("props") ?: JSONArray()
        val props = ArrayList<WireProp>(propsArr.length())
        for (idx in 0 until propsArr.length()) {
            val p = propsArr.getJSONObject(idx)
            props.add(WireProp(propId = p.getInt("propId"), value = parseValue(p.getJSONObject("value"))))
        }
        val modsArr = obj.optJSONArray("modifiers") ?: JSONArray()
        val modifiers = ArrayList<WireModifierOp>(modsArr.length())
        for (idx in 0 until modsArr.length()) {
            val m = modsArr.getJSONObject(idx)
            val argsArr = m.optJSONArray("args") ?: JSONArray()
            val args = ArrayList<WireValue>(argsArr.length())
            for (aIdx in 0 until argsArr.length()) {
                args.add(parseValue(argsArr.getJSONObject(aIdx)))
            }
            modifiers.add(WireModifierOp(modifierId = m.getInt("modifierId"), args = args))
        }
        val slotsArr = obj.optJSONArray("slots") ?: JSONArray()
        val slots = ArrayList<WireSlot>(slotsArr.length())
        for (idx in 0 until slotsArr.length()) {
            val s = slotsArr.getJSONObject(idx)
            val slotChildrenArr = s.optJSONArray("children") ?: JSONArray()
            val slotChildren = ArrayList<WireNode>(slotChildrenArr.length())
            for (cIdx in 0 until slotChildrenArr.length()) {
                slotChildren.add(parseNode(slotChildrenArr.getJSONObject(cIdx)))
            }
            slots.add(WireSlot(slotId = s.getInt("slotId"), children = slotChildren))
        }
        val childrenArr = obj.optJSONArray("children") ?: JSONArray()
        val children = ArrayList<WireNode>(childrenArr.length())
        for (idx in 0 until childrenArr.length()) {
            children.add(parseNode(childrenArr.getJSONObject(idx)))
        }
        return WireNode(
            nodeId = obj.getLong("nodeId"),
            kindId = obj.getInt("kindId"),
            props = props,
            modifiers = modifiers,
            slots = slots,
            children = children,
        )
    }

    private fun parsePatch(obj: JSONObject): WireNodePatch {
        val node = parseNode(obj)
        return WireNodePatch(
            nodeId = node.nodeId,
            kindId = node.kindId,
            props = node.props,
            modifiers = node.modifiers,
            slots = node.slots,
            children = node.children,
        )
    }

    private fun parseValue(obj: JSONObject): WireValue {
        return when (val tag = obj.getString("t")) {
            "bool" -> WireValue(tag = tag, b = obj.getBoolean("b"))
            "int" -> WireValue(tag = tag, i = obj.getInt("i"))
            "double" -> WireValue(tag = tag, d = obj.getDouble("d"))
            "string" -> WireValue(tag = tag, s = obj.getString("s"))
            "color" -> WireValue(tag = tag, c = obj.getLong("c"))
            "enum" -> WireValue(tag = tag, e = obj.getInt("e"))
            "handler" -> WireValue(tag = tag, h = obj.getLong("h"))
            "vector" -> WireValue(tag = tag, v = parseVector(obj.getJSONObject("v")))
            else -> throw IllegalArgumentException("Unknown WireValue tag: $tag")
        }
    }

    private fun parseVector(obj: JSONObject): WireVectorLeaf {
        val layersArr = obj.optJSONArray("layers") ?: JSONArray()
        val layers = ArrayList<WireVectorLayer>(layersArr.length())
        for (idx in 0 until layersArr.length()) {
            val l = layersArr.getJSONObject(idx)
            layers.add(
                WireVectorLayer(
                    svgPath = l.getString("svgPath"),
                    fillRule = l.optString("fillRule", "nonzero"),
                    fillColor = if (l.isNull("fillColor")) null else l.getLong("fillColor"),
                    fillCurrentContent = l.optBoolean("fillCurrentContent", true),
                    strokeColor = if (l.isNull("strokeColor")) null else l.getLong("strokeColor"),
                    strokeCurrentContent = l.optBoolean("strokeCurrentContent", false),
                    strokeWidth = l.optDouble("strokeWidth", 0.0),
                )
            )
        }
        return WireVectorLeaf(
            viewBoxWidth = obj.getDouble("viewBoxWidth"),
            viewBoxHeight = obj.getDouble("viewBoxHeight"),
            autoMirrorInRTL = obj.optBoolean("autoMirrorInRTL", false),
            layers = layers,
        )
    }
}

class ComposeWireStore {
    var root: WireNode? by mutableStateOf(null)
        private set
    var sessionEpoch: Long by mutableLongStateOf(0L)
        private set
    var terminated: Boolean by mutableStateOf(false)
        private set
    var terminationError: String? by mutableStateOf(null)
        private set
    var revision: Long by mutableLongStateOf(0L)
        private set

    private val controlledStates = HashMap<ControlledKey, ControlledState>()
    private var suppressingOnChange: Boolean = false

    fun validateHandshake(swiftSchemaJson: String): Boolean {
        if (terminated) return false
        val remote = try {
            ComposeWireDecoder.decodeSchema(swiftSchemaJson)
        } catch (ex: Exception) {
            abort("Invalid Swift schema JSON: \${ex.message}")
            return false
        }
        if (!remote.matchesHost()) {
            abort(
                "Schema mismatch: host=(\${ComposeSchema.TOOLKIT_ID}, v\${ComposeSchema.SCHEMA_VERSION}, \${ComposeSchema.SCHEMA_HASH}) " +
                    "remote=(\${remote.toolkitId}, v\${remote.schemaVersion}, \${remote.schemaHash})"
            )
            return false
        }
        return true
    }

    fun applyBatchJson(json: String): Boolean {
        if (terminated) return false
        val batch = try {
            ComposeWireDecoder.decodeBatch(json)
        } catch (ex: Exception) {
            abort("Failed to decode commit batch: \${ex.message}")
            return false
        }
        return applyBatch(batch)
    }

    fun applyBatch(batch: WireCommitBatch): Boolean {
        if (terminated) return false
        if (!batch.schema.matchesHost()) {
            abort(
                "Schema mismatch on commit: host=(\${ComposeSchema.TOOLKIT_ID}, v\${ComposeSchema.SCHEMA_VERSION}, \${ComposeSchema.SCHEMA_HASH}) " +
                    "batch=(\${batch.schema.toolkitId}, v\${batch.schema.schemaVersion}, \${batch.schema.schemaHash})"
            )
            return false
        }

        when (batch.mode) {
            "noop" -> {
                if (root == null || batch.sessionEpoch != sessionEpoch) {
                    return false
                }
                return true
            }
            "full" -> {
                val nextRoot = batch.root ?: run {
                    abort("Full commit batch missing root node")
                    return false
                }
                if (batch.sessionEpoch != sessionEpoch) {
                    controlledStates.clear()
                }
                sessionEpoch = batch.sessionEpoch
                root = nextRoot
                applyControlledAcks(nextRoot, batch.ackEdits)
                revision += 1L
                return true
            }
            "delta" -> {
                val current = root ?: return false
                if (batch.sessionEpoch != sessionEpoch) return false
                val patchMap = HashMap<Long, WireNodePatch>(batch.patches.size)
                for (patch in batch.patches) {
                    patchMap[patch.nodeId] = patch
                }
                val updated = applyPatches(current, patchMap)
                root = updated
                applyControlledAcks(updated, batch.ackEdits)
                revision += 1L
                return true
            }
            else -> {
                abort("Unknown commit batch mode: \${batch.mode}")
                return false
            }
        }
    }

    fun effectiveBool(node: WireNode, propId: Int, defaultValue: Boolean = false): Boolean {
        val key = ControlledKey(sessionEpoch, node.nodeId, propId)
        val local = controlledStates[key]
        if (local != null && local.localValue.tag == "bool") {
            return local.localValue.b
        }
        return node.boolProp(propId, defaultValue)
    }

    fun dispatchControlledBool(
        nodeId: Long,
        propId: Int,
        handlerToken: Long,
        newValue: Boolean,
        onEventJson: (String) -> Unit,
    ) {
        if (terminated || suppressingOnChange) return
        val key = ControlledKey(sessionEpoch, nodeId, propId)
        val state = controlledStates.getOrPut(key) {
            ControlledState(localValue = WireValue.boolVal(newValue))
        }
        if (state.localValue.tag == "bool" && state.localValue.b == newValue && state.localEditSeq > 0L) {
            return
        }
        state.localEditSeq += 1L
        state.localValue = WireValue.boolVal(newValue)
        state.isComposing = false
        revision += 1L
        onEventJson(
            encodeEventJson(
                nodeId = nodeId,
                propId = propId,
                handlerToken = handlerToken,
                localEditSeq = state.localEditSeq,
                isComposing = false,
                value = WireValue.boolVal(newValue),
            )
        )
    }

    fun dispatchAction(
        nodeId: Long,
        propId: Int,
        handlerToken: Long,
        value: WireValue? = null,
        onEventJson: (String) -> Unit,
    ) {
        if (terminated) return
        onEventJson(
            encodeEventJson(
                nodeId = nodeId,
                propId = propId,
                handlerToken = handlerToken,
                localEditSeq = 0L,
                isComposing = false,
                value = value,
            )
        )
    }

    fun encodeEventJson(
        nodeId: Long,
        propId: Int,
        handlerToken: Long,
        localEditSeq: Long = 0L,
        isComposing: Boolean = false,
        value: WireValue? = null,
    ): String {
        val obj = JSONObject()
            .put("sessionEpoch", sessionEpoch)
            .put("nodeId", nodeId)
            .put("propId", propId)
            .put("handlerToken", handlerToken)
            .put("localEditSeq", localEditSeq)
            .put("isComposing", isComposing)
        if (value == null) {
            obj.put("value", JSONObject.NULL)
        } else {
            obj.put("value", value.toJsonObject())
        }
        return obj.toString()
    }

    private fun abort(message: String) {
        terminated = true
        terminationError = message
        root = null
        controlledStates.clear()
        revision += 1L
    }

    private fun applyControlledAcks(treeRoot: WireNode, ackEdits: List<WireControlledAck>) {
        val ackMap = HashMap<ControlledKey, WireControlledAck>(ackEdits.size)
        for (ack in ackEdits) {
            ackMap[ControlledKey(ack.sessionEpoch, ack.nodeId, ack.propId)] = ack
        }
        suppressingOnChange = true
        try {
            val iterator = controlledStates.entries.iterator()
            while (iterator.hasNext()) {
                val (key, state) = iterator.next()
                if (key.sessionEpoch != sessionEpoch) {
                    iterator.remove()
                    continue
                }
                val node = findNode(treeRoot, key.nodeId) ?: run {
                    iterator.remove()
                    continue
                }
                val incoming = node.props.firstOrNull { it.propId == key.propId }?.value ?: continue
                val ack = ackMap[key]
                if (ack != null) {
                    if (ack.forceOverride) {
                        if (ack.stateRev > state.lastAppliedOverrideRev) {
                            state.lastAppliedOverrideRev = ack.stateRev
                            state.isComposing = false
                            state.localValue = incoming
                        }
                    } else if (!state.isComposing && ack.ackEditSeq >= state.localEditSeq) {
                        state.localValue = incoming
                    }
                } else if (!state.isComposing && state.localEditSeq == 0L) {
                    state.localValue = incoming
                }
            }
        } finally {
            suppressingOnChange = false
        }
    }

    private fun applyPatches(node: WireNode, patchMap: Map<Long, WireNodePatch>): WireNode {
        val patch = patchMap[node.nodeId]
        if (patch != null) {
            return WireNode(
                nodeId = patch.nodeId,
                kindId = patch.kindId,
                props = patch.props,
                modifiers = patch.modifiers,
                slots = patch.slots,
                children = patch.children,
            )
        }
        val updatedSlots = node.slots.map { slot ->
            WireSlot(
                slotId = slot.slotId,
                children = slot.children.map { applyPatches(it, patchMap) },
            )
        }
        val updatedChildren = node.children.map { applyPatches(it, patchMap) }
        return node.copy(slots = updatedSlots, children = updatedChildren)
    }

    private fun findNode(node: WireNode, nodeId: Long): WireNode? {
        if (node.nodeId == nodeId) return node
        for (slot in node.slots) {
            for (child in slot.children) {
                val found = findNode(child, nodeId)
                if (found != null) return found
            }
        }
        for (child in node.children) {
            val found = findNode(child, nodeId)
            if (found != null) return found
        }
        return null
    }
}

private fun WireNode.propValue(propId: Int): WireValue? = props.firstOrNull { it.propId == propId }?.value
private fun WireNode.boolProp(propId: Int, defaultValue: Boolean = false): Boolean = propValue(propId)?.b ?: defaultValue
private fun WireNode.intProp(propId: Int): Int? = propValue(propId)?.let { if (it.tag == "int") it.i else null }
private fun WireNode.doubleProp(propId: Int): Double? = propValue(propId)?.let { if (it.tag == "double") it.d else null }
private fun WireNode.stringProp(propId: Int, defaultValue: String = ""): String = propValue(propId)?.s ?: defaultValue
private fun WireNode.colorProp(propId: Int): Color? = propValue(propId)?.let { if (it.tag == "color") Color(it.c and 0xFFFFFFFFL) else null }
private fun WireNode.enumProp(propId: Int): Int? = propValue(propId)?.let { if (it.tag == "enum") it.e else null }
private fun WireNode.handlerProp(propId: Int): Long? = propValue(propId)?.let { if (it.tag == "handler") it.h else null }
private fun WireNode.vectorProp(propId: Int): WireVectorLeaf? = propValue(propId)?.v
private fun WireNode.slotChildren(slotId: Int): List<WireNode> = slots.firstOrNull { it.slotId == slotId }?.children ?: emptyList()

private fun foldComposeModifiers(
    node: WireNode,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
): Modifier {
    var mod: Modifier = Modifier
    for (op in node.modifiers) {
        mod = when (op.modifierId) {
            ComposeModifierID.PADDING_ALL -> {
                val all = op.args.getOrNull(0)?.d ?: 0.0
                mod.padding(all.dp)
            }
            ComposeModifierID.PADDING_SYMMETRIC -> {
                val horizontal = op.args.getOrNull(0)?.d ?: 0.0
                val vertical = op.args.getOrNull(1)?.d ?: 0.0
                mod.padding(horizontal = horizontal.dp, vertical = vertical.dp)
            }
            ComposeModifierID.FILL_MAX_WIDTH -> {
                val fraction = (op.args.getOrNull(0)?.d ?: 1.0).toFloat()
                mod.fillMaxWidth(fraction)
            }
            ComposeModifierID.FILL_MAX_SIZE -> {
                val fraction = (op.args.getOrNull(0)?.d ?: 1.0).toFloat()
                mod.fillMaxSize(fraction)
            }
            ComposeModifierID.BACKGROUND -> {
                val argb = op.args.getOrNull(0)?.c ?: 0L
                mod.background(Color(argb and 0xFFFFFFFFL))
            }
            ComposeModifierID.CLIP_ROUNDED -> {
                val radius = op.args.getOrNull(0)?.d ?: 0.0
                mod.clip(RoundedCornerShape(radius.dp))
            }
            ComposeModifierID.CLICKABLE -> {
                val token = op.args.getOrNull(0)?.h ?: 0L
                mod.clickable {
                    store.dispatchAction(
                        nodeId = node.nodeId,
                        propId = 0,
                        handlerToken = token,
                        onEventJson = onEventJson,
                    )
                }
            }
            else -> mod
        }
    }
    return mod
}

@Composable
fun ComposeToolkitRoot(
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
) {
    // Subscribe to revision so controlled state and patches always recompose cleanly.
    val currentRevision = store.revision
    if (store.terminated) {
        Box(modifier = Modifier.fillMaxSize().padding(16.dp), contentAlignment = Alignment.Center) {
            Text(
                text = store.terminationError ?: "SwiftCompose session terminated",
                color = MaterialTheme.colorScheme.error,
            )
        }
        return
    }
    val root = store.root
    if (root != null && currentRevision >= 0L) {
        RenderComposeNode(node = root, store = store, onEventJson = onEventJson)
    }
}

@Composable
private fun RenderComposeNode(
    node: WireNode,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
) {
    val modifier = foldComposeModifiers(node, store, onEventJson)
    when (node.kindId) {
        ComposeKindID.SCAFFOLD -> {
            val topBarNodes = node.slotChildren(ComposeSlotID.TOP_BAR)
            val bottomBarNodes = node.slotChildren(ComposeSlotID.BOTTOM_BAR)
            val contentNodes = node.slotChildren(ComposeSlotID.CONTENT)
            Scaffold(
                modifier = modifier,
                topBar = {
                    for (child in topBarNodes) {
                        RenderComposeNode(child, store, onEventJson)
                    }
                },
                bottomBar = {
                    for (child in bottomBarNodes) {
                        RenderComposeNode(child, store, onEventJson)
                    }
                },
            ) { innerPadding ->
                Box(modifier = Modifier.fillMaxSize().padding(innerPadding)) {
                    for (child in contentNodes) {
                        RenderComposeNode(child, store, onEventJson)
                    }
                }
            }
        }

        ComposeKindID.TOP_APP_BAR -> {
            val titleNodes = node.slotChildren(ComposeSlotID.TITLE)
            val actionNodes = node.slotChildren(ComposeSlotID.ACTIONS)
            TopAppBar(
                modifier = modifier,
                title = {
                    for (child in titleNodes) {
                        RenderComposeNode(child, store, onEventJson)
                    }
                },
                actions = {
                    for (child in actionNodes) {
                        RenderComposeNode(child, store, onEventJson)
                    }
                },
            )
        }

        ComposeKindID.NAVIGATION_BAR -> {
            NavigationBar(modifier = modifier) {
                for (child in node.children) {
                    if (child.kindId == ComposeKindID.NAVIGATION_BAR_ITEM) {
                        RenderNavigationBarItem(child, store, onEventJson)
                    } else {
                        RenderComposeNode(child, store, onEventJson)
                    }
                }
            }
        }

        ComposeKindID.NAVIGATION_BAR_ITEM -> {
            Row(modifier = Modifier.fillMaxWidth()) {
                RenderNavigationBarItem(node, store, onEventJson)
            }
        }

        ComposeKindID.BUTTON -> {
            val variant = node.enumProp(ComposePropID.VARIANT) ?: 0
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val clickToken = node.handlerProp(ComposePropID.ON_CLICK) ?: 0L
            val onClickAction: () -> Unit = {
                store.dispatchAction(
                    nodeId = node.nodeId,
                    propId = ComposePropID.ON_CLICK,
                    handlerToken = clickToken,
                    onEventJson = onEventJson,
                )
            }
            val buttonContent: @Composable RowScope.() -> Unit = {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson)
                }
            }
            when (variant) {
                1 -> FilledTonalButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = buttonContent,
                )
                2 -> OutlinedButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = buttonContent,
                )
                3 -> TextButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = buttonContent,
                )
                else -> Button(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = buttonContent,
                )
            }
        }

        ComposeKindID.SWITCH -> {
            val checked = store.effectiveBool(node, ComposePropID.CHECKED, false)
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val changeToken = node.handlerProp(ComposePropID.ON_CHECKED_CHANGE) ?: 0L
            Switch(
                checked = checked,
                onCheckedChange = { nextChecked ->
                    store.dispatchControlledBool(
                        nodeId = node.nodeId,
                        propId = ComposePropID.CHECKED,
                        handlerToken = changeToken,
                        newValue = nextChecked,
                        onEventJson = onEventJson,
                    )
                },
                modifier = modifier,
                enabled = enabled,
            )
        }

        ComposeKindID.LIST_ITEM -> {
            val headlineNodes = node.slotChildren(ComposeSlotID.HEADLINE_CONTENT)
            val supportingNodes = node.slotChildren(ComposeSlotID.SUPPORTING_CONTENT)
            val leadingNodes = node.slotChildren(ComposeSlotID.LEADING_CONTENT)
            val trailingNodes = node.slotChildren(ComposeSlotID.TRAILING_CONTENT)
            ListItem(
                modifier = modifier,
                headlineContent = {
                    for (child in headlineNodes) {
                        RenderComposeNode(child, store, onEventJson)
                    }
                },
                supportingContent = if (supportingNodes.isEmpty()) null else {
                    {
                        for (child in supportingNodes) {
                            RenderComposeNode(child, store, onEventJson)
                        }
                    }
                },
                leadingContent = if (leadingNodes.isEmpty()) null else {
                    {
                        for (child in leadingNodes) {
                            RenderComposeNode(child, store, onEventJson)
                        }
                    }
                },
                trailingContent = if (trailingNodes.isEmpty()) null else {
                    {
                        for (child in trailingNodes) {
                            RenderComposeNode(child, store, onEventJson)
                        }
                    }
                },
            )
        }

        ComposeKindID.LAZY_COLUMN -> {
            val spacing = node.doubleProp(ComposePropID.VERTICAL_SPACING)
            val verticalArrangement = if (spacing != null) Arrangement.spacedBy(spacing.dp) else Arrangement.Top
            val horizontalAlignment = mapHorizontalAlignment(node.enumProp(ComposePropID.HORIZONTAL_ALIGNMENT))
            LazyColumn(
                modifier = modifier,
                verticalArrangement = verticalArrangement,
                horizontalAlignment = horizontalAlignment,
            ) {
                items(items = node.children, key = { it.nodeId }) { child ->
                    RenderComposeNode(child, store, onEventJson)
                }
            }
        }

        ComposeKindID.COLUMN -> {
            val spacing = node.doubleProp(ComposePropID.VERTICAL_SPACING)
            val verticalArrangement = if (spacing != null) Arrangement.spacedBy(spacing.dp) else Arrangement.Top
            val horizontalAlignment = mapHorizontalAlignment(node.enumProp(ComposePropID.HORIZONTAL_ALIGNMENT))
            Column(
                modifier = modifier,
                verticalArrangement = verticalArrangement,
                horizontalAlignment = horizontalAlignment,
            ) {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson)
                }
            }
        }

        ComposeKindID.ROW -> {
            val spacing = node.doubleProp(ComposePropID.HORIZONTAL_SPACING)
            val horizontalArrangement = if (spacing != null) Arrangement.spacedBy(spacing.dp) else Arrangement.Start
            val verticalAlignment = mapVerticalAlignment(node.enumProp(ComposePropID.VERTICAL_ALIGNMENT))
            Row(
                modifier = modifier,
                horizontalArrangement = horizontalArrangement,
                verticalAlignment = verticalAlignment,
            ) {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson)
                }
            }
        }

        ComposeKindID.TEXT -> {
            val text = node.stringProp(ComposePropID.TEXT, "")
            val fontSize = node.doubleProp(ComposePropID.FONT_SIZE)?.sp ?: androidx.compose.ui.unit.TextUnit.Unspecified
            val fontWeight = mapFontWeight(node.enumProp(ComposePropID.FONT_WEIGHT))
            val color = node.colorProp(ComposePropID.COLOR) ?: Color.Unspecified
            val maxLines = node.intProp(ComposePropID.MAX_LINES) ?: Int.MAX_VALUE
            Text(
                text = text,
                modifier = modifier,
                color = color,
                fontSize = fontSize,
                fontWeight = fontWeight,
                maxLines = maxLines,
            )
        }

        ComposeKindID.VECTOR_ICON -> {
            val vector = node.vectorProp(ComposePropID.VECTOR_PAYLOAD)
            val iconSize = node.doubleProp(ComposePropID.SIZE) ?: 24.0
            val description = node.propValue(ComposePropID.CONTENT_DESCRIPTION)?.s
            if (vector != null) {
                RenderVectorIcon(
                    vector = vector,
                    iconSizeDp = iconSize,
                    description = description,
                    modifier = modifier,
                )
            }
        }

        else -> {
            throw IllegalStateException("Unsupported ComposeKindID: \${node.kindId}")
        }
    }
}

@Composable
private fun RowScope.RenderNavigationBarItem(
    node: WireNode,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
) {
    val modifier = foldComposeModifiers(node, store, onEventJson)
    val selected = node.boolProp(ComposePropID.SELECTED, false)
    val enabled = node.boolProp(ComposePropID.ENABLED, true)
    val clickToken = node.handlerProp(ComposePropID.ON_CLICK) ?: 0L
    val iconNodes = node.slotChildren(ComposeSlotID.ICON)
    val labelNodes = node.slotChildren(ComposeSlotID.LABEL)
    NavigationBarItem(
        selected = selected,
        onClick = {
            store.dispatchAction(
                nodeId = node.nodeId,
                propId = ComposePropID.ON_CLICK,
                handlerToken = clickToken,
                onEventJson = onEventJson,
            )
        },
        icon = {
            for (child in iconNodes) {
                RenderComposeNode(child, store, onEventJson)
            }
        },
        modifier = modifier,
        enabled = enabled,
        label = if (labelNodes.isEmpty()) null else {
            {
                for (child in labelNodes) {
                    RenderComposeNode(child, store, onEventJson)
                }
            }
        },
    )
}

@Composable
private fun RenderVectorIcon(
    vector: WireVectorLeaf,
    iconSizeDp: Double,
    description: String?,
    modifier: Modifier,
) {
    val contentColor = LocalContentColor.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val parsedPaths: List<Pair<WireVectorLayer, Path>> = remember(vector) {
        vector.layers.map { layer ->
            val path = PathParser().parsePathString(layer.svgPath).toPath()
            path.fillType = if (layer.fillRule == "evenodd") PathFillType.EvenOdd else PathFillType.NonZero
            layer to path
        }
    }
    val semanticModifier = if (description != null) {
        modifier.semantics { contentDescription = description }
    } else {
        modifier
    }
    Canvas(modifier = semanticModifier.size(iconSizeDp.dp)) {
        val vbW = if (vector.viewBoxWidth > 0.0) vector.viewBoxWidth.toFloat() else 24f
        val vbH = if (vector.viewBoxHeight > 0.0) vector.viewBoxHeight.toFloat() else 24f
        val scale = minOf(size.width / vbW, size.height / vbH)
        val dx = (size.width - vbW * scale) / 2f
        val dy = (size.height - vbH * scale) / 2f
        withTransform({
            if (isRtl && vector.autoMirrorInRTL) {
                scale(scaleX = -1f, scaleY = 1f, pivot = center)
            }
            translate(left = dx, top = dy)
            scale(scaleX = scale, scaleY = scale, pivot = Offset.Zero)
        }) {
            for ((layer, path) in parsedPaths) {
                val fill = when {
                    layer.fillCurrentContent -> contentColor
                    layer.fillColor != null -> Color(layer.fillColor and 0xFFFFFFFFL)
                    else -> null
                }
                if (fill != null) {
                    drawPath(path = path, color = fill)
                }
                val stroke = when {
                    layer.strokeCurrentContent -> contentColor
                    layer.strokeColor != null -> Color(layer.strokeColor and 0xFFFFFFFFL)
                    else -> null
                }
                if (stroke != null && layer.strokeWidth > 0.0) {
                    drawPath(
                        path = path,
                        color = stroke,
                        style = Stroke(width = layer.strokeWidth.toFloat()),
                    )
                }
            }
        }
    }
}

private fun mapHorizontalAlignment(code: Int?): Alignment.Horizontal = when (code) {
    1 -> Alignment.CenterHorizontally
    2 -> Alignment.End
    else -> Alignment.Start
}

private fun mapVerticalAlignment(code: Int?): Alignment.Vertical = when (code) {
    1 -> Alignment.CenterVertically
    2 -> Alignment.Bottom
    else -> Alignment.Top
}

private fun mapFontWeight(code: Int?): FontWeight? = when (code) {
    0 -> FontWeight.Normal
    1 -> FontWeight.Medium
    2 -> FontWeight.SemiBold
    3 -> FontWeight.Bold
    else -> null
}
`
}
