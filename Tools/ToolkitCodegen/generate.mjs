#!/usr/bin/env node
// Manifest-Driven Paired Code Generator for SwiftCompose and SwiftArkUI.
// Usage:
//   node Tools/ToolkitCodegen/generate.mjs          # generate all 4 outputs
//   node Tools/ToolkitCodegen/generate.mjs --check  # fail non-zero on drift

import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseComposeApi } from './parse-compose.mjs'
import { parseArkUIDts } from './parse-arkui.mjs'
import { buildResolvedSchema } from './schema.mjs'
import { emitComposeSwift, emitComposeKotlin } from './emit-compose.mjs'
import { emitArkUISwift, emitArkUIEts } from './emit-arkui.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
export const REPO_ROOT = path.resolve(__dirname, '..', '..')

export function generateAll({
  composeManifestPath = path.join(__dirname, 'manifests', 'compose.manifest.json'),
  arkuiManifestPath = path.join(__dirname, 'manifests', 'arkui.manifest.json'),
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

  const outputs = [
    {
      relPath: 'Sources/SwiftCompose/Generated/ComposeGenerated.swift',
      absPath: path.join(REPO_ROOT, 'Sources/SwiftCompose/Generated/ComposeGenerated.swift'),
      content: emitComposeSwift(composeSchema),
    },
    {
      relPath: 'Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/GeneratedComposeDispatcher.kt',
      absPath: path.join(
        REPO_ROOT,
        'Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/GeneratedComposeDispatcher.kt'
      ),
      content: emitComposeKotlin(composeSchema),
    },
    {
      relPath: 'Sources/SwiftArkUI/Generated/ArkUIGenerated.swift',
      absPath: path.join(REPO_ROOT, 'Sources/SwiftArkUI/Generated/ArkUIGenerated.swift'),
      content: emitArkUISwift(arkuiSchema),
    },
    {
      relPath: 'Sources/SwiftArkUIHarmony/ArkTS/GeneratedArkUIDispatcher.ets',
      absPath: path.join(
        REPO_ROOT,
        'Sources/SwiftArkUIHarmony/ArkTS/GeneratedArkUIDispatcher.ets'
      ),
      content: emitArkUIEts(arkuiSchema),
    },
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
      console.error('ToolkitCodegen drift detected:')
      for (const item of drifted) {
        console.error(`  - ${item}`)
      }
      process.exit(1)
    }
    console.log(
      `ToolkitCodegen check passed (compose=${composeSchema.schemaHash}, arkui=${arkuiSchema.schemaHash})`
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
