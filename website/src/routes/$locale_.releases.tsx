import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { isLocale, type Locale } from '@/lib/i18n'
import { getReleases } from '@/lib/releases'
import { buildPageHead } from '@/lib/seo'
import { getReleasesCopy } from './releases/_components/releases-copy'
import { ReleasesPage } from './releases/_components/releases-page'

export const Route = createFileRoute('/$locale_/releases')({
  beforeLoad: ({ params }) => {
    if (params.locale === 'en') throw redirect({ to: '/releases' })
    if (!isLocale(params.locale)) throw notFound()
  },
  loader: () => getReleases(),
  head: ({ params }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getReleasesCopy(locale)
    return buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale,
      pathname: '/releases',
    })
  },
  component: LocalizedReleasesPage,
})

function LocalizedReleasesPage() {
  const { locale } = Route.useParams()
  const data = Route.useLoaderData()
  return <ReleasesPage locale={locale as Locale} data={data} />
}
