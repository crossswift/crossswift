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
      throw new Error(`Unsupported Compose handler wireType: ${wireType}`)
  }
}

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
  lines.push('')
  lines.push(`  func border(width: Double, color: UInt32, cornerRadius: Double = 0) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.border, args: [.double(width), .color(color), .double(cornerRadius)])`)
  lines.push(`  }`)
  lines.push('')
  lines.push(`  func opacity(_ alpha: Double) -> ComposeModifier {`)
  lines.push(`    appending(modifierId: ComposeModifierID.opacity, args: [.double(alpha)])`)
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
  lines.push(`  func weight(_ weight: Double) -> ModifiedComposeElement<Self> {`)
  lines.push(`    modifier(ComposeModifier.empty.weight(weight))`)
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

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgeDefaults
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CenterAlignedTopAppBar
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DividerDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MediumTopAppBar
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.OutlinedIconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.ProgressIndicatorDefaults
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SearchBar
import androidx.compose.material3.SearchBarDefaults
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SingleChoiceSegmentedButtonRowScope
import androidx.compose.material3.Slider
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.TopAppBarScrollBehavior
import androidx.compose.material3.contentColorFor
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import kotlinx.coroutines.launch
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
    val sl: List<String> = emptyList(),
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
            "stringList" -> {
                val arr = JSONArray()
                for (item in sl) {
                    arr.put(item)
                }
                obj.put("sl", arr)
            }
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
        fun stringListVal(value: List<String>): WireValue = WireValue(tag = "stringList", sl = value)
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
            "stringList" -> {
                val arr = obj.optJSONArray("sl") ?: JSONArray()
                val items = ArrayList<String>(arr.length())
                for (idx in 0 until arr.length()) {
                    items.add(arr.getString(idx))
                }
                WireValue(tag = tag, sl = items)
            }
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

    fun effectiveDouble(node: WireNode, propId: Int, defaultValue: Double = 0.0): Double {
        val key = ControlledKey(sessionEpoch, node.nodeId, propId)
        val local = controlledStates[key]
        if (local != null && local.localValue.tag == "double") {
            return local.localValue.d
        }
        return node.doubleProp(propId) ?: defaultValue
    }

    fun effectiveString(node: WireNode, propId: Int, defaultValue: String = ""): String {
        val key = ControlledKey(sessionEpoch, node.nodeId, propId)
        val local = controlledStates[key]
        if (local != null && local.localValue.tag == "string") {
            return local.localValue.s
        }
        return node.stringProp(propId, defaultValue)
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

    fun dispatchControlledDouble(
        nodeId: Long,
        propId: Int,
        handlerToken: Long,
        newValue: Double,
        onEventJson: (String) -> Unit,
    ) {
        if (terminated || suppressingOnChange) return
        val key = ControlledKey(sessionEpoch, nodeId, propId)
        val state = controlledStates.getOrPut(key) {
            ControlledState(localValue = WireValue.doubleVal(newValue))
        }
        if (state.localValue.tag == "double" && state.localValue.d == newValue && state.localEditSeq > 0L) {
            return
        }
        state.localEditSeq += 1L
        state.localValue = WireValue.doubleVal(newValue)
        state.isComposing = false
        revision += 1L
        onEventJson(
            encodeEventJson(
                nodeId = nodeId,
                propId = propId,
                handlerToken = handlerToken,
                localEditSeq = state.localEditSeq,
                isComposing = false,
                value = WireValue.doubleVal(newValue),
            )
        )
    }

    fun dispatchControlledString(
        nodeId: Long,
        propId: Int,
        handlerToken: Long,
        newValue: String,
        isComposing: Boolean,
        onEventJson: (String) -> Unit,
    ) {
        if (terminated || suppressingOnChange) return
        val key = ControlledKey(sessionEpoch, nodeId, propId)
        val state = controlledStates.getOrPut(key) {
            ControlledState(localValue = WireValue.stringVal(newValue))
        }
        if (
            state.localValue.tag == "string" &&
            state.localValue.s == newValue &&
            state.isComposing == isComposing &&
            state.localEditSeq > 0L
        ) {
            return
        }
        state.localEditSeq += 1L
        state.localValue = WireValue.stringVal(newValue)
        state.isComposing = isComposing
        revision += 1L
        onEventJson(
            encodeEventJson(
                nodeId = nodeId,
                propId = propId,
                handlerToken = handlerToken,
                localEditSeq = state.localEditSeq,
                isComposing = isComposing,
                value = WireValue.stringVal(newValue),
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
        if (terminated || handlerToken == 0L) return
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
private fun WireNode.optionalStringProp(propId: Int): String? = propValue(propId)?.let { if (it.tag == "string") it.s else null }
private fun WireNode.stringListProp(propId: Int): List<String> = propValue(propId)?.let { if (it.tag == "stringList") it.sl else emptyList() } ?: emptyList()
private fun WireNode.colorProp(propId: Int): Color? = propValue(propId)?.let { if (it.tag == "color") Color(it.c and 0xFFFFFFFFL) else null }
private fun WireNode.enumProp(propId: Int): Int? = propValue(propId)?.let { if (it.tag == "enum") it.e else null }
private fun WireNode.handlerProp(propId: Int): Long? = propValue(propId)?.let { if (it.tag == "handler") it.h else null }
private fun WireNode.vectorProp(propId: Int): WireVectorLeaf? = propValue(propId)?.v
private fun WireNode.slotChildren(slotId: Int): List<WireNode> = slots.firstOrNull { it.slotId == slotId }?.children ?: emptyList()

private val LocalTopAppBarScrollBehavior = compositionLocalOf<TopAppBarScrollBehavior?> { null }

private val BACK_ARROW_VECTOR = WireVectorLeaf(
    viewBoxWidth = 24.0,
    viewBoxHeight = 24.0,
    autoMirrorInRTL = true,
    layers = listOf(
        WireVectorLayer(
            svgPath = "M20,11H7.83l5.59-5.59L12,4l-8,8l8,8l1.41-1.41L7.83,13H20V11z",
            fillRule = "nonzero",
            fillColor = null,
            fillCurrentContent = true,
            strokeColor = null,
            strokeCurrentContent = false,
            strokeWidth = 0.0,
        )
    ),
)

private fun findTopAppBarStyle(nodes: List<WireNode>): Int? {
    for (child in nodes) {
        if (child.kindId == ComposeKindID.TOP_APP_BAR) {
            return child.enumProp(ComposePropID.STYLE) ?: 0
        }
        val nested = findTopAppBarStyle(child.children)
        if (nested != null) return nested
    }
    return null
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private fun foldComposeModifiers(
    node: WireNode,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
    rowScope: RowScope? = null,
    columnScope: ColumnScope? = null,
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
            ComposeModifierID.BORDER -> {
                val width = op.args.getOrNull(0)?.d ?: 1.0
                val argb = op.args.getOrNull(1)?.c ?: 0L
                val radius = op.args.getOrNull(2)?.d ?: 0.0
                mod.border(
                    width = width.dp,
                    color = Color(argb and 0xFFFFFFFFL),
                    shape = RoundedCornerShape(radius.dp),
                )
            }
            ComposeModifierID.OPACITY -> {
                val alpha = (op.args.getOrNull(0)?.d ?: 1.0).toFloat().coerceIn(0f, 1f)
                mod.alpha(alpha)
            }
            ComposeModifierID.WEIGHT -> {
                val w = (op.args.getOrNull(0)?.d ?: 1.0).toFloat().coerceAtLeast(0.01f)
                when {
                    rowScope != null -> with(rowScope) { mod.weight(w) }
                    columnScope != null -> with(columnScope) { mod.weight(w) }
                    else -> mod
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
    onThemeModeChange: ((Boolean) -> Unit)? = null,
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
        RenderComposeNode(
            node = root,
            store = store,
            onEventJson = onEventJson,
            onThemeModeChange = onThemeModeChange,
        )
    }
}

@Composable
private fun RenderComposeNode(
    node: WireNode,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
    onThemeModeChange: ((Boolean) -> Unit)? = null,
    rowScope: RowScope? = null,
    columnScope: ColumnScope? = null,
) {
    val modifier = foldComposeModifiers(node, store, onEventJson, rowScope, columnScope)
    when (node.kindId) {
        ComposeKindID.THEME -> {
            val darkTheme = node.boolProp(ComposePropID.DARK_THEME, false)
            val fallbackScheme = if (darkTheme) darkColorScheme() else lightColorScheme()
            val primary = node.colorProp(ComposePropID.PRIMARY) ?: fallbackScheme.primary
            val onPrimary = node.colorProp(ComposePropID.ON_PRIMARY) ?: fallbackScheme.onPrimary
            val primaryContainer = node.colorProp(ComposePropID.PRIMARY_CONTAINER) ?: fallbackScheme.primaryContainer
            val onPrimaryContainer = node.colorProp(ComposePropID.ON_PRIMARY_CONTAINER) ?: fallbackScheme.onPrimaryContainer
            val secondary = node.colorProp(ComposePropID.SECONDARY) ?: fallbackScheme.secondary
            val onSecondary = node.colorProp(ComposePropID.ON_SECONDARY) ?: fallbackScheme.onSecondary
            val secondaryContainer = node.colorProp(ComposePropID.SECONDARY_CONTAINER) ?: fallbackScheme.secondaryContainer
            val onSecondaryContainer = node.colorProp(ComposePropID.ON_SECONDARY_CONTAINER) ?: fallbackScheme.onSecondaryContainer
            val tertiary = node.colorProp(ComposePropID.TERTIARY) ?: fallbackScheme.tertiary
            val onTertiary = node.colorProp(ComposePropID.ON_TERTIARY) ?: fallbackScheme.onTertiary
            val tertiaryContainer = node.colorProp(ComposePropID.TERTIARY_CONTAINER) ?: fallbackScheme.tertiaryContainer
            val onTertiaryContainer = node.colorProp(ComposePropID.ON_TERTIARY_CONTAINER) ?: fallbackScheme.onTertiaryContainer
            val error = node.colorProp(ComposePropID.ERROR) ?: fallbackScheme.error
            val onError = node.colorProp(ComposePropID.ON_ERROR) ?: fallbackScheme.onError
            val errorContainer = node.colorProp(ComposePropID.ERROR_CONTAINER) ?: fallbackScheme.errorContainer
            val onErrorContainer = node.colorProp(ComposePropID.ON_ERROR_CONTAINER) ?: fallbackScheme.onErrorContainer
            val background = node.colorProp(ComposePropID.BACKGROUND) ?: fallbackScheme.background
            val onBackground = node.colorProp(ComposePropID.ON_BACKGROUND) ?: fallbackScheme.onBackground
            val surface = node.colorProp(ComposePropID.SURFACE) ?: fallbackScheme.surface
            val onSurface = node.colorProp(ComposePropID.ON_SURFACE) ?: fallbackScheme.onSurface
            val surfaceVariant = node.colorProp(ComposePropID.SURFACE_VARIANT) ?: fallbackScheme.surfaceVariant
            val onSurfaceVariant = node.colorProp(ComposePropID.ON_SURFACE_VARIANT) ?: fallbackScheme.onSurfaceVariant
            val surfaceContainerLowest = node.colorProp(ComposePropID.SURFACE_CONTAINER_LOWEST) ?: fallbackScheme.surfaceContainerLowest
            val surfaceContainerLow = node.colorProp(ComposePropID.SURFACE_CONTAINER_LOW) ?: fallbackScheme.surfaceContainerLow
            val surfaceContainer = node.colorProp(ComposePropID.SURFACE_CONTAINER) ?: fallbackScheme.surfaceContainer
            val surfaceContainerHigh = node.colorProp(ComposePropID.SURFACE_CONTAINER_HIGH) ?: fallbackScheme.surfaceContainerHigh
            val surfaceContainerHighest = node.colorProp(ComposePropID.SURFACE_CONTAINER_HIGHEST) ?: fallbackScheme.surfaceContainerHighest
            val outline = node.colorProp(ComposePropID.OUTLINE) ?: fallbackScheme.outline
            val outlineVariant = node.colorProp(ComposePropID.OUTLINE_VARIANT) ?: fallbackScheme.outlineVariant

            val colorScheme = if (darkTheme) {
                darkColorScheme(
                    primary = primary,
                    onPrimary = onPrimary,
                    primaryContainer = primaryContainer,
                    onPrimaryContainer = onPrimaryContainer,
                    secondary = secondary,
                    onSecondary = onSecondary,
                    secondaryContainer = secondaryContainer,
                    onSecondaryContainer = onSecondaryContainer,
                    tertiary = tertiary,
                    onTertiary = onTertiary,
                    tertiaryContainer = tertiaryContainer,
                    onTertiaryContainer = onTertiaryContainer,
                    error = error,
                    onError = onError,
                    errorContainer = errorContainer,
                    onErrorContainer = onErrorContainer,
                    background = background,
                    onBackground = onBackground,
                    surface = surface,
                    onSurface = onSurface,
                    surfaceVariant = surfaceVariant,
                    onSurfaceVariant = onSurfaceVariant,
                    surfaceContainerLowest = surfaceContainerLowest,
                    surfaceContainerLow = surfaceContainerLow,
                    surfaceContainer = surfaceContainer,
                    surfaceContainerHigh = surfaceContainerHigh,
                    surfaceContainerHighest = surfaceContainerHighest,
                    outline = outline,
                    outlineVariant = outlineVariant,
                )
            } else {
                lightColorScheme(
                    primary = primary,
                    onPrimary = onPrimary,
                    primaryContainer = primaryContainer,
                    onPrimaryContainer = onPrimaryContainer,
                    secondary = secondary,
                    onSecondary = onSecondary,
                    secondaryContainer = secondaryContainer,
                    onSecondaryContainer = onSecondaryContainer,
                    tertiary = tertiary,
                    onTertiary = onTertiary,
                    tertiaryContainer = tertiaryContainer,
                    onTertiaryContainer = onTertiaryContainer,
                    error = error,
                    onError = onError,
                    errorContainer = errorContainer,
                    onErrorContainer = onErrorContainer,
                    background = background,
                    onBackground = onBackground,
                    surface = surface,
                    onSurface = onSurface,
                    surfaceVariant = surfaceVariant,
                    onSurfaceVariant = onSurfaceVariant,
                    surfaceContainerLowest = surfaceContainerLowest,
                    surfaceContainerLow = surfaceContainerLow,
                    surfaceContainer = surfaceContainer,
                    surfaceContainerHigh = surfaceContainerHigh,
                    surfaceContainerHighest = surfaceContainerHighest,
                    outline = outline,
                    outlineVariant = outlineVariant,
                )
            }

            val view = LocalView.current
            SideEffect {
                val window = view.context.findActivity()?.window
                if (window != null) {
                    val controller = WindowCompat.getInsetsController(window, view)
                    controller.isAppearanceLightStatusBars = !darkTheme
                    controller.isAppearanceLightNavigationBars = !darkTheme
                }
                onThemeModeChange?.invoke(darkTheme)
            }

            MaterialTheme(colorScheme = colorScheme) {
                Surface(
                    modifier = modifier,
                    color = colorScheme.background,
                    contentColor = colorScheme.onBackground,
                ) {
                    for (child in node.children) {
                        RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                    }
                }
            }
        }

        ComposeKindID.SCAFFOLD -> {
            val topBarNodes = node.slotChildren(ComposeSlotID.TOP_BAR)
            val bottomBarNodes = node.slotChildren(ComposeSlotID.BOTTOM_BAR)
            val contentNodes = node.slotChildren(ComposeSlotID.CONTENT)
            val snackbarMessage = node.optionalStringProp(ComposePropID.SNACKBAR_MESSAGE)
            val snackbarActionLabel = node.optionalStringProp(ComposePropID.SNACKBAR_ACTION_LABEL)
            val snackbarRevision = node.intProp(ComposePropID.SNACKBAR_REVISION) ?: 0
            val snackbarActionToken = node.handlerProp(ComposePropID.ON_SNACKBAR_ACTION) ?: 0L
            val snackbarDismissToken = node.handlerProp(ComposePropID.ON_SNACKBAR_DISMISS) ?: 0L
            val snackbarHostState = remember(node.nodeId) { SnackbarHostState() }
            LaunchedEffect(snackbarRevision) {
                if (snackbarRevision > 0 && !snackbarMessage.isNullOrEmpty()) {
                    snackbarHostState.currentSnackbarData?.dismiss()
                    val result = snackbarHostState.showSnackbar(
                        message = snackbarMessage,
                        actionLabel = snackbarActionLabel?.takeIf { it.isNotEmpty() },
                        withDismissAction = snackbarActionLabel.isNullOrEmpty(),
                        duration = SnackbarDuration.Short,
                    )
                    when (result) {
                        SnackbarResult.ActionPerformed -> {
                            if (snackbarActionToken != 0L) {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_SNACKBAR_ACTION,
                                    handlerToken = snackbarActionToken,
                                    onEventJson = onEventJson,
                                )
                            }
                        }
                        SnackbarResult.Dismissed -> {
                            if (snackbarDismissToken != 0L) {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_SNACKBAR_DISMISS,
                                    handlerToken = snackbarDismissToken,
                                    onEventJson = onEventJson,
                                )
                            }
                        }
                    }
                }
            }
            val topBarStyle = findTopAppBarStyle(topBarNodes)
            val scrollBehavior = if (topBarStyle == 2 || topBarStyle == 3) {
                TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
            } else {
                null
            }
            val scaffoldModifier = if (scrollBehavior != null) {
                modifier.nestedScroll(scrollBehavior.nestedScrollConnection)
            } else {
                modifier
            }
            CompositionLocalProvider(LocalTopAppBarScrollBehavior provides scrollBehavior) {
                Scaffold(
                    modifier = scaffoldModifier,
                    topBar = {
                        for (child in topBarNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                        }
                    },
                    bottomBar = {
                        for (child in bottomBarNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                        }
                    },
                    snackbarHost = {
                        SnackbarHost(hostState = snackbarHostState)
                    },
                ) { innerPadding ->
                    Box(modifier = Modifier.fillMaxSize().padding(innerPadding)) {
                        for (child in contentNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                        }
                    }
                }
            }
        }

        ComposeKindID.TOP_APP_BAR -> {
            val style = node.enumProp(ComposePropID.STYLE) ?: 0
            val showBack = node.boolProp(ComposePropID.SHOW_BACK, false)
            val backToken = node.handlerProp(ComposePropID.ON_BACK) ?: 0L
            val titleNodes = node.slotChildren(ComposeSlotID.TITLE)
            val actionNodes = node.slotChildren(ComposeSlotID.ACTIONS)
            val inheritedScrollBehavior = LocalTopAppBarScrollBehavior.current
            val effectiveScrollBehavior = if (style == 2 || style == 3) {
                inheritedScrollBehavior ?: TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
            } else {
                null
            }
            val titleContent: @Composable () -> Unit = {
                for (child in titleNodes) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                }
            }
            val navIconContent: @Composable () -> Unit = {
                if (showBack) {
                    IconButton(
                        onClick = {
                            if (backToken != 0L) {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_BACK,
                                    handlerToken = backToken,
                                    onEventJson = onEventJson,
                                )
                            }
                        },
                    ) {
                        RenderVectorIcon(
                            vector = BACK_ARROW_VECTOR,
                            iconSizeDp = 24.0,
                            description = "Back",
                            modifier = Modifier,
                        )
                    }
                }
            }
            val actionsContent: @Composable RowScope.() -> Unit = {
                for (child in actionNodes) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange, rowScope = this)
                }
            }
            when (style) {
                1 -> CenterAlignedTopAppBar(
                    title = titleContent,
                    modifier = modifier,
                    navigationIcon = navIconContent,
                    actions = actionsContent,
                )
                2 -> MediumTopAppBar(
                    title = titleContent,
                    modifier = modifier,
                    navigationIcon = navIconContent,
                    actions = actionsContent,
                    scrollBehavior = effectiveScrollBehavior,
                )
                3 -> LargeTopAppBar(
                    title = titleContent,
                    modifier = modifier,
                    navigationIcon = navIconContent,
                    actions = actionsContent,
                    scrollBehavior = effectiveScrollBehavior,
                )
                else -> TopAppBar(
                    title = titleContent,
                    modifier = modifier,
                    navigationIcon = navIconContent,
                    actions = actionsContent,
                )
            }
        }

        ComposeKindID.NAVIGATION_BAR -> {
            NavigationBar(modifier = modifier) {
                for (child in node.children) {
                    if (child.kindId == ComposeKindID.NAVIGATION_BAR_ITEM) {
                        RenderNavigationBarItem(child, store, onEventJson, onThemeModeChange)
                    } else {
                        RenderComposeNode(child, store, onEventJson, onThemeModeChange, rowScope = this)
                    }
                }
            }
        }

        ComposeKindID.NAVIGATION_BAR_ITEM -> {
            Row(modifier = Modifier.fillMaxWidth()) {
                RenderNavigationBarItem(node, store, onEventJson, onThemeModeChange)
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
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange, rowScope = this)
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

        ComposeKindID.ICON_BUTTON -> {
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
            val iconContent: @Composable () -> Unit = {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                }
            }
            when (variant) {
                1 -> FilledIconButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = iconContent,
                )
                2 -> FilledTonalIconButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = iconContent,
                )
                3 -> OutlinedIconButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = iconContent,
                )
                else -> IconButton(
                    onClick = onClickAction,
                    modifier = modifier,
                    enabled = enabled,
                    content = iconContent,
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

        ComposeKindID.CHECKBOX -> {
            val checked = store.effectiveBool(node, ComposePropID.CHECKED, false)
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val changeToken = node.handlerProp(ComposePropID.ON_CHECKED_CHANGE) ?: 0L
            Checkbox(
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

        ComposeKindID.RADIO_BUTTON -> {
            val selected = node.boolProp(ComposePropID.SELECTED, false)
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val clickToken = node.handlerProp(ComposePropID.ON_CLICK) ?: 0L
            RadioButton(
                selected = selected,
                onClick = {
                    store.dispatchAction(
                        nodeId = node.nodeId,
                        propId = ComposePropID.ON_CLICK,
                        handlerToken = clickToken,
                        onEventJson = onEventJson,
                    )
                },
                modifier = modifier,
                enabled = enabled,
            )
        }

        ComposeKindID.SLIDER -> {
            val minVal = (node.doubleProp(ComposePropID.MIN) ?: 0.0).toFloat()
            val maxRaw = (node.doubleProp(ComposePropID.MAX) ?: 1.0).toFloat()
            val maxVal = if (maxRaw > minVal) maxRaw else minVal + 1f
            val currentVal = store.effectiveDouble(node, ComposePropID.VALUE, minVal.toDouble())
                .toFloat()
                .coerceIn(minVal, maxVal)
            val steps = (node.intProp(ComposePropID.STEPS) ?: 0).coerceAtLeast(0)
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val changeToken = node.handlerProp(ComposePropID.ON_VALUE_CHANGE) ?: 0L
            Slider(
                value = currentVal,
                onValueChange = { nextVal ->
                    store.dispatchControlledDouble(
                        nodeId = node.nodeId,
                        propId = ComposePropID.VALUE,
                        handlerToken = changeToken,
                        newValue = nextVal.toDouble(),
                        onEventJson = onEventJson,
                    )
                },
                modifier = modifier,
                enabled = enabled,
                valueRange = minVal..maxVal,
                steps = steps,
            )
        }

        ComposeKindID.OUTLINED_TEXT_FIELD -> {
            val effectiveText = store.effectiveString(node, ComposePropID.VALUE, "")
            val labelText = node.optionalStringProp(ComposePropID.LABEL)
            val placeholderText = node.optionalStringProp(ComposePropID.PLACEHOLDER)
            val supportingText = node.optionalStringProp(ComposePropID.SUPPORTING_TEXT)
            val errorText = node.optionalStringProp(ComposePropID.ERROR_TEXT)
            val isError = node.boolProp(ComposePropID.IS_ERROR, false) || !errorText.isNullOrEmpty()
            val displayedSupportingText = if (!errorText.isNullOrEmpty()) errorText else supportingText
            val isSecure = node.boolProp(ComposePropID.IS_SECURE, false)
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val singleLine = node.boolProp(ComposePropID.SINGLE_LINE, true)
            val imeActionCode = node.enumProp(ComposePropID.IME_ACTION) ?: 0
            val submitToken = node.handlerProp(ComposePropID.ON_SUBMIT) ?: 0L
            val changeToken = node.handlerProp(ComposePropID.ON_VALUE_CHANGE) ?: 0L

            var textFieldValue by remember(node.nodeId) {
                mutableStateOf(TextFieldValue(text = effectiveText, selection = TextRange(effectiveText.length)))
            }
            if (textFieldValue.text != effectiveText && textFieldValue.composition == null) {
                val clampedStart = textFieldValue.selection.start.coerceIn(0, effectiveText.length)
                val clampedEnd = textFieldValue.selection.end.coerceIn(0, effectiveText.length)
                textFieldValue = TextFieldValue(
                    text = effectiveText,
                    selection = TextRange(clampedStart, clampedEnd),
                )
            }

            val triggerSubmit: () -> Unit = {
                if (submitToken != 0L) {
                    store.dispatchAction(
                        nodeId = node.nodeId,
                        propId = ComposePropID.ON_SUBMIT,
                        handlerToken = submitToken,
                        value = WireValue.stringVal(textFieldValue.text),
                        onEventJson = onEventJson,
                    )
                }
            }

            OutlinedTextField(
                value = textFieldValue,
                onValueChange = { nextValue ->
                    textFieldValue = nextValue
                    store.dispatchControlledString(
                        nodeId = node.nodeId,
                        propId = ComposePropID.VALUE,
                        handlerToken = changeToken,
                        newValue = nextValue.text,
                        isComposing = nextValue.composition != null,
                        onEventJson = onEventJson,
                    )
                },
                modifier = modifier,
                enabled = enabled,
                label = labelText?.let { { Text(it) } },
                placeholder = placeholderText?.let { { Text(it) } },
                supportingText = displayedSupportingText?.let { { Text(it) } },
                isError = isError,
                visualTransformation = if (isSecure) {
                    PasswordVisualTransformation()
                } else {
                    VisualTransformation.None
                },
                keyboardOptions = KeyboardOptions(imeAction = mapImeAction(imeActionCode)),
                keyboardActions = KeyboardActions(
                    onDone = { triggerSubmit() },
                    onNext = { triggerSubmit() },
                    onSearch = { triggerSubmit() },
                    onSend = { triggerSubmit() },
                ),
                singleLine = singleLine,
            )
        }

        ComposeKindID.SEARCH_BAR -> {
            val queryText = store.effectiveString(node, ComposePropID.QUERY, "")
            val placeholderText = node.optionalStringProp(ComposePropID.PLACEHOLDER)
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val changeToken = node.handlerProp(ComposePropID.ON_QUERY_CHANGE) ?: 0L
            val searchToken = node.handlerProp(ComposePropID.ON_SEARCH) ?: 0L
            SearchBar(
                inputField = {
                    SearchBarDefaults.InputField(
                        query = queryText,
                        onQueryChange = { nextQuery ->
                            store.dispatchControlledString(
                                nodeId = node.nodeId,
                                propId = ComposePropID.QUERY,
                                handlerToken = changeToken,
                                newValue = nextQuery,
                                isComposing = false,
                                onEventJson = onEventJson,
                            )
                        },
                        onSearch = { submitted ->
                            if (searchToken != 0L) {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_SEARCH,
                                    handlerToken = searchToken,
                                    value = WireValue.stringVal(submitted),
                                    onEventJson = onEventJson,
                                )
                            }
                        },
                        expanded = false,
                        onExpandedChange = {},
                        enabled = enabled,
                        placeholder = placeholderText?.let { { Text(it) } },
                    )
                },
                expanded = false,
                onExpandedChange = {},
                modifier = modifier,
                content = {},
            )
        }

        ComposeKindID.SINGLE_CHOICE_SEGMENTED_BUTTON_ROW -> {
            val segmentedChildren = node.children.filter { it.kindId == ComposeKindID.SEGMENTED_BUTTON }
            SingleChoiceSegmentedButtonRow(modifier = modifier) {
                val total = segmentedChildren.size.coerceAtLeast(1)
                segmentedChildren.forEachIndexed { index, child ->
                    RenderSegmentedButton(
                        node = child,
                        index = index,
                        count = total,
                        store = store,
                        onEventJson = onEventJson,
                    )
                }
            }
        }

        ComposeKindID.SEGMENTED_BUTTON -> {
            SingleChoiceSegmentedButtonRow(modifier = Modifier) {
                RenderSegmentedButton(
                    node = node,
                    index = 0,
                    count = 1,
                    store = store,
                    onEventJson = onEventJson,
                )
            }
        }

        ComposeKindID.DROPDOWN_MENU -> {
            val expanded = node.boolProp(ComposePropID.EXPANDED, false)
            val items = node.stringListProp(ComposePropID.ITEMS)
            val selectToken = node.handlerProp(ComposePropID.ON_SELECT) ?: 0L
            val dismissToken = node.handlerProp(ComposePropID.ON_DISMISS) ?: 0L
            Box(modifier = modifier) {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                }
                DropdownMenu(
                    expanded = expanded,
                    onDismissRequest = {
                        store.dispatchAction(
                            nodeId = node.nodeId,
                            propId = ComposePropID.ON_DISMISS,
                            handlerToken = dismissToken,
                            onEventJson = onEventJson,
                        )
                    },
                ) {
                    items.forEachIndexed { idx, label ->
                        DropdownMenuItem(
                            text = { Text(label) },
                            onClick = {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_SELECT,
                                    handlerToken = selectToken,
                                    value = WireValue.intVal(idx),
                                    onEventJson = onEventJson,
                                )
                            },
                        )
                    }
                }
            }
        }

        ComposeKindID.DATE_PICKER -> {
            val epochSeconds = node.doubleProp(ComposePropID.EPOCH_SECONDS) ?: 0.0
            val initialMillis = if (epochSeconds > 0.0) (epochSeconds * 1000.0).toLong() else null
            val selectToken = node.handlerProp(ComposePropID.ON_DATE_SELECTED) ?: 0L
            val pickerState = rememberDatePickerState(initialSelectedDateMillis = initialMillis)
            var lastReportedMillis by remember(node.nodeId) { mutableStateOf(initialMillis) }
            LaunchedEffect(pickerState.selectedDateMillis) {
                val selected = pickerState.selectedDateMillis
                if (selected != null && selected != lastReportedMillis) {
                    lastReportedMillis = selected
                    store.dispatchAction(
                        nodeId = node.nodeId,
                        propId = ComposePropID.ON_DATE_SELECTED,
                        handlerToken = selectToken,
                        value = WireValue.doubleVal(selected.toDouble() / 1000.0),
                        onEventJson = onEventJson,
                    )
                }
            }
            DatePicker(state = pickerState, modifier = modifier)
        }

        ComposeKindID.MODAL_BOTTOM_SHEET -> {
            val isPresented = node.boolProp(ComposePropID.IS_PRESENTED, false)
            val presentationToken = node.intProp(ComposePropID.PRESENTATION_TOKEN) ?: 0
            val dismissToken = node.handlerProp(ComposePropID.ON_DISMISS) ?: 0L
            if (isPresented) {
                key(presentationToken) {
                    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = false)
                    ModalBottomSheet(
                        onDismissRequest = {
                            store.dispatchAction(
                                nodeId = node.nodeId,
                                propId = ComposePropID.ON_DISMISS,
                                handlerToken = dismissToken,
                                onEventJson = onEventJson,
                            )
                        },
                        modifier = modifier,
                        sheetState = sheetState,
                    ) {
                        for (child in node.children) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange, columnScope = this)
                        }
                    }
                }
            }
        }

        ComposeKindID.ALERT_DIALOG -> {
            val isPresented = node.boolProp(ComposePropID.IS_PRESENTED, false)
            val presentationToken = node.intProp(ComposePropID.PRESENTATION_TOKEN) ?: 0
            val title = node.stringProp(ComposePropID.TITLE, "")
            val message = node.stringProp(ComposePropID.MESSAGE, "")
            val confirmLabel = node.stringProp(ComposePropID.CONFIRM_LABEL, "OK")
            val dismissLabel = node.optionalStringProp(ComposePropID.DISMISS_LABEL)
            val isDestructive = node.boolProp(ComposePropID.IS_DESTRUCTIVE, false)
            val confirmToken = node.handlerProp(ComposePropID.ON_CONFIRM) ?: 0L
            val dismissToken = node.handlerProp(ComposePropID.ON_DISMISS) ?: 0L
            if (isPresented) {
                key(presentationToken) {
                    AlertDialog(
                        onDismissRequest = {
                            store.dispatchAction(
                                nodeId = node.nodeId,
                                propId = ComposePropID.ON_DISMISS,
                                handlerToken = dismissToken,
                                onEventJson = onEventJson,
                            )
                        },
                        modifier = modifier,
                        title = { Text(title) },
                        text = { Text(message) },
                        confirmButton = {
                            TextButton(
                                onClick = {
                                    store.dispatchAction(
                                        nodeId = node.nodeId,
                                        propId = ComposePropID.ON_CONFIRM,
                                        handlerToken = confirmToken,
                                        onEventJson = onEventJson,
                                    )
                                },
                                colors = if (isDestructive) {
                                    ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)
                                } else {
                                    ButtonDefaults.textButtonColors()
                                },
                            ) {
                                Text(confirmLabel)
                            }
                        },
                        dismissButton = dismissLabel?.let { label ->
                            {
                                TextButton(
                                    onClick = {
                                        store.dispatchAction(
                                            nodeId = node.nodeId,
                                            propId = ComposePropID.ON_DISMISS,
                                            handlerToken = dismissToken,
                                            onEventJson = onEventJson,
                                        )
                                    },
                                ) {
                                    Text(label)
                                }
                            }
                        },
                    )
                }
            }
        }

        ComposeKindID.ACTION_SHEET -> {
            val isPresented = node.boolProp(ComposePropID.IS_PRESENTED, false)
            val presentationToken = node.intProp(ComposePropID.PRESENTATION_TOKEN) ?: 0
            val title = node.optionalStringProp(ComposePropID.TITLE)
            val items = node.stringListProp(ComposePropID.ITEMS)
            val destructiveIndex = node.intProp(ComposePropID.DESTRUCTIVE_INDEX) ?: -1
            val cancelLabel = node.optionalStringProp(ComposePropID.CANCEL_LABEL)
            val selectToken = node.handlerProp(ComposePropID.ON_SELECT) ?: 0L
            val dismissToken = node.handlerProp(ComposePropID.ON_DISMISS) ?: 0L
            if (isPresented) {
                key(presentationToken) {
                    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
                    ModalBottomSheet(
                        onDismissRequest = {
                            store.dispatchAction(
                                nodeId = node.nodeId,
                                propId = ComposePropID.ON_DISMISS,
                                handlerToken = dismissToken,
                                onEventJson = onEventJson,
                            )
                        },
                        modifier = modifier,
                        sheetState = sheetState,
                    ) {
                        Column(modifier = Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
                            if (title != null && title.isNotEmpty()) {
                                Text(
                                    text = title,
                                    fontSize = 16.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                                )
                                HorizontalDivider()
                            }
                            items.forEachIndexed { idx, item ->
                                val itemColor = if (idx == destructiveIndex) {
                                    MaterialTheme.colorScheme.error
                                } else {
                                    Color.Unspecified
                                }
                                ListItem(
                                    headlineContent = { Text(text = item, color = itemColor) },
                                    modifier = Modifier.clickable {
                                        store.dispatchAction(
                                            nodeId = node.nodeId,
                                            propId = ComposePropID.ON_SELECT,
                                            handlerToken = selectToken,
                                            value = WireValue.intVal(idx),
                                            onEventJson = onEventJson,
                                        )
                                    },
                                )
                            }
                            if (cancelLabel != null && cancelLabel.isNotEmpty()) {
                                HorizontalDivider()
                                ListItem(
                                    headlineContent = {
                                        Text(
                                            text = cancelLabel,
                                            fontWeight = FontWeight.Medium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    },
                                    modifier = Modifier.clickable {
                                        store.dispatchAction(
                                            nodeId = node.nodeId,
                                            propId = ComposePropID.ON_DISMISS,
                                            handlerToken = dismissToken,
                                            onEventJson = onEventJson,
                                        )
                                    },
                                )
                            }
                        }
                    }
                }
            }
        }

        ComposeKindID.BOX -> {
            val alignment = mapBoxAlignment(node.enumProp(ComposePropID.CONTENT_ALIGNMENT))
            Box(modifier = modifier, contentAlignment = alignment) {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                }
            }
        }

        ComposeKindID.SPACER -> {
            var spacerMod = modifier
            val w = node.doubleProp(ComposePropID.WIDTH)
            val h = node.doubleProp(ComposePropID.HEIGHT)
            if (w != null) spacerMod = spacerMod.width(w.dp)
            if (h != null) spacerMod = spacerMod.height(h.dp)
            Spacer(modifier = spacerMod)
        }

        ComposeKindID.CARD -> {
            val variant = node.enumProp(ComposePropID.VARIANT) ?: 0
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val clickToken = node.handlerProp(ComposePropID.ON_CLICK)
            val cardModifier = modifier.animateContentSize(
                animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
            )
            val cardContent: @Composable ColumnScope.() -> Unit = {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange, columnScope = this)
                }
            }
            if (clickToken != null && clickToken != 0L) {
                val onClickAction: () -> Unit = {
                    store.dispatchAction(
                        nodeId = node.nodeId,
                        propId = ComposePropID.ON_CLICK,
                        handlerToken = clickToken,
                        onEventJson = onEventJson,
                    )
                }
                when (variant) {
                    1 -> Card(onClick = onClickAction, modifier = cardModifier, enabled = enabled, content = cardContent)
                    2 -> OutlinedCard(onClick = onClickAction, modifier = cardModifier, enabled = enabled, content = cardContent)
                    else -> ElevatedCard(onClick = onClickAction, modifier = cardModifier, enabled = enabled, content = cardContent)
                }
            } else {
                when (variant) {
                    1 -> Card(modifier = cardModifier, content = cardContent)
                    2 -> OutlinedCard(modifier = cardModifier, content = cardContent)
                    else -> ElevatedCard(modifier = cardModifier, content = cardContent)
                }
            }
        }

        ComposeKindID.HORIZONTAL_DIVIDER -> {
            val thickness = node.doubleProp(ComposePropID.THICKNESS)?.dp ?: DividerDefaults.Thickness
            val color = node.colorProp(ComposePropID.COLOR) ?: DividerDefaults.color
            HorizontalDivider(
                modifier = modifier,
                thickness = thickness,
                color = color,
            )
        }

        ComposeKindID.LINEAR_PROGRESS_INDICATOR -> {
            val progress = node.doubleProp(ComposePropID.PROGRESS)
            val color = node.colorProp(ComposePropID.COLOR) ?: ProgressIndicatorDefaults.linearColor
            val trackColor = node.colorProp(ComposePropID.TRACK_COLOR) ?: ProgressIndicatorDefaults.linearTrackColor
            if (progress != null) {
                val clamped = progress.toFloat().coerceIn(0f, 1f)
                val animatedProgress by animateFloatAsState(
                    targetValue = clamped,
                    label = "linearProgress",
                )
                LinearProgressIndicator(
                    progress = { animatedProgress },
                    modifier = modifier,
                    color = color,
                    trackColor = trackColor,
                )
            } else {
                LinearProgressIndicator(
                    modifier = modifier,
                    color = color,
                    trackColor = trackColor,
                )
            }
        }

        ComposeKindID.CIRCULAR_PROGRESS_INDICATOR -> {
            val progress = node.doubleProp(ComposePropID.PROGRESS)
            val color = node.colorProp(ComposePropID.COLOR) ?: ProgressIndicatorDefaults.circularColor
            val strokeWidth = node.doubleProp(ComposePropID.STROKE_WIDTH)?.dp
                ?: ProgressIndicatorDefaults.CircularStrokeWidth
            if (progress != null) {
                val clamped = progress.toFloat().coerceIn(0f, 1f)
                val animatedProgress by animateFloatAsState(
                    targetValue = clamped,
                    label = "circularProgress",
                )
                val trackColor = node.colorProp(ComposePropID.TRACK_COLOR)
                    ?: ProgressIndicatorDefaults.circularDeterminateTrackColor
                CircularProgressIndicator(
                    progress = { animatedProgress },
                    modifier = modifier,
                    color = color,
                    strokeWidth = strokeWidth,
                    trackColor = trackColor,
                )
            } else {
                val trackColor = node.colorProp(ComposePropID.TRACK_COLOR)
                    ?: ProgressIndicatorDefaults.circularIndeterminateTrackColor
                CircularProgressIndicator(
                    modifier = modifier,
                    color = color,
                    strokeWidth = strokeWidth,
                    trackColor = trackColor,
                )
            }
        }

        ComposeKindID.BADGE -> {
            val badgeText = node.optionalStringProp(ComposePropID.TEXT)
            val containerColor = node.colorProp(ComposePropID.CONTAINER_COLOR) ?: BadgeDefaults.containerColor
            val contentColor = node.colorProp(ComposePropID.CONTENT_COLOR) ?: contentColorFor(containerColor)
            val badgeLeaf: @Composable () -> Unit = {
                if (badgeText != null && badgeText.isNotEmpty()) {
                    Badge(containerColor = containerColor, contentColor = contentColor) {
                        Text(badgeText)
                    }
                } else {
                    Badge(containerColor = containerColor, contentColor = contentColor)
                }
            }
            if (node.children.isNotEmpty()) {
                BadgedBox(
                    badge = { badgeLeaf() },
                    modifier = modifier,
                ) {
                    for (child in node.children) {
                        RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                    }
                }
            } else {
                Box(modifier = modifier) {
                    badgeLeaf()
                }
            }
        }

        ComposeKindID.FILTER_CHIP -> {
            val selected = node.boolProp(ComposePropID.SELECTED, false)
            val label = node.stringProp(ComposePropID.LABEL, "")
            val enabled = node.boolProp(ComposePropID.ENABLED, true)
            val clickToken = node.handlerProp(ComposePropID.ON_CLICK) ?: 0L
            val leadingIconNodes = node.slotChildren(ComposeSlotID.LEADING_ICON)
            FilterChip(
                selected = selected,
                onClick = {
                    store.dispatchAction(
                        nodeId = node.nodeId,
                        propId = ComposePropID.ON_CLICK,
                        handlerToken = clickToken,
                        onEventJson = onEventJson,
                    )
                },
                label = { Text(label) },
                modifier = modifier,
                enabled = enabled,
                leadingIcon = if (leadingIconNodes.isEmpty()) null else {
                    {
                        for (child in leadingIconNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                        }
                    }
                },
            )
        }

        ComposeKindID.LAZY_VERTICAL_GRID -> {
            val columns = (node.intProp(ComposePropID.COLUMNS) ?: 2).coerceAtLeast(1)
            val minColumnWidth = node.doubleProp(ComposePropID.MIN_COLUMN_WIDTH)
            val hSpacing = node.doubleProp(ComposePropID.HORIZONTAL_SPACING)
            val vSpacing = node.doubleProp(ComposePropID.VERTICAL_SPACING)
            val horizontalArrangement = if (hSpacing != null) Arrangement.spacedBy(hSpacing.dp) else Arrangement.Start
            val verticalArrangement = if (vSpacing != null) Arrangement.spacedBy(vSpacing.dp) else Arrangement.Top
            val gridCells = if (minColumnWidth != null && minColumnWidth > 0.0) {
                GridCells.Adaptive(minSize = minColumnWidth.dp)
            } else {
                GridCells.Fixed(columns)
            }
            LazyVerticalGrid(
                columns = gridCells,
                modifier = modifier,
                verticalArrangement = verticalArrangement,
                horizontalArrangement = horizontalArrangement,
            ) {
                items(items = node.children, key = { it.nodeId }) { child ->
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                }
            }
        }

        ComposeKindID.PULL_TO_REFRESH_BOX -> {
            val isRefreshing = node.boolProp(ComposePropID.IS_REFRESHING, false)
            val refreshToken = node.handlerProp(ComposePropID.ON_REFRESH) ?: 0L
            PullToRefreshBox(
                isRefreshing = isRefreshing,
                onRefresh = {
                    if (refreshToken != 0L) {
                        store.dispatchAction(
                            nodeId = node.nodeId,
                            propId = ComposePropID.ON_REFRESH,
                            handlerToken = refreshToken,
                            onEventJson = onEventJson,
                        )
                    }
                },
                modifier = modifier,
            ) {
                for (child in node.children) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                }
            }
        }

        ComposeKindID.SWIPE_TO_DISMISS_BOX -> {
            val enableStart = node.boolProp(ComposePropID.ENABLE_START, true)
            val enableEnd = node.boolProp(ComposePropID.ENABLE_END, true)
            val startLabel = node.optionalStringProp(ComposePropID.START_LABEL)
            val endLabel = node.optionalStringProp(ComposePropID.END_LABEL)
            val startColor = node.colorProp(ComposePropID.START_COLOR)
            val endColor = node.colorProp(ComposePropID.END_COLOR)
            val startToken = node.handlerProp(ComposePropID.ON_DISMISS_START) ?: 0L
            val endToken = node.handlerProp(ComposePropID.ON_DISMISS_END) ?: 0L
            val dismissState = rememberSwipeToDismissBoxState()
            val scope = rememberCoroutineScope()
            SwipeToDismissBox(
                state = dismissState,
                modifier = modifier,
                enableDismissFromStartToEnd = enableStart,
                enableDismissFromEndToStart = enableEnd,
                onDismiss = { direction ->
                    when (direction) {
                        SwipeToDismissBoxValue.StartToEnd -> {
                            if (startToken != 0L) {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_DISMISS_START,
                                    handlerToken = startToken,
                                    onEventJson = onEventJson,
                                )
                            }
                        }
                        SwipeToDismissBoxValue.EndToStart -> {
                            if (endToken != 0L) {
                                store.dispatchAction(
                                    nodeId = node.nodeId,
                                    propId = ComposePropID.ON_DISMISS_END,
                                    handlerToken = endToken,
                                    onEventJson = onEventJson,
                                )
                            }
                        }
                        SwipeToDismissBoxValue.Settled -> {}
                    }
                    scope.launch {
                        dismissState.reset()
                    }
                },
                backgroundContent = {
                    val direction = dismissState.dismissDirection
                    val bgColor = when (direction) {
                        SwipeToDismissBoxValue.StartToEnd -> startColor ?: MaterialTheme.colorScheme.primaryContainer
                        SwipeToDismissBoxValue.EndToStart -> endColor ?: MaterialTheme.colorScheme.errorContainer
                        SwipeToDismissBoxValue.Settled -> Color.Transparent
                    }
                    val labelColor = when (direction) {
                        SwipeToDismissBoxValue.StartToEnd -> {
                            if (startColor != null) {
                                if (startColor.luminance() > 0.5f) Color(0xFF1C1B1F) else Color.White
                            } else {
                                MaterialTheme.colorScheme.onPrimaryContainer
                            }
                        }
                        SwipeToDismissBoxValue.EndToStart -> {
                            if (endColor != null) {
                                if (endColor.luminance() > 0.5f) Color(0xFF1C1B1F) else Color.White
                            } else {
                                MaterialTheme.colorScheme.onErrorContainer
                            }
                        }
                        SwipeToDismissBoxValue.Settled -> Color.Transparent
                    }
                    val alignment = when (direction) {
                        SwipeToDismissBoxValue.StartToEnd -> Alignment.CenterStart
                        SwipeToDismissBoxValue.EndToStart -> Alignment.CenterEnd
                        SwipeToDismissBoxValue.Settled -> Alignment.Center
                    }
                    val actionText = when (direction) {
                        SwipeToDismissBoxValue.StartToEnd -> startLabel ?: "Action"
                        SwipeToDismissBoxValue.EndToStart -> endLabel ?: "Delete"
                        SwipeToDismissBoxValue.Settled -> ""
                    }
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(bgColor)
                            .padding(horizontal = 20.dp),
                        contentAlignment = alignment,
                    ) {
                        if (actionText.isNotEmpty()) {
                            Text(
                                text = actionText,
                                color = labelColor,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                    }
                },
            ) {
                Box(modifier = Modifier.fillMaxWidth()) {
                    for (child in node.children) {
                        RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                    }
                }
            }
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
                        RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                    }
                },
                supportingContent = if (supportingNodes.isEmpty()) null else {
                    {
                        for (child in supportingNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                        }
                    }
                },
                leadingContent = if (leadingNodes.isEmpty()) null else {
                    {
                        for (child in leadingNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
                        }
                    }
                },
                trailingContent = if (trailingNodes.isEmpty()) null else {
                    {
                        for (child in trailingNodes) {
                            RenderComposeNode(child, store, onEventJson, onThemeModeChange)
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
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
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
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange, columnScope = this)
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
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange, rowScope = this)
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
private fun SingleChoiceSegmentedButtonRowScope.RenderSegmentedButton(
    node: WireNode,
    index: Int,
    count: Int,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
) {
    val modifier = foldComposeModifiers(node, store, onEventJson)
    val selected = node.boolProp(ComposePropID.SELECTED, false)
    val label = node.stringProp(ComposePropID.LABEL, "")
    val enabled = node.boolProp(ComposePropID.ENABLED, true)
    val clickToken = node.handlerProp(ComposePropID.ON_CLICK) ?: 0L
    SegmentedButton(
        selected = selected,
        onClick = {
            store.dispatchAction(
                nodeId = node.nodeId,
                propId = ComposePropID.ON_CLICK,
                handlerToken = clickToken,
                onEventJson = onEventJson,
            )
        },
        shape = SegmentedButtonDefaults.itemShape(index = index, count = count),
        modifier = modifier,
        enabled = enabled,
        label = { Text(label) },
    )
}

@Composable
private fun RowScope.RenderNavigationBarItem(
    node: WireNode,
    store: ComposeWireStore,
    onEventJson: (String) -> Unit,
    onThemeModeChange: ((Boolean) -> Unit)? = null,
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
                RenderComposeNode(child, store, onEventJson, onThemeModeChange)
            }
        },
        modifier = modifier,
        enabled = enabled,
        label = if (labelNodes.isEmpty()) null else {
            {
                for (child in labelNodes) {
                    RenderComposeNode(child, store, onEventJson, onThemeModeChange)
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

private fun mapBoxAlignment(code: Int?): Alignment = when (code) {
    1 -> Alignment.TopCenter
    2 -> Alignment.TopEnd
    3 -> Alignment.CenterStart
    4 -> Alignment.Center
    5 -> Alignment.CenterEnd
    6 -> Alignment.BottomStart
    7 -> Alignment.BottomCenter
    8 -> Alignment.BottomEnd
    else -> Alignment.TopStart
}

private fun mapFontWeight(code: Int?): FontWeight? = when (code) {
    0 -> FontWeight.Normal
    1 -> FontWeight.Medium
    2 -> FontWeight.SemiBold
    3 -> FontWeight.Bold
    else -> null
}

private fun mapImeAction(code: Int?): ImeAction = when (code) {
    1 -> ImeAction.Next
    2 -> ImeAction.Search
    3 -> ImeAction.Send
    else -> ImeAction.Done
}
`
}
