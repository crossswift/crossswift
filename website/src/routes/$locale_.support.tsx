import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { isLocale, type Locale } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getSupportCopy } from './support/_components/support-copy'
import { SupportPage } from './support/_components/support-page'

export const Route = createFileRoute('/$locale_/support')({
  beforeLoad: ({ params }) => {
    if (params.locale === 'en') throw redirect({ to: '/support' })
    if (!isLocale(params.locale)) throw notFound()
  },
  head: ({ params }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getSupportCopy(locale)
    return buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale,
      pathname: '/support',
    })
  },
  component: LocalizedSupportPage,
})

function LocalizedSupportPage() {
  const { locale } = Route.useParams()
  return <SupportPage locale={locale as Locale} />
}
