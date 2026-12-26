import { createFileRoute } from '@tanstack/react-router'
import { buildPageHead } from '@/lib/seo'
import { getSupportCopy } from './support/_components/support-copy'
import { SupportPage } from './support/_components/support-page'

const copy = getSupportCopy('en')

export const Route = createFileRoute('/support')({
  head: () =>
    buildPageHead({
      title: copy.metaTitle,
      description: copy.metaDescription,
      locale: 'en',
      pathname: '/support',
    }),
  component: () => <SupportPage locale="en" />,
})
