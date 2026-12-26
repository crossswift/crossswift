import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseComposeApi } from '../compose/parser.mjs'
import { buildResolvedSchema } from '../shared/schema.mjs'

const __dirname = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const COMPOSE_MANIFEST_PATH = path.join(__dirname, 'compose', 'manifest.json')
const COMPOSE_UPSTREAM_PATH = path.join(__dirname, 'compose', 'upstream', 'compose-material3.api.txt')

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
