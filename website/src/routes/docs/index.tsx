import { createFileRoute } from '@tanstack/react-router'
import {
  docsHead,
  loadDocsPage,
  prefersMarkdown,
  serveDocMarkdown,
} from '@/lib/docs'
import { DocsPage } from './_components/docs-page'

export const Route = createFileRoute('/docs/')({
  server: {
    handlers: {
      GET: ({ request, next }) => {
        if (prefersMarkdown(request)) {
          return serveDocMarkdown('en', '')
        }
        return next()
      },
    },
  },
  loader: () => loadDocsPage('en', ''),
  head: ({ loaderData }) => docsHead('en', '', loaderData),
  component: DocsIndexPage,
})

function DocsIndexPage() {
  const page = Route.useLoaderData()
  return <DocsPage locale="en" page={page} />
}
