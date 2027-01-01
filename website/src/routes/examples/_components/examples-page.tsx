import {
  AppWindowIcon,
  ArrowLeftIcon,
  ArrowUpRightIcon,
  CheckIcon,
  Code2Icon,
  CopyIcon,
  ExternalLinkIcon,
  GitCommitHorizontalIcon,
  LayersIcon,
  Loader2Icon,
  MonitorIcon,
  PlayIcon,
  RefreshCwIcon,
  SmartphoneIcon,
  SquareIcon,
  TerminalIcon,
} from 'lucide-react'
import { useEffect, useMemo, useState } from 'react'
import { Container } from '@/components/container'
import { SiteFooter } from '@/components/site-footer'
import { SiteHeader } from '@/components/site-header'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card'
import {
  exampleLiveUrl,
  examplesPath,
  pickLocalizedList,
  pickLocalizedText,
  type ExampleCategory,
  type ExamplesLoaderData,
  type ExampleViewport,
  type PublishedExample,
} from '@/lib/examples'
import { formatBytes } from '@/lib/format'
import { docsUrl, localePath, localeTag, type Locale } from '@/lib/i18n'
import { GITHUB_REPO_URL } from '@/lib/seo'
import { cn } from '@/lib/utils'
import { getExamplesCopy } from './examples-copy'

const CATEGORY_ORDER: ReadonlyArray<'all' | ExampleCategory> = [
  'all',
  'showcase',
  'gallery',
  'app',
  'minimal',
]

function formatBuildDate(value: string, locale: Locale) {
  return new Intl.DateTimeFormat(localeTag(locale), {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(value))
}

function localDevCommand(example: PublishedExample): string {
  if (example.slug === 'counter') {
    return 'swift run Counter'
  }
  return `swift run crossxcodebuild -project ${example.sourcePath}/${example.name}.xcodeproj -scheme ${example.scheme} -destination generic/platform=Wasm -derivedDataPath build dev`
}

function ExampleStage({
  example,
  baseUrl,
  live,
  locale,
  showPermalink = true,
  tall = false,
}: {
  example: PublishedExample
  baseUrl: string
  live: boolean
  locale: Locale
  showPermalink?: boolean
  tall?: boolean
}) {
  const copy = getExamplesCopy(locale)
  const [viewport, setViewport] = useState<ExampleViewport>(example.viewport)
  const [reloadNonce, setReloadNonce] = useState(0)
  const [isLoading, setIsLoading] = useState(true)

  useEffect(() => {
    setViewport(example.viewport)
    setReloadNonce(0)
    setIsLoading(true)
  }, [example.slug, example.viewport])

  const liveUrl = exampleLiveUrl(baseUrl, example)
  const iframeSrc =
    reloadNonce > 0 ? `${liveUrl}?reload=${reloadNonce}` : liveUrl
  const title = pickLocalizedText(example.title, locale)
  const description = pickLocalizedText(example.description, locale)
  const highlights = pickLocalizedList(example.highlights, locale)

  const viewportOptions: ReadonlyArray<{
    id: ExampleViewport
    icon: typeof MonitorIcon
    label: string
  }> = [
    { id: 'desktop', icon: MonitorIcon, label: copy.viewports.desktop },
    { id: 'mobile', icon: SmartphoneIcon, label: copy.viewports.mobile },
    { id: 'compact', icon: SquareIcon, label: copy.viewports.compact },
  ]

  return (
    <div className="overflow-hidden rounded-2xl border bg-card shadow-sm">
      {/* Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b bg-muted/40 px-4 py-3">
        <div className="flex min-w-0 items-center gap-2.5">
          <div
            className="hidden items-center gap-1.5 sm:flex"
            aria-hidden="true"
          >
            <span className="size-2.5 rounded-full bg-border" />
            <span className="size-2.5 rounded-full bg-border" />
            <span className="size-2.5 rounded-full bg-border" />
          </div>
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="truncate text-sm font-semibold text-foreground sm:text-base">
                {title}
              </h2>
              <Badge variant="secondary" className="text-[11px]">
                {copy.categories[example.category]}
              </Badge>
              {example.windowMode === 'desktop' && (
                <Badge
                  variant="outline"
                  className="border-primary/35 text-[11px] text-primary"
                >
                  <AppWindowIcon className="mr-1 size-3" aria-hidden="true" />
                  {copy.windowModeDesktop}
                </Badge>
              )}
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <div
            role="group"
            aria-label="Viewport size"
            className="inline-flex items-center rounded-lg border bg-background p-0.5"
          >
            {viewportOptions.map(option => {
              const Icon = option.icon
              const active = viewport === option.id
              return (
                <button
                  key={option.id}
                  type="button"
                  onClick={() => setViewport(option.id)}
                  aria-pressed={active}
                  title={option.label}
                  className={cn(
                    'inline-flex cursor-pointer items-center gap-1.5 rounded-md px-2 py-1 text-xs font-medium transition-colors',
                    active
                      ? 'bg-primary text-primary-foreground shadow-2xs'
                      : 'text-muted-foreground hover:text-foreground'
                  )}
                >
                  <Icon className="size-3.5" aria-hidden="true" />
                  <span className="hidden xl:inline">{option.label}</span>
                </button>
              )
            })}
          </div>

          <Button
            type="button"
            size="sm"
            variant="outline"
            className="h-8 cursor-pointer px-2.5"
            disabled={!live}
            onClick={() => {
              setIsLoading(true)
              setReloadNonce(n => n + 1)
            }}
            title={copy.reload}
          >
            <RefreshCwIcon className="size-3.5" aria-hidden="true" />
            <span className="sr-only sm:not-sr-only sm:ml-1.5">
              {copy.reload}
            </span>
          </Button>

          {showPermalink && (
            <Button asChild size="sm" variant="outline" className="h-8 px-2.5">
              <a href={examplesPath(locale, example.slug)}>
                <span>{copy.dedicatedPage}</span>
              </a>
            </Button>
          )}

          {live && (
            <Button asChild size="sm" variant="outline" className="h-8 px-2.5">
              <a href={liveUrl} target="_blank" rel="noreferrer">
                <ExternalLinkIcon className="size-3.5" aria-hidden="true" />
                <span className="hidden sm:inline">{copy.openStandalone}</span>
              </a>
            </Button>
          )}

          <Button asChild size="sm" variant="ghost" className="h-8 px-2.5">
            <a href={example.githubUrl} target="_blank" rel="noreferrer">
              <Code2Icon className="size-3.5" aria-hidden="true" />
              <span className="hidden sm:inline">{copy.viewSource}</span>
            </a>
          </Button>
        </div>
      </div>

      {/* Interactive Canvas */}
      <div
        className={cn(
          'relative flex items-center justify-center bg-muted/30',
          viewport === 'desktop' ? 'p-0' : 'px-4 py-6 sm:px-6 sm:py-8'
        )}
      >
        {!live ? (
          <div className="flex min-h-[420px] max-w-lg flex-col items-center justify-center px-6 py-12 text-center">
            <div className="mb-4 flex size-12 items-center justify-center rounded-xl border bg-background text-primary shadow-2xs">
              <LayersIcon className="size-6" aria-hidden="true" />
            </div>
            <h3 className="text-lg font-semibold text-foreground">
              {copy.pendingBannerTitle}
            </h3>
            <p className="mt-2 text-sm leading-6 text-muted-foreground">
              {copy.pendingBannerDescription}
            </p>
            <div className="mt-5 flex flex-wrap justify-center gap-2.5">
              <Button asChild variant="outline" size="sm">
                <a href={example.githubUrl} target="_blank" rel="noreferrer">
                  <Code2Icon className="size-3.5" aria-hidden="true" />
                  {copy.viewSource}
                </a>
              </Button>
              <Button asChild size="sm">
                <a href={docsUrl(locale, true)}>
                  {copy.buildGuide}
                  <ArrowUpRightIcon data-icon="inline-end" />
                </a>
              </Button>
            </div>
          </div>
        ) : (
          <div
            className={cn(
              'relative overflow-hidden bg-background transition-[width,height] duration-200',
              viewport === 'desktop' &&
                (tall
                  ? 'h-[calc(100svh-16rem)] min-h-[560px] w-full'
                  : 'h-[620px] w-full'),
              viewport === 'mobile' &&
                'h-[740px] w-[min(390px,100%)] rounded-[2rem] border-4 border-foreground/15 shadow-xl',
              viewport === 'compact' &&
                'h-[540px] w-[min(460px,100%)] rounded-xl border shadow-lg'
            )}
          >
            {isLoading && (
              <div
                role="status"
                className="pointer-events-none absolute inset-0 z-10 flex flex-col items-center justify-center gap-2.5 bg-background/92 px-6 text-center backdrop-blur-xs"
              >
                <Loader2Icon
                  className="size-6 animate-spin text-primary"
                  aria-hidden="true"
                />
                <p className="text-sm font-medium text-foreground">
                  {copy.loadingTitle}
                </p>
                <p className="max-w-xs text-xs text-muted-foreground">
                  {copy.loadingHint}
                </p>
              </div>
            )}
            <iframe
              key={`${example.slug}-${reloadNonce}`}
              src={iframeSrc}
              title={title}
              onLoad={() => setIsLoading(false)}
              className="block size-full border-0 bg-background"
              allow="clipboard-read; clipboard-write"
            />
          </div>
        )}
      </div>

      {/* Footer Metadata Bar */}
      <div className="flex flex-col gap-3 border-t bg-muted/20 px-4 py-3.5 sm:flex-row sm:items-center sm:justify-between">
        <div className="min-w-0 space-y-1.5">
          <p className="text-sm leading-6 text-muted-foreground">
            {description}
          </p>
          <div className="flex flex-wrap items-center gap-1.5">
            {highlights.map(item => (
              <span
                key={item}
                className="inline-flex items-center rounded-full border border-border bg-background px-2.5 py-0.5 text-xs text-muted-foreground"
              >
                {item}
              </span>
            ))}
          </div>
        </div>
        <div className="flex shrink-0 flex-wrap items-center gap-x-4 gap-y-1 font-mono text-xs text-muted-foreground">
          {example.wasmSize > 0 && (
            <span>
              {copy.wasmSizeLabel}:{' '}
              <strong className="font-semibold text-foreground">
                {formatBytes(example.wasmSize)}
              </strong>{' '}
              ({example.compression})
            </span>
          )}
          {example.bundleSize > 0 && (
            <span>
              {copy.bundleSizeLabel}:{' '}
              <strong className="font-semibold text-foreground">
                {formatBytes(example.bundleSize)}
              </strong>
            </span>
          )}
        </div>
      </div>
    </div>
  )
}

export function ExamplesGalleryPage({
  locale,
  data,
  initialSlug,
}: {
  locale: Locale
  data: ExamplesLoaderData
  initialSlug?: string
}) {
  const copy = getExamplesCopy(locale)
  const [selectedSlug, setSelectedSlug] = useState<string>(() => {
    if (initialSlug && data.examples.some(item => item.slug === initialSlug)) {
      return initialSlug
    }
    return data.examples[0]?.slug ?? ''
  })
  const [activeCategory, setActiveCategory] = useState<'all' | ExampleCategory>(
    'all'
  )

  const activeExample = useMemo(
    () =>
      data.examples.find(item => item.slug === selectedSlug) ??
      data.examples[0] ??
      null,
    [data.examples, selectedSlug]
  )

  const filteredExamples = useMemo(() => {
    if (activeCategory === 'all') return data.examples
    return data.examples.filter(item => item.category === activeCategory)
  }, [data.examples, activeCategory])

  const availableCategories = useMemo(() => {
    const present = new Set(data.examples.map(item => item.category))
    return CATEGORY_ORDER.filter(cat => cat === 'all' || present.has(cat))
  }, [data.examples])

  const handleSelectExample = (slug: string, scrollToStage = false) => {
    setSelectedSlug(slug)
    if (scrollToStage && typeof document !== 'undefined') {
      document
        .getElementById('live-stage')
        ?.scrollIntoView({ behavior: 'smooth', block: 'start' })
    }
  }

  return (
    <div className="relative min-h-svh overflow-x-clip bg-background">
      <SiteHeader locale={locale} pagePath="/examples" />
      <div className="absolute inset-x-0 top-0 h-[34rem] bg-linear-to-b from-primary/10 via-background to-background" />

      <main className="relative pt-(--header-height)">
        {/* Hero */}
        <section className="pt-8 pb-10 text-center md:pt-12 md:pb-12">
          <Container className="max-w-5xl">
            <p className="text-sm font-semibold tracking-wide text-primary uppercase">
              {copy.eyebrow}
            </p>
            <h1 className="mt-3 text-balance text-4xl font-bold tracking-tight md:text-5xl">
              {copy.title}
            </h1>
            <p className="mx-auto mt-4 max-w-2xl text-pretty text-base leading-7 text-muted-foreground md:text-lg">
              {copy.description}
            </p>

            <div className="mt-6 flex flex-wrap items-center justify-center gap-2.5 text-xs">
              <Badge variant="secondary" className="gap-1.5 px-3 py-1">
                <PlayIcon className="size-3 text-primary" aria-hidden="true" />
                <span>{copy.totalExamples(data.examples.length)}</span>
              </Badge>

              {data.manifest?.commit && (
                <a
                  href={data.manifest.commit.url}
                  target="_blank"
                  rel="noreferrer"
                  className="inline-flex items-center gap-1.5 rounded-full border bg-background/80 px-3 py-1 font-mono text-xs text-muted-foreground transition-colors hover:border-primary/40 hover:text-foreground"
                >
                  <GitCommitHorizontalIcon
                    className="size-3.5 text-primary"
                    aria-hidden="true"
                  />
                  <span>
                    {copy.builtFrom}: {data.manifest.commit.ref}@
                    {data.manifest.commit.shortSha}
                  </span>
                </a>
              )}

              {data.manifest?.generatedAt && (
                <span className="text-muted-foreground">
                  {copy.updatedAt}{' '}
                  {formatBuildDate(data.manifest.generatedAt, locale)}
                </span>
              )}
            </div>

            <div className="mt-6 flex flex-wrap items-center justify-center gap-3">
              <Button asChild variant="outline" size="sm">
                <a
                  href={`${GITHUB_REPO_URL}/tree/main/Examples`}
                  target="_blank"
                  rel="noreferrer"
                >
                  <Code2Icon className="size-4" aria-hidden="true" />
                  {copy.browseGithub}
                  <ArrowUpRightIcon data-icon="inline-end" />
                </a>
              </Button>
              <Button asChild variant="ghost" size="sm">
                <a href={docsUrl(locale, true)}>
                  {copy.buildGuide}
                  <ArrowUpRightIcon data-icon="inline-end" />
                </a>
              </Button>
            </div>
          </Container>
        </section>

        {/* Live Interactive Stage + Sidebar Switcher */}
        {activeExample && (
          <section
            id="live-stage"
            className="scroll-mt-[calc(var(--header-height)+1rem)] pb-16"
          >
            <Container className="max-w-7xl">
              <div className="grid grid-cols-1 items-start gap-6 lg:grid-cols-[17.5rem_minmax(0,1fr)]">
                {/* Selector Sidebar */}
                <aside className="flex flex-col gap-2">
                  <div className="flex gap-2 overflow-x-auto pb-1 lg:flex-col lg:overflow-visible lg:pb-0">
                    {data.examples.map(example => {
                      const selected = example.slug === activeExample.slug
                      const itemTitle = pickLocalizedText(example.title, locale)
                      return (
                        <button
                          key={example.slug}
                          type="button"
                          aria-pressed={selected}
                          onClick={() => handleSelectExample(example.slug)}
                          className={cn(
                            'group flex min-w-[200px] shrink-0 cursor-pointer flex-col items-start gap-1 rounded-xl border px-3.5 py-3 text-left transition-all lg:min-w-0',
                            selected
                              ? 'border-primary/45 bg-primary/[0.07] shadow-2xs'
                              : 'border-border bg-card hover:border-primary/30 hover:bg-muted/40'
                          )}
                        >
                          <div className="flex w-full items-center justify-between gap-2">
                            <span
                              className={cn(
                                'truncate text-sm font-semibold',
                                selected ? 'text-primary' : 'text-foreground'
                              )}
                            >
                              {itemTitle}
                            </span>
                            {example.wasmSize > 0 && (
                              <span className="shrink-0 font-mono text-[11px] text-muted-foreground">
                                {formatBytes(example.wasmSize)}
                              </span>
                            )}
                          </div>
                          <div className="flex items-center gap-1.5 text-[11px] text-muted-foreground">
                            <span>{copy.categories[example.category]}</span>
                            {example.windowMode === 'desktop' && (
                              <>
                                <span aria-hidden="true">&middot;</span>
                                <span className="text-primary">
                                  {copy.windowModeDesktop}
                                </span>
                              </>
                            )}
                          </div>
                        </button>
                      )
                    })}
                  </div>
                </aside>

                {/* Live Stage */}
                <div className="min-w-0">
                  <ExampleStage
                    example={activeExample}
                    baseUrl={data.baseUrl}
                    live={data.live}
                    locale={locale}
                  />
                </div>
              </div>
            </Container>
          </section>
        )}

        {/* All Examples Grid */}
        <section className="border-t bg-muted/20 py-16 md:py-20">
          <Container className="max-w-7xl">
            <div className="flex flex-col gap-4 sm:flex-row sm:items-end sm:justify-between">
              <div>
                <h2 className="text-2xl font-bold tracking-tight text-foreground md:text-3xl">
                  {copy.allExamplesTitle}
                </h2>
                <p className="mt-1.5 text-sm text-muted-foreground md:text-base">
                  {copy.allExamplesDescription}
                </p>
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                {availableCategories.map(category => {
                  const active = activeCategory === category
                  return (
                    <button
                      key={category}
                      type="button"
                      aria-pressed={active}
                      onClick={() => setActiveCategory(category)}
                      className={cn(
                        'cursor-pointer rounded-full border px-3 py-1 text-xs font-medium transition-colors',
                        active
                          ? 'border-primary/40 bg-primary text-primary-foreground'
                          : 'border-border bg-background text-muted-foreground hover:border-primary/35 hover:text-foreground'
                      )}
                    >
                      {copy.categories[category]}
                    </button>
                  )
                })}
              </div>
            </div>

            <div className="mt-8 grid grid-cols-1 gap-5 md:grid-cols-2 lg:grid-cols-3">
              {filteredExamples.map(example => {
                const isSelected = activeExample?.slug === example.slug
                const itemTitle = pickLocalizedText(example.title, locale)
                const itemDesc = pickLocalizedText(example.description, locale)
                const itemHighlights = pickLocalizedList(
                  example.highlights,
                  locale
                )
                const liveUrl = exampleLiveUrl(data.baseUrl, example)

                return (
                  <Card
                    key={example.slug}
                    className={cn(
                      'flex flex-col justify-between transition-[border-color,box-shadow] hover:border-primary/40 hover:shadow-md',
                      isSelected && 'border-primary/50 ring-1 ring-primary/20'
                    )}
                  >
                    <CardHeader className="gap-2.5">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <Badge variant="secondary" className="text-[11px]">
                            {copy.categories[example.category]}
                          </Badge>
                          {example.windowMode === 'desktop' && (
                            <Badge
                              variant="outline"
                              className="border-primary/35 text-[11px] text-primary"
                            >
                              {copy.windowModeDesktop}
                            </Badge>
                          )}
                        </div>
                        {example.wasmSize > 0 && (
                          <span className="font-mono text-xs text-muted-foreground">
                            {formatBytes(example.wasmSize)}
                          </span>
                        )}
                      </div>
                      <CardTitle className="text-lg">
                        <a
                          href={examplesPath(locale, example.slug)}
                          className="transition-colors hover:text-primary"
                        >
                          {itemTitle}
                        </a>
                      </CardTitle>
                      <CardDescription className="text-sm leading-6">
                        {itemDesc}
                      </CardDescription>
                    </CardHeader>

                    <CardContent className="flex flex-col gap-4">
                      <div className="flex flex-wrap gap-1.5">
                        {itemHighlights.map(tag => (
                          <span
                            key={tag}
                            className="rounded-md bg-muted px-2 py-0.5 text-xs text-muted-foreground"
                          >
                            {tag}
                          </span>
                        ))}
                      </div>

                      <div className="flex flex-wrap items-center gap-2 border-t pt-3.5">
                        <Button
                          type="button"
                          size="sm"
                          variant={isSelected ? 'default' : 'secondary'}
                          className="cursor-pointer"
                          onClick={() =>
                            handleSelectExample(example.slug, true)
                          }
                        >
                          <PlayIcon className="size-3.5" aria-hidden="true" />
                          {copy.previewHere}
                        </Button>
                        <Button asChild size="sm" variant="outline">
                          <a href={examplesPath(locale, example.slug)}>
                            {copy.dedicatedPage}
                          </a>
                        </Button>
                        {data.live && (
                          <Button
                            asChild
                            size="sm"
                            variant="ghost"
                            className="ml-auto px-2"
                            title={copy.openStandalone}
                          >
                            <a href={liveUrl} target="_blank" rel="noreferrer">
                              <ExternalLinkIcon
                                className="size-3.5"
                                aria-hidden="true"
                              />
                              <span className="sr-only">
                                {copy.openStandalone}
                              </span>
                            </a>
                          </Button>
                        )}
                        <Button
                          asChild
                          size="sm"
                          variant="ghost"
                          className={cn(!data.live && 'ml-auto', 'px-2')}
                          title={copy.viewSource}
                        >
                          <a
                            href={example.githubUrl}
                            target="_blank"
                            rel="noreferrer"
                          >
                            <Code2Icon
                              className="size-3.5"
                              aria-hidden="true"
                            />
                            <span className="sr-only">{copy.viewSource}</span>
                          </a>
                        </Button>
                      </div>
                    </CardContent>
                  </Card>
                )
              })}
            </div>

            <p className="pt-10 text-center text-sm text-muted-foreground">
              <a
                className="underline underline-offset-4 hover:text-foreground"
                href={localePath(locale)}
              >
                {copy.backHome}
              </a>
            </p>
          </Container>
        </section>
      </main>

      <SiteFooter locale={locale} />
    </div>
  )
}

export function ExampleDetailPage({
  locale,
  data,
  slug,
}: {
  locale: Locale
  data: ExamplesLoaderData
  slug: string
}) {
  const copy = getExamplesCopy(locale)
  const [copiedCmd, setCopiedCmd] = useState(false)
  const example = data.examples.find(item => item.slug === slug) ?? null

  if (!example) {
    return (
      <div className="relative min-h-svh bg-background">
        <SiteHeader locale={locale} pagePath={`/examples/${slug}`} />
        <main className="pt-(--header-height)">
          <Container className="max-w-3xl py-20 text-center">
            <h1 className="text-3xl font-bold">{copy.notFoundTitle}</h1>
            <p className="mt-3 text-muted-foreground">
              {copy.notFoundDescription}
            </p>
            <Button asChild className="mt-6">
              <a href={examplesPath(locale)}>
                <ArrowLeftIcon className="size-4" aria-hidden="true" />
                {copy.backToExamples}
              </a>
            </Button>
          </Container>
        </main>
        <SiteFooter locale={locale} />
      </div>
    )
  }

  const command = localDevCommand(example)
  const copyCommand = async () => {
    try {
      await navigator.clipboard.writeText(command)
      setCopiedCmd(true)
      window.setTimeout(() => setCopiedCmd(false), 2000)
    } catch {
      setCopiedCmd(false)
    }
  }

  return (
    <div className="relative min-h-svh overflow-x-clip bg-background">
      <SiteHeader locale={locale} pagePath={`/examples/${example.slug}`} />
      <div className="absolute inset-x-0 top-0 h-[22rem] bg-linear-to-b from-primary/[0.08] via-background to-background" />

      <main className="relative pt-(--header-height)">
        <Container className="max-w-7xl py-6 md:py-8">
          {/* Top Bar: Breadcrumb + Example Switcher */}
          <div className="mb-5 flex flex-wrap items-center justify-between gap-3">
            <Button asChild variant="ghost" size="sm" className="-ml-2">
              <a href={examplesPath(locale)}>
                <ArrowLeftIcon className="size-4" aria-hidden="true" />
                {copy.backToExamples}
              </a>
            </Button>

            <div className="flex flex-wrap items-center gap-1.5">
              {data.examples.map(item => {
                const active = item.slug === example.slug
                return (
                  <a
                    key={item.slug}
                    href={examplesPath(locale, item.slug)}
                    className={cn(
                      'rounded-full border px-2.5 py-1 text-xs font-medium transition-colors',
                      active
                        ? 'border-primary/40 bg-primary text-primary-foreground'
                        : 'border-border bg-background text-muted-foreground hover:border-primary/35 hover:text-foreground'
                    )}
                  >
                    {pickLocalizedText(item.title, locale)}
                  </a>
                )
              })}
            </div>
          </div>

          <ExampleStage
            example={example}
            baseUrl={data.baseUrl}
            live={data.live}
            locale={locale}
            showPermalink={false}
            tall
          />

          {/* Local Run Command */}
          <div className="mt-6 rounded-xl border bg-card p-4 sm:p-5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2 text-sm font-semibold text-foreground">
                <TerminalIcon
                  className="size-4 text-primary"
                  aria-hidden="true"
                />
                <span>{copy.runLocallyTitle}</span>
              </div>
              {data.manifest?.commit && (
                <a
                  href={data.manifest.commit.url}
                  target="_blank"
                  rel="noreferrer"
                  className="inline-flex items-center gap-1 font-mono text-xs text-muted-foreground hover:text-foreground"
                >
                  <GitCommitHorizontalIcon
                    className="size-3.5"
                    aria-hidden="true"
                  />
                  {data.manifest.commit.ref}@{data.manifest.commit.shortSha}
                </a>
              )}
            </div>
            <div className="mt-3 flex items-center gap-2 overflow-hidden rounded-lg border bg-muted/40 px-3 py-2">
              <code className="min-w-0 flex-1 overflow-x-auto font-mono text-xs whitespace-nowrap text-foreground">
                {command}
              </code>
              <Button
                type="button"
                size="icon"
                variant="ghost"
                className="size-7 shrink-0 cursor-pointer"
                onClick={() => void copyCommand()}
                aria-label="Copy command"
              >
                {copiedCmd ? (
                  <CheckIcon className="size-3.5 text-primary" />
                ) : (
                  <CopyIcon className="size-3.5" />
                )}
              </Button>
            </div>
          </div>
        </Container>
      </main>

      <SiteFooter locale={locale} />
    </div>
  )
}
