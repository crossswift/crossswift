import type { Locale } from '@/lib/i18n'

export interface SupportCopy {
  metaTitle: string
  metaDescription: string
  eyebrow: string
  title: string
  description: string
  cards: readonly {
    title: string
    description: string
    action: string
  }[]
  faqEyebrow: string
  faqTitle: string
  faqDescription: string
  contactTitle: string
  contactDescription: string
  contactAction: string
  backHome: string
}

const supportCopy: Record<Locale, SupportCopy> = {
  en: {
    metaTitle: 'Support — CrossSwift',
    metaDescription:
      'Get help with CrossSwift, browse documentation, inspect API compatibility, and find answers to common questions.',
    eyebrow: 'Support',
    title: 'How can we help?',
    description:
      'Find setup guides, API compatibility references, GitHub issues, and answers to frequently asked questions.',
    cards: [
      {
        title: 'Documentation',
        description:
          'Browse platform setup, architecture, API compatibility, and known divergences.',
        action: 'Read the docs',
      },
      {
        title: 'GitHub Community',
        description:
          'Report bugs, request SwiftUI APIs, or discuss cross-platform builds on GitHub.',
        action: 'Visit GitHub',
      },
      {
        title: 'FAQ',
        description: 'Quick answers to the most common questions.',
        action: 'View FAQ',
      },
    ],
    faqEyebrow: 'FAQ',
    faqTitle: 'Frequently Asked Questions',
    faqDescription:
      'Quick answers to the most common questions about CrossSwift.',
    contactTitle: 'Still need help?',
    contactDescription:
      'Open an issue or start a discussion in the CrossSwift GitHub repository.',
    contactAction: 'Visit GitHub',
    backHome: 'Back to CrossSwift',
  },
  zh: {
    metaTitle: '支持 — CrossSwift',
    metaDescription:
      '查找 CrossSwift 的构建指南、API 兼容性表与常见问题解答，或前往 GitHub 提交反馈与参与讨论。',
    eyebrow: '支持',
    title: '有什么可以帮你的？',
    description: '查找平台构建文档、API 兼容性参考、社区交流和常见问题解答。',
    cards: [
      {
        title: '使用文档',
        description: '浏览各平台环境准备、架构说明、API 兼容性与已知差异。',
        action: '阅读文档',
      },
      {
        title: 'GitHub 社区',
        description: '在 GitHub 上反馈问题、提交 API 需求或交流跨平台构建经验。',
        action: '访问 GitHub',
      },
      {
        title: '常见问题',
        description: '快速查找最常见问题的答案。',
        action: '查看 FAQ',
      },
    ],
    faqEyebrow: '常见问题',
    faqTitle: '常见问题解答',
    faqDescription: '关于 CrossSwift 最常见问题的快速解答。',
    contactTitle: '仍然需要帮助？',
    contactDescription:
      '欢迎前往 CrossSwift 的 GitHub 仓库提交 Issue 或参与讨论。',
    contactAction: '访问 GitHub',
    backHome: '返回 CrossSwift',
  },
}

export function getSupportCopy(locale: Locale) {
  return supportCopy[locale]
}
