import type { Locale } from './i18n'
import type { PublicReleaseAsset, ReleasePlatform } from './releases'

type EventName =
  | 'copy_install_command'
  | 'cli_download_click'
  | 'getting_started_click'
type EventParams = Record<string, string>
type Gtag = (command: 'event', name: EventName, params: EventParams) => void

function track(name: EventName, params: EventParams) {
  if (typeof window === 'undefined') return
  try {
    const { gtag } = window as Window & { gtag?: Gtag }
    gtag?.('event', name, params)
  } catch {
    // A blocked or broken tag must not interfere with copying or navigation.
  }
}

export function trackInstallCopy(locale: Locale, platform: ReleasePlatform) {
  track('copy_install_command', { site_locale: locale, target_os: platform })
}

export function trackCliDownload(
  locale: Locale,
  version: string,
  asset: PublicReleaseAsset
) {
  const { name, platform, arch } = asset
  if (!platform || !arch) return
  if (!name.startsWith('crossxcodebuild-')) return

  track('cli_download_click', {
    site_locale: locale,
    target_os: platform,
    target_arch: arch,
    cli_version: version,
  })
}

export function trackGettingStarted(
  locale: Locale,
  placement: 'hero' | 'features' | 'steps' | 'footer'
) {
  track('getting_started_click', {
    site_locale: locale,
    cta_location: placement,
  })
}
