import { createFileRoute } from '@tanstack/react-router'
import { serveDocMarkdown } from '@/lib/docs'
import { isLocale } from '@/lib/i18n'

export const Route = createFileRoute('/$locale_/docs.md')({
  server: {
    handlers: {
      GET: ({ params }) => {
        if (!isLocale(params.locale)) {
          return new Response('Not Found', {
            status: 404,
            headers: { 'Content-Type': 'text/plain; charset=utf-8' },
          })
        }
        return serveDocMarkdown(params.locale, '')
      },
    },
  },
})
