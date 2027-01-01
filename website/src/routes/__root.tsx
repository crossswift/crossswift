import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import {
  createRootRoute,
  HeadContent,
  Outlet,
  Scripts,
  useRouterState,
} from '@tanstack/react-router'
import { useState, type ReactNode } from 'react'
import { Toaster } from 'sonner'
import geistLatinWoff2 from '@fontsource-variable/geist/files/geist-latin-wght-normal.woff2?url'
import appCss from '../styles.css?url'
import { localeFromPath, localeTag, type Locale } from '@/lib/i18n'
import {
  BING_SITE_VERIFICATION,
  GA_MEASUREMENT_ID,
  GOOGLE_SITE_VERIFICATION,
  SITE_URL,
} from '@/lib/seo'

const themeInitScript = `(function () {
  var media = window.matchMedia('(prefers-color-scheme: dark)')
  var applyTheme = function () {
    document.documentElement.classList.toggle('dark', media.matches)
  }
  applyTheme()
  if (media.addEventListener) media.addEventListener('change', applyTheme)
})()`

const gaScripts = GA_MEASUREMENT_ID
  ? [
      {
        src: `https://www.googletagmanager.com/gtag/js?id=${GA_MEASUREMENT_ID}`,
        async: true,
      },
      {
        children: `window.dataLayer=window.dataLayer||[];function gtag(){dataLayer.push(arguments);}gtag('js',new Date());gtag('config','${GA_MEASUREMENT_ID}');`,
      },
    ]
  : []

export const Route = createRootRoute({
  head: () => ({
    meta: [
      { charSet: 'utf-8' },
      { name: 'viewport', content: 'width=device-width, initial-scale=1' },
      { name: 'theme-color', content: '#F44D29' },
      { title: 'CrossSwift' },
      {
        name: 'description',
        content:
          'CrossSwift - Build SwiftUI apps for Windows, Linux, the web, Android, and HarmonyOS.',
      },
      ...(GOOGLE_SITE_VERIFICATION
        ? [
            {
              name: 'google-site-verification',
              content: GOOGLE_SITE_VERIFICATION,
            },
          ]
        : []),
      ...(BING_SITE_VERIFICATION
        ? [{ name: 'msvalidate.01', content: BING_SITE_VERIFICATION }]
        : []),
    ],
    links: [
      {
        rel: 'preload',
        href: geistLatinWoff2,
        as: 'font',
        type: 'font/woff2',
        crossOrigin: 'anonymous',
      },
      { rel: 'stylesheet', href: appCss },
      { rel: 'icon', href: '/favicon.ico', sizes: '48x48' },
      { rel: 'icon', type: 'image/svg+xml', href: '/favicon.svg' },
      {
        rel: 'apple-touch-icon',
        sizes: '180x180',
        href: '/apple-touch-icon.png',
      },
      { rel: 'manifest', href: '/site.webmanifest' },
      {
        rel: 'alternate',
        type: 'application/rss+xml',
        title: 'CrossSwift Blog',
        href: `${SITE_URL}/rss.xml`,
      },
    ],
    scripts: [{ children: themeInitScript }, ...gaScripts],
  }),
  component: RootComponent,
})

function RootComponent() {
  const pathname = useRouterState({ select: state => state.location.pathname })
  const locale = localeFromPath(pathname)
  const [queryClient] = useState(
    () =>
      new QueryClient({
        defaultOptions: { queries: { staleTime: 30_000, retry: 1 } },
      })
  )

  return (
    <RootDocument locale={locale}>
      <QueryClientProvider client={queryClient}>
        <Outlet />
        <Toaster richColors position="top-right" theme="system" />
      </QueryClientProvider>
    </RootDocument>
  )
}

function RootDocument({
  children,
  locale,
}: {
  children: ReactNode
  locale: Locale
}) {
  return (
    <html lang={localeTag(locale)} suppressHydrationWarning>
      <head>
        <HeadContent />
      </head>
      <body>
        {children}
        <Scripts />
      </body>
    </html>
  )
}
