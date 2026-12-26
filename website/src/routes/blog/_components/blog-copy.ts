import type { Locale } from '@/lib/i18n'

const blogCopy = {
  en: {
    metaTitle: 'Cross-platform SwiftUI guides and release news - CrossSwift Blog',
    metaDescription:
      'Announcements, architecture notes, and cross-platform SwiftUI guides from the CrossSwift team.',
    eyebrow: 'Blog',
    title: 'CrossSwift Blog',
    heroPrefix: 'Stay ',
    heroHighlight: 'in the loop',
    heroSuffix: ' with the latest from CrossSwift',
    description:
      'Release highlights, runtime architecture notes, and practical guides for shipping SwiftUI apps across desktop, mobile, and the web.',
    allTags: 'All',
    postsHeading: 'Posts',
    taggedHeadingBefore: 'Posts tagged as ',
    taggedHeadingAfter: '',
    filterByTag: 'Filter posts by tag',
    clearFilter: 'Clear filter',
    followTitle: 'Want to hear more from us?',
    followDescription:
      'Follow CrossSwift releases, guides, and engineering discussions:',
    readArticle: 'Read article',
    readMore: 'Read more',
    backToBlog: 'Back to blog',
    backHome: 'Back to CrossSwift',
    onThisPage: 'On this page',
    minRead: (minutes: number) => `${minutes} min read`,
    postsCount: (count: number) =>
      count === 1 ? '1 post shown' : `${count} posts shown`,
    paginationLabel: 'Blog pagination',
    previousPage: 'Previous page',
    nextPage: 'Next page',
    ctaEyebrow: 'Start now',
    ctaPrefix: 'Build SwiftUI apps ',
    ctaHighlight: 'everywhere',
    ctaSuffix: '',
    ctaDescription:
      'Keep your Xcode project and compile native apps for Windows, Linux, WebAssembly, Android, and HarmonyOS.',
    ctaAction: 'Get started with CrossSwift',
    emptyTitle: 'No matching posts',
    emptyDescription:
      'Try selecting a different tag or clearing the active filter to browse all articles.',
  },
  zh: {
    metaTitle: '博客 - CrossSwift',
    metaDescription:
      '阅读 CrossSwift 团队的技术博客，了解跨平台 SwiftUI 运行时设计、SwiftCompose / SwiftArkUI 以及 crossxcodebuild 构建实践。',
    eyebrow: '博客',
    title: 'CrossSwift 博客',
    heroPrefix: '了解 CrossSwift 的',
    heroHighlight: '最新动态',
    heroSuffix: '与工程实践',
    description:
      '分享版本发布动态、运行时架构演进以及跨平台 SwiftUI 桌面、移动与 Web 构建实践。',
    allTags: '全部',
    postsHeading: '文章列表',
    taggedHeadingBefore: '标签为 ',
    taggedHeadingAfter: ' 的文章',
    filterByTag: '按标签筛选',
    clearFilter: '清除筛选',
    followTitle: '想了解更多动态？',
    followDescription:
      '通过以下渠道持续获取 CrossSwift 版本发布、技术文章与社区讨论：',
    readArticle: '阅读全文',
    readMore: '阅读全文',
    backToBlog: '返回博客列表',
    backHome: '返回 CrossSwift',
    onThisPage: '目录',
    minRead: (minutes: number) => `阅读约 ${minutes} 分钟`,
    postsCount: (count: number) => `共显示 ${count} 篇文章`,
    paginationLabel: '博客分页导航',
    previousPage: '上一页',
    nextPage: '下一页',
    ctaEyebrow: '立即开始',
    ctaPrefix: '让 SwiftUI 运行在',
    ctaHighlight: '全平台',
    ctaSuffix: '',
    ctaDescription:
      '保留现有 Xcode 工程，直接构建 Windows、Linux、WebAssembly、Android 与 HarmonyOS 原生应用。',
    ctaAction: '开始使用 CrossSwift',
    emptyTitle: '暂无匹配文章',
    emptyDescription: '可以尝试切换其他标签，或清除筛选查看全部博客文章。',
  },
} as const

export function getBlogCopy(locale: Locale) {
  return blogCopy[locale]
}
