import { createFileRoute } from '@tanstack/react-router'
import { blogPath, getBlogPosts } from '@/lib/blog'
import { absoluteUrl, SITE_NAME, SITE_URL } from '@/lib/seo'

function escapeXml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;')
}

function buildRssXml(): string {
  const posts = getBlogPosts('en')
  const feedUrl = absoluteUrl('/rss.xml')
  const blogUrl = absoluteUrl('/blog')

  const itemsXml = posts
    .map(post => {
      const url = absoluteUrl(blogPath('en', post.slug))
      const pubDate = new Date(`${post.date}T00:00:00Z`).toUTCString()
      const categories = post.tags
        .map(tag => `\n      <category>${escapeXml(tag)}</category>`)
        .join('')

      return `    <item>
      <title>${escapeXml(post.title)}</title>
      <link>${escapeXml(url)}</link>
      <guid isPermaLink="true">${escapeXml(url)}</guid>
      <pubDate>${pubDate}</pubDate>
      <description>${escapeXml(post.description)}</description>${categories}
    </item>`
    })
    .join('\n')

  return `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
  <channel>
    <title>${SITE_NAME} Blog</title>
    <link>${blogUrl}</link>
    <description>Release notes, architecture deep dives, and cross-platform SwiftUI guides from the CrossSwift team.</description>
    <language>en-US</language>
    <atom:link href="${feedUrl}" rel="self" type="application/rss+xml" />
    <docs>${SITE_URL}/docs</docs>
${itemsXml}
  </channel>
</rss>
`
}

export const Route = createFileRoute('/rss.xml')({
  server: {
    handlers: {
      GET: () =>
        new Response(buildRssXml(), {
          headers: {
            'Content-Type': 'application/rss+xml; charset=utf-8',
            'Cache-Control': 'public, max-age=3600, s-maxage=3600',
          },
        }),
    },
  },
})
