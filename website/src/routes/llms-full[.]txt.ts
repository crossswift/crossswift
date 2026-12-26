import { createFileRoute } from '@tanstack/react-router'
import llmsFullTxt from '@/content/docs-gen/llms-full.txt?raw'

export const Route = createFileRoute('/llms-full.txt')({
  server: {
    handlers: {
      GET: () =>
        new Response(llmsFullTxt, {
          headers: {
            'Content-Type': 'text/plain; charset=utf-8',
            'Cache-Control': 'public, max-age=3600, s-maxage=3600',
          },
        }),
    },
  },
})
