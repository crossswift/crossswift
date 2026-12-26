import { GithubIcon, RssIcon } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { trackGettingStarted } from '@/lib/analytics'
import {
  docsUrl,
  getMessages,
  legalLocale,
  localizedPath,
  type Locale,
} from '@/lib/i18n'
import { GITHUB_REPO_URL } from '@/lib/seo'
import { Container } from './container'

const socialLinks = [
  {
    label: 'GitHub',
    href: GITHUB_REPO_URL,
    icon: GithubIcon,
    external: true,
  },
  {
    label: 'RSS',
    href: '/rss.xml',
    icon: RssIcon,
    external: false,
  },
] as const

export function SiteFooter({ locale }: { locale: Locale }) {
  const copy = getMessages(locale)
  const columns = [
    {
      title: copy.footer.columns[0].title,
      links: [
        {
          label: copy.footer.columns[0].links[0],
          href: docsUrl(locale, true),
          onClick: () => trackGettingStarted(locale, 'footer'),
        },
        {
          label: copy.footer.columns[0].links[1],
          href: `${localizedPath(locale, '/')}#features`,
        },
        {
          label: copy.footer.columns[0].links[2],
          href: localizedPath(locale, '/releases'),
        },
        {
          label: copy.footer.columns[0].links[3],
          href: localizedPath(locale, '/blog'),
        },
        {
          label: copy.footer.columns[0].links[4],
          href: GITHUB_REPO_URL,
          external: true,
        },
      ],
    },
    {
      title: copy.footer.columns[1].title,
      links: [
        {
          label: copy.footer.columns[1].links[0],
          href: `${localizedPath(locale, '/')}#faq`,
        },
        {
          label: copy.footer.columns[1].links[1],
          href: localizedPath(locale, '/docs'),
        },
        {
          label: copy.footer.columns[1].links[2],
          href: localizedPath(locale, '/support'),
        },
      ],
    },
    {
      title: copy.footer.columns[2].title,
      links: [
        {
          label: copy.footer.columns[2].links[0],
          href: localizedPath(legalLocale(locale), '/legal/terms'),
        },
        {
          label: copy.footer.columns[2].links[1],
          href: localizedPath(legalLocale(locale), '/legal/privacy'),
        },
      ],
    },
  ]

  return (
    <footer className="border-t bg-background">
      <Container className="pt-16 pb-8">
        <div className="mb-12 grid grid-cols-1 gap-8 text-center sm:grid-cols-2 sm:text-left lg:grid-cols-[2fr_1fr_1fr_1fr] lg:gap-10">
          <div className="grid grid-cols-[auto_1fr] items-center gap-5 sm:col-span-2 lg:col-span-1">
            <svg
              viewBox="0 0 128 128"
              className="h-16 w-16 md:h-20 md:w-20"
              aria-hidden="true"
            >
              <g
                fill="none"
                stroke="#F05138"
                strokeWidth="1.5"
                strokeDasharray="4 3"
              >
                <path d="M16,108 L86,20 L112,20 L42,108 Z" />
                <path d="M16,20 L42,20 L58.89,41.23 L45.89,57.57 Z" />
                <path d="M69.11,86.77 L82.11,70.43 L112,108 L86,108 Z" />
              </g>
            </svg>
            <div>
              <p className="text-sm leading-6 text-muted-foreground">
                {copy.footer.tagline}
                <br />
                {copy.footer.taglineSecond}
              </p>
              <p className="mt-2 text-xs text-muted-foreground/80">
                {copy.footer.disclaimer}
              </p>
            </div>
          </div>

          {columns.map(column => (
            <div
              key={column.title}
              className="flex flex-col items-center gap-2.5 sm:items-start"
            >
              <h2 className="mb-1 text-xs font-bold text-foreground uppercase">
                {column.title}
              </h2>
              {column.links.map(link => (
                <a
                  key={link.label}
                  href={link.href}
                  onClick={'onClick' in link ? link.onClick : undefined}
                  target={
                    'external' in link && link.external ? '_blank' : undefined
                  }
                  rel={
                    'external' in link && link.external
                      ? 'noreferrer'
                      : undefined
                  }
                  className="text-sm text-muted-foreground transition-colors hover:text-foreground"
                >
                  {link.label}
                </a>
              ))}
            </div>
          ))}
        </div>

        <div className="flex flex-col items-center justify-between gap-4 border-t pt-6 text-center sm:flex-row sm:text-left">
          <span className="text-sm text-muted-foreground">
            &copy; 2025-{new Date().getFullYear()} LiJianying. MIT License.
          </span>
          <div className="flex items-center gap-1">
            {socialLinks.map(link => (
              <Button
                key={link.label}
                asChild
                variant="ghost"
                size="icon"
                title={link.label}
              >
                <a
                  href={link.href}
                  target={link.external ? '_blank' : undefined}
                  rel={link.external ? 'noreferrer' : undefined}
                  aria-label={link.label}
                >
                  <link.icon />
                </a>
              </Button>
            ))}
          </div>
        </div>
      </Container>
    </footer>
  )
}
