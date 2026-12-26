// Manifest validation, deterministic ID assignment, and canonical SHA-256 schemaHash calculation.

import crypto from 'node:crypto'
import { resolveArkUIClassMethod } from '../arkui/parser.mjs'

export function asciiCompare(a, b) {
  if (a < b) return -1
  if (a > b) return 1
  return 0
}

export function sha256Hex(content) {
  return crypto.createHash('sha256').update(content, 'utf8').digest('hex')
}

export function canonicalizeJson(value) {
  if (Array.isArray(value)) {
    return value.map(canonicalizeJson)
  }
  if (value !== null && typeof value === 'object') {
    const sorted = {}
    for (const key of Object.keys(value).sort(asciiCompare)) {
      sorted[key] = canonicalizeJson(value[key])
    }
    return sorted
  }
  return value
}

function validateComposeManifest(manifest, parsed, upstreamSource) {
  const actualSha = sha256Hex(upstreamSource)
  if (manifest.upstream.snapshotSha256 !== actualSha) {
    throw new Error(
      `Compose upstream snapshot SHA-256 mismatch: manifest expects ${manifest.upstream.snapshotSha256}, actual ${actualSha}`
    )
  }
  if (parsed.upstreamName !== manifest.upstream.name) {
    throw new Error(
      `Compose upstream name mismatch: manifest expects ${manifest.upstream.name}, parsed ${parsed.upstreamName}`
    )
  }
  if (parsed.upstreamVersion !== manifest.upstream.version) {
    throw new Error(
      `Compose upstream version mismatch: manifest expects ${manifest.upstream.version}, parsed ${parsed.upstreamVersion}`
    )
  }

  for (const [enumName, enumDef] of Object.entries(manifest.enums ?? {})) {
    if (enumDef.upstreamEnum) {
      const upstreamMembers = parsed.enums.get(enumDef.upstreamEnum)
      if (!upstreamMembers) {
        throw new Error(
          `Compose enum "${enumName}" references missing upstream enum "${enumDef.upstreamEnum}"`
        )
      }
      for (const c of enumDef.cases) {
        if (!c.upstreamMember || !upstreamMembers.has(c.upstreamMember)) {
          throw new Error(
            `Compose enum "${enumName}.${c.name}" references missing upstream member "${enumDef.upstreamEnum}.${c.upstreamMember}"`
          )
        }
      }
    }
  }

  for (const comp of manifest.components) {
    const symbols = comp.upstreamSymbols ?? [comp.upstreamSymbol]
    if (!symbols || symbols.length === 0 || !symbols[0]) {
      throw new Error(`Compose component "${comp.swiftName}" missing upstreamSymbol(s)`)
    }
    const resolvedComposables = symbols.map(sym => {
      const found = parsed.composables.get(sym)
      if (!found) {
        throw new Error(
          `Compose component "${comp.swiftName}" references missing upstream @Composable "${sym}"`
        )
      }
      return found
    })

    for (const prop of comp.props ?? []) {
      if (prop.synthetic) continue
      if (!prop.upstreamParam) {
        throw new Error(
          `Compose prop "${comp.swiftName}.${prop.key}" must specify upstreamParam or synthetic:true`
        )
      }
      for (const fn of resolvedComposables) {
        if (!fn.params.has(prop.upstreamParam)) {
          throw new Error(
            `Compose prop "${comp.swiftName}.${prop.key}" references missing upstream param "${prop.upstreamParam}" on ${fn.fqName}`
          )
        }
      }
    }

    for (const slot of comp.slots ?? []) {
      if (!slot.upstreamParam) {
        throw new Error(
          `Compose slot "${comp.swiftName}.${slot.key}" must specify upstreamParam`
        )
      }
      for (const fn of resolvedComposables) {
        if (!fn.params.has(slot.upstreamParam)) {
          throw new Error(
            `Compose slot "${comp.swiftName}.${slot.key}" references missing upstream param "${slot.upstreamParam}" on ${fn.fqName}`
          )
        }
      }
    }
  }

  for (const mod of manifest.modifiers) {
    const overloads = parsed.modifiers.get(mod.upstreamMethod)
    if (!overloads || overloads.length === 0) {
      throw new Error(
        `Compose modifier "${mod.key}" references missing upstream Modifier.${mod.upstreamMethod}`
      )
    }
    const expectedParams = mod.upstreamParams ?? []
    const matched = overloads.some(ov =>
      expectedParams.every(p => ov.params.has(p))
    )
    if (!matched) {
      throw new Error(
        `Compose modifier "${mod.key}" upstream Modifier.${mod.upstreamMethod} does not match params [${expectedParams.join(', ')}]`
      )
    }
  }
}

function validateArkUIManifest(manifest, parsed, upstreamSource) {
  const actualSha = sha256Hex(upstreamSource)
  if (manifest.upstream.snapshotSha256 !== actualSha) {
    throw new Error(
      `ArkUI upstream snapshot SHA-256 mismatch: manifest expects ${manifest.upstream.snapshotSha256}, actual ${actualSha}`
    )
  }
  if (parsed.upstreamName !== manifest.upstream.name) {
    throw new Error(
      `ArkUI upstream name mismatch: manifest expects ${manifest.upstream.name}, parsed ${parsed.upstreamName}`
    )
  }
  if (parsed.upstreamVersion !== manifest.upstream.version) {
    throw new Error(
      `ArkUI upstream version mismatch: manifest expects ${manifest.upstream.version}, parsed ${parsed.upstreamVersion}`
    )
  }

  for (const [enumName, enumDef] of Object.entries(manifest.enums ?? {})) {
    if (!enumDef.upstreamEnum) continue
    const upstreamMembers = parsed.enums.get(enumDef.upstreamEnum)
    if (!upstreamMembers) {
      throw new Error(
        `ArkUI enum "${enumName}" references missing upstream enum "${enumDef.upstreamEnum}"`
      )
    }
    for (const c of enumDef.cases) {
      if (!c.upstreamMember || !upstreamMembers.has(c.upstreamMember)) {
        throw new Error(
          `ArkUI enum "${enumName}.${c.name}" references missing upstream member "${enumDef.upstreamEnum}.${c.upstreamMember}"`
        )
      }
    }
  }

  for (const comp of manifest.components) {
    const iface = parsed.interfaces.get(comp.upstreamInterface)
    if (!iface) {
      throw new Error(
        `ArkUI component "${comp.swiftName}" references missing upstream interface "${comp.upstreamInterface}"`
      )
    }
    const attrCls = parsed.classes.get(comp.upstreamAttribute)
    if (!attrCls) {
      throw new Error(
        `ArkUI component "${comp.swiftName}" references missing upstream attribute class "${comp.upstreamAttribute}"`
      )
    }

    const validateTarget = (kind, key, target) => {
      if (!target) {
        throw new Error(`ArkUI ${kind} "${comp.swiftName}.${key}" missing upstreamTarget`)
      }
      if (target.startsWith('method:')) {
        const methodName = target.slice('method:'.length)
        if (!resolveArkUIClassMethod(parsed, comp.upstreamAttribute, methodName)) {
          throw new Error(
            `ArkUI ${kind} "${comp.swiftName}.${key}" references missing method "${comp.upstreamAttribute}.${methodName}"`
          )
        }
      } else if (target.startsWith('option:')) {
        const [optIface, optField] = target.slice('option:'.length).split('.')
        const foundIface = parsed.interfaces.get(optIface)
        if (!foundIface || !foundIface.properties.has(optField)) {
          throw new Error(
            `ArkUI ${kind} "${comp.swiftName}.${key}" references missing option "${optIface}.${optField}"`
          )
        }
      } else if (target.startsWith('ctor:')) {
        const paramName = target.slice('ctor:'.length)
        const hasParam = iface.callSignatures.some(sig => sig.params.has(paramName))
        if (!hasParam) {
          throw new Error(
            `ArkUI ${kind} "${comp.swiftName}.${key}" references missing constructor param "${comp.upstreamInterface}(${paramName})"`
          )
        }
      } else {
        throw new Error(`Unknown ArkUI upstreamTarget "${target}" on ${comp.swiftName}.${key}`)
      }
    }

    for (const prop of comp.props ?? []) {
      if (prop.synthetic) continue
      validateTarget('prop', prop.key, prop.upstreamTarget)
    }
    for (const slot of comp.slots ?? []) {
      if (slot.synthetic) continue
      validateTarget('slot', slot.key, slot.upstreamTarget)
    }
  }

  for (const mod of manifest.modifiers) {
    if (!resolveArkUIClassMethod(parsed, 'CommonMethod', mod.upstreamMethod)) {
      throw new Error(
        `ArkUI modifier "${mod.key}" references missing upstream CommonMethod.${mod.upstreamMethod}`
      )
    }
  }
}

export function buildResolvedSchema(manifest, parsedUpstream, upstreamSource) {
  if (manifest.toolkitId === 'compose') {
    validateComposeManifest(manifest, parsedUpstream, upstreamSource)
  } else if (manifest.toolkitId === 'arkui') {
    validateArkUIManifest(manifest, parsedUpstream, upstreamSource)
  } else {
    throw new Error(`Unsupported toolkitId: ${manifest.toolkitId}`)
  }

  // Deterministic ASCII-sorted IDs
  const sortedComponents = [...manifest.components].sort((a, b) =>
    asciiCompare(a.key, b.key)
  )
  const kindIds = new Map()
  sortedComponents.forEach((comp, idx) => {
    if (kindIds.has(comp.key)) {
      throw new Error(`Duplicate component key "${comp.key}" in ${manifest.toolkitId}`)
    }
    kindIds.set(comp.key, idx + 1)
  })

  const propKeySet = new Set()
  const slotKeySet = new Set()
  for (const comp of sortedComponents) {
    for (const prop of comp.props ?? []) propKeySet.add(prop.key)
    for (const slot of comp.slots ?? []) slotKeySet.add(slot.key)
  }
  const sortedPropKeys = [...propKeySet].sort(asciiCompare)
  const propIds = new Map()
  sortedPropKeys.forEach((key, idx) => propIds.set(key, idx + 1))

  const sortedSlotKeys = [...slotKeySet].sort(asciiCompare)
  const slotIds = new Map()
  sortedSlotKeys.forEach((key, idx) => slotIds.set(key, idx + 1))

  const sortedModifiers = [...manifest.modifiers].sort((a, b) =>
    asciiCompare(a.key, b.key)
  )
  const modifierIds = new Map()
  sortedModifiers.forEach((mod, idx) => {
    if (modifierIds.has(mod.key)) {
      throw new Error(`Duplicate modifier key "${mod.key}" in ${manifest.toolkitId}`)
    }
    modifierIds.set(mod.key, idx + 1)
  })

  const sortedEnumNames = Object.keys(manifest.enums ?? {}).sort(asciiCompare)
  const enums = sortedEnumNames.map(name => {
    const def = manifest.enums[name]
    const seenCodes = new Set()
    const cases = def.cases.map(c => {
      if (seenCodes.has(c.code)) {
        throw new Error(`Duplicate enum code ${c.code} in ${name}`)
      }
      seenCodes.add(c.code)
      return {
        name: c.name,
        code: c.code,
        upstreamMember: c.upstreamMember ?? null,
      }
    })
    return {
      name,
      upstreamEnum: def.upstreamEnum ?? null,
      cases,
    }
  })

  const canonicalSchema = canonicalizeJson({
    toolkitId: manifest.toolkitId,
    schemaVersion: manifest.schemaVersion,
    upstream: {
      name: manifest.upstream.name,
      version: manifest.upstream.version,
      snapshotSha256: manifest.upstream.snapshotSha256,
    },
    kinds: sortedComponents.map(c => ({
      id: kindIds.get(c.key),
      key: c.key,
      swiftName: c.swiftName,
      manualOverride: Boolean(c.manualOverride),
      hasChildren: Boolean(c.hasChildren),
      props: (c.props ?? []).map(p => ({
        id: propIds.get(p.key),
        key: p.key,
        wireType: p.wireType,
        enumType: p.enumType ?? null,
        required: Boolean(p.required),
        controlled: Boolean(p.controlled),
      })),
      slots: (c.slots ?? []).map(s => ({
        id: slotIds.get(s.key),
        key: s.key,
        required: Boolean(s.required),
      })),
    })),
    props: sortedPropKeys.map(key => ({ id: propIds.get(key), key })),
    slots: sortedSlotKeys.map(key => ({ id: slotIds.get(key), key })),
    modifiers: sortedModifiers.map(m => ({
      id: modifierIds.get(m.key),
      key: m.key,
      args: m.args.map(a => ({ name: a.name, wireType: a.wireType })),
    })),
    enums,
  })

  const canonicalJson = JSON.stringify(canonicalSchema)
  const schemaHash = sha256Hex(canonicalJson)

  return {
    toolkitId: manifest.toolkitId,
    schemaVersion: manifest.schemaVersion,
    schemaHash,
    upstream: manifest.upstream,
    components: sortedComponents.map(c => ({
      ...c,
      id: kindIds.get(c.key),
      props: (c.props ?? []).map(p => ({ ...p, id: propIds.get(p.key) })),
      slots: (c.slots ?? []).map(s => ({ ...s, id: slotIds.get(s.key) })),
    })),
    props: sortedPropKeys.map(key => ({ id: propIds.get(key), key })),
    slots: sortedSlotKeys.map(key => ({ id: slotIds.get(key), key })),
    modifiers: sortedModifiers.map(m => ({ ...m, id: modifierIds.get(m.key) })),
    enums,
    kindIds,
    propIds,
    slotIds,
    modifierIds,
    canonicalSchema,
  }
}
