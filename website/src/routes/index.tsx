import { createFileRoute } from '@tanstack/react-router'
import {
  AppleIcon,
  ArrowRightIcon,
  BookOpenIcon,
  CheckIcon,
  ChevronDownIcon,
  Code2Icon,
  CopyIcon,
  CpuIcon,
  GithubIcon,
  GlobeIcon,
  HammerIcon,
  LayersIcon,
  MonitorIcon,
  PlayIcon,
  SmartphoneIcon,
  StarIcon,
  TerminalIcon,
  ZapIcon,
} from 'lucide-react'
import { useEffect, useState } from 'react'
import { Container } from '@/components/container'
import { FeatureIllustration } from '@/components/feature-illustrations'
import { HeroIllustration } from '@/components/hero-illustration'
import { SiteFooter } from '@/components/site-footer'
import { SiteHeader } from '@/components/site-header'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { trackGettingStarted, trackInstallCopy } from '@/lib/analytics'
import { getGithubStats, type GithubStats } from '@/lib/github-stats'
import {
  docsUrl,
  getMessages,
  homeLocaleRedirectScript,
  localizedPath,
  type Locale,
} from '@/lib/i18n'
import {
  buildHomeJsonLd,
  buildPageHead,
  GITHUB_REPO_URL,
  SITE_URL,
} from '@/lib/seo'

const defaultCopy = getMessages('en')

export const Route = createFileRoute('/')({
  head: () =>
    buildPageHead({
      title: defaultCopy.metadata.title,
      description: defaultCopy.metadata.description,
      locale: 'en',
      pathname: '/',
      jsonLd: buildHomeJsonLd({
        locale: 'en',
        title: defaultCopy.metadata.title,
        description: defaultCopy.metadata.description,
        version: defaultCopy.home.releaseBadgeTag,
        faqs: defaultCopy.home.faqs,
      }),
      extraScripts: [{ children: homeLocaleRedirectScript() }],
    }),
  loader: () => getGithubStats(),
  component: RouteComponent,
})

function RouteComponent() {
  const githubStats = Route.useLoaderData()
  return <HomePage locale="en" githubStats={githubStats} />
}

const baseBenefits = [
  { icon: AppleIcon },
  { icon: CpuIcon },
  { icon: TerminalIcon },
] as const

const baseFeatures = [
  {
    id: 'native-targets',
    docSlug: 'building',
    icon: LayersIcon,
  },
  {
    id: 'xcodebuild-cli',
    docSlug: 'building',
    icon: HammerIcon,
  },
  {
    id: 'ui-frameworks',
    docSlug: 'swiftcompose',
    icon: SmartphoneIcon,
  },
  {
    id: 'apple-shims',
    docSlug: 'compatibility',
    icon: Code2Icon,
  },
  {
    id: 'wasm-hot-reload',
    docSlug: 'architecture',
    icon: GlobeIcon,
  },
] as const

const baseSteps = [{ number: '1' }, { number: '2' }, { number: '3' }] as const

const baseInstallCommands = [
  {
    id: 'macos',
    name: 'macOS',
    icon: AppleIcon,
    command: `curl -fsSL ${SITE_URL}/install.sh | sh`,
  },
  {
    id: 'windows',
    name: 'Windows',
    icon: MonitorIcon,
    command: `iwr ${SITE_URL}/install.ps1 -UseBasicParsing | iex`,
  },
  {
    id: 'linux',
    name: 'Linux',
    icon: TerminalIcon,
    command: `curl -fsSL ${SITE_URL}/install.sh | sh`,
  },
] as const

type InstallPlatform = (typeof baseInstallCommands)[number]['id']

export function HomePage({
  locale,
  githubStats,
}: {
  locale: Locale
  githubStats: GithubStats
}) {
  const copy = getMessages(locale)
  const docsGettingStarted = docsUrl(locale, true)
  const benefits = baseBenefits.map((benefit, index) => ({
    ...benefit,
    ...copy.home.benefits[index],
  }))
  const features = baseFeatures.map((feature, index) => ({
    ...feature,
    ...copy.home.featureItems[index],
  }))
  const steps = baseSteps.map((step, index) => ({
    ...step,
    ...copy.home.steps[index],
  }))
  const faqs = copy.home.faqs
  const installCommands = baseInstallCommands.map((platform, index) => ({
    ...platform,
    description: copy.home.platformDescriptions[index],
  }))
  const [selectedPlatform, setSelectedPlatform] =
    useState<InstallPlatform>('macos')
  const [copiedInstall, setCopiedInstall] = useState<InstallPlatform | null>(
    null
  )
  const selectedInstall =
    installCommands.find(platform => platform.id === selectedPlatform) ??
    installCommands[0]
  const trustItems = [
    { value: '5', label: copy.home.trustLabels[0] },
    { value: '49', label: copy.home.trustLabels[1] },
    {
      value:
        githubStats.stars > 0
          ? formatNumber(githubStats.stars, locale)
          : 'Open',
      label: copy.home.trustLabels[2],
    },
    { value: 'MIT', label: copy.home.trustLabels[3] },
  ]

  useEffect(() => {
    if (locale !== 'en') {
      window.localStorage.setItem('crossswift-locale', locale)
    }
  }, [locale])

  useEffect(() => {
    const ua = navigator.userAgent.toLowerCase()
    if (ua.includes('win')) {
      setSelectedPlatform('windows')
    } else if (ua.includes('linux') && !ua.includes('android')) {
      setSelectedPlatform('linux')
    }
  }, [])

  async function copyInstallCommand(
    platform: InstallPlatform,
    command: string
  ) {
    try {
      await navigator.clipboard.writeText(command)
      trackInstallCopy(locale, platform)
      setCopiedInstall(platform)
      window.setTimeout(() => {
        setCopiedInstall(current => (current === platform ? null : current))
      }, 2000)
    } catch {
      setCopiedInstall(null)
    }
  }

  return (
    <div className="relative min-h-svh overflow-x-hidden bg-background">
      <SiteHeader locale={locale} />
      <div className="absolute inset-x-0 top-0 h-[520px] bg-linear-to-b from-orange-50 via-white to-white dark:from-orange-950/25 dark:via-background dark:to-background" />

      <main className="relative z-10">
        <section id="install" className="scroll-mt-20 pt-(--header-height)">
          <Container className="grid items-center gap-12 pt-10 pb-8 md:pb-12 lg:min-h-[620px] lg:grid-cols-[0.9fr_1.1fr] lg:gap-16 lg:pt-16 lg:pb-20">
            <div className="order-2 text-center lg:order-1 lg:text-left">
              <a
                href={localizedPath(locale, '/releases')}
                className="group mb-5 inline-flex items-center gap-2 rounded-full border bg-background/80 py-1 pr-3 pl-1.5 text-xs font-medium text-foreground shadow-2xs transition-colors hover:border-primary/40 hover:bg-background"
              >
                <span className="rounded-full bg-primary/10 px-2 py-0.5 font-semibold text-primary">
                  {copy.home.releaseBadgeTag}
                </span>
                <span className="text-muted-foreground group-hover:text-foreground">
                  {copy.home.releaseBadgeText}
                </span>
                <ArrowRightIcon
                  className="size-3.5 text-muted-foreground transition-transform group-hover:translate-x-0.5 group-hover:text-primary"
                  aria-hidden="true"
                />
              </a>
              <h1 className="text-4xl leading-[1.12] font-bold md:text-5xl">
                <span className="block">{copy.home.heroLine1}</span>
                <span className="block">
                  {copy.home.heroLine2}
                  <span className="text-primary">
                    {copy.home.heroHighlight}
                  </span>
                </span>
              </h1>
              <p className="mx-auto mt-5 max-w-xl text-lg leading-8 text-muted-foreground md:text-xl lg:mx-0">
                {copy.home.heroDescription}
              </p>

              <div className="mx-auto mt-7 max-w-xl lg:mx-0">
                <div className="flex items-center overflow-hidden rounded-lg border bg-background/90 shadow-xs">
                  <span
                    className="pl-3.5 font-mono text-xs font-semibold text-primary select-none"
                    aria-hidden="true"
                  >
                    {selectedPlatform === 'windows' ? 'PS>' : '$'}
                  </span>
                  <code className="min-w-0 flex-1 overflow-x-auto px-2.5 py-3 text-left font-mono text-xs whitespace-nowrap text-foreground sm:text-sm">
                    {selectedInstall.command}
                  </code>
                  <div className="flex shrink-0 items-center border-l px-1.5">
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      className="size-8 cursor-pointer"
                      onClick={() =>
                        void copyInstallCommand(
                          selectedInstall.id,
                          selectedInstall.command
                        )
                      }
                      aria-label={`${copy.home.copyCommand}: ${selectedInstall.name}`}
                      title={
                        copiedInstall === selectedInstall.id
                          ? copy.home.copied
                          : copy.home.copyCommand
                      }
                    >
                      {copiedInstall === selectedInstall.id ? (
                        <CheckIcon className="size-4 text-primary" />
                      ) : (
                        <CopyIcon className="size-4" />
                      )}
                    </Button>
                  </div>
                </div>
                <div className="mt-2.5 flex flex-wrap items-center justify-center gap-x-3 gap-y-1 text-xs text-muted-foreground lg:justify-start">
                  <div className="inline-flex items-center gap-1 rounded-md border bg-muted/40 p-0.5">
                    {installCommands.map(platform => (
                      <button
                        key={platform.id}
                        type="button"
                        onClick={() => {
                          setSelectedPlatform(platform.id)
                          setCopiedInstall(null)
                        }}
                        className={`cursor-pointer rounded px-2 py-0.5 text-xs font-medium transition-colors ${
                          selectedPlatform === platform.id
                            ? 'bg-background text-foreground shadow-2xs'
                            : 'text-muted-foreground hover:text-foreground'
                        }`}
                      >
                        {platform.name}
                      </button>
                    ))}
                  </div>
                  <span>{selectedInstall.description}</span>
                </div>
              </div>

              <div className="mt-7 flex flex-col items-center gap-3 sm:flex-row sm:justify-center lg:justify-start">
                <Button size="lg" className="min-w-40 font-semibold" asChild>
                  <a
                    href={docsGettingStarted}
                    onClick={() => trackGettingStarted(locale, 'hero')}
                  >
                    <BookOpenIcon />
                    {copy.home.getStarted}
                  </a>
                </Button>
                <Button
                  size="lg"
                  variant="outline"
                  className="min-w-40 font-semibold"
                  asChild
                >
                  <a href={localizedPath(locale, '/examples')}>
                    <PlayIcon />
                    {copy.home.tryExamples}
                  </a>
                </Button>
                <Button
                  size="lg"
                  variant="ghost"
                  className="font-semibold"
                  asChild
                >
                  <a href={GITHUB_REPO_URL} target="_blank" rel="noreferrer">
                    <GithubIcon />
                    {copy.home.viewGithub}
                  </a>
                </Button>
              </div>
              <p className="mt-4 text-sm text-muted-foreground">
                {copy.home.heroNote}
              </p>
            </div>

            <div className="order-1 lg:order-2">
              <HeroIllustration className="mx-auto aspect-[16/10] w-full max-w-xl lg:max-w-none" />
            </div>
          </Container>
        </section>

        <section className="border-y bg-background/70">
          <Container>
            <div className="grid grid-cols-2 lg:grid-cols-4">
              {trustItems.map((item, index) => (
                <div
                  key={item.label}
                  className={`py-7 text-center ${
                    index % 2 ? 'border-l' : ''
                  } ${index >= 2 ? 'border-t lg:border-t-0' : ''} ${
                    index === 2 ? 'lg:border-l' : ''
                  }`}
                >
                  <strong className="block text-2xl font-bold md:text-3xl">
                    {item.value}
                  </strong>
                  <span className="mt-1 block text-xs font-medium text-muted-foreground uppercase">
                    {item.label}
                  </span>
                </div>
              ))}
            </div>
          </Container>
        </section>

        <section id="features" className="scroll-mt-20 py-20 md:py-24">
          <Container>
            <div className="mx-auto mb-10 max-w-2xl text-center md:mb-14">
              <p className="text-sm font-semibold text-primary uppercase">
                {copy.home.featuresEyebrow}
              </p>
              <h2 className="mt-3 text-3xl font-bold md:text-4xl">
                {copy.home.featuresTitle}
              </h2>
              <p className="mt-4 text-lg text-muted-foreground">
                {copy.home.featuresDescription}
              </p>
            </div>

            <div className="border-t">
              {features.map(feature => (
                <article
                  id={feature.id}
                  key={feature.id}
                  className="landing-reveal flex scroll-mt-24 flex-col items-center gap-8 border-b py-14 lg:flex-row lg:gap-16 lg:py-20 lg:even:flex-row-reverse"
                >
                  <div className="w-full lg:basis-1/2">
                    <FeatureIllustration id={feature.id} />
                  </div>
                  <div className="w-full lg:basis-1/2">
                    <Badge variant="secondary" className="mb-4">
                      <feature.icon />
                      {feature.category}
                    </Badge>
                    <h3 className="text-2xl font-semibold md:text-3xl">
                      {feature.title}
                    </h3>
                    <p className="mt-4 text-lg leading-8 text-muted-foreground">
                      {feature.details}
                    </p>
                    <Button
                      asChild
                      variant="link"
                      className="mt-5 h-auto px-0 text-base"
                    >
                      <a
                        href={localizedPath(locale, `/docs/${feature.docSlug}`)}
                        onClick={
                          feature.docSlug === 'building'
                            ? () => trackGettingStarted(locale, 'features')
                            : undefined
                        }
                      >
                        {copy.home.viewDocs}
                        <ArrowRightIcon />
                      </a>
                    </Button>
                  </div>
                </article>
              ))}
            </div>
          </Container>
        </section>

        <section className="landing-reveal border-y bg-muted/30 py-20">
          <Container>
            <div className="grid gap-4 md:grid-cols-3">
              {benefits.map(benefit => (
                <div
                  key={benefit.title}
                  className="rounded-lg border bg-background p-6"
                >
                  <div className="mb-5 flex size-11 items-center justify-center rounded-lg bg-primary/10 text-primary">
                    <benefit.icon />
                  </div>
                  <h3 className="text-lg font-semibold">{benefit.title}</h3>
                  <p className="mt-2 leading-7 text-muted-foreground">
                    {benefit.description}
                  </p>
                </div>
              ))}
            </div>
          </Container>
        </section>

        <section className="landing-reveal py-20 md:py-24">
          <Container className="max-w-5xl">
            <h2 className="text-center text-3xl font-bold md:text-4xl">
              {copy.home.stepsTitle}
            </h2>
            <div className="mt-12 grid gap-8 md:grid-cols-3">
              {steps.map(step => (
                <div key={step.number} className="text-center">
                  <div className="mx-auto flex size-12 items-center justify-center rounded-lg border border-primary/20 bg-primary/10 text-lg font-bold text-primary">
                    {step.number}
                  </div>
                  <h3 className="mt-5 text-lg font-semibold">{step.title}</h3>
                  <p className="mx-auto mt-2 max-w-xs leading-7 text-muted-foreground">
                    {step.description}
                  </p>
                </div>
              ))}
            </div>
            <div className="mt-14 flex flex-col items-center gap-3">
              <Button size="lg" asChild>
                <a
                  href={docsGettingStarted}
                  onClick={() => trackGettingStarted(locale, 'steps')}
                >
                  <BookOpenIcon />
                  {copy.home.getStarted}
                </a>
              </Button>
              <span className="text-sm text-muted-foreground">
                {copy.home.nativeCli}
              </span>
            </div>
          </Container>
        </section>

        <section className="landing-reveal border-y bg-muted/30 py-20 md:py-24">
          <Container className="grid items-center gap-10 md:grid-cols-[1fr_auto]">
            <div>
              <h2 className="mt-5 text-3xl font-bold md:text-4xl">
                {copy.home.communityTitle}
              </h2>
              <p className="mt-4 max-w-2xl text-lg leading-8 text-muted-foreground">
                {copy.home.communityDescription}
              </p>
              <Button className="mt-6" variant="outline" asChild>
                <a href={GITHUB_REPO_URL} target="_blank" rel="noreferrer">
                  <GithubIcon />
                  {copy.home.viewGithub}
                </a>
              </Button>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div className="min-w-32 rounded-lg border bg-background p-5 text-center">
                <StarIcon className="mx-auto text-primary" />
                <strong className="mt-3 block text-2xl">
                  {formatNumber(githubStats.stars, locale)}
                </strong>
                <span className="text-xs text-muted-foreground">Stars</span>
              </div>
              <div className="min-w-32 rounded-lg border bg-background p-5 text-center">
                <ZapIcon className="mx-auto text-primary" />
                <strong className="mt-3 block text-2xl">
                  {formatNumber(githubStats.forks, locale)}
                </strong>
                <span className="text-xs text-muted-foreground">Forks</span>
              </div>
            </div>
          </Container>
        </section>

        <section
          id="faq"
          className="landing-reveal scroll-mt-20 py-20 md:py-24"
        >
          <Container className="max-w-4xl">
            <h2 className="text-center text-3xl font-bold md:text-4xl">
              {copy.home.faqTitle}
            </h2>
            <div className="mt-10 border-t">
              {faqs.map(item => (
                <details key={item.question} className="group border-b">
                  <summary className="flex cursor-pointer list-none items-center justify-between gap-6 py-6 text-left text-lg font-semibold">
                    {item.question}
                    <ChevronDownIcon className="shrink-0 transition-transform group-open:rotate-180" />
                  </summary>
                  <p className="max-w-3xl pb-6 leading-7 text-muted-foreground">
                    {item.answer}
                  </p>
                </details>
              ))}
            </div>
          </Container>
        </section>
      </main>
      <SiteFooter locale={locale} />
    </div>
  )
}

function formatNumber(value: number, locale: Locale) {
  return new Intl.NumberFormat(locale).format(value)
}
