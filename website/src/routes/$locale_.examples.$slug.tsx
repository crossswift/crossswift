import { createFileRoute, notFound, redirect } from '@tanstack/react-router'
import { getExamplesManifest, pickLocalizedText } from '@/lib/examples'
import { isLocale, type Locale } from '@/lib/i18n'
import { buildPageHead } from '@/lib/seo'
import { getExamplesCopy } from './examples/_components/examples-copy'
import { ExampleDetailPage } from './examples/_components/examples-page'

export const Route = createFileRoute('/$locale_/examples/$slug')({
  beforeLoad: ({ params }) => {
    if (params.locale === 'en') {
      throw redirect({ to: '/examples/$slug', params: { slug: params.slug } })
    }
    if (!isLocale(params.locale)) throw notFound()
  },
  loader: () => getExamplesManifest(),
  head: ({ loaderData, params }) => {
    const locale: Locale = isLocale(params.locale) ? params.locale : 'en'
    const copy = getExamplesCopy(locale)
    const example = loaderData?.examples.find(item => item.slug === params.slug)
    const title = example
      ? copy.detailMetaTitle(pickLocalizedText(example.title, locale))
      : copy.metaTitle
    const description = example
      ? pickLocalizedText(example.description, locale)
      : copy.metaDescription
    return buildPageHead({
      title,
      description,
      locale,
      pathname: `/examples/${params.slug}`,
    })
  },
  component: LocalizedExampleDetailPage,
})

function LocalizedExampleDetailPage() {
  const { locale, slug } = Route.useParams()
  const data = Route.useLoaderData()
  return <ExampleDetailPage locale={locale as Locale} data={data} slug={slug} />
}
