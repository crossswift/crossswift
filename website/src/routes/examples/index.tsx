import { createFileRoute } from '@tanstack/react-router'
import { getExamplesManifest } from '@/lib/examples'
import { buildPageHead } from '@/lib/seo'
import { getExamplesCopy } from './_components/examples-copy'
import { ExamplesGalleryPage } from './_components/examples-page'

const copy = getExamplesCopy('en')

export const Route = createFileRoute('/examples/')({
  loader: () => getExamplesManifest(),
  head: () =>
    buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale: 'en',
      pathname: '/examples',
    }),
  component: ExamplesIndexRoutePage,
})

function ExamplesIndexRoutePage() {
  const data = Route.useLoaderData()
  return <ExamplesGalleryPage locale="en" data={data} />
}
