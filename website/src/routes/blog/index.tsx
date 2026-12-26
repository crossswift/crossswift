import { createFileRoute } from '@tanstack/react-router'
import { getBlogPosts, validateBlogListSearch } from '@/lib/blog'
import { buildPageHead } from '@/lib/seo'
import { getBlogCopy } from './_components/blog-copy'
import { BlogListPage } from './_components/blog-list-page'

const copy = getBlogCopy('en')

export const Route = createFileRoute('/blog/')({
  validateSearch: validateBlogListSearch,
  head: () =>
    buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale: 'en',
      pathname: '/blog',
    }),
  component: BlogIndexRoutePage,
})

function BlogIndexRoutePage() {
  const { include_unlisted, tag, page } = Route.useSearch()
  const navigate = Route.useNavigate()

  return (
    <BlogListPage
      locale="en"
      posts={getBlogPosts('en', {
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
