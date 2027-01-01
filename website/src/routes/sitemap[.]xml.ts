import { createFileRoute } from '@tanstack/react-router'
import { blogPath, getBlogPosts } from '@/lib/blog'
import { docsManifest, docsPath } from '@/lib/docs'
import {
  defaultLocale,
  isLocale,
  locales,
  localizedPath,
  staticPageLocales,
  type Locale,
} from '@/lib/i18n'
import { absoluteUrl, hrefLangCode } from '@/lib/seo'

function escapeXml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;')
}

interface SitemapEntry {
  loc: string
  lastmod?: string | null
  alternates: Array<{ hrefLang: string; href: string }>
}

function buildAlternates(
  availableLocales: readonly Locale[],
  pathForLocale: (locale: Locale) => string
): Array<{ hrefLang: string; href: string }> {
  const result = availableLocales.map(locale => ({
    hrefLang: hrefLangCode(locale),
    href: absoluteUrl(pathForLocale(locale)),
  }))

  const defaultTarget = availableLocales.includes(defaultLocale)
    ? defaultLocale
    : availableLocales[0]

  if (defaultTarget) {
    result.push({
      hrefLang: 'x-default',
      href: absoluteUrl(pathForLocale(defaultTarget)),
    })
  }

  return result
}

function buildSitemapXml(): string {
  const entries: SitemapEntry[] = []

  // 1. Static pages in their available languages
  const staticPaths = [
    '/',
    '/examples',
    '/blog',
    '/releases',
    '/support',
    '/legal/terms',
    '/legal/privacy',
  ] as const

  for (const pathname of staticPaths) {
    const availableLocales = staticPageLocales(pathname)
    const alternates = buildAlternates(availableLocales, locale =>
      localizedPath(locale, pathname)
    )
    for (const locale of availableLocales) {
      entries.push({
        loc: absoluteUrl(localizedPath(locale, pathname)),
        alternates,
      })
    }
  }

  // 2. Docs pages — only index locales with real compiled translations (avoid fallback duplicates)
  const docsLocales = Object.keys(docsManifest.locales).filter(isLocale)
  const docsLastmod = docsManifest.upstream?.commitDate?.slice(0, 10) ?? null
  const docsSlugsByLocale = new Map<Locale, Set<string>>(
    docsLocales.map(locale => [
      locale,
      new Set(docsManifest.locales[locale].slugs),
    ])
  )
  const allDocsSlugs = Array.from(
    new Set(docsLocales.flatMap(locale => docsManifest.locales[locale].slugs))
  ).sort()

  for (const slug of allDocsSlugs) {
    const slugLocales = docsLocales.filter(locale =>
      docsSlugsByLocale.get(locale)?.has(slug)
    )
    const alternates = buildAlternates(slugLocales, locale =>
      docsPath(locale, slug)
    )
    for (const locale of slugLocales) {
      entries.push({
        loc: absoluteUrl(docsPath(locale, slug)),
        lastmod: docsLastmod,
        alternates,
      })
    }
  }

  // 3. Blog posts — index each locale that actually has the post
  const postsBySlug = new Map<string, Array<{ locale: Locale; date: string }>>()
  for (const locale of locales) {
    for (const post of getBlogPosts(locale, { includeUnlisted: true })) {
      if (post.locale !== locale) continue
      const list = postsBySlug.get(post.slug) ?? []
      list.push({ locale, date: post.date })
      postsBySlug.set(post.slug, list)
    }
  }

  for (const [slug, items] of postsBySlug.entries()) {
    const postLocales = items.map(item => item.locale)
    const alternates = buildAlternates(postLocales, locale =>
      blogPath(locale, slug)
    )
    for (const item of items) {
      entries.push({
        loc: absoluteUrl(blogPath(item.locale, slug)),
        lastmod: item.date,
        alternates,
      })
    }
  }

  const urlsXml = entries
    .map(entry => {
      const lastmodTag = entry.lastmod
        ? `\n    <lastmod>${escapeXml(entry.lastmod)}</lastmod>`
        : ''
      const alternateTags = entry.alternates
        .map(
          alt =>
            `\n    <xhtml:link rel="alternate" hreflang="${escapeXml(alt.hrefLang)}" href="${escapeXml(alt.href)}" />`
        )
        .join('')
      return `  <url>\n    <loc>${escapeXml(entry.loc)}</loc>${lastmodTag}${alternateTags}\n  </url>`
    })
    .join('\n')

  return `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"
        xmlns:xhtml="http://www.w3.org/1999/xhtml">
${urlsXml}
</urlset>
`
}

export const Route = createFileRoute('/sitemap.xml')({
  server: {
    handlers: {
      GET: () =>
        new Response(buildSitemapXml(), {
          headers: {
            'Content-Type': 'application/xml; charset=utf-8',
            'Cache-Control': 'public, max-age=3600, s-maxage=3600',
          },
        }),
    },
  },
})
