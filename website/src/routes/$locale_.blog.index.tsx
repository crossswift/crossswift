import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { getBlogPosts, validateBlogListSearch } from '@/lib/blog'
import { isLocale, type Locale } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getBlogCopy } from './blog/_components/blog-copy'
import { BlogListPage } from './blog/_components/blog-list-page'

export const Route = createFileRoute('/$locale_/blog/')({
  validateSearch: validateBlogListSearch,
  beforeLoad: ({ params, search }) => {
    if (params.locale === 'en') throw redirect({ to: '/blog', search })
    if (!isLocale(params.locale)) throw notFound()
  },
  head: ({ params }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getBlogCopy(locale)
    return buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale,
      pathname: '/blog',
    })
  },
  component: LocalizedBlogIndexPage,
})

function LocalizedBlogIndexPage() {
  const { locale } = Route.useParams()
  const { include_unlisted, tag, page } = Route.useSearch()
  const navigate = Route.useNavigate()
  const activeLocale = locale as Locale

  return (
    <BlogListPage
      locale={activeLocale}
      posts={getBlogPosts(activeLocale, {
        includeUnlisted: Boolean(include_unlisted),
      })}
      selectedTag={tag ?? null}
      currentPage={page ?? 1}
      onSelectTag={nextTag => {
        void navigate({
          search: prev => ({
            ...prev,
            tag: nextTag ?? undefined,
            page: undefined,
          }),
          resetScroll: false,
        })
      }}
      onPageChange={nextPage => {
        void navigate({
          search: prev => ({
            ...prev,
            page: nextPage > 1 ? nextPage : undefined,
          }),
          resetScroll: false,
        })
      }}
    />
  )
}
