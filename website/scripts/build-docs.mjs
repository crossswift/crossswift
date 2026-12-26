#!/usr/bin/env node
/**
 * Compile CrossSwift repository Markdown documentation into JSON consumed by
 * the website's /docs and /zh/docs routes, plus /llms-full.txt.
 *
 * Output (gitignored, regenerated before dev/build):
 *   src/content/docs-gen/manifest.json
 *   src/content/docs-gen/pages/<locale>/<slug>.json
 *   src/content/docs-gen/llms-full.txt
 */
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join, posix } from 'node:path'
import { fileURLToPath } from 'node:url'
import rehypeShiki from '@shikijs/rehype'
import { toString as hastToString } from 'hast-util-to-string'
import { toString as mdastToString } from 'mdast-util-to-string'
import rehypeSlug from 'rehype-slug'
import rehypeStringify from 'rehype-stringify'
import remarkGfm from 'remark-gfm'
import remarkParse from 'remark-parse'
import remarkRehype from 'remark-rehype'
import { unified } from 'unified'
import { visit } from 'unist-util-visit'

const appDir = join(dirname(fileURLToPath(import.meta.url)), '..')
const repoDir = join(appDir, '..')
const outDir = join(appDir, 'src/content/docs-gen')

const UPSTREAM_REPO = 'crossswift/crossswift'
const UPSTREAM_REF = 'main'
const UPSTREAM_TREE_URL = `https://github.com/${UPSTREAM_REPO}/blob/${UPSTREAM_REF}`
const SITE_URL = 'https://crossswift.dev'

const PATH_PREFIX = { en: '/docs', zh: '/zh/docs' }

/**
 * Curated mapping from CrossSwift repository files to documentation routes.
 * Ordered as displayed in the sidebar navigation.
 */
const DOC_ENTRIES = {
  en: [
    { slug: '', sourcePath: 'README.md', navTitle: 'Overview' },
    { slug: 'building', sourcePath: 'docs/BUILDING.md', navTitle: 'Building & Targets' },
    { slug: 'architecture', sourcePath: 'docs/ARCHITECTURE.md', navTitle: 'Architecture' },
    { slug: 'compatibility', sourcePath: 'docs/COMPAT.md', navTitle: 'API Compatibility' },
    { slug: 'divergences', sourcePath: 'docs/DIVERGENCES.md', navTitle: 'Known Divergences' },
    { slug: 'android', sourcePath: 'docs/ANDROID.md', navTitle: 'Android Backend' },
    { slug: 'swiftcompose', sourcePath: 'Sources/SwiftCompose/README.md', navTitle: 'SwiftCompose' },
    { slug: 'swiftarkui', sourcePath: 'Sources/SwiftArkUI/README.md', navTitle: 'SwiftArkUI' },
    { slug: 'skills', sourcePath: 'skills/README.md', navTitle: 'Agent Skills' },
  ],
  zh: [
    { slug: '', sourcePath: 'README-ZH.md', navTitle: '总览' },
    { slug: 'building', sourcePath: 'docs/BUILDING-ZH.md', navTitle: '构建与目标平台' },
    { slug: 'architecture', sourcePath: 'docs/ARCHITECTURE-ZH.md', navTitle: '架构设计' },
    { slug: 'compatibility', sourcePath: 'docs/COMPAT-ZH.md', navTitle: 'API 兼容性' },
    { slug: 'divergences', sourcePath: 'docs/DIVERGENCES-ZH.md', navTitle: '已知差异' },
    { slug: 'android', sourcePath: 'docs/ANDROID-ZH.md', navTitle: 'Android 后端' },
    { slug: 'swiftcompose', sourcePath: 'specs/swiftcompose.md', navTitle: 'SwiftCompose' },
    { slug: 'swiftarkui', sourcePath: 'specs/swiftarkui.md', navTitle: 'SwiftArkUI' },
    { slug: 'skills', sourcePath: 'skills/README-ZH.md', navTitle: '智能体技能' },
  ],
}

const GITHUB_ALERTS = new Set(['NOTE', 'TIP', 'IMPORTANT', 'WARNING', 'CAUTION'])

function slugToPageFile(slug) {
  return `${slug === '' ? 'index' : slug.replace(/\//g, '__')}.json`
}

/** Build lookup map from repo-relative path -> { locale, slug }. */
function buildSourceIndex() {
  const index = new Map()
  for (const [locale, entries] of Object.entries(DOC_ENTRIES)) {
    for (const entry of entries) {
      if (existsSync(join(repoDir, entry.sourcePath))) {
        index.set(posix.normalize(entry.sourcePath), { locale, slug: entry.slug })
      }
    }
  }
  return index
}

function remarkDocsTransforms({ sourcePath, sourceIndex }) {
  return tree => {
    visit(tree, 'link', node => {
      const url = node.url ?? ''
      if (/^(?:[a-z][a-z0-9+.-]*:|\/\/|#|\/)/i.test(url)) return

      const [pathPart, hash] = url.split('#')
      if (!pathPart) return
      const suffix = hash ? `#${hash}` : ''

      const resolved = posix.normalize(posix.join(posix.dirname(sourcePath), pathPart))
      const cleanResolved = resolved.replace(/\/$/, '')

      const mapped =
        sourceIndex.get(cleanResolved) ?? sourceIndex.get(`${cleanResolved}/README.md`)
      if (mapped) {
        node.url = `${PATH_PREFIX[mapped.locale]}${mapped.slug ? `/${mapped.slug}` : ''}${suffix}`
        return
      }

      if (!resolved.startsWith('..')) {
        node.url = `${UPSTREAM_TREE_URL}/${resolved}${suffix}`
      }
    })

    visit(tree, 'blockquote', node => {
      const first = node.children?.[0]
      if (first?.type !== 'paragraph') return
      const text = first.children?.[0]
      if (text?.type !== 'text') return
      const match = /^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*\n?/.exec(text.value)
      if (!match || !GITHUB_ALERTS.has(match[1])) return

      text.value = text.value.slice(match[0].length)
      if (!text.value && first.children.length === 1) node.children.shift()
      node.data ??= {}
      node.data.hProperties = {
        ...node.data.hProperties,
        class: `docs-alert docs-alert-${match[1].toLowerCase()}`,
        'data-alert': match[1],
      }
    })
  }
}

function rehypeExtractToc({ toc }) {
  return tree => {
    visit(tree, 'element', node => {
      if (node.tagName !== 'h2' && node.tagName !== 'h3') return
      if (!node.properties?.id) return
      toc.push({
        id: String(node.properties.id),
        text: hastToString(node),
        depth: node.tagName === 'h2' ? 2 : 3,
      })
    })
  }
}

function truncateDescription(text, maxLength = 160) {
  if (text.length <= maxLength) return text
  const sliced = text.slice(0, maxLength - 1)
  const lastSpace = sliced.lastIndexOf(' ')
  const cut = lastSpace > maxLength * 0.6 ? sliced.slice(0, lastSpace) : sliced
  return `${cut.replace(/[.,;:!?，。；：！？]+$/, '')}…`
}

function extractTitleAndDescription(mdast, fallbackTitle) {
  let title = fallbackTitle
  let description = ''
  for (const node of mdast.children) {
    if (node.type === 'heading' && node.depth === 1 && title === fallbackTitle) {
      title = mdastToString(node)
    } else if (node.type === 'paragraph' && !description) {
      const text = mdastToString(node).replace(/\s+/g, ' ').trim()
      if (
        /English\s*[·|]\s*简体中文/.test(text) ||
        /^Unofficial; not affiliated with Apple/i.test(text) ||
        /^非官方项目/.test(text) ||
        /^(?:Windows|Gallery)\s*·/.test(text) ||
        /[:：]$/.test(text)
      ) {
        continue
      }
      description = truncateDescription(text)
    }
    if (title !== fallbackTitle && description) break
  }
  return { title, description }
}

async function compileLocale(locale, sourceIndex) {
  const entries = DOC_ENTRIES[locale] ?? []
  const pages = new Map()
  const nav = []

  mkdirSync(join(outDir, 'pages', locale), { recursive: true })

  for (const entry of entries) {
    const absPath = join(repoDir, entry.sourcePath)
    if (!existsSync(absPath)) continue

    const source = readFileSync(absPath, 'utf8')
    const toc = []

    const processor = unified()
      .use(remarkParse)
      .use(remarkGfm)
      .use(remarkDocsTransforms, { sourcePath: entry.sourcePath, sourceIndex })
      .use(remarkRehype)
      .use(rehypeSlug)
      .use(rehypeShiki, {
        themes: { light: 'github-light', dark: 'github-dark' },
        defaultColor: 'light',
        fallbackLanguage: 'text',
      })
      .use(rehypeExtractToc, { toc })
      .use(rehypeStringify)

    const mdast = processor.parse(source)
    const fallbackTitle = entry.navTitle
    const { title, description } = extractTitleAndDescription(mdast, fallbackTitle)
    const hast = await processor.run(mdast)
    const html = processor.stringify(hast)

    const page = {
      slug: entry.slug,
      locale,
      title,
      description,
      markdown: source,
      html,
      toc,
      sourcePath: entry.sourcePath,
    }
    pages.set(entry.slug, page)
    if (entry.slug !== '') {
      nav.push({ type: 'page', slug: entry.slug, title: entry.navTitle })
    }

    writeFileSync(
      join(outDir, 'pages', locale, slugToPageFile(entry.slug)),
      JSON.stringify(page),
    )
  }

  return { pages, nav }
}

async function main() {
  const sourceIndex = buildSourceIndex()

  rmSync(outDir, { recursive: true, force: true })
  mkdirSync(join(outDir, 'pages'), { recursive: true })

  const localeManifests = {}
  const compiledByLocale = {}
  let total = 0

  for (const locale of Object.keys(DOC_ENTRIES)) {
    const { pages, nav } = await compileLocale(locale, sourceIndex)
    if (pages.size === 0) continue

    compiledByLocale[locale] = pages
    total += pages.size

    const descriptions = {}
    for (const [slug, page] of pages.entries()) {
      descriptions[slug] = page.description
    }

    localeManifests[locale] = {
      indexTitle: pages.get('')?.title ?? 'CrossSwift',
      nav,
      slugs: [...pages.keys()].sort(),
      descriptions,
    }
  }

  const manifest = {
    upstream: {
      repo: UPSTREAM_REPO,
      ref: UPSTREAM_REF,
      commit: 'HEAD',
      commitDate: new Date().toISOString(),
      syncedAt: new Date().toISOString(),
    },
    locales: localeManifests,
  }
  writeFileSync(join(outDir, 'manifest.json'), JSON.stringify(manifest, null, 2))

  // Generate full ordered English documentation bundle for /llms-full.txt
  const enPages = compiledByLocale.en
  const enManifest = localeManifests.en
  if (enPages && enManifest) {
    const orderedSlugs = ['', ...enManifest.nav.map(item => item.slug)]
    const sections = [
      '# CrossSwift — Complete Documentation',
      '',
      '> CrossSwift lets you build SwiftUI apps for Windows, Linux, WebAssembly, Android, and HarmonyOS. It pairs an Apple framework compatibility layer with `crossxcodebuild`, a command-line tool that reads existing `.xcodeproj` and `.xcworkspace` files while keeping Apple SDKs for macOS and iOS.',
      `> Website: ${SITE_URL}`,
      `> Repository: https://github.com/${UPSTREAM_REPO}`,
      `> Install (macOS / Linux): \`curl -fsSL ${SITE_URL}/install.sh | sh\``,
      `> Install (Windows PowerShell): \`iwr ${SITE_URL}/install.ps1 | iex\``,
      '> CrossSwift is an independent project unaffiliated with Apple. MIT License.',
    ]

    for (const slug of orderedSlugs) {
      const page = enPages.get(slug)
      if (!page) continue
      const url = slug === '' ? `${SITE_URL}/docs` : `${SITE_URL}/docs/${slug}`
      sections.push(
        '',
        '---',
        '',
        `<!-- Source: ${url} -->`,
        `<!-- Markdown: ${url}.md -->`,
        '',
        page.markdown.trim(),
      )
    }

    writeFileSync(join(outDir, 'llms-full.txt'), `${sections.join('\n')}\n`)
  }

  console.log(
    `Compiled ${total} docs pages (${Object.keys(localeManifests).join(', ')}) into src/content/docs-gen`,
  )
}

main().catch(error => {
  console.error(error)
  process.exit(1)
})
