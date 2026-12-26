import { legalLocale, type legalLocales, type Locale } from '@/lib/i18n'

export type LegalBlock =
  | { type: 'paragraph'; text: string }
  | { type: 'list'; items: readonly string[] }

export interface LegalSectionCopy {
  id: string
  title: string
  blocks: readonly LegalBlock[]
}

export interface LegalDocumentCopy {
  metaTitle: string
  metaDescription: string
  eyebrow: string
  breadcrumb: string
  contentsLabel: string
  updatedLabel: string
  updatedAt: string
  title: string
  description: string
  sections: readonly LegalSectionCopy[]
}

const terms: Record<(typeof legalLocales)[number], LegalDocumentCopy> = {
  en: {
    metaTitle: 'Terms of Service — CrossSwift',
    metaDescription:
      'Read the terms for using CrossSwift, including the MIT software license, independence notice, and warranty disclaimer.',
    eyebrow: 'Legal',
    breadcrumb: 'Terms of Service',
    contentsLabel: 'On this page',
    updatedLabel: 'Last updated',
    updatedAt: 'December 26, 2026',
    title: 'Terms of Service',
    description:
      'These terms explain the rules that apply when you download, access, or use CrossSwift.',
    sections: [
      {
        id: 'agreement',
        title: 'Agreement to these terms',
        blocks: [
          {
            type: 'paragraph',
            text: 'These Terms of Service govern your use of the CrossSwift software, crossxcodebuild CLI, website, documentation, and related resources (collectively, the "Service"). By downloading, installing, or using the Service, you agree to these terms.',
          },
          {
            type: 'paragraph',
            text: 'CrossSwift is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc.',
          },
        ],
      },
      {
        id: 'license',
        title: 'License',
        blocks: [
          {
            type: 'paragraph',
            text: 'CrossSwift is distributed under the MIT License. You are free to use, modify, and distribute the software in accordance with the terms of that license.',
          },
          {
            type: 'paragraph',
            text: 'The full text of the MIT License is available in the CrossSwift GitHub repository.',
          },
        ],
      },
      {
        id: 'use-of-service',
        title: 'Use of the Service',
        blocks: [
          {
            type: 'paragraph',
            text: 'You agree to use the Service only for lawful purposes. You are solely responsible for the applications, code, and assets you compile or distribute using CrossSwift.',
          },
        ],
      },
      {
        id: 'disclaimer',
        title: 'Disclaimer',
        blocks: [
          {
            type: 'paragraph',
            text: 'The Service is provided "as is" without warranty of any kind, express or implied. The authors and contributors of CrossSwift disclaim all warranties, including merchantability, fitness for a particular purpose, and non-infringement.',
          },
        ],
      },
    ],
  },
  zh: {
    metaTitle: '服务条款 — CrossSwift',
    metaDescription:
      '查看下载、安装和使用 CrossSwift 时适用的服务条款、MIT 开源许可证说明与免责声明。',
    eyebrow: '法律',
    breadcrumb: '服务条款',
    contentsLabel: '本页目录',
    updatedLabel: '最后更新',
    updatedAt: '2026 年 12 月 26 日',
    title: '服务条款',
    description: '这些条款说明你下载、访问或使用 CrossSwift 时需要遵守的规则。',
    sections: [
      {
        id: 'agreement',
        title: '同意这些条款',
        blocks: [
          {
            type: 'paragraph',
            text: '这些服务条款适用于你对 CrossSwift 软件、crossxcodebuild 命令行工具、官网与文档（统称为“服务”）的使用。下载、安装或使用本服务即表示你同意这些条款。',
          },
          {
            type: 'paragraph',
            text: 'CrossSwift 是独立的开源项目，与 Apple Inc. 无任何隶属、认可或赞助关系。',
          },
        ],
      },
      {
        id: 'license',
        title: '开源许可证',
        blocks: [
          {
            type: 'paragraph',
            text: 'CrossSwift 采用 MIT 许可证发布，你可以按照许可证条款自由使用、修改和分发本软件。',
          },
          {
            type: 'paragraph',
            text: '完整的 MIT 许可证文本可在 CrossSwift GitHub 仓库中查阅。',
          },
        ],
      },
      {
        id: 'use-of-service',
        title: '服务使用',
        blocks: [
          {
            type: 'paragraph',
            text: '你同意仅出于合法目的使用本服务，并对你通过 CrossSwift 构建与分发的所有应用、代码及资源承担全部责任。',
          },
        ],
      },
      {
        id: 'disclaimer',
        title: '免责声明',
        blocks: [
          {
            type: 'paragraph',
            text: '本服务按“现状”提供，不附带任何明示或暗示的担保。CrossSwift 的作者与贡献者不对适销性、特定用途适用性及不侵权承担保证责任。',
          },
        ],
      },
    ],
  },
}

const privacy: Record<(typeof legalLocales)[number], LegalDocumentCopy> = {
  en: {
    metaTitle: 'Privacy Policy — CrossSwift',
    metaDescription:
      'Learn how the CrossSwift website handles browser preferences, server requests, and third-party links.',
    eyebrow: 'Legal',
    breadcrumb: 'Privacy Policy',
    contentsLabel: 'On this page',
    updatedLabel: 'Last updated',
    updatedAt: 'December 26, 2026',
    title: 'Privacy Policy',
    description:
      'This policy explains what minimal information is processed when you visit the CrossSwift website.',
    sections: [
      {
        id: 'overview',
        title: 'Overview',
        blocks: [
          {
            type: 'paragraph',
            text: 'CrossSwift is an open-source developer toolkit. The crossxcodebuild CLI runs locally on your machine and does not send telemetry to CrossSwift servers.',
          },
        ],
      },
      {
        id: 'local-storage',
        title: 'Browser preferences',
        blocks: [
          {
            type: 'paragraph',
            text: 'This website stores your preferred display language in your browser localStorage (`crossswift-locale`) so returning visits open in your chosen language.',
          },
        ],
      },
      {
        id: 'third-party',
        title: 'Third-party services',
        blocks: [
          {
            type: 'paragraph',
            text: 'Public repository statistics, releases, and install scripts are fetched from GitHub. Links to GitHub or external documentation are governed by those providers’ privacy policies.',
          },
        ],
      },
      {
        id: 'contact',
        title: 'Contact',
        blocks: [
          {
            type: 'paragraph',
            text: 'If you have questions about this privacy policy, please open an issue on the CrossSwift GitHub repository.',
          },
        ],
      },
    ],
  },
  zh: {
    metaTitle: '隐私政策 — CrossSwift',
    metaDescription:
      '了解 CrossSwift 官网如何处理语言偏好、服务器请求和第三方链接。',
    eyebrow: '法律',
    breadcrumb: '隐私政策',
    contentsLabel: '本页目录',
    updatedLabel: '最后更新',
    updatedAt: '2026 年 12 月 26 日',
    title: '隐私政策',
    description: '本政策说明你访问 CrossSwift 官网时涉及的极简信息处理方式。',
    sections: [
      {
        id: 'overview',
        title: '概述',
        blocks: [
          {
            type: 'paragraph',
            text: 'CrossSwift 是开源开发工具链。crossxcodebuild 命令行工具在你的本地环境中运行，不会向 CrossSwift 服务器发送遥测数据。',
          },
        ],
      },
      {
        id: 'local-storage',
        title: '浏览器偏好存储',
        blocks: [
          {
            type: 'paragraph',
            text: '本网站会在浏览器 localStorage 中保存你的语言偏好（`crossswift-locale`），以便下次访问时保持你选择的语言。',
          },
        ],
      },
      {
        id: 'third-party',
        title: '第三方服务',
        blocks: [
          {
            type: 'paragraph',
            text: '官网展示的仓库统计、发布版本与安装脚本来自 GitHub。前往 GitHub 或其他外部链接时，适用对应服务方的隐私政策。',
          },
        ],
      },
      {
        id: 'contact',
        title: '联系方式',
        blocks: [
          {
            type: 'paragraph',
            text: '如果你对本隐私政策有任何疑问，欢迎在 CrossSwift 的 GitHub 仓库提交 Issue。',
          },
        ],
      },
    ],
  },
}

export function getLegalCopy(
  document: 'terms' | 'privacy',
  locale: Locale
): LegalDocumentCopy {
  const resolved = legalLocale(locale)
  return document === 'terms' ? terms[resolved] : privacy[resolved]
}
