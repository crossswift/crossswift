import { createFileRoute } from '@tanstack/react-router'
import { legalLocales } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getLegalCopy } from './_components/legal-copy'
import { LegalPage } from './_components/legal-page'

const copy = getLegalCopy('terms', 'en')

export const Route = createFileRoute('/legal/terms')({
  head: () =>
    buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale: 'en',
      pathname: '/legal/terms',
      availableLocales: legalLocales,
    }),
  component: TermsPage,
})

function TermsPage() {
  return <LegalPage locale="en" pagePath="/legal/terms" copy={copy} />
}
