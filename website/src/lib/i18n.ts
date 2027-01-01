export const locales = ['en', 'zh'] as const

export type Locale = (typeof locales)[number]

export const defaultLocale: Locale = 'en'

export const legalLocales = ['en', 'zh'] as const

export function legalLocale(locale: Locale) {
  return legalLocales.find(item => item === locale) ?? 'en'
}

export function staticPageLocales(pathname: string): readonly Locale[] {
  return pathname === '/legal/privacy' || pathname === '/legal/terms'
    ? legalLocales
    : locales
}

const localeTags: Record<Locale, string> = {
  en: 'en-US',
  zh: 'zh-CN',
}

export function localeTag(locale: Locale): string {
  return localeTags[locale]
}

export function isLocale(value: string): value is Locale {
  return locales.includes(value as Locale)
}

export function localePath(locale: Locale) {
  return localizedPath(locale, '/')
}

export function localizedPath(locale: Locale, pathname: string) {
  const normalizedPath = pathname.startsWith('/') ? pathname : `/${pathname}`
  if (locale === defaultLocale) return normalizedPath
  return normalizedPath === '/' ? `/${locale}` : `/${locale}${normalizedPath}`
}

export function localeFromPath(pathname: string): Locale {
  const segment = pathname.split('/')[1]
  return isLocale(segment) ? segment : defaultLocale
}

const sharedLanguages = {
  en: 'English',
  zh: '简体中文',
} as const

const messages = {
  en: {
    languageName: 'English',
    languages: sharedLanguages,
    metadata: {
      title: 'CrossSwift - Build SwiftUI apps for every platform',
      description:
        'CrossSwift pairs an Apple framework compatibility layer with crossxcodebuild so you can build SwiftUI apps for Windows, Linux, WebAssembly, Android, and HarmonyOS.',
    },
    header: {
      menu: 'Menu',
      openMenu: 'Open menu',
      closeMenu: 'Close menu',
      home: 'Home',
      features: 'Features',
      examples: 'Examples',
      docs: 'Docs',
      releases: 'Releases',
      blog: 'Blog',
      install: 'Install CLI',
      language: 'Language',
    },
    home: {
      badge: 'Open source · Cross-platform SwiftUI',
      releaseBadgeTag: 'Swift 6.4',
      releaseBadgeText: 'Windows, Linux, Wasm, Android & HarmonyOS',
      heroLine1: 'Build SwiftUI apps',
      heroLine2: 'for ',
      heroHighlight: 'every platform',
      heroDescription:
        'Keep import SwiftUI and your existing .xcodeproj. CrossSwift compiles your Swift sources and assets into native Windows, Linux, WebAssembly, Android, and HarmonyOS apps while Apple SDKs build macOS and iOS.',
      getStarted: 'Get started',
      tryExamples: 'Live demos',
      heroNote:
        'Supports SwiftUI, SwiftCompose (Android Material 3), SwiftArkUI (HarmonyOS), plus AppKit & UIKit shims',
      trustLabels: [
        'Non-Apple targets',
        'Apple shims',
        'GitHub Stars',
        'License',
      ],
      featuresEyebrow: 'Core capabilities',
      featuresTitle: 'One Swift codebase across desktop, mobile, and the web',
      featuresDescription:
        'Pair a platform-independent SwiftUI runtime with native platform hosts and a drop-in xcodebuild CLI.',
      featureItems: [
        {
          category: 'Native targets',
          title: 'Five non-Apple targets from one SwiftUI engine',
          details:
            'Render native WinUI 3 controls on Windows, GTK 4 on Linux, HTML/DOM & SVG in WebAssembly, Jetpack Compose on Android, and ArkUI on HarmonyOS — while macOS and iOS continue building with Apple SDKs.',
        },
        {
          category: 'CrossXcodeBuild',
          title: 'Build your existing .xcodeproj and .xcworkspace',
          details:
            'crossxcodebuild reads project.pbxproj, .xcconfig, Package.resolved, and Info.plist, adapts SwiftPM dependencies, and compiles .xcassets and .xcstrings catalogs for every destination.',
        },
        {
          category: 'Native UI frameworks',
          title: 'SwiftUI everywhere, plus SwiftCompose and SwiftArkUI',
          details:
            'Use SwiftUI targeting iOS 27 and macOS 27, or opt into SwiftCompose for native Android Material 3 and SwiftArkUI for native HarmonyOS — all backed by Swift state and CrossUIBridge.',
        },
        {
          category: 'Apple compatibility layer',
          title: '49 framework shims, AppKit, and programmatic UIKit',
          details:
            'Ship real apps with CrossFoundation, Combine, CoreGraphics, CryptoKit, Security Keychain, UniformTypeIdentifiers, CrossAppKit, and programmatic CrossUIKit without rewriting shared business logic.',
        },
        {
          category: 'Browser dev server',
          title: 'Preview SwiftUI in the browser with hot reload',
          details:
            'Run crossxcodebuild with generic/platform=Wasm dev on macOS or Linux to compile Swift to WebAssembly, serve a local preview at 127.0.0.1:8000, and live-reload as you edit Swift files.',
        },
      ],
      viewDocs: 'Read documentation',
      benefits: [
        {
          title: 'Keep Apple SDKs on macOS & iOS',
          description:
            'Your Apple builds stay untouched. CrossSwift only steps in for Windows, Linux, WebAssembly, Android, and HarmonyOS targets.',
        },
        {
          title: 'Pure-native platform hosts',
          description:
            'No bundled Chromium or custom rasterizer required for standard UI — desktop uses WinUI 3 and GTK 4, mobile uses Jetpack Compose and ArkUI.',
        },
        {
          title: 'AI & CI friendly toolchain',
          description:
            'Script builds with familiar -project, -scheme, -destination, and -showBuildSettings -json flags, plus built-in coding agent skills.',
        },
      ],
      stepsTitle: 'Go cross-platform in three steps',
      steps: [
        {
          title: 'Install crossxcodebuild',
          description:
            'Run the one-line installer on macOS, Linux, or Windows, or invoke swift run crossxcodebuild directly from the repository.',
        },
        {
          title: 'Pick your destination',
          description:
            'Point crossxcodebuild at your existing .xcodeproj or .xcworkspace and choose Windows, Linux, Wasm, Android, or HarmonyOS.',
        },
        {
          title: 'Build, preview, and ship',
          description:
            'Iterate live in the browser with Wasm hot reload or produce native .exe, GTK 4, .apk, and .hap deliverables.',
        },
      ],
      nativeCli:
        'Prebuilt crossxcodebuild binaries for macOS, Linux, and Windows',
      communityTitle: 'Open source, built in the open',
      communityDescription:
        'Explore the runtime, inspect API compatibility and platform divergences, browse desktop and mobile galleries, or contribute new SwiftUI and backend capabilities on GitHub.',
      viewGithub: 'View on GitHub',
      faqTitle: 'Frequently asked questions',
      faqs: [
        {
          question: 'What is CrossSwift?',
          answer:
            'CrossSwift is an open-source, unofficial compatibility layer and build toolchain (crossxcodebuild) that compiles SwiftUI apps — along with subsets of AppKit, UIKit, and 49 Apple framework shims — for Windows, Linux, WebAssembly, Android, and HarmonyOS.',
        },
        {
          question: 'Do I have to stop using Apple’s SwiftUI on macOS or iOS?',
          answer:
            'No. You keep import SwiftUI and build macOS and iOS apps directly against Apple’s native SDKs with Xcode. CrossSwift provides the SwiftUI facade and runtime on non-Apple targets.',
        },
        {
          question: 'Which target platforms and outputs are supported?',
          answer:
            'CrossSwift targets Windows (native .exe with WinUI 3 via NativeAPI), Linux (GTK 4 app via NativeAPI), WebAssembly (static HTML/DOM & SVG site), Android (Jetpack Compose project & APK), and HarmonyOS (ArkUI Stage project & HAP).',
        },
        {
          question: 'What are SwiftCompose and SwiftArkUI?',
          answer:
            'In addition to SwiftUI, CrossSwift offers SwiftCompose (native Android Material 3 Jetpack Compose screens written in Swift) and SwiftArkUI (native HarmonyOS ArkUI screens written in Swift), sharing CrossUIBridge with the runtime.',
        },
        {
          question: 'Are Storyboards, XIBs, or every Apple API supported?',
          answer:
            'Storyboards and XIBs are not supported, and CrossSwift implements a well-tested subset rather than full Apple SDK parity. Review the Compatibility table and Known Divergences docs before porting an app.',
        },
        {
          question: 'Is CrossSwift affiliated with Apple?',
          answer:
            'No. CrossSwift is an independent open-source project licensed under the MIT License and is unaffiliated with Apple.',
        },
      ],
      copied: 'Copied',
      copyCommand: 'Copy install command',
      platformDescriptions: [
        'Universal binary for Apple Silicon and Intel Macs.',
        'Prebuilt x86_64 binary for Windows.',
        'Prebuilt x86_64 binary for Linux.',
      ],
    },
    footer: {
      tagline: 'Build SwiftUI apps for every platform.',
      taglineSecond: 'Windows, Linux, WebAssembly, Android, and HarmonyOS.',
      disclaimer: 'Independent open-source project, unaffiliated with Apple.',
      columns: [
        {
          title: 'Project',
          links: [
            'Get started',
            'Features',
            'Examples',
            'Releases',
            'Blog',
            'GitHub',
          ],
        },
        {
          title: 'Resources',
          links: ['FAQ', 'Documentation', 'Support'],
        },
        {
          title: 'Legal',
          links: ['Terms of Service', 'Privacy Policy'],
        },
      ],
    },
  },
  zh: {
    languageName: '简体中文',
    languages: sharedLanguages,
    metadata: {
      title: 'CrossSwift - 让 SwiftUI 应用运行在全平台',
      description:
        'CrossSwift 提供 Apple 框架兼容层与 crossxcodebuild 命令行工具，让 SwiftUI 应用在 Windows、Linux、WebAssembly、Android 与 HarmonyOS 上原生运行。',
    },
    header: {
      menu: '菜单',
      openMenu: '打开菜单',
      closeMenu: '关闭菜单',
      home: '首页',
      features: '特性',
      examples: '在线示例',
      docs: '文档',
      releases: '更新日志',
      blog: '博客',
      install: '安装 CLI',
      language: '语言',
    },
    home: {
      badge: '开源 · 跨平台 SwiftUI',
      releaseBadgeTag: 'Swift 6.4',
      releaseBadgeText: '支持 Windows、Linux、Wasm、Android 与 HarmonyOS',
      heroLine1: '让 SwiftUI 应用',
      heroLine2: '原生运行在',
      heroHighlight: '全平台',
      heroDescription:
        '保留 import SwiftUI 与现有 .xcodeproj 工程。CrossSwift 直接编译你的 Swift 源码与资源，输出 Windows、Linux、WebAssembly、Android 和 HarmonyOS 应用，同时继续用 Apple SDK 构建 macOS 和 iOS。',
      getStarted: '快速开始',
      tryExamples: '在线示例',
      heroNote:
        '支持 SwiftUI、SwiftCompose（Android Material 3）、SwiftArkUI（鸿蒙原生），以及 AppKit 与代码构建的 UIKit',
      trustLabels: [
        '非 Apple 目标平台',
        'Apple 框架兼容层',
        'GitHub Stars',
        '开源协议',
      ],
      featuresEyebrow: '核心能力',
      featuresTitle: '一套 Swift 代码，覆盖桌面端、移动端与浏览器',
      featuresDescription:
        '将平台无关的声明式 SwiftUI 运行时、各平台原生宿主与兼容 xcodebuild 的命令行工具融为一体。',
      featureItems: [
        {
          category: '多端原生目标',
          title: '一套 SwiftUI 引擎，覆盖五大非 Apple 平台',
          details:
            '在 Windows 使用 WinUI 3、Linux 使用 GTK 4、浏览器使用 WebAssembly + HTML/SVG、Android 使用 Jetpack Compose、HarmonyOS 使用 ArkUI，macOS 与 iOS 则继续使用 Apple 原生 SDK。',
        },
        {
          category: 'CrossXcodeBuild',
          title: '直接构建现有 .xcodeproj 与 .xcworkspace',
          details:
            'crossxcodebuild 解析 project.pbxproj、.xcconfig、Package.resolved 和 Info.plist，自动适配 SwiftPM 依赖，并编译 .xcassets 资源目录与 .xcstrings 多语言文件。',
        },
        {
          category: '多框架自由选择',
          title: '通用 SwiftUI，也提供 SwiftCompose 与 SwiftArkUI',
          details:
            '既可使用面向 iOS 27 与 macOS 27 的 SwiftUI，也可在 Android 上导入 SwiftCompose（Material 3）或在鸿蒙上导入 SwiftArkUI，由同一套 Swift 状态与 CrossUIBridge 驱动。',
        },
        {
          category: 'Apple 框架兼容层',
          title: '49 个系统框架垫片、AppKit 与代码式 UIKit',
          details:
            '内置 CrossFoundation、Combine、CoreGraphics、CryptoKit、Security 钥匙串、UniformTypeIdentifiers，以及桌面端 CrossAppKit 与代码构建的 CrossUIKit，无需重写业务逻辑。',
        },
        {
          category: '浏览器热重载开发',
          title: '在浏览器中实时预览 SwiftUI 并体验热重载',
          details:
            '在 macOS 或 Linux 上运行 crossxcodebuild 的 Wasm dev 模式，即可将 Swift 编译为 WebAssembly 并在 127.0.0.1:8000 启动热重载预览，修改源码即时生效。',
        },
      ],
      viewDocs: '查看文档',
      benefits: [
        {
          title: 'macOS 与 iOS 保持原汁原味',
          description:
            'Apple 平台构建完全沿用官方 SDK 与 Xcode；CrossSwift 仅在编译非 Apple 目标平台时接管兼容层与宿主。',
        },
        {
          title: '真正的原生控件宿主',
          description:
            '无需打包完整浏览器内核：桌面端对接 WinUI 3 与 GTK 4，移动端对接 Jetpack Compose 与 ArkUI，兼顾体积与原生体验。',
        },
        {
          title: '贴合 CI 与编码智能体',
          description:
            '沿用熟悉的 -project、-scheme、-destination 与 -showBuildSettings -json 参数，并内置面向编码智能体的 CLI 技能包。',
        },
      ],
      stepsTitle: '三步将 SwiftUI 带到更多平台',
      steps: [
        {
          title: '安装 crossxcodebuild',
          description:
            '在 macOS、Linux 或 Windows 终端执行一行安装命令，或直接在仓库中通过 swift run crossxcodebuild 运行。',
        },
        {
          title: '指定目标平台',
          description:
            '指向现有的 .xcodeproj 或 .xcworkspace，通过 -destination 选择 Windows、Linux、Wasm、Android 或 HarmonyOS。',
        },
        {
          title: '调试、打包与交付',
          description:
            '使用 Wasm 热重载快速验证界面，或一键生成原生 .exe、GTK 4 应用、.apk 与 .hap 产物。',
        },
      ],
      nativeCli: '提供 macOS、Linux 与 Windows 预编译 crossxcodebuild 二进制',
      communityTitle: '完全开源，透明演进',
      communityDescription:
        '浏览运行时源码、查看 API 兼容性与已知差异文档、运行桌面与移动端组件示例，或在 GitHub 上参与讨论与贡献代码。',
      viewGithub: '前往 GitHub',
      faqTitle: '常见问题',
      faqs: [
        {
          question: 'CrossSwift 是什么？',
          answer:
            'CrossSwift 是一个独立的开源非官方项目，提供 Apple 框架兼容层与 crossxcodebuild 命令行工具，可将 SwiftUI（以及部分 AppKit、代码式 UIKit 和 49 个系统框架垫片）编译运行在 Windows、Linux、WebAssembly、Android 和 HarmonyOS 上。',
        },
        {
          question: '使用 CrossSwift 会影响我的 macOS 或 iOS 原生构建吗？',
          answer:
            '不会。你可以继续保留 import SwiftUI 并使用 Xcode 与 Apple 官方 SDK 构建 macOS 和 iOS 应用，CrossSwift 只在非 Apple 目标平台上提供兼容门面与运行时。',
        },
        {
          question: '目前支持哪些目标平台和构建产物？',
          answer:
            '支持 Windows（基于 NativeAPI / WinUI 3 的原生 .exe）、Linux（GTK 4 应用）、WebAssembly（HTML/DOM 与 SVG 静态站点）、Android（Jetpack Compose 工程与 APK）以及 HarmonyOS（ArkUI Stage 工程与 HAP）。',
        },
        {
          question: 'SwiftCompose 和 SwiftArkUI 与 SwiftUI 有什么区别？',
          answer:
            'SwiftUI 在跨平台场景中遵循 iOS 27 / macOS 27 交互与布局模型；如果你希望直接调用平台原生的 Android Material 3 或鸿蒙 ArkUI 组件，可以导入 SwiftCompose 或 SwiftArkUI，由 Swift 管理状态并通过 CrossUIBridge 驱动原生宿主。',
        },
        {
          question: '是否支持 Storyboard、XIB 或全部 Apple API？',
          answer:
            '暂不支持 Storyboard 和 XIB，API 覆盖也聚焦于实用且经过测试的子集，并不等同于完整 Apple SDK。迁移前建议先查阅 API 兼容性表与已知差异文档。',
        },
        {
          question: 'CrossSwift 与 Apple 有关联吗？',
          answer:
            '没有关联。CrossSwift 是采用 MIT 许可证发布的独立开源项目，与 Apple 无任何隶属或合作关系。',
        },
      ],
      copied: '已复制',
      copyCommand: '复制安装命令',
      platformDescriptions: [
        '提供 Apple Silicon 与 Intel 通用二进制。',
        '提供 Windows x86_64 预编译二进制。',
        '提供 Linux x86_64 预编译二进制。',
      ],
    },
    footer: {
      tagline: '让 SwiftUI 应用原生运行在全平台。',
      taglineSecond: '支持 Windows、Linux、WebAssembly、Android 与 HarmonyOS。',
      disclaimer: '独立的开源非官方项目，与 Apple 无关。',
      columns: [
        {
          title: '项目',
          links: [
            '快速开始',
            '核心特性',
            '在线示例',
            '更新日志',
            '博客',
            'GitHub',
          ],
        },
        {
          title: '资源',
          links: ['常见问题', '文档中心', '支持与帮助'],
        },
        {
          title: '法律条款',
          links: ['服务条款', '隐私政策'],
        },
      ],
    },
  },
} as const

export function getMessages(locale: Locale) {
  return messages[locale]
}

export function docsUrl(locale: Locale, gettingStarted = false) {
  return localizedPath(locale, gettingStarted ? '/docs/building' : '/docs')
}

export function homeLocaleRedirectScript() {
  return `(function () {
  var supported = ${JSON.stringify(locales)};
  var saved = window.localStorage.getItem('crossswift-locale');
  if (saved && supported.indexOf(saved) !== -1) {
    if (saved !== 'en') window.location.replace('/' + saved + window.location.hash);
    return;
  }
  var langs = navigator.languages || [navigator.language || ''];
  for (var i = 0; i < langs.length; i++) {
    var lang = String(langs[i]).toLowerCase();
    if (lang.startsWith('zh')) {
      window.location.replace('/zh' + window.location.hash);
      return;
    }
    if (lang.startsWith('en')) return;
  }
})();`
}
