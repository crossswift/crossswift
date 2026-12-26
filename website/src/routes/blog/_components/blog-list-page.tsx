import {
  ChevronLeftIcon,
  ChevronRightIcon,
  GithubIcon,
  RssIcon,
  XIcon,
} from 'lucide-react'
import { useMemo } from 'react'
import { BrandIcon } from '@/components/brand-icon'
import { Container } from '@/components/container'
import { SiteFooter } from '@/components/site-footer'
import { SiteHeader } from '@/components/site-header'
import { Avatar, AvatarFallback } from '@/components/ui/avatar'
import { Button } from '@/components/ui/button'
import { blogPath, type BlogPostSummary } from '@/lib/blog'
import { docsUrl, localeTag, type Locale } from '@/lib/i18n'
import { GITHUB_REPO_URL } from '@/lib/seo'
import { cn } from '@/lib/utils'
import { getBlogCopy } from './blog-copy'

const POSTS_PER_PAGE = 7

const communityLinks = [
  {
    label: 'GitHub',
    href: GITHUB_REPO_URL,
    icon: GithubIcon,
    external: true,
  },
  {
    label: 'RSS',
    href: '/rss.xml',
    icon: RssIcon,
    external: false,
  },
] as const

function formatPostDate(value: string, locale: Locale) {
  return new Intl.DateTimeFormat(localeTag(locale), {
    weekday: 'short',
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    timeZone: 'UTC',
  }).format(new Date(`${value}T00:00:00Z`))
}

function getAuthorInitials(author: string) {
  const parts = author.trim().split(/\s+/).filter(Boolean)
  if (parts.length === 0) return 'CS'
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase()
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase()
}

function getPaginationItems(
  currentPage: number,
  totalPages: number
): (number | 'ellipsis')[] {
  if (totalPages <= 7) {
    return Array.from({ length: totalPages }, (_, index) => index + 1)
  }

  const items: (number | 'ellipsis')[] = [1]
  const start = Math.max(2, currentPage - 1)
  const end = Math.min(totalPages - 1, currentPage + 1)

  if (start > 2) items.push('ellipsis')
  for (let page = start; page <= end; page += 1) {
    items.push(page)
  }
  if (end < totalPages - 1) items.push('ellipsis')
  items.push(totalPages)

  return items
}

function AuthorMeta({
  author,
  date,
  locale,
  minReadLabel,
}: {
  author: string
  date: string
  locale: Locale
  minReadLabel: string
}) {
  const isCrossSwiftTeam = author.toLowerCase().includes('crossswift')

  return (
    <div className="flex flex-col gap-2">
      <Avatar className="size-8 border bg-background">
        <AvatarFallback className="bg-primary/[0.08] text-xs font-semibold text-primary">
          {isCrossSwiftTeam ? (
            <BrandIcon className="size-4" />
          ) : (
            getAuthorInitials(author)
          )}
        </AvatarFallback>
      </Avatar>
      <div className="flex flex-col gap-0.5">
        <span className="text-sm leading-tight font-semibold text-foreground">
          {author}
        </span>
        <div className="flex flex-wrap items-center gap-x-1.5 text-xs text-muted-foreground">
          <time dateTime={date}>{formatPostDate(date, locale)}</time>
          <span aria-hidden="true">&middot;</span>
          <span>{minReadLabel}</span>
        </div>
      </div>
    </div>
  )
}

function PostTagPills({
  tags,
  selectedTag,
  onSelectTag,
}: {
  tags: string[]
  selectedTag: string | null
  onSelectTag: (tag: string) => void
}) {
  if (tags.length === 0) return null

  return (
    <div className="flex flex-wrap items-center gap-1.5">
      {tags.map(tag => {
        const isSelected = selectedTag === tag
        return (
          <button
            key={tag}
            type="button"
            aria-pressed={isSelected}
            onClick={() => onSelectTag(tag)}
            className={cn(
              'inline-flex cursor-pointer items-center rounded-full border px-2.5 py-0.5 text-xs font-medium transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring',
              isSelected
                ? 'border-primary/40 bg-primary text-primary-foreground'
                : 'border-primary/20 bg-primary/[0.07] text-primary hover:border-primary/35 hover:bg-primary/12'
            )}
          >
            {tag}
          </button>
        )
      })}
    </div>
  )
}

export function BlogListPage({
  locale,
  posts,
  selectedTag = null,
  currentPage = 1,
  onSelectTag,
  onPageChange,
}: {
  locale: Locale
  posts: BlogPostSummary[]
  selectedTag?: string | null
  currentPage?: number
  onSelectTag: (tag: string | null) => void
  onPageChange: (page: number) => void
}) {
  const copy = getBlogCopy(locale)

  const tags = useMemo(() => {
    const counts = new Map<string, number>()
    for (const post of posts) {
      for (const tag of post.tags) {
        counts.set(tag, (counts.get(tag) ?? 0) + 1)
      }
    }
    return Array.from(counts.entries())
      .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
      .map(([tag]) => tag)
  }, [posts])

  const activeTag =
    selectedTag && tags.includes(selectedTag) ? selectedTag : null
  const featuredPosts = useMemo(() => posts.slice(0, 2), [posts])

  const listPosts = useMemo(() => {
    if (activeTag) {
      return posts.filter(post => post.tags.includes(activeTag))
    }
    if (posts.length > 2) {
      return posts.slice(2)
    }
    return posts
  }, [posts, activeTag])

  const totalPages = Math.max(1, Math.ceil(listPosts.length / POSTS_PER_PAGE))
  const safePage = Math.min(Math.max(1, currentPage), totalPages)
  const paginatedPosts = useMemo(() => {
    const start = (safePage - 1) * POSTS_PER_PAGE
    return listPosts.slice(start, start + POSTS_PER_PAGE)
  }, [listPosts, safePage])

  const paginationItems = useMemo(
    () => getPaginationItems(safePage, totalPages),
    [safePage, totalPages]
  )

  const handleTagToggle = (tag: string) => {
    const nextTag = activeTag === tag ? null : tag
    onSelectTag(nextTag)
    if (typeof document !== 'undefined') {
      const target = document.getElementById('posts')
      if (target && nextTag) {
        target.scrollIntoView({ behavior: 'smooth', block: 'start' })
      }
    }
  }

  const handlePageChange = (page: number) => {
    onPageChange(page)
    if (typeof document !== 'undefined') {
      document
        .getElementById('posts')
        ?.scrollIntoView({ behavior: 'smooth', block: 'start' })
    }
  }

  return (
    <div className="relative min-h-svh overflow-x-clip bg-background">
      <SiteHeader locale={locale} pagePath="/blog" />

      <main className="relative pt-(--header-height)">
        {/* Hero & Featured Stories */}
        <section className="relative -mt-(--header-height) overflow-hidden border-b border-border/60 bg-linear-to-b from-primary/[0.09] via-primary/[0.03] to-background pt-[calc(var(--header-height)+2.5rem)] pb-12 md:pt-[calc(var(--header-height)+3.5rem)] md:pb-16">
          <Container className="max-w-6xl">
            <div className="mx-auto max-w-2xl text-center">
              <p className="text-sm font-semibold tracking-tight text-primary">
                {copy.eyebrow}
              </p>
              <h1 className="mt-3 text-balance text-3xl leading-[1.15] font-bold tracking-tight text-foreground sm:text-4xl md:text-[2.75rem]">
                {copy.heroPrefix}
                <span className="text-primary">{copy.heroHighlight}</span>
                {copy.heroSuffix}
              </h1>
            </div>

            {featuredPosts.length > 0 && (
              <div
                className={cn(
                  'mt-10 grid grid-cols-1 gap-5 md:mt-12',
                  featuredPosts.length > 1
                    ? 'md:grid-cols-2'
                    : 'mx-auto max-w-xl'
                )}
              >
                {featuredPosts.map(post => (
                  <article
                    key={post.slug}
                    className="blog-card group flex flex-col justify-between gap-5 rounded-xl border bg-card p-6 shadow-xs transition-[border-color,box-shadow] duration-200 hover:border-primary/40 hover:shadow-md"
                  >
                    <div className="flex flex-col gap-3">
                      <PostTagPills
                        tags={post.tags}
                        selectedTag={activeTag}
                        onSelectTag={handleTagToggle}
                      />
                      <h2 className="text-xl leading-snug font-bold tracking-tight text-foreground transition-colors group-hover:text-primary">
                        <a
                          href={blogPath(locale, post.slug)}
                          className="blog-card-link"
                        >
                          {post.title}
                        </a>
                      </h2>
                      {(post.description || post.excerpt) && (
                        <p className="line-clamp-3 text-sm leading-6 text-muted-foreground">
                          {post.description || post.excerpt}
                        </p>
                      )}
                    </div>

                    <div className="mt-auto flex items-end justify-between gap-4 pt-2">
                      <AuthorMeta
                        author={post.author}
                        date={post.date}
                        locale={locale}
                        minReadLabel={copy.minRead(post.readingTime)}
                      />
                      <span
                        aria-hidden="true"
                        className="inline-flex shrink-0 items-center gap-1 text-sm font-semibold text-primary"
                      >
                        <span>{copy.readMore}</span>
                        <ChevronRightIcon className="size-4 transition-transform group-hover:translate-x-0.5" />
                      </span>
                    </div>
                  </article>
                ))}
              </div>
            )}
          </Container>
        </section>

        {/* Main Posts Feed + Sticky Sidebar */}
        <section
          id="posts"
          className="scroll-mt-[calc(var(--header-height)+1rem)] py-12 md:py-16"
        >
          <Container className="max-w-6xl">
            <div className="grid grid-cols-1 items-start gap-10 lg:grid-cols-[minmax(0,1fr)_20rem] lg:gap-12">
              {/* Left Column: Posts List */}
              <div className="min-w-0">
                <div className="flex flex-wrap items-baseline justify-between gap-3">
                  <h2 className="text-2xl font-bold tracking-tight text-foreground">
                    {activeTag ? (
                      <>
                        {copy.taggedHeadingBefore}
                        <span className="text-primary">
                          &ldquo;{activeTag}&rdquo;
                        </span>
                        {copy.taggedHeadingAfter}
                      </>
                    ) : (
                      copy.postsHeading
                    )}
                  </h2>
                  {activeTag && (
                    <button
                      type="button"
                      onClick={() => onSelectTag(null)}
                      className="inline-flex cursor-pointer items-center gap-1 text-xs font-medium text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
                    >
                      <XIcon className="size-3.5" aria-hidden="true" />
                      {copy.clearFilter}
                    </button>
                  )}
                </div>

                <p className="sr-only" aria-live="polite">
                  {copy.postsCount(listPosts.length)}
                </p>

                {paginatedPosts.length === 0 ? (
                  <div className="mt-6 flex flex-col items-start gap-3 rounded-xl border bg-card p-6">
                    <h3 className="text-lg font-semibold text-foreground">
                      {copy.emptyTitle}
                    </h3>
                    <p className="text-sm leading-6 text-muted-foreground">
                      {copy.emptyDescription}
                    </p>
                    {activeTag && (
                      <Button
                        type="button"
                        variant="outline"
                        size="sm"
                        className="mt-1 cursor-pointer"
                        onClick={() => onSelectTag(null)}
                      >
                        {copy.clearFilter}
                      </Button>
                    )}
                  </div>
                ) : (
                  <ul className="mt-2 divide-y divide-border">
                    {paginatedPosts.map(post => (
                      <li key={post.slug}>
                        <article className="blog-card group flex flex-col gap-3.5 rounded-lg py-7 first:pt-5">
                          <PostTagPills
                            tags={post.tags}
                            selectedTag={activeTag}
                            onSelectTag={handleTagToggle}
                          />

                          <h3 className="text-xl leading-snug font-bold tracking-tight text-foreground transition-colors group-hover:text-primary">
                            <a
                              href={blogPath(locale, post.slug)}
                              className="blog-card-link"
                            >
                              {post.title}
                            </a>
                          </h3>

                          {(post.description || post.excerpt) && (
                            <p className="text-sm leading-6 text-muted-foreground sm:text-[0.9375rem]">
                              {post.description || post.excerpt}
                            </p>
                          )}

                          <div className="flex items-end justify-between gap-4 pt-1">
                            <AuthorMeta
                              author={post.author}
                              date={post.date}
                              locale={locale}
                              minReadLabel={copy.minRead(post.readingTime)}
                            />
                            <span
                              aria-hidden="true"
                              className="inline-flex shrink-0 items-center gap-1 text-sm font-semibold text-primary"
                            >
                              <span>{copy.readMore}</span>
                              <ChevronRightIcon className="size-4 transition-transform group-hover:translate-x-0.5" />
                            </span>
                          </div>
                        </article>
                      </li>
                    ))}
                  </ul>
                )}

                {totalPages > 1 && (
                  <nav
                    aria-label={copy.paginationLabel}
                    className="mt-8 flex flex-wrap items-center gap-1.5 border-t pt-6"
                  >
                    <button
                      type="button"
                      disabled={safePage <= 1}
                      aria-label={copy.previousPage}
                      onClick={() => handlePageChange(safePage - 1)}
                      className="inline-flex size-9 cursor-pointer items-center justify-center rounded-lg border border-border bg-background text-sm text-foreground transition-colors hover:bg-accent disabled:pointer-events-none disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
                    >
                      <ChevronLeftIcon className="size-4" aria-hidden="true" />
                    </button>

                    {paginationItems.map((item, index) =>
                      item === 'ellipsis' ? (
                        <span
                          key={`ellipsis-${index}`}
                          aria-hidden="true"
                          className="inline-flex size-9 items-center justify-center text-sm text-muted-foreground"
                        >
                          &hellip;
                        </span>
                      ) : (
                        <button
                          key={item}
                          type="button"
                          aria-current={item === safePage ? 'page' : undefined}
                          onClick={() => handlePageChange(item)}
                          className={cn(
                            'inline-flex size-9 cursor-pointer items-center justify-center rounded-lg border text-sm font-medium transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring',
                            item === safePage
                              ? 'border-primary/40 bg-primary/10 font-semibold text-primary'
                              : 'border-border bg-background text-foreground hover:bg-accent'
                          )}
                        >
                          {item}
                        </button>
                      )
                    )}

                    <button
                      type="button"
                      disabled={safePage >= totalPages}
                      aria-label={copy.nextPage}
                      onClick={() => handlePageChange(safePage + 1)}
                      className="inline-flex size-9 cursor-pointer items-center justify-center rounded-lg border border-border bg-background text-sm text-foreground transition-colors hover:bg-accent disabled:pointer-events-none disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
                    >
                      <ChevronRightIcon className="size-4" aria-hidden="true" />
                    </button>
                  </nav>
                )}
              </div>

              {/* Right Column: Sticky Sidebar */}
              <aside className="flex flex-col gap-5 lg:sticky lg:top-[calc(var(--header-height)+1.5rem)]">
                {tags.length > 0 && (
                  <search
                    aria-label={copy.filterByTag}
                    className="rounded-xl border bg-card p-5"
                  >
                    <h2 className="text-sm font-semibold text-foreground">
                      {copy.filterByTag}
                    </h2>
                    <div className="blog-tag-cloud mt-3.5 flex max-h-60 flex-wrap gap-2 overflow-y-auto overscroll-contain p-0.5">
                      {tags.map(tag => {
                        const isSelected = activeTag === tag
                        return (
                          <button
                            key={tag}
                            type="button"
                            aria-pressed={isSelected}
                            onClick={() => handleTagToggle(tag)}
                            className={cn(
                              'inline-flex min-h-7 cursor-pointer items-center gap-1 rounded-full border px-3 py-1 text-xs font-medium transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring',
                              isSelected
                                ? 'border-primary/35 bg-primary/10 font-semibold text-primary hover:bg-primary/15'
                                : 'border-border bg-background text-foreground/80 hover:border-primary/40 hover:bg-accent hover:text-foreground'
                            )}
                          >
                            <span>{tag}</span>
                            {isSelected && (
                              <XIcon
                                className="size-3 shrink-0"
                                aria-hidden="true"
                              />
                            )}
                          </button>
                        )
                      })}
                    </div>
                  </search>
                )}

                <div className="rounded-xl border bg-card p-5">
                  <h2 className="text-sm font-semibold text-foreground">
                    {copy.followTitle}
                  </h2>
                  <p className="mt-2 text-sm leading-6 text-muted-foreground">
                    {copy.followDescription}
                  </p>
                  <div className="mt-4 flex flex-wrap items-center gap-x-4 gap-y-2.5">
                    {communityLinks.map(link => (
                      <a
                        key={link.label}
                        href={link.href}
                        target={link.external ? '_blank' : undefined}
                        rel={link.external ? 'noreferrer' : undefined}
                        className="inline-flex items-center gap-1.5 text-sm font-medium text-primary underline-offset-4 transition-colors hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
                      >
                        <link.icon className="size-4" aria-hidden="true" />
                        <span>{link.label}</span>
                      </a>
                    ))}
                  </div>
                </div>
              </aside>
            </div>
          </Container>
        </section>

        {/* Pre-Footer CTA Band */}
        <section className="border-t bg-linear-to-b from-background via-primary/[0.04] to-primary/[0.09] py-16 md:py-20">
          <Container className="max-w-3xl text-center">
            <p className="text-sm font-semibold tracking-tight text-primary">
              {copy.ctaEyebrow}
            </p>
            <h2 className="mt-3 text-balance text-3xl font-bold tracking-tight text-foreground sm:text-4xl">
              {copy.ctaPrefix}
              <span className="text-primary">{copy.ctaHighlight}</span>
              {copy.ctaSuffix}
            </h2>
            <p className="mx-auto mt-4 max-w-xl text-pretty text-base leading-7 text-muted-foreground">
              {copy.ctaDescription}
            </p>
            <div className="mt-7 flex justify-center">
              <Button asChild size="lg" className="cursor-pointer">
                <a href={docsUrl(locale, true)}>
                  {copy.ctaAction}
                  <ChevronRightIcon data-icon="inline-end" aria-hidden="true" />
                </a>
              </Button>
            </div>
          </Container>
        </section>
      </main>

      <SiteFooter locale={locale} />
    </div>
  )
}
