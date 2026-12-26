#!/usr/bin/env node
/**
 * Compile website/content/blog/<locale>/*.md into JSON consumed by the blog
 * routes.
 *
 * Output (gitignored, regenerated before dev/build):
 *   src/content/blog-gen/manifest.json              per-locale post summaries
 *   src/content/blog-gen/posts/<locale>/<slug>.json full compiled post
 */
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import rehypeShiki from '@shikijs/rehype'
import { toString as hastToString } from 'hast-util-to-string'
import rehypeSlug from 'rehype-slug'
import rehypeStringify from 'rehype-stringify'
import remarkGfm from 'remark-gfm'
import remarkParse from 'remark-parse'
import remarkRehype from 'remark-rehype'
import { unified } from 'unified'
import { visit } from 'unist-util-visit'

const appDir = join(dirname(fileURLToPath(import.meta.url)), '..')
const blogDir = join(appDir, 'content/blog')
const outDir = join(appDir, 'src/content/blog-gen')

function stripQuotes(value) {
  const trimmed = value.trim()
  if (
    (trimmed.startsWith('"') && trimmed.endsWith('"')) ||
    (trimmed.startsWith("'") && trimmed.endsWith("'"))
  ) {
    return trimmed.slice(1, -1)
  }
  return trimmed
}

function parseFrontmatter(raw) {
  const match = /^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/.exec(raw)
  if (!match) {
    return { data: {}, content: raw }
  }

  const data = {}
  const lines = match[1].split(/\r?\n/)
  let currentListKey = null

  for (const line of lines) {
    if (!line.trim() || line.trim().startsWith('#')) continue

    const listItemMatch = /^\s*-\s+(.+)$/.exec(line)
    if (listItemMatch && currentListKey) {
      if (!Array.isArray(data[currentListKey])) data[currentListKey] = []
      data[currentListKey].push(stripQuotes(listItemMatch[1]))
      continue
    }

    currentListKey = null
    const kvMatch = /^([A-Za-z0-9_-]+):\s*(.*)$/.exec(line)
    if (!kvMatch) continue

    const [, key, rawVal] = kvMatch
    const val = rawVal.trim()

    if (val === '') {
      data[key] = []
      currentListKey = key
    } else if (val.startsWith('[') && val.endsWith(']')) {
      const inner = val.slice(1, -1).trim()
      data[key] = inner
        ? inner
            .split(',')
            .map(item => stripQuotes(item))
            .filter(Boolean)
        : []
    } else if (val === 'true' || val === 'false') {
      data[key] = val === 'true'
    } else {
      data[key] = stripQuotes(val)
    }
  }

  return { data, content: match[2] }
}

function estimateReadingTime(content) {
  const plain = content
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/`[^`]*`/g, ' ')
    .replace(/[#>*_[\]()-]/g, ' ')
  const cjkChars = (plain.match(/[\u4e00-\u9fff\u3040-\u30ff]/g) ?? []).length
  const latinWords = plain
    .replace(/[\u4e00-\u9fff\u3040-\u30ff]/g, ' ')
    .split(/\s+/)
    .filter(Boolean).length
  const minutes = Math.ceil(cjkChars / 400 + latinWords / 220)
  return Math.max(1, minutes)
}

function stripInlineMarkdown(text) {
  return text
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/\*\*([^*]+)\*\*/g, '$1')
    .replace(/\*([^*]+)\*/g, '$1')
    .replace(/\s+/g, ' ')
    .trim()
}

function extractFaqItems(content) {
  const faqHeadingPattern =
    /^##\s+(?:faq|frequently asked questions|常见问题)(?:\s*[（(]faq[）)])?\s*$/i
  const lines = content.split(/\r?\n/)
  const items = []
  let inFaq = false
  let currentQuestion = null
  let currentAnswer = []

  const flush = () => {
    if (currentQuestion) {
      const answer = stripInlineMarkdown(currentAnswer.join(' '))
      if (answer) {
        items.push({ question: stripInlineMarkdown(currentQuestion), answer })
      }
    }
    currentQuestion = null
    currentAnswer = []
  }

  for (const line of lines) {
    if (!inFaq) {
      if (faqHeadingPattern.test(line.trim())) {
        inFaq = true
      }
      continue
    }
    if (/^##\s+/.test(line)) {
      flush()
      break
    }
    const qMatch = /^###\s+(.+)$/.exec(line)
    if (qMatch) {
      flush()
      currentQuestion = qMatch[1].trim()
      continue
    }
    if (currentQuestion && line.trim()) {
      currentAnswer.push(line.trim())
    }
  }
  flush()
  return items
}

function rehypeCollectToc(toc) {
  return tree => {
    visit(tree, 'element', node => {
      if (node.tagName === 'h2' || node.tagName === 'h3') {
        const id = node.properties?.id
        const text = hastToString(node).trim()
        if (typeof id === 'string' && id && text) {
          toc.push({
            id,
            text,
            depth: node.tagName === 'h2' ? 2 : 3,
          })
        }
      }
    })
  }
}

async function compileMarkdown(content) {
  const toc = []
  const file = await unified()
    .use(remarkParse)
    .use(remarkGfm)
    .use(remarkRehype)
    .use(rehypeSlug)
    .use(rehypeCollectToc, toc)
    .use(rehypeShiki, {
      themes: {
        light: 'github-light',
        dark: 'github-dark',
      },
      defaultColor: 'light',
      fallbackLanguage: 'text',
    })
    .use(rehypeStringify)
    .process(content)

  return { html: String(file), toc }
}

async function main() {
  rmSync(outDir, { recursive: true, force: true })
  mkdirSync(join(outDir, 'posts'), { recursive: true })

  const manifest = { locales: {} }
  let totalPosts = 0

  if (existsSync(blogDir)) {
    const localeDirs = readdirSync(blogDir, { withFileTypes: true })
      .filter(entry => entry.isDirectory())
      .map(entry => entry.name)
      .sort()

    for (const locale of localeDirs) {
      const localeDir = join(blogDir, locale)
      const localeOutDir = join(outDir, 'posts', locale)
      mkdirSync(localeOutDir, { recursive: true })

      const files = readdirSync(localeDir)
        .filter(name => name.endsWith('.md'))
        .sort()

      const summaries = []

      for (const fileName of files) {
        const slug = fileName.replace(/\.md$/i, '')
        const raw = readFileSync(join(localeDir, fileName), 'utf8')
        const { data, content } = parseFrontmatter(raw)

        if (data.draft === true) continue

        const title =
          typeof data.title === 'string' && data.title.trim()
            ? data.title.trim()
            : slug
        const description =
          typeof data.description === 'string' ? data.description.trim() : ''
        const date =
          typeof data.date === 'string' && data.date.trim()
            ? data.date.trim()
            : '2026-01-01'
        const author =
          typeof data.author === 'string' && data.author.trim()
            ? data.author.trim()
            : 'CrossSwift Team'
        const tags = Array.isArray(data.tags)
          ? data.tags.map(String).filter(Boolean)
          : []
        const defaultOgPath = join(appDir, 'public/og/blog', `${slug}.png`)
        const image =
          typeof data.image === 'string' && data.image.trim()
            ? data.image.trim()
            : existsSync(defaultOgPath)
              ? `/og/blog/${slug}.png`
              : null
        const readingTime = estimateReadingTime(content)
        const faq = extractFaqItems(content)
        const { html, toc } = await compileMarkdown(content)

        const summary = {
          slug,
          locale,
          title,
          description,
          date,
          author,
          tags,
          image,
          unlisted: data.unlisted === true,
          readingTime,
          excerpt: typeof data.excerpt === 'string' ? data.excerpt.trim() : '',
          sections: toc
            .filter(item => item.depth === 2)
            .map(({ id, text }) => ({ id, text })),
        }

        writeFileSync(
          join(localeOutDir, `${slug}.json`),
          JSON.stringify({ ...summary, html, toc, faq }, null, 2),
        )

        summaries.push(summary)
        totalPosts += 1
      }

      summaries.sort((a, b) => b.date.localeCompare(a.date))
      manifest.locales[locale] = { posts: summaries }
    }
  }

  writeFileSync(
    join(outDir, 'manifest.json'),
    JSON.stringify(manifest, null, 2),
  )
  console.log(
    `Compiled ${totalPosts} blog posts (${Object.keys(manifest.locales).join(', ') || 'none'}) into src/content/blog-gen`,
  )
}

await main()
