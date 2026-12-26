import { createFileRoute } from '@tanstack/react-router'
import { blogPostHead, loadBlogPost } from '@/lib/blog'
import { BlogPostPage } from './_components/blog-post-page'

export const Route = createFileRoute('/blog/$slug')({
  loader: ({ params }) => loadBlogPost('en', params.slug),
  head: ({ params, loaderData }) => blogPostHead('en', params.slug, loaderData),
  component: BlogDetailRoutePage,
})

function BlogDetailRoutePage() {
  const post = Route.useLoaderData()
  return <BlogPostPage locale="en" post={post} />
}
