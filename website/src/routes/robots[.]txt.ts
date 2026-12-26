import { createFileRoute } from '@tanstack/react-router'
import { SITE_URL } from '@/lib/seo'

const sharedRules = `Allow: /
Disallow: /install.sh
Disallow: /install.ps1
Disallow: /uninstall.sh
Disallow: /uninstall.ps1`

const robotsTxt = `# CrossSwift robots.txt
# AI / LLM documentation indexes:
#   ${SITE_URL}/llms.txt
#   ${SITE_URL}/llms-full.txt

User-agent: *
${sharedRules}

User-agent: OAI-SearchBot
${sharedRules}

User-agent: ChatGPT-User
${sharedRules}

User-agent: PerplexityBot
${sharedRules}

User-agent: ClaudeBot
${sharedRules}

User-agent: Claude-SearchBot
${sharedRules}

User-agent: Google-Extended
${sharedRules}

Sitemap: ${SITE_URL}/sitemap.xml
`

export const Route = createFileRoute('/robots.txt')({
  server: {
    handlers: {
      GET: () =>
        new Response(robotsTxt, {
          headers: {
            'Content-Type': 'text/plain; charset=utf-8',
            'Cache-Control': 'public, max-age=3600, s-maxage=3600',
          },
        }),
    },
  },
})
