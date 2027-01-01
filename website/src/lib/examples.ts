import { createServerFn } from '@tanstack/react-start'
import { localizedPath, type Locale } from '@/lib/i18n'
import { GITHUB_REPO_URL } from '@/lib/seo'

export const EXAMPLES_BASE_URL = 'https://examples.crossswift.dev'
export const EXAMPLES_MANIFEST_URL = `${EXAMPLES_BASE_URL}/manifest.json`

export type ExampleCategory = 'showcase' | 'gallery' | 'app' | 'minimal'
export type ExampleViewport = 'desktop' | 'mobile' | 'compact'
export type ExampleWindowMode = 'desktop' | 'single'

export interface LocalizedText {
  en: string
  zh: string
}

export interface LocalizedList {
  en: string[]
  zh: string[]
}

export interface PublishedExample {
  slug: string
  name: string
  scheme: string
  category: ExampleCategory
  viewport: ExampleViewport
  windowMode: ExampleWindowMode
  entryPath: string
  sourcePath: string
  githubUrl: string
  title: LocalizedText
  description: LocalizedText
  highlights: LocalizedList
  wasmFile: string
  wasmSize: number
  bundleSize: number
  fileCount: number
  compression: string
  buildDurationSeconds?: number
}

export interface ExamplesCommitInfo {
  sha: string
  shortSha: string
  ref: string
  url: string
}

export interface ExamplesManifest {
  version: number
  generatedAt: string
  baseUrl: string
  commit: ExamplesCommitInfo
  examples: PublishedExample[]
}

export interface ExamplesLoaderData {
  manifest: ExamplesManifest | null
  examples: PublishedExample[]
  baseUrl: string
  live: boolean
  error: string | null
}

/**
 * Fallback catalog used before the first R2 publish completes or if the
 * manifest endpoint is temporarily unreachable. Kept in sync with
 * `scripts/publish_examples.py`.
 */
export const FALLBACK_EXAMPLES: PublishedExample[] = [
  {
    slug: 'xcode-demo',
    name: 'XcodeDemo',
    scheme: 'XcodeDemo',
    category: 'showcase',
    viewport: 'desktop',
    windowMode: 'single',
    entryPath: 'xcode-demo/index.html',
    sourcePath: 'Examples/XcodeDemo',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/XcodeDemo`,
    title: { en: 'XcodeDemo', zh: 'XcodeDemo' },
    description: {
      en: 'Full SwiftUI Xcode project with asset catalogs, localization (.xcstrings), FluentIcons, and interactive task state.',
      zh: '完整的 SwiftUI Xcode 工程示例，包含资源目录、.xcstrings 多语言、FluentIcons 与交互式任务状态。',
    },
    highlights: {
      en: ['Assets & .xcstrings', 'SwiftPM packages', 'Interactive state'],
      zh: ['资源与多语言', 'SwiftPM 依赖', '交互状态管理'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'window-scenes',
    name: 'WindowScenes',
    scheme: 'WindowScenes',
    category: 'showcase',
    viewport: 'desktop',
    windowMode: 'desktop',
    entryPath: 'window-scenes/index.html',
    sourcePath: 'Examples/WindowScenes',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/WindowScenes`,
    title: { en: 'Window Scenes', zh: '多窗口场景' },
    description: {
      en: 'Multi-window desktop SwiftUI in the browser with floating WindowGroup, Window, Settings, openWindow, and dismissWindow.',
      zh: '浏览器中的多窗口桌面 SwiftUI，支持浮动 WindowGroup、Window、Settings 以及 openWindow / dismissWindow。',
    },
    highlights: {
      en: ['Multi-window host', 'WindowGroup & Settings', 'Independent state'],
      zh: ['多窗口宿主', 'WindowGroup 与设置', '独立窗口状态'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'desktop-ui-gallery',
    name: 'DesktopUIGallery',
    scheme: 'DesktopUIGallery',
    category: 'gallery',
    viewport: 'desktop',
    windowMode: 'single',
    entryPath: 'desktop-ui-gallery/index.html',
    sourcePath: 'Examples/DesktopUIGallery',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/DesktopUIGallery`,
    title: { en: 'Desktop UI Gallery', zh: '桌面端 UI 组件馆' },
    description: {
      en: 'Comprehensive catalog of desktop SwiftUI controls, navigation, layout containers, vector graphics, and interactive states.',
      zh: '全面的桌面端 SwiftUI 控件展示，涵盖基础控件、导航、布局容器、矢量绘图与复杂交互。',
    },
    highlights: {
      en: ['Controls & forms', 'Navigation & layout', 'Vector graphics'],
      zh: ['控件与表单', '导航与布局', '矢量图形'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'mobile-ui-gallery',
    name: 'MobileUIGallery',
    scheme: 'MobileUIGallery',
    category: 'gallery',
    viewport: 'mobile',
    windowMode: 'single',
    entryPath: 'mobile-ui-gallery/index.html',
    sourcePath: 'Examples/MobileUIGallery',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/MobileUIGallery`,
    title: { en: 'Mobile UI Gallery', zh: '移动端 UI 组件馆' },
    description: {
      en: 'Mobile-first SwiftUI gallery featuring TabView navigation, multi-step flows, sheets, motion, and live theme switching.',
      zh: '面向移动端的 SwiftUI 组件馆，包含 TabView 导航、多步业务流、Sheet 弹层、动效与实时主题切换。',
    },
    highlights: {
      en: ['TabView & sheets', 'Validated flows', 'Live theming'],
      zh: ['TabView 与弹层', '表单校验流', '实时主题'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'kanban-board',
    name: 'KanbanBoard',
    scheme: 'KanbanBoard',
    category: 'app',
    viewport: 'desktop',
    windowMode: 'single',
    entryPath: 'kanban-board/index.html',
    sourcePath: 'Examples/KanbanBoard',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/KanbanBoard`,
    title: { en: 'Kanban Board', zh: '看板应用' },
    description: {
      en: 'Zero-Foundation productivity board with task columns, priority badges, inline creation, and status transitions.',
      zh: '零 Foundation 依赖的轻量级看板应用，支持多列任务流转、优先级标签与快速创建。',
    },
    highlights: {
      en: ['Zero-Foundation build', 'Multi-column layout', 'Task management'],
      zh: ['零 Foundation 裁剪', '多列布局', '任务流转'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'metrics-dashboard',
    name: 'MetricsDashboard',
    scheme: 'MetricsDashboard',
    category: 'app',
    viewport: 'desktop',
    windowMode: 'single',
    entryPath: 'metrics-dashboard/index.html',
    sourcePath: 'Examples/MetricsDashboard',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/MetricsDashboard`,
    title: { en: 'Metrics Dashboard', zh: '监控仪表盘' },
    description: {
      en: 'Real-time observability dashboard with service health tables, time range filters, latency charts, and dark mode.',
      zh: '服务健康度与指标监控面板，包含状态列表、时间区间切换、图表可视化与深浅色切换。',
    },
    highlights: {
      en: ['Data visualization', 'Dark mode toggle', 'Responsive cards'],
      zh: ['数据可视化', '深色模式切换', '响应式卡片'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'notes-app',
    name: 'NotesApp',
    scheme: 'NotesApp',
    category: 'app',
    viewport: 'desktop',
    windowMode: 'single',
    entryPath: 'notes-app/index.html',
    sourcePath: 'Examples/NotesApp',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/NotesApp`,
    title: { en: 'Notes App', zh: '笔记应用' },
    description: {
      en: 'Three-pane notes workspace with folder filtering, pinned notes, live search, and rich editing controls.',
      zh: '经典三栏式笔记工作台，支持文件夹筛选、置顶笔记、实时搜索与编辑操作。',
    },
    highlights: {
      en: ['Split workspace', 'Search & folders', 'Pin & edit'],
      zh: ['分栏布局', '搜索与目录', '置顶与编辑'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'menu-bar-demo',
    name: 'MenuBarDemo',
    scheme: 'MenuBarDemo',
    category: 'app',
    viewport: 'compact',
    windowMode: 'single',
    entryPath: 'menu-bar-demo/index.html',
    sourcePath: 'Examples/MenuBarDemo',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/MenuBarDemo`,
    title: { en: 'Focus Timer', zh: '专注计时器' },
    description: {
      en: 'Compact Pomodoro focus timer built with MenuBarExtra, circular progress rings, async task ticks, and presets.',
      zh: '基于 MenuBarExtra 架构的紧凑型番茄钟应用，包含环形进度条、异步计时器与预设切换。',
    },
    highlights: {
      en: ['Circular progress', 'Async task timer', 'Compact layout'],
      zh: ['环形进度绘制', '异步定时任务', '紧凑面板'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
  {
    slug: 'counter',
    name: 'Counter',
    scheme: 'Counter',
    category: 'minimal',
    viewport: 'compact',
    windowMode: 'single',
    entryPath: 'counter/index.html',
    sourcePath: 'Examples/Counter',
    githubUrl: `${GITHUB_REPO_URL}/tree/main/Examples/Counter`,
    title: { en: 'Counter', zh: '计数器' },
    description: {
      en: 'Minimal SwiftPM SwiftUI starter showing @State updates, button actions, and the smallest possible Wasm bundle.',
      zh: '最精简的 SwiftPM SwiftUI 入门示例，展示 @State 状态更新与极致的 Wasm 产物体积。',
    },
    highlights: {
      en: ['Minimal footprint', 'SwiftPM starter', '@State reactivity'],
      zh: ['极致精简体积', 'SwiftPM 模板', '@State 响应式'],
    },
    wasmFile: '',
    wasmSize: 0,
    bundleSize: 0,
    fileCount: 0,
    compression: 'zstd',
  },
]

export function examplesPath(locale: Locale, slug?: string): string {
  return localizedPath(locale, slug ? `/examples/${slug}` : '/examples')
}

export function exampleLiveUrl(
  baseUrl: string,
  example: Pick<PublishedExample, 'entryPath' | 'slug'>
): string {
  const root = baseUrl.replace(/\/+$/, '')
  const entry =
    example.entryPath.replace(/^\/+/, '') || `${example.slug}/index.html`
  return `${root}/${entry}`
}

export function pickLocalizedText(text: LocalizedText, locale: Locale): string {
  return text[locale] || text.en
}

export function pickLocalizedList(
  list: LocalizedList,
  locale: Locale
): string[] {
  return list[locale]?.length ? list[locale] : list.en
}

export const getExamplesManifest = createServerFn({ method: 'GET' }).handler(
  async (): Promise<ExamplesLoaderData> => {
    try {
      const response = await fetch(EXAMPLES_MANIFEST_URL, {
        headers: {
          Accept: 'application/json',
          'User-Agent': 'crossswift-website',
        },
        // @ts-expect-error `cf` is a Cloudflare Workers-only fetch option
        cf: { cacheTtl: 60, cacheEverything: true },
      })

      if (!response.ok) {
        return {
          manifest: null,
          examples: FALLBACK_EXAMPLES,
          baseUrl: EXAMPLES_BASE_URL,
          live: false,
          error:
            response.status === 404 || response.status === 403
              ? null
              : `Manifest returned HTTP ${response.status}`,
        }
      }

      const manifest = (await response.json()) as ExamplesManifest
      if (
        !manifest ||
        !Array.isArray(manifest.examples) ||
        manifest.examples.length === 0
      ) {
        return {
          manifest: null,
          examples: FALLBACK_EXAMPLES,
          baseUrl: EXAMPLES_BASE_URL,
          live: false,
          error: null,
        }
      }

      return {
        manifest,
        examples: manifest.examples,
        baseUrl: manifest.baseUrl || EXAMPLES_BASE_URL,
        live: true,
        error: null,
      }
    } catch {
      return {
        manifest: null,
        examples: FALLBACK_EXAMPLES,
        baseUrl: EXAMPLES_BASE_URL,
        live: false,
        error: 'Unable to reach examples.crossswift.dev right now.',
      }
    }
  }
)
