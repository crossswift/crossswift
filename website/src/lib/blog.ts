import { notFound } from '@tanstack/react-router'
import manifest from '@/content/blog-gen/manifest.json'
import { getMessages, isLocale, localizedPath, type Locale } from '@/lib/i18n'
import { buildBlogPostJsonLd, buildPageHead } from '@/lib/seo'

export interface BlogTocItem {
  id: string
  text: string
  depth: 2 | 3
}

export interface BlogPostSummary {
  slug: string
  locale: string
  title: string
  description: string
  date: string
  author: string
  tags: string[]
  image: string | null
  unlisted?: boolean
  readingTime: number
  excerpt: string
  sections: Pick<BlogTocItem, 'id' | 'text'>[]
}

export interface BlogFaqItem {
  question: string
  answer: string
}

export interface BlogPostData extends BlogPostSummary {
  html: string
  toc: BlogTocItem[]
  faq?: BlogFaqItem[]
}

interface BlogLocaleManifest {
  posts: BlogPostSummary[]
}

interface BlogManifest {
  locales: Record<string, BlogLocaleManifest>
}

const blogManifest = manifest as unknown as BlogManifest

const postModules = import.meta.glob('../content/blog-gen/posts/*/*.json', {
  import: 'default',
}) as Record<string, () => Promise<BlogPostData>>

export function blogContentLocale(locale: Locale): string {
  return locale in blogManifest.locales ? locale : 'en'
}

export interface BlogListSearch {
  include_unlisted?: boolean
  tag?: string
  page?: number
}

export function validateBlogListSearch(
  search: Record<string, unknown>
): BlogListSearch {
  const result: BlogListSearch = {}
  const raw = search.include_unlisted
  if (raw === true || raw === 1 || raw === '1' || raw === 'true') {
    result.include_unlisted = true
  }

  const rawTag = search.tag ?? search.tags
  if (typeof rawTag === 'string' && rawTag.trim()) {
    result.tag = rawTag.trim()
  }

  const rawPage = Number(search.page)
  if (Number.isInteger(rawPage) && rawPage > 1) {
    result.page = rawPage
  }

  return result
}

export function getBlogPosts(
  locale: Locale,
  options?: { includeUnlisted?: boolean }
): BlogPostSummary[] {
  const posts = blogManifest.locales[blogContentLocale(locale)]?.posts ?? []
  if (options?.includeUnlisted) return posts
  return posts.filter(post => !post.unlisted)
}

const DOC_RELATED_GUIDES: Record<string, readonly string[]> = {
  building: ['xcodebuild-for-every-platform', 'introducing-crossswift'],
  swiftcompose: ['swiftcompose-and-swiftarkui'],
  swiftarkui: ['swiftcompose-and-swiftarkui'],
  android: ['swiftcompose-and-swiftarkui'],
}

export function getRelatedGuides(
  docSlug: string,
  locale: Locale
): BlogPostSummary[] {
  const slugs = DOC_RELATED_GUIDES[docSlug]
  if (!slugs || slugs.length === 0) return []
  const bySlug = new Map(
    getBlogPosts(locale, { includeUnlisted: true }).map(post => [
      post.slug,
      post,
    ])
  )
  return slugs
    .map(slug => bySlug.get(slug))
    .filter((post): post is BlogPostSummary => Boolean(post))
}

export async function loadBlogPost(
  locale: Locale,
  slug: string
): Promise<BlogPostData> {
  const normalized = slug.replace(/^\/+|\/+$/g, '')
  const contentLocale = blogContentLocale(locale)
  const loader =
    postModules[
      `../content/blog-gen/posts/${contentLocale}/${normalized}.json`
    ] ?? postModules[`../content/blog-gen/posts/en/${normalized}.json`]
  if (!loader) throw notFound()
  return loader()
}

export function blogPath(locale: Locale, slug?: string) {
  return localizedPath(locale, slug ? `/blog/${slug}` : '/blog')
}

export function blogPostAvailableLocales(slug: string): Locale[] {
  return Object.keys(blogManifest.locales)
    .filter(isLocale)
    .filter(loc =>
      blogManifest.locales[loc].posts.some(post => post.slug === slug)
    )
}

export function blogPostHead(
  locale: Locale,
  slug: string,
  post?: BlogPostData
) {
  if (!post) return {}

  const availableLocales = blogPostAvailableLocales(slug)
  const isFallback = post.locale !== locale
  const canonicalLocale: Locale =
    isFallback && isLocale(post.locale) ? post.locale : locale
  const siteCopy = getMessages(locale)
  const pathname = blogPath(canonicalLocale, slug)
  const postImage = post.image || undefined

  return buildPageHead({
    title: `${post.title} — CrossSwift`,
    description: post.description || siteCopy.metadata.description,
    locale,
    pathname: `/blog/${slug}`,
    canonicalPath: pathname,
    availableLocales: availableLocales.length > 0 ? availableLocales : ['en'],
    pathForLocale: item => blogPath(item, slug),
    noindex: isFallback,
    type: 'article',
    image: postImage,
    article: {
      publishedTime: post.date,
      modifiedTime: post.date,
      author: post.author,
      tags: post.tags,
    },
    jsonLd: buildBlogPostJsonLd({
      locale: canonicalLocale,
      title: post.title,
      description: post.description || siteCopy.metadata.description,
      pathname,
      date: post.date,
      author: post.author,
      tags: post.tags,
      image: postImage,
      faq: post.faq,
      homeLabel: siteCopy.header.home,
      blogLabel: siteCopy.header.blog,
    }),
  })
}
