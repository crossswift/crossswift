import { createFileRoute } from '@tanstack/react-router'
import { legalLocales } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getLegalCopy } from './_components/legal-copy'
import { LegalPage } from './_components/legal-page'

const copy = getLegalCopy('privacy', 'en')

export const Route = createFileRoute('/legal/privacy')({
  head: () =>
    buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale: 'en',
      pathname: '/legal/privacy',
      availableLocales: legalLocales,
    }),
  component: PrivacyPage,
})

function PrivacyPage() {
  return <LegalPage locale="en" pagePath="/legal/privacy" copy={copy} />
}
