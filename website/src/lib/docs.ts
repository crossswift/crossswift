import { notFound } from '@tanstack/react-router'
import manifest from '@/content/docs-gen/manifest.json'
import { docsSearchTitle } from '@/lib/docs-titles'
import { getMessages, isLocale, localizedPath, type Locale } from '@/lib/i18n'
import { absoluteUrl, buildDocsJsonLd, buildPageHead } from '@/lib/seo'

export interface DocsTocItem {
  id: string
  text: string
  depth: 2 | 3
}

export interface DocsPageData {
  slug: string
  /** Language the content was compiled from (may differ from the UI locale). */
  locale: string
  title: string
  description: string
  markdown: string
  html: string
  toc: DocsTocItem[]
  sourcePath: string
}

export interface DocsNavChild {
  slug: string
  title: string
}

export type DocsNavItem =
  | { type: 'page'; slug: string; title: string }
  | {
      type: 'group'
      slug: string
      title: string
      hasIndex: boolean
      children: DocsNavChild[]
    }

interface DocsLocaleManifest {
  indexTitle: string
  nav: DocsNavItem[]
  slugs: string[]
  descriptions?: Record<string, string>
}

interface DocsManifest {
  upstream: {
    repo: string
    ref: string
    commit: string
    commitDate: string | null
    syncedAt: string
  } | null
  locales: Record<string, DocsLocaleManifest>
}

export const docsManifest = manifest as unknown as DocsManifest

const pageModules = import.meta.glob('../content/docs-gen/pages/*/*.json', {
  import: 'default',
}) as Record<string, () => Promise<DocsPageData>>

export function docsContentLocale(locale: Locale): string {
  return locale in docsManifest.locales ? locale : 'en'
}

export function getDocsNav(locale: Locale): DocsNavItem[] {
  return docsManifest.locales[docsContentLocale(locale)].nav
}

export function normalizeDocsSlug(splat: string | undefined) {
  return (splat ?? '').replace(/^\/+|\/+$/g, '')
}

export async function loadDocsPage(
  locale: Locale,
  slug: string
): Promise<DocsPageData> {
  const file = slug === '' ? 'index' : slug.replaceAll('/', '__')
  const contentLocale = docsContentLocale(locale)
  const loader =
    pageModules[`../content/docs-gen/pages/${contentLocale}/${file}.json`] ??
    pageModules[`../content/docs-gen/pages/en/${file}.json`]
  if (!loader) throw notFound()
  return loader()
}

export function docsPath(locale: Locale, slug: string) {
  return localizedPath(locale, slug === '' ? '/docs' : `/docs/${slug}`)
}

export function docsMarkdownPath(locale: Locale, slug: string) {
  return localizedPath(locale, slug === '' ? '/docs.md' : `/docs/${slug}.md`)
}

export function getDocDescription(locale: Locale, slug: string): string {
  return (
    docsManifest.locales[docsContentLocale(locale)]?.descriptions?.[slug] ?? ''
  )
}

export function prefersMarkdown(request: Request): boolean {
  const accept = request.headers.get('accept') ?? ''
  return accept.includes('text/markdown')
}

export async function serveDocMarkdown(
  locale: Locale,
  rawSlug: string
): Promise<Response> {
  const normalized = normalizeDocsSlug(rawSlug)
    .replace(/\.md$/i, '')
    .replace(/^index$/i, '')
  const file = normalized === '' ? 'index' : normalized.replaceAll('/', '__')
  const contentLocale = docsContentLocale(locale)
  const loader =
    pageModules[`../content/docs-gen/pages/${contentLocale}/${file}.json`] ??
    pageModules[`../content/docs-gen/pages/en/${file}.json`]

  if (!loader) {
    return new Response('Not Found', {
      status: 404,
      headers: { 'Content-Type': 'text/plain; charset=utf-8' },
    })
  }

  const page = await loader()
  const canonicalLocale: Locale = isLocale(page.locale) ? page.locale : 'en'
  const canonicalUrl = absoluteUrl(docsPath(canonicalLocale, page.slug))
  const body = `<!-- Source: ${canonicalUrl} -->\n\n${page.markdown.trim()}\n`

  return new Response(body, {
    headers: {
      'Content-Type': 'text/markdown; charset=utf-8',
      'Cache-Control': 'public, max-age=3600, s-maxage=3600',
      Vary: 'Accept',
      Link: `<${canonicalUrl}>; rel="canonical"`,
    },
  })
}

export function docsSourceUrl(page: DocsPageData) {
  const repo = docsManifest.upstream?.repo ?? 'crossswift/crossswift'
  const ref = docsManifest.upstream?.ref ?? 'main'
  return `https://github.com/${repo}/blob/${ref}/${page.sourcePath}`
}

export function getDocsPrevNext(
  locale: Locale,
  activeSlug: string
): {
  prev: { slug: string; title: string } | null
  next: { slug: string; title: string } | null
} {
  const flat: Array<{ slug: string; title: string }> = [
    {
      slug: '',
      title: docsManifest.locales[docsContentLocale(locale)].indexTitle,
    },
  ]
  for (const item of getDocsNav(locale)) {
    if (item.type === 'page') {
      flat.push({ slug: item.slug, title: item.title })
    } else {
      if (item.hasIndex) {
        flat.push({ slug: item.slug, title: item.title })
      }
      for (const child of item.children) {
        flat.push({ slug: child.slug, title: child.title })
      }
    }
  }

  const index = flat.findIndex(item => item.slug === activeSlug)
  if (index === -1) return { prev: null, next: null }
  return {
    prev: index > 0 ? flat[index - 1] : null,
    next: index < flat.length - 1 ? flat[index + 1] : null,
  }
}

export function docsAvailableLocales(slug: string): Locale[] {
  return Object.keys(docsManifest.locales)
    .filter(isLocale)
    .filter(loc => docsManifest.locales[loc].slugs.includes(slug))
}

export function docsHead(locale: Locale, slug: string, page?: DocsPageData) {
  if (!page) return {}

  const availableLocales = docsAvailableLocales(slug)
  const isFallback = page.locale !== locale
  const canonicalLocale: Locale =
    isFallback && isLocale(page.locale) ? page.locale : locale
  const siteCopy = getMessages(locale)
  const pathname = docsPath(canonicalLocale, slug)
  const dateModified = docsManifest.upstream?.commitDate ?? undefined

  return buildPageHead({
    title: `${docsSearchTitle(page.slug, page.locale, page.title)} — CrossSwift`,
    description: page.description || siteCopy.metadata.description,
    locale,
    pathname: slug === '' ? '/docs' : `/docs/${slug}`,
    canonicalPath: pathname,
    availableLocales: availableLocales.length > 0 ? availableLocales : ['en'],
    pathForLocale: item => docsPath(item, slug),
    noindex: isFallback,
    type: 'article',
    article: { modifiedTime: dateModified },
    extraLinks: [
      {
        rel: 'alternate',
        type: 'text/markdown',
        href: absoluteUrl(docsMarkdownPath(canonicalLocale, slug)),
      },
    ],
    jsonLd: buildDocsJsonLd({
      locale: canonicalLocale,
      title: page.title,
      description: page.description || siteCopy.metadata.description,
      pathname,
      dateModified,
      homeLabel: siteCopy.header.home,
      docsLabel: siteCopy.header.docs,
      isIndex: slug === '',
    }),
  })
}
