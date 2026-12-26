import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { isLocale, legalLocale, legalLocales, type Locale } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getLegalCopy } from './legal/_components/legal-copy'
import { LegalPage } from './legal/_components/legal-page'

export const Route = createFileRoute('/$locale_/legal/privacy')({
  beforeLoad: ({ params }) => {
    if (!isLocale(params.locale)) throw notFound()
    if (legalLocale(params.locale) === 'en') {
      throw redirect({ to: '/legal/privacy', statusCode: 301 })
    }
  },
  head: ({ params }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getLegalCopy('privacy', locale)
    return buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale,
      pathname: '/legal/privacy',
      availableLocales: legalLocales,
    })
  },
  component: LocalizedPrivacyPage,
})

function LocalizedPrivacyPage() {
  const { locale } = Route.useParams()
  const normalizedLocale = locale as Locale
  return (
    <LegalPage
      locale={normalizedLocale}
      pagePath="/legal/privacy"
      copy={getLegalCopy('privacy', normalizedLocale)}
    />
  )
}
