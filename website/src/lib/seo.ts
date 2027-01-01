import {
  defaultLocale,
  localeTag,
  locales,
  localizedPath,
  type Locale,
} from '@/lib/i18n'

export const SITE_URL = 'https://crossswift.dev'
export const SITE_NAME = 'CrossSwift'
export const GA_MEASUREMENT_ID = 'G-45407HJ0X6'
export const GOOGLE_SITE_VERIFICATION =
  'ZBIjzaaizqj022KxI688E4MocQIp_QLbQB2XqH7Btu4'
export const BING_SITE_VERIFICATION = 'D59CEF9431DFC2DB081A230328832D5A'
export const GITHUB_REPO_URL = 'https://github.com/crossswift/crossswift'

const defaultOgImages: Record<Locale, string> = {
  en: `${SITE_URL}/og-default.png`,
  zh: `${SITE_URL}/og-default-zh.png`,
}

const hrefLangMap: Record<Locale, string> = {
  en: 'en',
  zh: 'zh-Hans',
}

export function hrefLangCode(locale: Locale): string {
  return hrefLangMap[locale]
}

export function ogLocaleCode(locale: Locale): string {
  return localeTag(locale).replace('-', '_')
}

export function absoluteUrl(pathname: string): string {
  if (/^https?:\/\//i.test(pathname)) return pathname
  const normalized = pathname.startsWith('/') ? pathname : `/${pathname}`
  return `${SITE_URL}${normalized}`
}

export function serializeJsonLd(data: unknown): string {
  return JSON.stringify(data).replace(/</g, '\\u003c')
}

export interface AlternateLink {
  rel: 'alternate'
  hrefLang: string
  href: string
}

export function buildAlternateLinks(
  pathname: string,
  availableLocales: readonly Locale[] = locales,
  pathForLocale?: (locale: Locale) => string
): AlternateLink[] {
  const resolvePath =
    pathForLocale ?? ((loc: Locale) => localizedPath(loc, pathname))

  const links: AlternateLink[] = availableLocales.map(item => ({
    rel: 'alternate',
    hrefLang: hrefLangCode(item),
    href: absoluteUrl(resolvePath(item)),
  }))

  const defaultTarget = availableLocales.includes(defaultLocale)
    ? defaultLocale
    : availableLocales[0]

  if (defaultTarget) {
    links.push({
      rel: 'alternate',
      hrefLang: 'x-default',
      href: absoluteUrl(resolvePath(defaultTarget)),
    })
  }

  return links
}

export interface ArticleMeta {
  publishedTime?: string
  modifiedTime?: string
  author?: string
  tags?: readonly string[]
}

export interface PageHeadOptions {
  title: string
  description: string
  locale: Locale
  pathname: string
  canonicalPath?: string
  availableLocales?: readonly Locale[]
  pathForLocale?: (locale: Locale) => string
  noindex?: boolean
  type?: 'website' | 'article'
  image?: string
  article?: ArticleMeta
  jsonLd?: Record<string, unknown> | Array<Record<string, unknown>>
  extraLinks?: Array<Record<string, string>>
  extraScripts?: Array<{ children: string; type?: string }>
}

export function buildPageHead(options: PageHeadOptions) {
  const {
    title,
    description,
    locale,
    pathname,
    canonicalPath,
    availableLocales = locales,
    pathForLocale,
    noindex = false,
    type = 'website',
    image = defaultOgImages[locale],
    article,
    jsonLd,
    extraLinks = [],
    extraScripts = [],
  } = options

  const canonicalUrl = absoluteUrl(
    canonicalPath ??
      (pathForLocale ? pathForLocale(locale) : localizedPath(locale, pathname))
  )
  const imageUrl = absoluteUrl(image)

  const meta: Array<Record<string, string>> = [
    { title },
    { name: 'description', content: description },
    { property: 'og:site_name', content: SITE_NAME },
    { property: 'og:type', content: type },
    { property: 'og:title', content: title },
    { property: 'og:description', content: description },
    { property: 'og:url', content: canonicalUrl },
    { property: 'og:locale', content: ogLocaleCode(locale) },
    { property: 'og:image', content: imageUrl },
    { property: 'og:image:width', content: '1200' },
    { property: 'og:image:height', content: '630' },
    { property: 'og:image:alt', content: title },
    { name: 'twitter:card', content: 'summary_large_image' },
    { name: 'twitter:title', content: title },
    { name: 'twitter:description', content: description },
    { name: 'twitter:image', content: imageUrl },
    { name: 'twitter:image:alt', content: title },
  ]

  if (noindex) {
    meta.push({ name: 'robots', content: 'noindex, follow' })
  }

  if (type === 'article' && article) {
    if (article.publishedTime) {
      meta.push({
        property: 'article:published_time',
        content: article.publishedTime,
      })
    }
    if (article.modifiedTime) {
      meta.push({
        property: 'article:modified_time',
        content: article.modifiedTime,
      })
    }
    if (article.author) {
      meta.push({ property: 'article:author', content: article.author })
    }
    for (const tag of article.tags ?? []) {
      meta.push({ property: 'article:tag', content: tag })
    }
  }

  const links = [
    { rel: 'canonical', href: canonicalUrl },
    ...buildAlternateLinks(pathname, availableLocales, pathForLocale),
    ...extraLinks,
  ]

  const jsonLdItems = jsonLd ? (Array.isArray(jsonLd) ? jsonLd : [jsonLd]) : []

  const scripts = [
    ...jsonLdItems.map(item => ({
      type: 'application/ld+json',
      children: serializeJsonLd(item),
    })),
    ...extraScripts,
  ]

  return {
    meta,
    links,
    ...(scripts.length > 0 ? { scripts } : {}),
  }
}

export function buildHomeJsonLd(options: {
  locale: Locale
  title: string
  description: string
  version: string
  faqs: ReadonlyArray<{ question: string; answer: string }>
}): Array<Record<string, unknown>> {
  const pageUrl = absoluteUrl(localizedPath(options.locale, '/'))
  const lang = localeTag(options.locale)

  return [
    {
      '@context': 'https://schema.org',
      '@type': 'Organization',
      name: SITE_NAME,
      url: SITE_URL,
      logo: `${SITE_URL}/favicon-48x48.png`,
      sameAs: [GITHUB_REPO_URL],
    },
    {
      '@context': 'https://schema.org',
      '@type': 'WebSite',
      name: SITE_NAME,
      url: pageUrl,
      inLanguage: lang,
      description: options.description,
    },
    {
      '@context': 'https://schema.org',
      '@type': 'SoftwareApplication',
      name: SITE_NAME,
      alternateName: ['CrossSwiftUI', 'CrossXcodeBuild', 'crossxcodebuild'],
      applicationCategory: 'DeveloperApplication',
      operatingSystem: 'macOS, Windows, Linux',
      programmingLanguage: 'Swift',
      softwareVersion: options.version,
      url: pageUrl,
      codeRepository: GITHUB_REPO_URL,
      downloadUrl: `${GITHUB_REPO_URL}/releases`,
      license: 'https://opensource.org/licenses/MIT',
      isAccessibleForFree: true,
      description: options.description,
      featureList: [
        'Build SwiftUI apps for Windows (WinUI 3), Linux (GTK 4), WebAssembly, Android (Jetpack Compose), and HarmonyOS (ArkUI)',
        'crossxcodebuild CLI reading existing .xcodeproj and .xcworkspace files',
        'SwiftCompose for native Android Material 3 UI in Swift',
        'SwiftArkUI for native HarmonyOS ArkUI screens in Swift',
        'CrossAppKit, programmatic CrossUIKit, CrossFoundation, and 49 Apple framework shims',
        'WebAssembly browser dev server with hot reload',
      ],
      sameAs: [GITHUB_REPO_URL],
      offers: {
        '@type': 'Offer',
        price: '0',
        priceCurrency: 'USD',
      },
    },
    {
      '@context': 'https://schema.org',
      '@type': 'FAQPage',
      inLanguage: lang,
      mainEntity: options.faqs.map(item => ({
        '@type': 'Question',
        name: item.question,
        acceptedAnswer: {
          '@type': 'Answer',
          text: item.answer,
        },
      })),
    },
  ]
}

export function buildBreadcrumbJsonLd(
  items: ReadonlyArray<{ name: string; pathname: string }>
): Record<string, unknown> {
  return {
    '@context': 'https://schema.org',
    '@type': 'BreadcrumbList',
    itemListElement: items.map((item, index) => ({
      '@type': 'ListItem',
      position: index + 1,
      name: item.name,
      item: absoluteUrl(item.pathname),
    })),
  }
}

export function buildDocsJsonLd(options: {
  locale: Locale
  title: string
  description: string
  pathname: string
  dateModified?: string | null
  homeLabel: string
  docsLabel: string
  isIndex: boolean
}): Array<Record<string, unknown>> {
  const breadcrumbs = [
    { name: options.homeLabel, pathname: localizedPath(options.locale, '/') },
    {
      name: options.docsLabel,
      pathname: localizedPath(options.locale, '/docs'),
    },
  ]
  if (!options.isIndex) {
    breadcrumbs.push({ name: options.title, pathname: options.pathname })
  }

  return [
    {
      '@context': 'https://schema.org',
      '@type': 'TechArticle',
      headline: options.title,
      description: options.description,
      url: absoluteUrl(options.pathname),
      inLanguage: localeTag(options.locale),
      ...(options.dateModified ? { dateModified: options.dateModified } : {}),
      publisher: {
        '@type': 'Organization',
        name: SITE_NAME,
        url: SITE_URL,
      },
    },
    buildBreadcrumbJsonLd(breadcrumbs),
  ]
}

export function buildBlogPostJsonLd(options: {
  locale: Locale
  title: string
  description: string
  pathname: string
  date: string
  author: string
  tags: readonly string[]
  image?: string
  faq?: ReadonlyArray<{ question: string; answer: string }>
  homeLabel: string
  blogLabel: string
}): Array<Record<string, unknown>> {
  const graphs: Array<Record<string, unknown>> = [
    {
      '@context': 'https://schema.org',
      '@type': 'BlogPosting',
      headline: options.title,
      description: options.description,
      url: absoluteUrl(options.pathname),
      datePublished: options.date,
      dateModified: options.date,
      inLanguage: localeTag(options.locale),
      image: absoluteUrl(options.image ?? defaultOgImages[options.locale]),
      keywords: options.tags.join(', '),
      author: {
        '@type': 'Person',
        name: options.author,
      },
      publisher: {
        '@type': 'Organization',
        name: SITE_NAME,
        url: SITE_URL,
        logo: {
          '@type': 'ImageObject',
          url: `${SITE_URL}/favicon-48x48.png`,
        },
      },
    },
    buildBreadcrumbJsonLd([
      { name: options.homeLabel, pathname: localizedPath(options.locale, '/') },
      {
        name: options.blogLabel,
        pathname: localizedPath(options.locale, '/blog'),
      },
      { name: options.title, pathname: options.pathname },
    ]),
  ]

  if (options.faq && options.faq.length > 0) {
    graphs.push({
      '@context': 'https://schema.org',
      '@type': 'FAQPage',
      inLanguage: localeTag(options.locale),
      mainEntity: options.faq.map(item => ({
        '@type': 'Question',
        name: item.question,
        acceptedAnswer: {
          '@type': 'Answer',
          text: item.answer,
        },
      })),
    })
  }

  return graphs
}
