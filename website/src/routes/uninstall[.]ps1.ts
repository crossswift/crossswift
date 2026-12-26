import { createFileRoute } from '@tanstack/react-router'

const scriptUrl =
  'https://raw.githubusercontent.com/crossswift/crossswift/main/uninstall.ps1'

export const Route = createFileRoute('/uninstall.ps1')({
  server: {
    handlers: {
      GET: async () => {
        const response = await fetch(scriptUrl)

        if (!response.ok) {
          return new Response('Unable to load the CrossSwift uninstaller.', {
            status: 502,
            headers: {
              'Content-Type': 'text/plain; charset=utf-8',
            },
          })
        }

        return new Response(response.body, {
          headers: {
            'Content-Type': 'text/plain; charset=utf-8',
          },
        })
      },
    },
  },
})
