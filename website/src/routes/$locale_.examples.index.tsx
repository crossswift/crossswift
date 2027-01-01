import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { getExamplesManifest } from '@/lib/examples'
import { isLocale, type Locale } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getExamplesCopy } from './examples/_components/examples-copy'
import { ExamplesGalleryPage } from './examples/_components/examples-page'

export const Route = createFileRoute('/$locale_/examples/')({
  beforeLoad: ({ params }) => {
    if (params.locale === 'en') throw redirect({ to: '/examples' })
    if (!isLocale(params.locale)) throw notFound()
  },
  loader: () => getExamplesManifest(),
  head: ({ params }) => {
    const locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getExamplesCopy(locale)
    return buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale,
      pathname: '/examples',
    })
  },
  component: LocalizedExamplesIndexPage,
})

function LocalizedExamplesIndexPage() {
  const { locale } = Route.useParams()
  const data = Route.useLoaderData()
  return <ExamplesGalleryPage locale={locale as Locale} data={data} />
}
