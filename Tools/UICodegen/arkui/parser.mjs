// Zero-dependency TypeScript .d.ts declaration parser for pinned HarmonyOS ArkUI SDK declarations.

function splitTopLevel(input, delimiter) {
  const parts = []
  let current = ''
  let parenDepth = 0
  let angleDepth = 0
  let braceDepth = 0
  let bracketDepth = 0
  for (let i = 0; i < input.length; i++) {
    const ch = input[i]
    if (ch === '(') parenDepth++
    else if (ch === ')') parenDepth--
    else if (ch === '<') angleDepth++
    else if (ch === '>' && input[i - 1] !== '-' && input[i - 1] !== '=' && angleDepth > 0) angleDepth--
    else if (ch === '{') braceDepth++
    else if (ch === '}') braceDepth--
    else if (ch === '[') bracketDepth++
    else if (ch === ']') bracketDepth--
    if (
      ch === delimiter &&
      parenDepth === 0 &&
      angleDepth === 0 &&
      braceDepth === 0 &&
      bracketDepth === 0
    ) {
      if (current.trim()) parts.push(current.trim())
      current = ''
    } else {
      current += ch
    }
  }
  if (current.trim()) parts.push(current.trim())
  return parts
}

function parseTsParams(rawParams) {
  const params = new Map()
  for (const item of splitTopLevel(rawParams, ',')) {
    const colonIdx = item.indexOf(':')
    if (colonIdx === -1) continue
    const rawName = item.slice(0, colonIdx).trim()
    const optional = rawName.endsWith('?')
    const name = optional ? rawName.slice(0, -1).trim() : rawName
    const type = item.slice(colonIdx + 1).trim()
    params.set(name, { name, optional, type })
  }
  return params
}

function stripCommentsAndExtractMeta(sourceText) {
  let upstreamName = null
  let upstreamVersion = null
  for (const line of sourceText.split('\n')) {
    const nameMatch = line.match(/^\/\/\s*@upstream-name\s+(\S+)/)
    if (nameMatch) upstreamName = nameMatch[1]
    const verMatch = line.match(/^\/\/\s*@upstream-version\s+(\S+)/)
    if (verMatch) upstreamVersion = verMatch[1]
  }
  const withoutBlock = sourceText.replace(/\/\*[\s\S]*?\*\//g, '')
  const cleanedLines = withoutBlock
    .split('\n')
    .map(l => l.replace(/\/\/.*$/, '').trim())
    .filter(Boolean)
  return { upstreamName, upstreamVersion, cleanedLines }
}

export function parseArkUIDts(sourceText) {
  const { upstreamName, upstreamVersion, cleanedLines } =
    stripCommentsAndExtractMeta(sourceText)

  const enums = new Map()
  const interfaces = new Map()
  const classes = new Map()

  let i = 0
  while (i < cleanedLines.length) {
    const line = cleanedLines[i]

    const enumMatch = line.match(/^(?:export\s+)?(?:declare\s+)?enum\s+([A-Za-z0-9_]+)\s*\{$/)
    if (enumMatch) {
      const name = enumMatch[1]
      const members = new Set()
      i++
      while (i < cleanedLines.length && cleanedLines[i] !== '}') {
        const m = cleanedLines[i].match(/^([A-Za-z0-9_]+)(?:\s*=\s*[^,]+)?,?$/)
        if (m) members.add(m[1])
        i++
      }
      enums.set(name, members)
      i++
      continue
    }

    const ifaceMatch = line.match(
      /^(?:export\s+)?(?:declare\s+)?interface\s+([A-Za-z0-9_]+)(?:<[^>]+>)?(?:\s+extends\s+([A-Za-z0-9_]+)(?:<[^>]+>)?)?\s*\{$/
    )
    if (ifaceMatch) {
      const name = ifaceMatch[1]
      const extendsName = ifaceMatch[2] ?? null
      const callSignatures = []
      const properties = new Map()
      const methods = new Map()
      i++
      while (i < cleanedLines.length && cleanedLines[i] !== '}') {
        const member = cleanedLines[i].replace(/;$/, '').trim()
        const callMatch = member.match(/^\(([\s\S]*)\)\s*:\s*([\s\S]+)$/)
        if (callMatch) {
          callSignatures.push({
            params: parseTsParams(callMatch[1]),
            returnType: callMatch[2].trim(),
          })
          i++
          continue
        }
        const methodMatch = member.match(/^([A-Za-z0-9_]+)\s*\(([\s\S]*)\)\s*:\s*([\s\S]+)$/)
        if (methodMatch) {
          const [, mName, rawParams, returnType] = methodMatch
          const list = methods.get(mName) ?? []
          list.push({ params: parseTsParams(rawParams), returnType: returnType.trim() })
          methods.set(mName, list)
          i++
          continue
        }
        const propMatch = member.match(/^([A-Za-z0-9_]+)(\?)?\s*:\s*([\s\S]+)$/)
        if (propMatch) {
          const [, pName, opt, pType] = propMatch
          properties.set(pName, { name: pName, optional: Boolean(opt), type: pType.trim() })
          i++
          continue
        }
        throw new Error(`Unsupported ArkUI interface member in ${name}: ${member}`)
      }
      interfaces.set(name, { name, extendsName, callSignatures, properties, methods })
      i++
      continue
    }

    const classMatch = line.match(
      /^(?:export\s+)?(?:declare\s+)?class\s+([A-Za-z0-9_]+)(?:<[^>]+>)?(?:\s+extends\s+([A-Za-z0-9_]+)(?:<[^>]+>)?)?\s*\{$/
    )
    if (classMatch) {
      const name = classMatch[1]
      const extendsName = classMatch[2] ?? null
      const methods = new Map()
      i++
      while (i < cleanedLines.length && cleanedLines[i] !== '}') {
        const member = cleanedLines[i].replace(/;$/, '').trim()
        const methodMatch = member.match(/^([A-Za-z0-9_]+)\s*\(([\s\S]*)\)\s*:\s*([\s\S]+)$/)
        if (!methodMatch) {
          throw new Error(`Unsupported ArkUI class member in ${name}: ${member}`)
        }
        const [, mName, rawParams, returnType] = methodMatch
        const list = methods.get(mName) ?? []
        list.push({ params: parseTsParams(rawParams), returnType: returnType.trim() })
        methods.set(mName, list)
        i++
      }
      classes.set(name, { name, extendsName, methods })
      i++
      continue
    }

    throw new Error(`Unsupported top-level ArkUI declaration: ${line}`)
  }

  return {
    upstreamName,
    upstreamVersion,
    enums,
    interfaces,
    classes,
  }
}

export function resolveArkUIClassMethod(parsed, className, methodName) {
  let current = className
  const visited = new Set()
  while (current && !visited.has(current)) {
    visited.add(current)
    const cls = parsed.classes.get(current)
    if (!cls) return null
    if (cls.methods.has(methodName)) {
      return cls.methods.get(methodName)
    }
    current = cls.extendsName
  }
  return null
}
