import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { generateAll } from '../generate.mjs'

// Run the generated store itself. Only the view layer needs the device SDK.
const ets = generateAll().outputs.find(o => o.relPath.endsWith('GeneratedDispatcher.ets')).content
const source = ets.slice(ets.indexOf('export const ARKUI_TOOLKIT_ID'), ets.indexOf('function buildColumnsTemplate'))
const js = stripTypeScriptTypes(source + '\nexport { remapOffset, listChildKey, buttonLabelColor, WireActiveTheme }')
const host = await import('data:text/javascript;base64,' + Buffer.from(js).toString('base64'))

function node(nodeId, kindId, props = [], children = []) {
  return Object.assign(new host.WireNode(), { nodeId, kindId, props, children })
}

function batch(root, patches = [], ackEdits = []) {
  const schema = host.decodeWireSchemaJson(host.getArkUIHostSchemaJson())
  return { schema, sessionEpoch: 1, mode: root ? 'full' : 'delta', root, patches, ackEdits }
}

test('formatted caret and both selection endpoints stay on UTF-16 boundaries', () => {
  const map = host.remapOffset
  assert.equal(map('12345', '123 45', 3), 4)
  assert.equal(map('12345', '123 45', 4), 5)
  assert.equal(map('123 45', '12345', 4), 3)
  assert.equal(map('你好', '你，好', 2), 3)
  assert.equal(map('aXb', 'a😀b', 2), 3)
  assert.equal(map('😀', '😀', 1), 2)
  assert.equal(map('abc', '', 2), 0)
})

test('node lookup tracks slots, patch replacements, unmount and repeated mount', () => {
  const store = new host.ArkUIWireStore()
  const rows = Array.from({length: 2000}, (_, i) => node(i + 2, host.KIND_TEXT))
  const root = node(1, host.KIND_COLUMN)
  root.slots = [{ slotId: 1, children: rows }]
  assert.ok(store.applyBatch(batch(root)))
  const changed = node(999, host.KIND_TEXT, [{propId: host.PROP_TEXT, value: host.WireValue.makeString('new')}])
  assert.ok(store.applyBatch(batch(null, [changed])))
  assert.equal(store.findNode(2), rows[0])
  assert.equal(store.findNode(999).props[0].value.s, 'new')
  assert.ok(store.applyBatch(batch(null, [node(1, host.KIND_COLUMN)])))
  assert.equal(store.findNode(999), null)
  store.resetForMount()
  assert.equal(store.findNode(1), null)
  assert.ok(store.applyBatch(batch(node(1, host.KIND_TEXT))))
  assert.equal(store.findNode(1).kindId, host.KIND_TEXT)
})

test('list offsets survive navigation and ignore teardown callbacks until the session changes', () => {
  const store = new host.ArkUIWireStore()
  const list = key => node(1, host.KIND_LIST, [
    { propId: host.PROP_SCROLL_KEY, value: host.WireValue.makeString(key) },
  ])
  assert.ok(store.applyBatch(batch(list('catalog'))))
  store.saveListOffset(1, 'catalog', 412.5)
  assert.ok(store.applyBatch(batch(list('detail'))))
  store.saveListOffset(1, 'catalog', 0)
  store.saveListOffset(1, 'detail', 32)
  assert.equal(store.listOffset('catalog'), 412.5)
  assert.equal(store.listOffset('detail'), 32)
  assert.ok(store.applyBatch({ ...batch(list('catalog')), sessionEpoch: 2 }))
  assert.equal(store.listOffset('catalog'), 0)
  store.saveListOffset(1, 'catalog', 50)
  store.resetForMount()
  assert.equal(store.listOffset('catalog'), 0)
})

test('system back visits only the active tab and leaves native overlays alone', () => {
  const store = new host.ArkUIWireStore()
  const nav = id => node(id, host.KIND_NAVIGATION, [
    { propId: host.PROP_SHOW_BACK, value: host.WireValue.makeBool(true) },
    { propId: host.PROP_ON_BACK, value: { t: 'handler', h: id + 100 } },
  ])
  const tabs = node(1, host.KIND_TABS, [{ propId: host.PROP_INDEX, value: host.WireValue.makeInt(1) }],
    [nav(2), nav(3)])
  const events = []
  const send = json => events.push(JSON.parse(json))
  assert.ok(store.applyBatch(batch(tabs)))
  store.active = false
  assert.equal(store.dispatchBack(send), false)
  store.active = true
  assert.ok(store.dispatchBack(send))
  assert.deepEqual(events.map(e => e.nodeId), [3])
  const sheet = node(4, host.KIND_SHEET,
    [{propId: host.PROP_IS_PRESENTED, value: host.WireValue.makeBool(true)}], [tabs])
  assert.ok(store.applyBatch(batch(sheet)))
  assert.equal(store.dispatchBack(send), false)
  assert.equal(events.length, 1)
})

test('IME previews survive routine formatting and older acks until commit', () => {
  const store = new host.ArkUIWireStore()
  const text = host.PROP_TEXT
  const editor = value => node(1, host.KIND_TEXT_INPUT, [{propId: text, value: host.WireValue.makeString(value)}])
  const ack = (seq, forceOverride) => ({
    sessionEpoch: 1, nodeId: 1, propId: text, ackEditSeq: seq, stateRev: seq, forceOverride,
  })
  assert.ok(store.applyBatch(batch(editor(''))))
  const events = []
  const edit = (value, preview) => store.dispatchControlledString(store.root, text, 42, value,
    preview, json => events.push(JSON.parse(json)))
  const current = () => store.effectiveString(store.root, text, '')
  edit('n', true)
  edit('你', true)
  assert.ok(store.applyBatch(batch(null, [editor('N')], [ack(1, true)])))
  assert.equal(current(), '你')
  assert.ok(store.applyBatch(batch(null, [editor('你！')], [ack(2, false)])))
  assert.equal(current(), '你')
  edit('你', false)
  assert.ok(store.applyBatch(batch(null, [], [ack(3, true)])))
  assert.equal(current(), '你！')
  store.active = false
  edit('stale', false)
  assert.equal(current(), '你！')
  assert.deepEqual(events.map(e => e.localEditSeq), [1, 2, 3])
})

test('filtering a list refreshes the group builder while row edits preserve it', () => {
  const group = (header, ids, text = '') => node(1, host.KIND_LIST_ITEM_GROUP,
    [{ propId: host.PROP_HEADER, value: host.WireValue.makeString(header) }],
    ids.map(id => node(id, host.KIND_LIST_ITEM,
      [{ propId: host.PROP_TITLE, value: host.WireValue.makeString(text) }])))
  const key = host.listChildKey(group('Actions', [2, 3]))
  assert.notEqual(host.listChildKey(group('Inputs & Pickers', [2, 3])), key)
  assert.notEqual(host.listChildKey(group('Actions', [2])), key)
  assert.notEqual(host.listChildKey(group('Actions', [3, 2])), key)
  assert.equal(host.listChildKey(group('Actions', [2, 3], 'updated')), key)
})

test('a theme change refreshes the background captured by a retained list group', () => {
  const group = node(1, host.KIND_LIST_ITEM_GROUP, [], [node(2, host.KIND_LIST_ITEM)])
  const color = Object.assign(new host.WireValue(), { t: 'color', c: 0xffffffff })
  group.modifiers = [{ modifierId: host.MOD_BACKGROUND_COLOR, args: [color] }]
  const light = host.listChildKey(group)
  color.c = 0xff202020
  assert.notEqual(host.listChildKey(group), light)
  color.c = 0xffffffff
  assert.equal(host.listChildKey(group), light)
})

test('native button labels follow the active theme and respect custom fills', () => {
  const button = node(1, host.KIND_BUTTON)
  const theme = new host.WireActiveTheme()
  assert.equal(host.buttonLabelColor(button, 0, theme), undefined)
  theme.isCustom = true
  theme.fontOnPrimary = '#FFD6FF3F'
  theme.fontEmphasize = '#FF1C2A41'
  assert.equal(host.buttonLabelColor(button, 0, theme), '#FFD6FF3F')
  assert.equal(host.buttonLabelColor(button, 1, theme), '#FF1C2A41')
  assert.equal(host.buttonLabelColor(button, 2, theme), '#FF1C2A41')
  theme.fontOnPrimary = '#FF111C2E'
  assert.equal(host.buttonLabelColor(button, 0, theme), '#FF111C2E')
  button.modifiers = [{ modifierId: host.MOD_BACKGROUND_COLOR }]
  assert.equal(host.buttonLabelColor(button, 0, theme), undefined)
  button.props = [{ propId: host.PROP_FONT_COLOR, value: { t: 'color', c: 0xff123456 } }]
  assert.equal(host.buttonLabelColor(button, 2, theme), '#ff123456')
  theme.isCustom = false
  assert.equal(host.buttonLabelColor(button, 0, theme), '#ff123456')
  assert.match(ets, /\.fontColor\(buttonLabelColor\(this.node as WireNode, this.buttonStyle, this.activeTheme\)\)/)
})
