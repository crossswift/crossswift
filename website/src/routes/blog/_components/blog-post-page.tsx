import { ArrowLeftIcon, CalendarIcon, ClockIcon, UserIcon } from 'lucide-react'
import { Container } from '@/components/container'
import { SiteFooter } from '@/components/site-footer'
import { SiteHeader } from '@/components/site-header'
import { Badge } from '@/components/ui/badge'
import { blogPath, type BlogPostData } from '@/lib/blog'
import { localeTag, type Locale } from '@/lib/i18n'
import { cn } from '@/lib/utils'
import { getBlogCopy } from './blog-copy'

function formatPostDate(value: string, locale: Locale) {
  return new Intl.DateTimeFormat(localeTag(locale), {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  }).format(new Date(`${value}T00:00:00Z`))
}

export function BlogPostPage({
  locale,
  post,
}: {
  locale: Locale
  post: BlogPostData
}) {
  const copy = getBlogCopy(locale)
  const hasToc = post.toc.length > 0

  return (
    <div className="relative min-h-svh overflow-x-clip bg-background">
      <SiteHeader locale={locale} pagePath={`/blog/${post.slug}`} />
      <div className="absolute inset-x-0 top-0 h-[28rem] bg-linear-to-b from-primary/10 via-background to-background" />

      <main className="relative pt-(--header-height)">
        <Container
          className={cn(
            'py-10 md:py-16',
            hasToc ? 'max-w-[52rem] lg:max-w-6xl' : 'max-w-[52rem]'
          )}
        >
          <a
            href={blogPath(locale)}
            className="inline-flex items-center gap-1.5 text-sm font-medium text-muted-foreground transition-colors hover:text-foreground"
          >
            <ArrowLeftIcon className="size-4" aria-hidden="true" />
            {copy.backToBlog}
          </a>

          <div
            className={cn(
              'mt-8',
              hasToc &&
                'grid gap-12 lg:grid-cols-[minmax(0,1fr)_15rem] lg:gap-14'
            )}
          >
            <div className="min-w-0">
              <header className="border-b pb-8">
                <div className="flex flex-wrap items-center gap-4 text-sm text-muted-foreground">
                  <time
                    dateTime={post.date}
                    className="inline-flex items-center gap-1.5"
                  >
                    <CalendarIcon className="size-4" aria-hidden="true" />
                    {formatPostDate(post.date, locale)}
                  </time>
                  <span className="inline-flex items-center gap-1.5">
                    <ClockIcon className="size-4" aria-hidden="true" />
                    {copy.minRead(post.readingTime)}
                  </span>
                  <span className="inline-flex items-center gap-1.5">
                    <UserIcon className="size-4" aria-hidden="true" />
                    {post.author}
                  </span>
                </div>
                <h1 className="mt-4 text-balance text-3xl leading-tight font-bold tracking-tight md:text-4xl lg:text-5xl lg:leading-[1.15]">
                  {post.title}
                </h1>
                {post.description && (
                  <p className="mt-4 text-pretty text-lg leading-8 text-muted-foreground">
                    {post.description}
                  </p>
                )}
                {post.tags.length > 0 && (
                  <div className="mt-5 flex flex-wrap items-center gap-1.5">
                    {post.tags.map(tag => (
                      <a
                        key={tag}
                        href={`${blogPath(locale)}?tag=${encodeURIComponent(tag)}`}
                        className="rounded-full focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
                      >
                        <Badge
                          variant="secondary"
                          className="rounded-full border-primary/20 bg-primary/[0.07] px-2.5 text-primary transition-colors hover:bg-primary/12"
                        >
                          {tag}
                        </Badge>
                      </a>
                    ))}
                  </div>
                )}
              </header>

              <article
                className="docs-prose blog-prose mt-8"
                // Compiled at build time from repository Markdown by scripts/build-blog.mjs.
                dangerouslySetInnerHTML={{ __html: post.html }}
              />

              <div className="mt-12 border-t pt-8">
                <a
                  href={blogPath(locale)}
                  className="inline-flex items-center gap-1.5 text-sm font-medium text-primary hover:underline underline-offset-4"
                >
                  <ArrowLeftIcon className="size-4" aria-hidden="true" />
                  {copy.backToBlog}
                </a>
              </div>
            </div>

            {hasToc && (
              <aside className="hidden lg:block">
                <nav
                  aria-label={copy.onThisPage}
                  className="sticky top-[calc(var(--header-height)+2rem)] max-h-[calc(100svh-var(--header-height)-4rem)] overflow-y-auto overscroll-contain"
                >
                  <p className="mb-4 text-xs font-semibold tracking-wide text-foreground uppercase">
                    {copy.onThisPage}
                  </p>
                  <ul className="flex flex-col gap-2.5 border-l pl-4 text-sm">
                    {post.toc.map(item => (
                      <li key={item.id}>
                        <a
                          href={`#${item.id}`}
                          className={cn(
                            'block leading-5 text-muted-foreground transition-colors hover:text-foreground',
                            item.depth === 3 && 'pl-3'
                          )}
                        >
                          {item.text}
                        </a>
                      </li>
                    ))}
                  </ul>
                </nav>
              </aside>
            )}
          </div>
        </Container>
      </main>

      <SiteFooter locale={locale} />
    </div>
  )
}
