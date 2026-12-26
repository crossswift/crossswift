import type { Locale } from '@/lib/i18n'

export interface DocsCopy {
  breadcrumb: string
  docsHome: string
  navLabel: string
  onThisPage: string
  editOnGitHub: string
  languageNotice: string
  supportLabel: string
  supportDescription: string
  supportAction: string
}

const docsCopy: Record<Locale, DocsCopy> = {
  en: {
    breadcrumb: 'Documentation',
    docsHome: 'Overview',
    navLabel: 'Documentation',
    onThisPage: 'On this page',
    editOnGitHub: 'Edit this page on GitHub',
    languageNotice: '',
    supportLabel: 'Need help?',
    supportDescription:
      'Questions about building with CrossSwift, crossxcodebuild, or platform backends? Explore our support resources.',
    supportAction: 'View support',
  },
  zh: {
    breadcrumb: '文档',
    docsHome: '总览',
    navLabel: '文档',
    onThisPage: '本页内容',
    editOnGitHub: '在 GitHub 上编辑此页',
    languageNotice: '本页暂无中文翻译，以下显示英文原文。',
    supportLabel: '需要帮助？',
    supportDescription:
      '关于 CrossSwift、crossxcodebuild 或各平台后端的问题，欢迎查看支持中心或在 GitHub 交流。',
    supportAction: '前往支持中心',
  },
}

export function getDocsCopy(locale: Locale): DocsCopy {
  return docsCopy[locale]
}
