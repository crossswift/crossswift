import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { generateAll, REPO_ROOT } from '../generate.mjs'
import { parseArkUIDts } from '../arkui/parser.mjs'
import { buildResolvedSchema } from '../shared/schema.mjs'

const __dirname = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const ARKUI_MANIFEST_PATH = path.join(__dirname, 'arkui', 'manifest.json')
const ARKUI_UPSTREAM_PATH = path.join(__dirname, 'arkui', 'upstream', 'arkui-sdk.d.ts')

test('ArkTS generated dispatcher obeys strict nominal ArkTS hygiene', () => {
  const { outputs } = generateAll()
  const ets = outputs.find(o => o.relPath.endsWith('GeneratedDispatcher.ets')).content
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
  assert.ok(codeOnly.includes('accentSelection ? this.activeTheme.fontOnPrimary : this.activeTheme.fontPrimary'))
  assert.ok(codeOnly.includes('accentSelection ? this.activeTheme.brand : this.activeTheme.compBackgroundPrimary'))
  assert.ok(codeOnly.includes('selectedFontColor: selectedInk'))
  assert.ok(codeOnly.includes('selectedBackgroundColor: selectedFill'))
  assert.ok(codeOnly.includes('activatedBackgroundColor:'), 'ArkTS Chip must configure explicit theme colors')
  assert.ok(codeOnly.includes('function vectorLayerKey('), 'ArkTS vector icon ForEach key must include fill/stroke/viewBox')
  assert.ok(codeOnly.includes('instance.borderWidth('), 'ArkTS border modifier must preserve borderRadius')
  assert.ok(codeOnly.includes('Refresh({ refreshing: this.refreshActive })'), 'ArkTS must emit Refresh container')
  assert.ok(codeOnly.includes('.swipeAction('), 'ArkTS must emit ListItem swipeAction')
  assert.ok(codeOnly.includes('getPromptAction().showToast('), 'ArkTS Navigation must wire showToast')
  const input = codeOnly.slice(codeOnly.indexOf('this.nodeKind === KIND_TEXT_INPUT'), codeOnly.lastIndexOf('this.nodeKind === KIND_SEARCH'))
  assert.match(input, /Text\(this.inputErrorText\)[\s\S]+Text\(this.inputSupportingText\)[\s\S]+TextInput\(\{/,
    'Validation and supporting text must stay above the field while the keyboard tracks the caret')
  const search = codeOnly.slice(codeOnly.indexOf('Search({'), codeOnly.indexOf('Select(this.selectOptions)'))
  assert.ok(search.includes('.fontColor(this.activeTheme.fontPrimary)'))
  assert.ok(search.includes('.placeholderColor(this.activeTheme.fontSecondary)'))
  assert.ok(search.includes('.caretStyle({ color: this.activeTheme.brand })'))
  assert.ok(codeOnly.includes('.enterKeyType(mapEnterKeyType('), 'ArkTS TextInput must wire enterKeyType')
  assert.ok(codeOnly.includes('.onAreaChange('), 'ArkTS Grid must compute adaptive columns via onAreaChange')
  assert.ok(codeOnly.includes('.selectedTextStyle('), 'ArkTS DatePicker must set explicit theme text styles')
  assert.ok(codeOnly.includes('.menuBackgroundColor('), 'ArkTS Select must set explicit dark-mode menu background')
  assert.ok(codeOnly.includes('.radioStyle('), 'ArkTS Radio must set explicit theme radioStyle')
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
  badEnum.enums.ButtonStyle.cases[0].upstreamMember = 'NON_EXISTENT_STYLE'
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
