// Zero-dependency parser for pinned AndroidX Jetpack Compose Kotlin API declarations.

function splitTopLevelCommas(input) {
  const parts = []
  let current = ''
  let parenDepth = 0
  let angleDepth = 0
  let braceDepth = 0
  for (let i = 0; i < input.length; i++) {
    const ch = input[i]
    if (ch === '(') parenDepth++
    else if (ch === ')') parenDepth--
    else if (ch === '<') angleDepth++
    else if (ch === '>' && input[i - 1] !== '-' && input[i - 1] !== '=' && angleDepth > 0) angleDepth--
    else if (ch === '{') braceDepth++
    else if (ch === '}') braceDepth--
    if (ch === ',' && parenDepth === 0 && angleDepth === 0 && braceDepth === 0) {
      if (current.trim()) parts.push(current.trim())
      current = ''
    } else {
      current += ch
    }
  }
  if (current.trim()) parts.push(current.trim())
  return parts
}

function parseParamList(rawParams) {
  const params = new Map()
  for (const entry of splitTopLevelCommas(rawParams)) {
    const colonIdx = entry.indexOf(':')
    if (colonIdx === -1) {
      throw new Error(`Invalid Compose parameter declaration: "${entry}"`)
    }
    const name = entry.slice(0, colonIdx).trim()
    const rest = entry.slice(colonIdx + 1).trim()
    let eqIdx = -1
    let parenDepth = 0
    let braceDepth = 0
    for (let i = 0; i < rest.length; i++) {
      const ch = rest[i]
      if (ch === '(') parenDepth++
      else if (ch === ')') parenDepth--
      else if (ch === '{') braceDepth++
      else if (ch === '}') braceDepth--
      else if (ch === '=' && parenDepth === 0 && braceDepth === 0) {
        eqIdx = i
        break
      }
    }
    const type = eqIdx === -1 ? rest : rest.slice(0, eqIdx).trim()
    const defaultValue = eqIdx === -1 ? null : rest.slice(eqIdx + 1).trim()
    params.set(name, { name, type, hasDefault: eqIdx !== -1, defaultValue })
  }
  return params
}

export function parseComposeApi(sourceText) {
  let upstreamName = null
  let upstreamVersion = null
  for (const line of sourceText.split('\n')) {
    const nameMatch = line.match(/^\/\/\s*@upstream-name\s+(\S+)/)
    if (nameMatch) upstreamName = nameMatch[1]
    const verMatch = line.match(/^\/\/\s*@upstream-version\s+(\S+)/)
    if (verMatch) upstreamVersion = verMatch[1]
  }

  const composables = new Map()
  const modifiers = new Map()
  const enums = new Map()

  const lines = sourceText.split('\n')
  let currentPackage = ''
  let pendingComposable = false
  let i = 0

  while (i < lines.length) {
    const trimmed = lines[i].trim()
    if (!trimmed || trimmed.startsWith('//')) {
      i++
      continue
    }
    if (trimmed.startsWith('package ')) {
      currentPackage = trimmed.slice('package '.length).trim()
      pendingComposable = false
      i++
      continue
    }
    if (trimmed === '@Composable') {
      pendingComposable = true
      i++
      continue
    }
    if (trimmed.startsWith('object ') || trimmed.startsWith('enum class ')) {
      const m = trimmed.match(/^(?:object|enum class)\s+([A-Za-z0-9_]+)\s*\{/)
      if (!m) {
        throw new Error(`Malformed enum/object header at line ${i + 1}: ${trimmed}`)
      }
      const enumName = m[1]
      const members = new Set()
      i++
      while (i < lines.length && !lines[i].trim().startsWith('}')) {
        const memberLine = lines[i].trim()
        const vm = memberLine.match(/^(?:val\s+)?([A-Za-z0-9_]+)/)
        if (vm && !memberLine.startsWith('//')) {
          members.add(vm[1])
        }
        i++
      }
      enums.set(enumName, members)
      i++
      continue
    }
    if (trimmed.startsWith('fun ')) {
      let decl = trimmed
      let depth = 0
      let opened = false
      for (const ch of decl) {
        if (ch === '(') {
          depth++
          opened = true
        } else if (ch === ')') {
          depth--
        }
      }
      while (!opened || depth > 0) {
        i++
        if (i >= lines.length) {
          throw new Error(`Unterminated Compose function declaration: ${decl}`)
        }
        const nextLine = lines[i].trim()
        decl += ' ' + nextLine
        for (const ch of nextLine) {
          if (ch === '(') {
            depth++
            opened = true
          } else if (ch === ')') {
            depth--
          }
        }
      }
      const fnMatch = decl.match(/^fun\s+(?:([A-Za-z0-9_.]+)\.)?([A-Za-z0-9_]+)\s*\(([\s\S]*)\)(?:\s*:\s*([A-Za-z0-9_.<>?]+))?$/)
      if (!fnMatch) {
        throw new Error(`Malformed Compose fun declaration: ${decl}`)
      }
      const [, receiver, name, rawParams, returnType] = fnMatch
      const params = parseParamList(rawParams)
      if (receiver === 'Modifier') {
        const list = modifiers.get(name) ?? []
        list.push({
          name,
          packageName: currentPackage,
          params,
          returnType: returnType ?? 'Modifier',
        })
        modifiers.set(name, list)
      } else if (pendingComposable) {
        const fqName = currentPackage ? `${currentPackage}.${name}` : name
        const entry = {
          name,
          fqName,
          packageName: currentPackage,
          receiver: receiver ?? null,
          params,
        }
        composables.set(name, entry)
        composables.set(fqName, entry)
      }
      pendingComposable = false
      i++
      continue
    }
    throw new Error(`Unexpected token in Compose API snapshot at line ${i + 1}: ${trimmed}`)
  }

  return {
    upstreamName,
    upstreamVersion,
    composables,
    modifiers,
    enums,
  }
}
