import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { generateAll, REPO_ROOT } from '../generate.mjs'
import { swiftIdent, toScreamingSnake } from '../shared/naming.mjs'

const { composeSchema, arkuiSchema, outputs } = generateAll()
const source = suffix => outputs.find(o => o.relPath.endsWith(suffix)).content
  .replace(/\/\/.*$/gm, '')

for (const [name, schema, extension] of [
  ['Compose', composeSchema, 'kt'],
  ['ArkUI', arkuiSchema, 'ets'],
]) {
  const swift = file => source(`Swift${name}/Generated/${file}.swift`)
  const vector = readFileSync(`${REPO_ROOT}/Sources/Swift${name}/Runtime/VectorIcon.swift`, 'utf8')
  const components = swift('Components') + vector
  const modifiers = swift('Modifiers')
  const host = source(`GeneratedDispatcher.${extension}`).replace(/^export const .*$/gm, '')
  const compose = name === 'Compose'

  test(`${name} dispatcher covers ${schema.components.length} components and ${schema.modifiers.length} ordered modifiers`, () => {
    for (const { key, swiftName } of schema.components) {
      const id = toScreamingSnake(key)
      if (key === 'vectorIcon') {
        assert.ok(vector.includes(`public typealias VectorIcon = BridgeVectorIcon<${name}Schema>`))
        assert.ok(vector.includes(`vectorKind = ${name}KindID.vectorIcon`))
      } else {
        assert.ok(components.includes(`public struct ${swiftName}: ${name}Element`), key)
        assert.ok(components.includes(`kindId: ${name}KindID.${swiftIdent(key)},`), key)
      }
      const branch = compose ? `ComposeKindID.${id} ->` : `nodeKind === KIND_${id}`
      assert.match(host, new RegExp(branch + (compose ? '\\s' : '\\b')), key)
    }
    for (const { key } of schema.modifiers) {
      const id = toScreamingSnake(key)
      assert.ok(modifiers.includes(`modifierId: ${name}ModifierID.${swiftIdent(key)}`), key)
      assert.ok(host.includes(compose ? `ComposeModifierID.${id} ->` : `case MOD_${id}:`), key)
    }
  })

  test(`${name} uses all ${schema.props.length} property IDs and ${schema.slots.length} slot IDs on both sides`, () => {
    for (const [kind, fields] of [['Prop', schema.props], ['Slot', schema.slots]]) {
      for (const { key } of fields) {
        const prefix = compose ? `Compose${kind}ID\\.` : `${kind.toUpperCase()}_`
        assert.match(host, new RegExp(`\\b${prefix}${toScreamingSnake(key)}\\b`), key)
        assert.ok(components.includes(`${name}${kind}ID.${swiftIdent(key)}`), key)
      }
    }
  })
}
