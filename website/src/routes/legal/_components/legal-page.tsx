import { Container } from '@/components/container'
import { SiteFooter } from '@/components/site-footer'
import { SiteHeader } from '@/components/site-header'
import { getMessages, localePath, type Locale } from '@/lib/i18n'
import type { LegalDocumentCopy } from './legal-copy'

export function LegalPage({
  locale,
  pagePath,
  copy,
}: {
  locale: Locale
  pagePath: string
  copy: LegalDocumentCopy
}) {
  const siteCopy = getMessages(locale)

  return (
    <div className="relative min-h-svh overflow-x-hidden bg-background">
      <SiteHeader locale={locale} pagePath={pagePath} />
      <div className="absolute inset-x-0 top-0 h-96 bg-linear-to-b from-primary/10 via-background to-background" />

      <main className="relative pt-(--header-height)">
        <Container className="pt-6 pb-12 md:pt-10 md:pb-20">
          <nav
            aria-label="Breadcrumb"
            className="mb-8 flex items-center gap-2 text-sm text-muted-foreground"
          >
            <a
              className="transition-colors hover:text-foreground"
              href={localePath(locale)}
            >
              {siteCopy.header.home}
            </a>
            <span aria-hidden="true">/</span>
            <span className="text-foreground">{copy.breadcrumb}</span>
          </nav>

          <header className="max-w-3xl border-b pb-10 md:pb-12">
            <p className="mb-3 text-sm font-semibold tracking-wide text-primary uppercase">
              {copy.eyebrow}
            </p>
            <h1 className="text-4xl leading-tight font-bold tracking-tight md:text-5xl">
              {copy.title}
            </h1>
            <p className="mt-5 max-w-2xl text-lg leading-8 text-muted-foreground">
              {copy.description}
            </p>
            <p className="mt-5 text-sm text-muted-foreground">
              {copy.updatedLabel}:{' '}
              <time dateTime="2026-12-26">{copy.updatedAt}</time>
            </p>
          </header>

          <div className="grid gap-12 pt-10 lg:grid-cols-[13rem_minmax(0,1fr)] lg:gap-16 lg:pt-14">
            <aside>
              <nav
                aria-label={`${copy.title} ${copy.contentsLabel}`}
                className="lg:sticky lg:top-[calc(var(--header-height)+2rem)]"
              >
                <p className="mb-4 text-xs font-semibold tracking-wide text-foreground uppercase">
                  {copy.contentsLabel}
                </p>
                <ol className="flex flex-col gap-3 border-l pl-4 text-sm">
                  {copy.sections.map(section => (
                    <li key={section.id}>
                      <a
                        className="leading-5 text-muted-foreground transition-colors hover:text-foreground"
                        href={`#${section.id}`}
                      >
                        {section.title}
                      </a>
                    </li>
                  ))}
                </ol>
              </nav>
            </aside>

            <article className="min-w-0 max-w-3xl">
              <div className="flex flex-col gap-10 md:gap-12">
                {copy.sections.map((section, index) => (
                  <section
                    id={section.id}
                    key={section.id}
                    className="scroll-mt-28"
                    aria-labelledby={`${section.id}-title`}
                  >
                    <div className="mb-4 flex items-baseline gap-3">
                      <span className="text-sm font-medium text-primary">
                        {String(index + 1).padStart(2, '0')}
                      </span>
                      <h2
                        id={`${section.id}-title`}
                        className="text-2xl font-semibold tracking-tight"
                      >
                        {section.title}
                      </h2>
                    </div>
                    <div className="flex flex-col gap-4 pl-8 leading-7 text-muted-foreground [&_a]:font-medium [&_a]:text-foreground [&_a]:underline [&_a]:underline-offset-4 [&_li]:pl-1 [&_strong]:font-semibold [&_strong]:text-foreground [&_ul]:flex [&_ul]:list-disc [&_ul]:flex-col [&_ul]:gap-2 [&_ul]:pl-5">
                      {section.blocks.map((block, blockIndex) =>
                        block.type === 'paragraph' ? (
                          <p key={blockIndex}>{block.text}</p>
                        ) : (
                          <ul key={blockIndex}>
                            {block.items.map(item => (
                              <li key={item}>{item}</li>
                            ))}
                          </ul>
                        )
                      )}
                    </div>
                  </section>
                ))}
              </div>
            </article>
          </div>
        </Container>
      </main>

      <SiteFooter locale={locale} />
    </div>
  )
}
