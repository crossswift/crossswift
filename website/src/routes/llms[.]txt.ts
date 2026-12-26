import { createFileRoute } from '@tanstack/react-router'
import { blogPath, getBlogPosts } from '@/lib/blog'
import {
  docsMarkdownPath,
  docsPath,
  getDocDescription,
  getDocsNav,
} from '@/lib/docs'
import { absoluteUrl, GITHUB_REPO_URL, SITE_URL } from '@/lib/seo'

function formatDocEntry(title: string, slug: string, indent = ''): string {
  const url = absoluteUrl(docsMarkdownPath('en', slug))
  const desc = getDocDescription('en', slug)
  return desc
    ? `${indent}- [${title}](${url}): ${desc}`
    : `${indent}- [${title}](${url})`
}

function buildLlmsTxt(): string {
  const lines: string[] = [
    '# CrossSwift',
    '',
    '> CrossSwift lets you build SwiftUI apps for Windows, Linux, WebAssembly, Android, and HarmonyOS. It pairs an Apple framework compatibility layer with `crossxcodebuild`, a command-line tool that reads existing `.xcodeproj` and `.xcworkspace` files while leaving macOS and iOS builds on Apple SDKs.',
    '',
    '## Key Facts',
    '',
    '- **UI Frameworks**: `SwiftUI` (targeting iOS 27 on mobile and macOS 27 on desktop), `SwiftCompose` (native Android Material 3 Jetpack Compose in Swift), and `SwiftArkUI` (native HarmonyOS ArkUI in Swift).',
    '- **Target Platforms (5 non-Apple)**: Windows (WinUI 3 via NativeAPI), Linux (GTK 4 via NativeAPI), WebAssembly (HTML/DOM & SVG), Android (Jetpack Compose & APK), and HarmonyOS (ArkUI Stage host & HAP).',
    '- **Compatibility Layer**: `CrossSwiftUIRuntime`, `CrossAppKit`, programmatic `CrossUIKit`, `CrossFoundation`, and 49 Apple framework shims (including `Combine`, `CoreGraphics`, `CryptoKit`, `Security`, `UniformTypeIdentifiers`, `OSLog`).',
    '- **Toolchain**: `crossxcodebuild` reads `project.pbxproj`, `.xcconfig`, `Package.resolved`, `Info.plist`, `.xcassets`, and `.xcstrings`.',
    '- **License**: MIT Open Source. Independent project unaffiliated with Apple.',
    '',
    '## Quick Install',
    '',
    `- macOS / Linux: \`curl -fsSL ${SITE_URL}/install.sh | sh\``,
    `- Windows (PowerShell): \`iwr ${SITE_URL}/install.ps1 -UseBasicParsing | iex\``,
    '',
    '## Common CLI Commands',
    '',
    '- `crossxcodebuild -list -json -project MyApp.xcodeproj` — List schemes in JSON',
    '- `crossxcodebuild -showBuildSettings -json -project MyApp.xcodeproj -scheme MyApp -destination generic/platform=Wasm` — Inspect resolved build settings',
    '- `crossxcodebuild -project Examples/XcodeDemo/XcodeDemo.xcodeproj -scheme XcodeDemo -destination generic/platform=Wasm -derivedDataPath build dev` — Run WebAssembly dev server with hot reload',
    '',
    '## AI-Friendly Resources',
    '',
    `- Full Documentation Bundle (single Markdown file): ${absoluteUrl('/llms-full.txt')}`,
    `- Documentation Markdown Index: ${absoluteUrl('/docs.md')} (append \`.md\` to any \`/docs/...\` or \`/zh/docs/...\` URL, or send \`Accept: text/markdown\`)`,
    `- Website: ${SITE_URL}/`,
    `- Documentation (English): ${absoluteUrl(docsPath('en', ''))}`,
    `- Documentation (Simplified Chinese): ${absoluteUrl(docsPath('zh', ''))}`,
    `- Releases: ${absoluteUrl('/releases')}`,
    `- Blog: ${absoluteUrl('/blog')}`,
    `- RSS Feed: ${absoluteUrl('/rss.xml')}`,
    `- GitHub: ${GITHUB_REPO_URL}`,
    '',
    '## Documentation Index',
    '',
  ]

  for (const item of getDocsNav('en')) {
    if (item.type === 'page') {
      lines.push(formatDocEntry(item.title, item.slug))
    } else {
      if (item.hasIndex) {
        lines.push(formatDocEntry(item.title, item.slug))
      } else {
        lines.push(`- ${item.title}`)
      }
      for (const child of item.children) {
        lines.push(formatDocEntry(child.title, child.slug, '  '))
      }
    }
  }

  const posts = getBlogPosts('en', { includeUnlisted: true })
  if (posts.length > 0) {
    lines.push('', '## Blog', '')
    for (const post of posts) {
      lines.push(
        `- [${post.title}](${absoluteUrl(blogPath('en', post.slug))}): ${post.description}`
      )
    }
  }

  return `${lines.join('\n')}\n`
}

export const Route = createFileRoute('/llms.txt')({
  server: {
    handlers: {
      GET: () =>
        new Response(buildLlmsTxt(), {
          headers: {
            'Content-Type': 'text/plain; charset=utf-8',
            'Cache-Control': 'public, max-age=3600, s-maxage=3600',
          },
        }),
    },
  },
})
