import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { generateAll, REPO_ROOT } from './generate.mjs'
import { parseComposeApi } from './parse-compose.mjs'
import { parseArkUIDts } from './parse-arkui.mjs'
import { buildResolvedSchema } from './schema.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const COMPOSE_MANIFEST_PATH = path.join(__dirname, 'manifests', 'compose.manifest.json')
const ARKUI_MANIFEST_PATH = path.join(__dirname, 'manifests', 'arkui.manifest.json')
const COMPOSE_UPSTREAM_PATH = path.join(__dirname, 'upstream', 'compose-material3.api.txt')
const ARKUI_UPSTREAM_PATH = path.join(__dirname, 'upstream', 'arkui-sdk.d.ts')

test('generator is deterministic across repeated runs', () => {
  const first = generateAll()
  const second = generateAll()
  assert.equal(first.composeSchema.schemaHash, second.composeSchema.schemaHash)
  assert.equal(first.arkuiSchema.schemaHash, second.arkuiSchema.schemaHash)
  assert.equal(first.outputs.length, 4)
  for (let i = 0; i < first.outputs.length; i++) {
    assert.equal(first.outputs[i].relPath, second.outputs[i].relPath)
    assert.equal(first.outputs[i].content, second.outputs[i].content)
  }
})

test('schemaHash parity between Swift DSL and Kotlin / ArkTS dispatchers', () => {
  const { composeSchema, arkuiSchema, outputs } = generateAll()
  const byRel = new Map(outputs.map(o => [o.relPath, o.content]))

  const composeSwift = byRel.get('Sources/SwiftCompose/Generated/ComposeGenerated.swift')
  const composeKt = byRel.get(
    'Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/GeneratedComposeDispatcher.kt'
  )
  const arkuiSwift = byRel.get('Sources/SwiftArkUI/Generated/ArkUIGenerated.swift')
  const arkuiEts = byRel.get('Sources/SwiftArkUIHarmony/ArkTS/GeneratedArkUIDispatcher.ets')

  assert.match(composeSchema.schemaHash, /^[0-9a-f]{64}$/)
  assert.match(arkuiSchema.schemaHash, /^[0-9a-f]{64}$/)
  assert.notEqual(composeSchema.schemaHash, arkuiSchema.schemaHash)

  assert.ok(composeSwift.includes(`schemaHash: String = "${composeSchema.schemaHash}"`))
  assert.ok(composeKt.includes(`SCHEMA_HASH: String = "${composeSchema.schemaHash}"`))
  assert.ok(arkuiSwift.includes(`schemaHash: String = "${arkuiSchema.schemaHash}"`))
  assert.ok(arkuiEts.includes(`ARKUI_SCHEMA_HASH: string = '${arkuiSchema.schemaHash}'`))

  // Verify curated mobile component + modifier + enum counts
  assert.equal(composeSchema.components.length, 37)
  assert.equal(arkuiSchema.components.length, 37)
  assert.equal(composeSchema.modifiers.length, 10)
  assert.equal(arkuiSchema.modifiers.length, 10)
  assert.equal(composeSchema.enums.length, 9)
  assert.equal(arkuiSchema.enums.length, 14)

  // Verify new deep native mobile capabilities are emitted on both sides
  assert.ok(composeKt.includes('PullToRefreshBox('), 'Compose must emit PullToRefreshBox')
  assert.ok(composeKt.includes('SwipeToDismissBox('), 'Compose must emit SwipeToDismissBox')
  assert.ok(composeKt.includes('TopAppBarDefaults.exitUntilCollapsedScrollBehavior()'), 'Compose must wire collapsing top app bar')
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

test('ArkTS generated dispatcher obeys strict nominal ArkTS hygiene', () => {
  const { outputs } = generateAll()
  const ets = outputs.find(o => o.relPath.endsWith('GeneratedArkUIDispatcher.ets')).content
  // Strip single-line comments before hygiene assertions
  const codeOnly = ets
    .split('\n')
    .map(l => l.replace(/\/\/.*$/, ''))
    .join('\n')

  assert.equal(/\bany\b/.test(codeOnly), false, 'ArkTS output must contain zero `any`')
  assert.equal(/\bunknown\b/.test(codeOnly), false, 'ArkTS output must contain zero `unknown`')
  assert.equal(/Object\.keys\b/.test(codeOnly), false, 'ArkTS output must not use Object.keys')
  assert.equal(/\bRecord\s*</.test(codeOnly), false, 'ArkTS output must not use Record<...>')
  assert.equal(
    /\[\s*[a-zA-Z0-9_]+\s*:\s*string\s*\]/.test(codeOnly),
    false,
    'ArkTS output must not use index signatures'
  )
  assert.equal(/\bJSON\.parse\b/.test(codeOnly), false, 'ArkTS output must use strict nominal parser, not JSON.parse')

  // Verify required nominal wire classes are emitted
  for (const cls of [
    'export class WireSchema',
    'export class WireValue',
    'export class WireProp',
    'export class WireMod',
    'export class WireSlot',
    'export class WireNode',
    'export class WireBatch',
    'export class WireVector',
    'export class WireVectorLayer',
  ]) {
    assert.ok(codeOnly.includes(cls), `Missing nominal ArkTS class: ${cls}`)
  }
  assert.ok(codeOnly.includes('vp2px(1)'), 'ArkTS vector path scaling must use vp2px(1)')
  assert.ok(codeOnly.includes('autoMirrorInRTL'), 'ArkTS vector icon must support autoMirrorInRTL')
  assert.ok(codeOnly.includes('fillCurrentContent'), 'ArkTS vector icon must support currentContentColor')
  assert.ok(codeOnly.includes('class WireActiveTheme'), 'ArkTS dispatcher must provide active theme state')
  assert.ok(codeOnly.includes("allowOverride: 'arkuiTheme'"), 'ArkTS theme host must provide overridable active theme')
  assert.ok(codeOnly.includes('selectedFontColor:'), 'ArkTS SegmentButton must configure explicit theme colors')
  assert.ok(codeOnly.includes('activatedBackgroundColor:'), 'ArkTS Chip must configure explicit theme colors')
  assert.ok(codeOnly.includes('function vectorLayerKey('), 'ArkTS vector icon ForEach key must include fill/stroke/viewBox')
  assert.ok(codeOnly.includes('instance.borderWidth('), 'ArkTS border modifier must preserve borderRadius')
  assert.ok(codeOnly.includes('Refresh({ refreshing: this.refreshActive })'), 'ArkTS must emit Refresh container')
  assert.ok(codeOnly.includes('.swipeAction('), 'ArkTS must emit ListItem swipeAction')
  assert.ok(codeOnly.includes('getPromptAction().showToast('), 'ArkTS Navigation must wire showToast')
  assert.ok(codeOnly.includes('.enterKeyType(mapEnterKeyType('), 'ArkTS TextInput must wire enterKeyType')
  assert.ok(codeOnly.includes('.onAreaChange('), 'ArkTS Grid must compute adaptive columns via onAreaChange')
  assert.ok(codeOnly.includes('.selectedTextStyle('), 'ArkTS DatePicker must set explicit theme text styles')
  assert.ok(codeOnly.includes('.menuBackgroundColor('), 'ArkTS Select must set explicit dark-mode menu background')
  assert.ok(codeOnly.includes('.radioStyle('), 'ArkTS Radio must set explicit theme radioStyle')
})

test('fails loudly on missing/mismatched Compose upstream declaration', () => {
  const manifest = JSON.parse(fs.readFileSync(COMPOSE_MANIFEST_PATH, 'utf8'))
  const upstreamSource = fs.readFileSync(COMPOSE_UPSTREAM_PATH, 'utf8')
  const parsed = parseComposeApi(upstreamSource)

  // Missing @Composable symbol
  const badComp = structuredClone(manifest)
  badComp.components[0].upstreamSymbol = 'NonExistentComposable'
  assert.throws(
    () => buildResolvedSchema(badComp, parsed, upstreamSource),
    /missing upstream @Composable "NonExistentComposable"/
  )

  // Missing parameter on @Composable
  const badParam = structuredClone(manifest)
  badParam.components.find(c => c.key === 'text').props[0].upstreamParam = 'missingParam'
  assert.throws(
    () => buildResolvedSchema(badParam, parsed, upstreamSource),
    /missing upstream param "missingParam"/
  )

  // Missing Modifier method
  const badMod = structuredClone(manifest)
  badMod.modifiers[0].upstreamMethod = 'missingModifier'
  assert.throws(
    () => buildResolvedSchema(badMod, parsed, upstreamSource),
    /missing upstream Modifier\.missingModifier/
  )

  // Snapshot SHA-256 mismatch
  const badSha = structuredClone(manifest)
  badSha.upstream.snapshotSha256 = '0'.repeat(64)
  assert.throws(
    () => buildResolvedSchema(badSha, parsed, upstreamSource),
    /SHA-256 mismatch/
  )
})

test('fails loudly on missing/mismatched ArkUI upstream declaration', () => {
  const manifest = JSON.parse(fs.readFileSync(ARKUI_MANIFEST_PATH, 'utf8'))
  const upstreamSource = fs.readFileSync(ARKUI_UPSTREAM_PATH, 'utf8')
  const parsed = parseArkUIDts(upstreamSource)

  // Missing interface
  const badIface = structuredClone(manifest)
  badIface.components[0].upstreamInterface = 'MissingInterface'
  assert.throws(
    () => buildResolvedSchema(badIface, parsed, upstreamSource),
    /missing upstream interface "MissingInterface"/
  )

  // Missing attribute method
  const badMethod = structuredClone(manifest)
  badMethod.components.find(c => c.key === 'text').props[1].upstreamTarget = 'method:nonExistentFontMethod'
  assert.throws(
    () => buildResolvedSchema(badMethod, parsed, upstreamSource),
    /missing method "TextAttribute\.nonExistentFontMethod"/
  )

  // Missing enum member
  const badEnum = structuredClone(manifest)
  badEnum.enums.ArkButtonStyle.cases[0].upstreamMember = 'NON_EXISTENT_STYLE'
  assert.throws(
    () => buildResolvedSchema(badEnum, parsed, upstreamSource),
    /missing upstream member "ButtonStyleMode\.NON_EXISTENT_STYLE"/
  )

  // Missing CommonMethod modifier
  const badMod = structuredClone(manifest)
  badMod.modifiers[0].upstreamMethod = 'nonExistentCommonMethod'
  assert.throws(
    () => buildResolvedSchema(badMod, parsed, upstreamSource),
    /missing upstream CommonMethod\.nonExistentCommonMethod/
  )
})

test('generate.mjs --check exits 0 when synced and non-zero on drift', () => {
  const genScript = path.join(__dirname, 'generate.mjs')
  // Synced check must pass
  const okOut = execFileSync(process.execPath, [genScript, '--check'], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
  })
  assert.match(okOut, /ToolkitCodegen check passed/)

  // Introduce temporary drift, verify non-zero exit, then restore cleanly
  const target = path.join(REPO_ROOT, 'Sources/SwiftCompose/Generated/ComposeGenerated.swift')
  const original = fs.readFileSync(target, 'utf8')
  try {
    fs.writeFileSync(target, original + '\n// drift\n', 'utf8')
    let exitCode = 0
    let stderr = ''
    try {
      execFileSync(process.execPath, [genScript, '--check'], {
        cwd: REPO_ROOT,
        encoding: 'utf8',
        stdio: 'pipe',
      })
    } catch (err) {
      exitCode = err.status
      stderr = String(err.stderr ?? '')
    }
    assert.notEqual(exitCode, 0, '--check must fail non-zero when generated file drifts')
    assert.match(stderr, /ComposeGenerated\.swift \(modified\)/)
  } finally {
    fs.writeFileSync(target, original, 'utf8')
  }

  // Verify restored state passes again
  execFileSync(process.execPath, [genScript, '--check'], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
  })
})
