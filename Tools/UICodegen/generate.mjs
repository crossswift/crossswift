#!/usr/bin/env node
// Manifest-Driven Paired Code Generator for SwiftCompose and SwiftArkUI.
// Usage:
//   node Tools/UICodegen/generate.mjs          # generate all outputs
//   node Tools/UICodegen/generate.mjs --check  # fail non-zero on drift

import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseComposeApi } from './compose/parser.mjs'
import { parseArkUIDts } from './arkui/parser.mjs'
import { buildResolvedSchema } from './shared/schema.mjs'
import { emitComposeSwift } from './compose/swift.mjs'
import { emitComposeKotlin } from './compose/kotlin.mjs'
import { emitArkUISwift } from './arkui/swift.mjs'
import { emitArkUIEts } from './arkui/arkts.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
export const REPO_ROOT = path.resolve(__dirname, '..', '..')

export function generateAll({
  composeManifestPath = path.join(__dirname, 'compose', 'manifest.json'),
  arkuiManifestPath = path.join(__dirname, 'arkui', 'manifest.json'),
} = {}) {
  const composeManifest = JSON.parse(fs.readFileSync(composeManifestPath, 'utf8'))
  const composeUpstreamPath = path.resolve(
    path.dirname(composeManifestPath),
    composeManifest.upstream.snapshotFile
  )
  const composeUpstreamSource = fs.readFileSync(composeUpstreamPath, 'utf8')
  const parsedCompose = parseComposeApi(composeUpstreamSource)
  const composeSchema = buildResolvedSchema(
    composeManifest,
    parsedCompose,
    composeUpstreamSource
  )

  const arkuiManifest = JSON.parse(fs.readFileSync(arkuiManifestPath, 'utf8'))
  const arkuiUpstreamPath = path.resolve(
    path.dirname(arkuiManifestPath),
    arkuiManifest.upstream.snapshotFile
  )
  const arkuiUpstreamSource = fs.readFileSync(arkuiUpstreamPath, 'utf8')
  const parsedArkUI = parseArkUIDts(arkuiUpstreamSource)
  const arkuiSchema = buildResolvedSchema(
    arkuiManifest,
    parsedArkUI,
    arkuiUpstreamSource
  )

  const output = (relPath, content) => ({ relPath, absPath: path.join(REPO_ROOT, relPath), content })
  const swiftFiles = (module, sections) => Object.entries(sections).map(([name, source]) =>
    output(`Sources/${module}/Generated/${name}.swift`, source))
  const outputs = [
    ...swiftFiles('SwiftCompose', emitComposeSwift(composeSchema)),
    output('Sources/SwiftCompose/Android/Kotlin/dev/crossswift/compose/GeneratedDispatcher.kt', emitComposeKotlin(composeSchema)),
    ...swiftFiles('SwiftArkUI', emitArkUISwift(arkuiSchema)),
    output('Sources/SwiftArkUI/Harmony/ArkTS/GeneratedDispatcher.ets', emitArkUIEts(arkuiSchema)),
  ]

  return { composeSchema, arkuiSchema, outputs }
}

function runCli() {
  const args = new Set(process.argv.slice(2))
  const checkMode = args.has('--check')

  const { composeSchema, arkuiSchema, outputs } = generateAll()

  if (checkMode) {
    const drifted = []
    for (const file of outputs) {
      if (!fs.existsSync(file.absPath)) {
        drifted.push(`${file.relPath} (missing)`)
        continue
      }
      const existing = fs.readFileSync(file.absPath, 'utf8')
      if (existing !== file.content) {
        drifted.push(`${file.relPath} (modified)`)
      }
    }
    if (drifted.length > 0) {
      console.error('UICodegen drift detected:')
      for (const item of drifted) {
        console.error(`  - ${item}`)
      }
      process.exit(1)
    }
    console.log(
      `UICodegen check passed (compose=${composeSchema.schemaHash}, arkui=${arkuiSchema.schemaHash})`
    )
    return
  }

  for (const file of outputs) {
    fs.mkdirSync(path.dirname(file.absPath), { recursive: true })
    fs.writeFileSync(file.absPath, file.content, 'utf8')
    console.log(`Generated ${file.relPath} (${file.content.length} bytes)`)
  }
  console.log(`Compose schemaHash: ${composeSchema.schemaHash}`)
  console.log(`ArkUI   schemaHash: ${arkuiSchema.schemaHash}`)
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  runCli()
}
