import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { blogPostHead, loadBlogPost } from '@/lib/blog'
import { isLocale, type Locale } from '@/lib/i18n'
import { BlogPostPage } from './blog/_components/blog-post-page'

export const Route = createFileRoute('/$locale_/blog/$slug')({
  beforeLoad: ({ params }) => {
    if (params.locale === 'en') {
      throw redirect({ to: '/blog/$slug', params: { slug: params.slug } })
    }
    if (!isLocale(params.locale)) throw notFound()
  },
  loader: ({ params }) =>
    loadBlogPost(isLocale(params.locale) ? params.locale : 'en', params.slug),
  head: ({ params, loaderData }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    return blogPostHead(locale, params.slug, loaderData)
  },
  component: LocalizedBlogPostPage,
})

function LocalizedBlogPostPage() {
  const { locale } = Route.useParams()
  const post = Route.useLoaderData()
  return <BlogPostPage locale={locale as Locale} post={post} />
}
