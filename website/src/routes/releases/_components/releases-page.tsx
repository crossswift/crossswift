import {
  ArrowUpRightIcon,
  CalendarIcon,
  DownloadIcon,
  PackageIcon,
  TagIcon,
} from 'lucide-react'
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
import { trackCliDownload } from '@/lib/analytics'
import { formatBytes } from '@/lib/format'
import { localePath, localeTag, type Locale } from '@/lib/i18n'
import type {
  PublicRelease,
  PublicReleaseAsset,
  ReleasesLoaderData,
} from '@/lib/releases'
import { getReleasesCopy } from './releases-copy'

const githubReleasesUrl = 'https://github.com/crossswift/crossswift/releases'

const platformLabels: Record<
  NonNullable<PublicReleaseAsset['platform']>,
  string
> = {
  macos: 'macOS',
  linux: 'Linux',
  windows: 'Windows',
}

function formatReleaseDate(value: string | null, locale: Locale) {
  if (!value) return '—'
  return new Intl.DateTimeFormat(localeTag(locale), {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  }).format(new Date(value))
}

function ReleaseNotes({
  bodyHtml,
  emptyText,
}: {
  bodyHtml: string
  emptyText: string
}) {
  if (!bodyHtml) {
    return <p className="text-sm text-muted-foreground">{emptyText}</p>
  }

  return (
    <div
      className="docs-prose release-prose"
      // HTML is compiled server-side via remark/rehype (raw HTML stripped by default).
      dangerouslySetInnerHTML={{ __html: bodyHtml }}
    />
  )
}

function AssetList({
  release,
  locale,
  title,
  downloadLabel,
}: {
  release: PublicRelease
  locale: Locale
  title: string
  downloadLabel: string
}) {
  const { assets, version } = release
  if (assets.length === 0) return null

  return (
    <div className="space-y-3">
      <div className="flex items-center gap-2 text-xs font-semibold tracking-wide text-muted-foreground uppercase">
        <PackageIcon className="size-3.5" aria-hidden="true" />
        <span>{title}</span>
      </div>
      <div className="grid gap-2.5 sm:grid-cols-2">
        {assets.map(asset => (
          <a
            key={asset.name}
            href={asset.downloadUrl}
            onClick={() => trackCliDownload(locale, version, asset)}
            className="group flex items-center justify-between gap-3 rounded-lg border bg-muted/30 px-3.5 py-2.5 transition-colors hover:border-primary/40 hover:bg-muted/60"
          >
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-1.5">
                {asset.platform && (
                  <Badge variant="secondary" className="text-xs">
                    {platformLabels[asset.platform]}
                    {asset.arch ? ` · ${asset.arch}` : ''}
                  </Badge>
                )}
                <span className="text-xs text-muted-foreground">
                  {formatBytes(asset.size)}
                </span>
              </div>
              <p className="mt-1 truncate font-mono text-xs text-foreground">
                {asset.name}
              </p>
            </div>
            <span className="inline-flex shrink-0 items-center gap-1 text-xs font-medium text-primary">
              <DownloadIcon className="size-3.5" aria-hidden="true" />
              <span className="hidden sm:inline">{downloadLabel}</span>
            </span>
          </a>
        ))}
      </div>
    </div>
  )
}

function ReleaseCard({
  release,
  locale,
  isLatest,
}: {
  release: PublicRelease
  locale: Locale
  isLatest: boolean
}) {
  const copy = getReleasesCopy(locale)

  return (
    <Card className={isLatest ? 'border-primary/40 shadow-sm' : undefined}>
      <CardHeader className="gap-3 sm:flex-row sm:items-start sm:justify-between">
        <div className="space-y-2">
          <div className="flex flex-wrap items-center gap-2">
            <CardTitle className="flex items-center gap-2 text-xl sm:text-2xl">
              <TagIcon className="size-4 text-primary" aria-hidden="true" />
              <span>{release.tag}</span>
            </CardTitle>
            {release.prerelease && (
              <Badge variant="outline">{copy.prereleaseBadge}</Badge>
            )}
          </div>
          {release.name && release.name !== release.tag && (
            <CardDescription className="text-base text-foreground/80">
              {release.name}
            </CardDescription>
          )}
          <div className="flex items-center gap-1.5 text-xs text-muted-foreground">
            <CalendarIcon className="size-3.5" aria-hidden="true" />
            <span>
              {copy.publishedOn}{' '}
              {formatReleaseDate(release.publishedAt, locale)}
            </span>
          </div>
        </div>
        <Button asChild variant="outline" size="sm" className="shrink-0">
          <a href={release.htmlUrl} target="_blank" rel="noreferrer">
            {copy.viewRelease}
            <ArrowUpRightIcon data-icon="inline-end" />
          </a>
        </Button>
      </CardHeader>
      <CardContent className="space-y-6">
        <AssetList
          release={release}
          locale={locale}
          title={copy.assetsTitle}
          downloadLabel={copy.download}
        />
        <div className="space-y-2.5">
          <p className="text-xs font-semibold tracking-wide text-muted-foreground uppercase">
            {copy.releaseNotes}
          </p>
          <ReleaseNotes bodyHtml={release.bodyHtml} emptyText={copy.noNotes} />
        </div>
      </CardContent>
    </Card>
  )
}

export function ReleasesPage({
  locale,
  data,
}: {
  locale: Locale
  data: ReleasesLoaderData
}) {
  const copy = getReleasesCopy(locale)
  const [latestRelease, ...previousReleases] = data.releases

  return (
    <div className="relative min-h-svh overflow-x-hidden bg-background">
      <SiteHeader locale={locale} pagePath="/releases" />
      <div className="absolute inset-x-0 top-0 h-[34rem] bg-linear-to-b from-primary/10 via-background to-background" />

      <main className="relative pt-(--header-height)">
        <section className="pt-8 pb-12 text-center md:pt-12 md:pb-16">
          <Container className="max-w-4xl">
            <p className="text-sm font-semibold tracking-wide text-primary uppercase">
              {copy.eyebrow}
            </p>
            <h1 className="mt-4 text-4xl font-bold tracking-tight md:text-6xl">
              {copy.title}
            </h1>
            <p className="mx-auto mt-5 max-w-2xl text-lg leading-8 text-muted-foreground md:text-xl">
              {copy.description}
            </p>
            <div className="mt-7 flex flex-wrap items-center justify-center gap-3">
              <Button asChild variant="outline">
                <a href={githubReleasesUrl} target="_blank" rel="noreferrer">
                  {copy.viewAllOnGithub}
                  <ArrowUpRightIcon data-icon="inline-end" />
                </a>
              </Button>
            </div>
          </Container>
        </section>

        <section className="pb-20 md:pb-24">
          <Container className="max-w-4xl space-y-10">
            {data.error ? (
              <Card>
                <CardHeader>
                  <CardTitle as="h2">{copy.errorTitle}</CardTitle>
                  <CardDescription>{copy.errorDescription}</CardDescription>
                </CardHeader>
                <CardContent>
                  <Button asChild variant="outline">
                    <a
                      href={githubReleasesUrl}
                      target="_blank"
                      rel="noreferrer"
                    >
                      {copy.viewAllOnGithub}
                      <ArrowUpRightIcon data-icon="inline-end" />
                    </a>
                  </Button>
                </CardContent>
              </Card>
            ) : !latestRelease ? (
              <Card>
                <CardHeader>
                  <CardTitle as="h2">{copy.emptyTitle}</CardTitle>
                  <CardDescription>{copy.emptyDescription}</CardDescription>
                </CardHeader>
                <CardContent>
                  <Button asChild variant="outline">
                    <a
                      href={githubReleasesUrl}
                      target="_blank"
                      rel="noreferrer"
                    >
                      {copy.viewAllOnGithub}
                      <ArrowUpRightIcon data-icon="inline-end" />
                    </a>
                  </Button>
                </CardContent>
              </Card>
            ) : (
              <>
                <section className="space-y-5">
                  <h2 className="text-xl font-semibold tracking-tight md:text-2xl">
                    {copy.latestTitle}
                  </h2>
                  <ReleaseCard
                    release={latestRelease}
                    locale={locale}
                    isLatest
                  />
                </section>

                {previousReleases.length > 0 && (
                  <div className="space-y-5">
                    <h2 className="text-xl font-semibold tracking-tight md:text-2xl">
                      {copy.previousTitle}
                    </h2>
                    <div className="space-y-5">
                      {previousReleases.map(release => (
                        <ReleaseCard
                          key={release.id}
                          release={release}
                          locale={locale}
                          isLatest={false}
                        />
                      ))}
                    </div>
                  </div>
                )}
              </>
            )}

            <p className="pt-4 text-center text-sm text-muted-foreground">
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
