import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { HomePage } from './index'
import { getGithubStats } from '@/lib/github-stats'
import { getMessages, isLocale, type Locale } from '@/lib/i18n'
import { buildHomeJsonLd, buildPageHead } from '@/lib/seo'

export const Route = createFileRoute('/$locale')({
  beforeLoad: ({ params }) => {
    if (params.locale === 'en') {
      throw redirect({ to: '/' })
    }
    if (!isLocale(params.locale)) {
      throw notFound()
    }
  },
  head: ({ params }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getMessages(locale)

    return buildPageHead({
      title: copy.metadata.title,
      description: copy.metadata.description,
      locale,
      pathname: '/',
      jsonLd: buildHomeJsonLd({
        locale,
        title: copy.metadata.title,
        description: copy.metadata.description,
        version: copy.home.releaseBadgeTag,
        faqs: copy.home.faqs,
      }),
    })
  },
  loader: () => getGithubStats(),
  component: LocalizedHomePage,
})

function LocalizedHomePage() {
  const { locale } = Route.useParams()
  const githubStats = Route.useLoaderData()
  return <HomePage locale={locale as Locale} githubStats={githubStats} />
}
