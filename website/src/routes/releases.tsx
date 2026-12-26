import { createFileRoute } from '@tanstack/react-router'
import { getReleases } from '@/lib/releases'
import { buildPageHead } from '@/lib/seo'
import { getReleasesCopy } from './releases/_components/releases-copy'
import { ReleasesPage } from './releases/_components/releases-page'

const copy = getReleasesCopy('en')

export const Route = createFileRoute('/releases')({
  loader: () => getReleases(),
  head: () =>
    buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale: 'en',
      pathname: '/releases',
    }),
  component: ReleasesRoutePage,
})

function ReleasesRoutePage() {
  const data = Route.useLoaderData()
  return <ReleasesPage locale="en" data={data} />
}
