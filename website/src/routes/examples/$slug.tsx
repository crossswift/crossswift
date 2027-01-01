import { createFileRoute } from '@tanstack/react-router'
import { getExamplesManifest, pickLocalizedText } from '@/lib/examples'
import { buildPageHead } from '@/lib/seo'
import { getExamplesCopy } from './_components/examples-copy'
import { ExampleDetailPage } from './_components/examples-page'

const copy = getExamplesCopy('en')

export const Route = createFileRoute('/examples/$slug')({
  loader: () => getExamplesManifest(),
  head: ({ loaderData, params }) => {
    const example = loaderData?.examples.find(item => item.slug === params.slug)
    const title = example
      ? copy.detailMetaTitle(pickLocalizedText(example.title, 'en'))
      : copy.metaTitle
    const description = example
      ? pickLocalizedText(example.description, 'en')
      : copy.metaDescription
    return buildPageHead({
      title,
      description,
      locale: 'en',
      pathname: `/examples/${params.slug}`,
    })
  },
  component: ExampleSlugRoutePage,
})

function ExampleSlugRoutePage() {
  const { slug } = Route.useParams()
  const data = Route.useLoaderData()
  return <ExampleDetailPage locale="en" data={data} slug={slug} />
}
