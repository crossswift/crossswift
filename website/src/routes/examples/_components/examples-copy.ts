import type { ExampleCategory, ExampleViewport } from '@/lib/examples'
import type { Locale } from '@/lib/i18n'

const examplesCopy = {
  en: {
    metaTitle: 'Live Examples - CrossSwift',
    metaDescription:
      'Run CrossSwift SwiftUI apps live in your browser. Every example is compiled from Swift to WebAssembly on every commit and hosted on Cloudflare R2.',
    detailMetaTitle: (title: string) => `${title} - CrossSwift Examples`,
    eyebrow: 'Live WebAssembly Demos',
    title: 'Run SwiftUI directly in the browser',
    description:
      'Every example in the CrossSwift repository is automatically compiled from unmodified SwiftUI to WebAssembly on each commit to main and served from examples.crossswift.dev.',
    builtFrom: 'Latest build',
    updatedAt: 'Updated',
    totalExamples: (count: number) => `${count} live apps`,
    browseGithub: 'Browse Examples/ on GitHub',
    buildGuide: 'Wasm build guide',
    categories: {
      all: 'All',
      showcase: 'Showcase',
      gallery: 'Galleries',
      app: 'Apps',
      minimal: 'Minimal',
    } as Record<'all' | ExampleCategory, string>,
    viewports: {
      desktop: 'Desktop',
      mobile: 'Mobile',
      compact: 'Compact',
    } as Record<ExampleViewport, string>,
    windowModeDesktop: 'Multi-window',
    windowModeSingle: 'Single window',
    wasmSizeLabel: 'Wasm',
    bundleSizeLabel: 'Bundle',
    reload: 'Reload',
    openStandalone: 'Open standalone',
    dedicatedPage: 'Permalink',
    viewSource: 'Source',
    previewHere: 'Preview',
    loadingTitle: 'Loading WebAssembly app…',
    loadingHint:
      'Streaming zstd-compressed Swift Wasm binary from examples.crossswift.dev.',
    pendingBannerTitle: 'First automated publish is pending',
    pendingBannerDescription:
      'The R2 hosting pipeline is configured at examples.crossswift.dev. Once the Publish Examples workflow finishes on main, every app below will load live here.',
    allExamplesTitle: 'All WebAssembly examples',
    allExamplesDescription:
      'Pick any app to launch it in the live stage above, open its dedicated page, or inspect the Swift source.',
    backToExamples: 'All examples',
    backHome: 'Back to CrossSwift',
    runLocallyTitle: 'Run locally with hot reload',
    notFoundTitle: 'Example not found',
    notFoundDescription:
      'That example slug is not in the current WebAssembly catalog.',
  },
  zh: {
    metaTitle: '在线示例 - CrossSwift',
    metaDescription:
      '直接在浏览器中体验 CrossSwift 编译的 SwiftUI 应用。每个示例在每次提交到 main 后自动编译为 WebAssembly 并发布到 Cloudflare R2。',
    detailMetaTitle: (title: string) => `${title} - CrossSwift 在线示例`,
    eyebrow: 'WebAssembly 在线体验',
    title: '在浏览器中直接运行 SwiftUI',
    description:
      '仓库中所有支持 WebAssembly 的 SwiftUI 示例都会在每次提交到 main 时自动编译打包，并通过 examples.crossswift.dev 在线提供实时预览。',
    builtFrom: '最新构建',
    updatedAt: '更新于',
    totalExamples: (count: number) => `共 ${count} 个在线示例`,
    browseGithub: '在 GitHub 浏览 Examples/',
    buildGuide: 'Wasm 构建文档',
    categories: {
      all: '全部',
      showcase: '精选展示',
      gallery: '组件馆',
      app: '完整应用',
      minimal: '极简入门',
    } as Record<'all' | ExampleCategory, string>,
    viewports: {
      desktop: '桌面视图',
      mobile: '手机视图',
      compact: '紧凑视图',
    } as Record<ExampleViewport, string>,
    windowModeDesktop: '多窗口',
    windowModeSingle: '单窗口',
    wasmSizeLabel: 'Wasm',
    bundleSizeLabel: '总产物',
    reload: '重新加载',
    openStandalone: '新标签打开',
    dedicatedPage: '独立页面',
    viewSource: '查看源码',
    previewHere: '在线预览',
    loadingTitle: '正在加载 WebAssembly 应用…',
    loadingHint: '正从 examples.crossswift.dev 流式加载并解压 zstd Wasm 模块。',
    pendingBannerTitle: '等待首次自动发布',
    pendingBannerDescription:
      'examples.crossswift.dev 托管环境已就绪。待 main 分支的 Publish Examples 工作流运行完成后，下方全部示例将自动上线并可交互预览。',
    allExamplesTitle: '全部 WebAssembly 示例',
    allExamplesDescription:
      '点击任意卡片即可在上方实时沙盒中切换预览、打开独立分享页，或直接阅读对应的 SwiftUI 源码。',
    backToExamples: '返回全部示例',
    backHome: '返回 CrossSwift 首页',
    runLocallyTitle: '本地热重载运行',
    notFoundTitle: '未找到该示例',
    notFoundDescription: '当前 WebAssembly 示例目录中不包含此示例标识。',
  },
} as const

export function getExamplesCopy(locale: Locale) {
  return examplesCopy[locale]
}
