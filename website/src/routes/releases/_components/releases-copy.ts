import type { Locale } from '@/lib/i18n'

const releasesCopy = {
  en: {
    metaTitle: 'Releases - CrossSwift',
    metaDescription:
      'Browse CrossSwift release notes, version history, and prebuilt crossxcodebuild binary downloads for macOS, Linux, and Windows.',
    eyebrow: 'Releases',
    title: 'CrossSwift Releases',
    description:
      'Explore every published version of CrossSwift, read release notes, and download prebuilt crossxcodebuild binaries.',
    viewAllOnGithub: 'View on GitHub',
    latestTitle: 'Latest release',
    prereleaseBadge: 'Pre-release',
    publishedOn: 'Published',
    assetsTitle: 'Downloads',
    download: 'Download',
    releaseNotes: 'Release notes',
    noNotes: 'No release notes provided for this version.',
    viewRelease: 'GitHub release',
    previousTitle: 'Previous releases',
    emptyTitle: 'No releases found',
    emptyDescription:
      'No published releases are available right now. Check GitHub Releases for the latest updates.',
    errorTitle: 'Could not load releases',
    errorDescription:
      'GitHub Releases could not be reached right now. You can still view all releases directly on GitHub.',
    backHome: 'Back to CrossSwift',
  },
  zh: {
    metaTitle: '更新日志 - CrossSwift',
    metaDescription:
      '查看 CrossSwift 各版本更新日志、历史发布记录以及 macOS、Linux、Windows 平台的 crossxcodebuild 预编译二进制下载。',
    eyebrow: '更新日志',
    title: 'CrossSwift 更新日志',
    description:
      '浏览 CrossSwift 的所有历史版本、更新说明与各平台预编译 crossxcodebuild 二进制包。',
    viewAllOnGithub: '在 GitHub 查看',
    latestTitle: '最新版本',
    prereleaseBadge: '预发布',
    publishedOn: '发布于',
    assetsTitle: '二进制下载',
    download: '下载',
    releaseNotes: '更新日志',
    noNotes: '该版本暂无更新说明。',
    viewRelease: 'GitHub Release',
    previousTitle: '历史版本',
    emptyTitle: '暂无发布版本',
    emptyDescription:
      '当前没有可展示的发布记录，你可以直接前往 GitHub Releases 查看。',
    errorTitle: '暂时无法加载版本列表',
    errorDescription:
      '当前无法从 GitHub 获取发布信息，你可以直接前往 GitHub Releases 查看所有版本。',
    backHome: '返回 CrossSwift',
  },
} as const

export function getReleasesCopy(locale: Locale) {
  return releasesCopy[locale]
}
