import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { generateAll, REPO_ROOT } from '../generate.mjs'

const __dirname = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

test('generator is deterministic across repeated runs', () => {
  const first = generateAll()
  const second = generateAll()
  assert.equal(first.composeSchema.schemaHash, second.composeSchema.schemaHash)
  assert.equal(first.arkuiSchema.schemaHash, second.arkuiSchema.schemaHash)
  assert.equal(first.outputs.length, 10)
  for (let i = 0; i < first.outputs.length; i++) {
    assert.equal(first.outputs[i].relPath, second.outputs[i].relPath)
    assert.equal(first.outputs[i].content, second.outputs[i].content)
  }
})

test('schemaHash parity between Swift DSL and Kotlin / ArkTS dispatchers', () => {
  const { composeSchema, arkuiSchema, outputs } = generateAll()
  const byRel = new Map(outputs.map(o => [o.relPath, o.content]))

  const composeSwift = byRel.get('Sources/SwiftCompose/Generated/Schema.swift')
  const composeKt = byRel.get(
    'Sources/SwiftCompose/Android/Kotlin/dev/crossswift/compose/GeneratedDispatcher.kt'
  )
  const arkuiSwift = byRel.get('Sources/SwiftArkUI/Generated/Schema.swift')
  const arkuiEts = byRel.get('Sources/SwiftArkUI/Harmony/ArkTS/GeneratedDispatcher.ets')

  assert.match(composeSchema.schemaHash, /^[0-9a-f]{64}$/)
  assert.match(arkuiSchema.schemaHash, /^[0-9a-f]{64}$/)
  assert.notEqual(composeSchema.schemaHash, arkuiSchema.schemaHash)

  assert.ok(composeSwift.includes(`schemaHash: String = "${composeSchema.schemaHash}"`))
  assert.ok(composeKt.includes(`SCHEMA_HASH: String = "${composeSchema.schemaHash}"`))
  assert.ok(arkuiSwift.includes(`schemaHash: String = "${arkuiSchema.schemaHash}"`))
  assert.ok(arkuiEts.includes(`ARKUI_SCHEMA_HASH: string = '${arkuiSchema.schemaHash}'`))

  // Verify curated mobile component + modifier + enum counts
  assert.equal(composeSchema.components.length, 42)
  assert.equal(arkuiSchema.components.length, 42)
  assert.equal(composeSchema.modifiers.length, 13)
  assert.equal(arkuiSchema.modifiers.length, 12)
  assert.equal(composeSchema.enums.length, 10)
  assert.equal(arkuiSchema.enums.length, 14)

  // Verify new deep native mobile capabilities are emitted on both sides
  const components = byRel.get('Sources/SwiftCompose/Generated/Components.swift')
  assert.ok(components.includes('useSystemTypography: Bool = false'))
  assert.ok(composeKt.includes('node.boolProp(ComposePropID.USE_SYSTEM_TYPOGRAPHY, false)'))
  assert.ok(composeKt.includes('face == android.graphics.Typeface.DEFAULT'))
  assert.ok(components.includes('typography: TypographyRole? = nil'))
  for (const role of composeSchema.enums.find(e => e.name === 'TypographyRole').cases) {
    assert.ok(composeKt.includes(`${role.code} -> typography.${role.name}`))
  }
  assert.ok(composeKt.includes('else -> LocalTextStyle.current'))
  assert.ok(composeKt.includes('bodyMedium.systemRole("body-medium")'))
  assert.ok(composeKt.includes('PullToRefreshBox('), 'Compose must emit PullToRefreshBox')
  assert.ok(composeKt.includes('SwipeToDismissBox('), 'Compose must emit SwipeToDismissBox')
  assert.ok(composeKt.includes('TopAppBarDefaults.exitUntilCollapsedScrollBehavior()'), 'Compose must wire collapsing top app bar')
  for (const [field, saved] of [['HeightOffsetLimit', 'appBarLimit'], ['HeightOffset', 'appBarOffset'], ['ContentOffset', 'contentOffset']]) {
    assert.ok(composeKt.includes('initial' + field + ' = saved?.' + saved), 'Restore app bar ' + field)
    assert.ok(composeKt.includes('appBar?.' + field[0].toLowerCase() + field.slice(1)), 'Save app bar ' + field)
  }
  assert.ok(composeKt.includes('.padding(innerPadding).consumeWindowInsets(innerPadding)'),
    'Scaffold content must consume the insets it has already applied')
  assert.ok(composeKt.includes('SnackbarHost(hostState = snackbarHostState)'), 'Compose Scaffold must wire SnackbarHost')
  assert.ok(composeKt.includes('GridCells.Adaptive(minSize = minColumnWidth.dp)'), 'Compose LazyVerticalGrid must support GridCells.Adaptive')
  assert.ok(composeKt.includes('animateContentSize('), 'Compose Card must apply animateContentSize')
  assert.ok(composeKt.includes('KeyboardOptions(imeAction = mapImeAction(imeActionCode))'), 'Compose OutlinedTextField must wire KeyboardOptions')

  // Verify every KindID, PropID, ModifierID, SlotID matches between Swift and host
  for (const c of composeSchema.components) {
    assert.ok(
      composeSwift.includes(`static let ${c.key}: UInt16 = ${c.id}`) ||
        composeSwift.includes(`static let \`${c.key}\`: UInt16 = ${c.id}`),
      `Missing ComposeKindID.${c.key}`
    )
    const snake = c.key.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase()
    assert.ok(composeKt.includes(`const val ${snake}: Int = ${c.id}`))
    assert.ok(composeKt.includes(`ComposeKindID.${snake} ->`))
  }
  for (const c of arkuiSchema.components) {
    assert.ok(
      arkuiSwift.includes(`static let ${c.key}: UInt16 = ${c.id}`) ||
        arkuiSwift.includes(`static let \`${c.key}\`: UInt16 = ${c.id}`),
      `Missing ArkUIKindID.${c.key}`
    )
    const snake = c.key.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase()
    assert.ok(arkuiEts.includes(`export const KIND_${snake}: number = ${c.id};`))
    assert.ok(arkuiEts.includes(`case KIND_${snake}:`))
  }
})

test('generate.mjs --check exits 0 when synced and non-zero on drift', () => {
  const genScript = path.join(__dirname, 'generate.mjs')
  // Synced check must pass
  const okOut = execFileSync(process.execPath, [genScript, '--check'], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
  })
  assert.match(okOut, /UICodegen check passed/)

  // Keep the real sources readable by concurrent Swift builds and syncs.
  const sandbox = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'uicodegen-'))
  try {
    const dir = path.join(sandbox, 'Tools/UICodegen')
    fs.cpSync(__dirname, dir, { recursive: true })
    const script = path.join(dir, 'generate.mjs')
    execFileSync(process.execPath, [script], { cwd: sandbox })
    fs.appendFileSync(path.join(sandbox, 'Sources/SwiftCompose/Generated/Schema.swift'), '\n// drift\n')
    assert.throws(
      () => execFileSync(process.execPath, [script, '--check'], { cwd: sandbox, stdio: 'pipe' }),
      err => err.status === 1 && /Schema\.swift \(modified\)/.test(String(err.stderr))
    )
  } finally {
    fs.rmSync(sandbox, { recursive: true, force: true })
  }
})
