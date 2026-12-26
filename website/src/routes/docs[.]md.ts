import { createFileRoute } from '@tanstack/react-router'
import { serveDocMarkdown } from '@/lib/docs'

export const Route = createFileRoute('/docs.md')({
  server: {
    handlers: {
      GET: () => serveDocMarkdown('en', ''),
    },
  },
})
