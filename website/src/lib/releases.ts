import { createServerFn } from '@tanstack/react-start'
import type { Root } from 'hast'
import rehypeStringify from 'rehype-stringify'
import remarkGfm from 'remark-gfm'
import remarkParse from 'remark-parse'
import remarkRehype from 'remark-rehype'
import { unified } from 'unified'
import { visit } from 'unist-util-visit'

export type ReleasePlatform = 'macos' | 'linux' | 'windows'
export type ReleaseArch = 'universal' | 'arm64' | 'x64'

export interface PublicReleaseAsset {
  name: string
  size: number
  contentType: string
  downloadUrl: string
  downloadCount: number
  platform: ReleasePlatform | null
  arch: ReleaseArch | null
  target: string | null
}

export interface PublicRelease {
  id: number
  tag: string
  version: string
  name: string
  body: string
  bodyHtml: string
  prerelease: boolean
  publishedAt: string | null
  htmlUrl: string
  assets: PublicReleaseAsset[]
}

export interface ReleasesLoaderData {
  releases: PublicRelease[]
  error: string | null
}

interface GithubReleaseAsset {
  name: string
  size: number
  content_type: string
  browser_download_url: string
  download_count: number
}

interface GithubRelease {
  id: number
  tag_name: string
  name: string | null
  body: string | null
  draft: boolean
  prerelease: boolean
  published_at: string | null
  html_url: string
  assets: GithubReleaseAsset[]
}

const markdownProcessor = unified()
  .use(remarkParse)
  .use(remarkGfm)
  .use(remarkRehype)
  .use(() => (tree: Root) => {
    const ancestors: number[] = []
    visit(tree, 'element', node => {
      if (!/^h[1-6]$/.test(node.tagName)) return
      const rank = Number(node.tagName[1])
      while (ancestors.length && ancestors[ancestors.length - 1] >= rank) {
        ancestors.pop()
      }
      ancestors.push(rank)
      node.tagName = `h${Math.min(3 + ancestors.length, 6)}`
    })
  })
  .use(rehypeStringify)

async function renderReleaseMarkdown(markdown: string): Promise<string> {
  const trimmed = markdown.trim()
  if (!trimmed) return ''
  const result = await markdownProcessor.process(trimmed)
  return String(result)
}

function classifyAsset(name: string): {
  platform: ReleasePlatform | null
  arch: ReleaseArch | null
  target: string | null
} {
  const lower = name.toLowerCase()
  if (lower.includes('macos')) {
    const arch: ReleaseArch = lower.includes('universal')
      ? 'universal'
      : lower.includes('arm64')
        ? 'arm64'
        : 'x64'
    return { platform: 'macos', arch, target: `macos-${arch}` }
  }
  if (lower.includes('linux')) {
    const arch: ReleaseArch =
      lower.includes('arm64') || lower.includes('aarch64') ? 'arm64' : 'x64'
    return {
      platform: 'linux',
      arch,
      target: arch === 'arm64' ? 'linux-arm64' : 'linux-x86_64',
    }
  }
  if (lower.includes('windows')) {
    const arch: ReleaseArch = lower.includes('arm64') ? 'arm64' : 'x64'
    return {
      platform: 'windows',
      arch,
      target: arch === 'arm64' ? 'windows-arm64' : 'windows-x86_64',
    }
  }
  return { platform: null, arch: null, target: null }
}

export const getReleases = createServerFn({ method: 'GET' }).handler(
  async (): Promise<ReleasesLoaderData> => {
    try {
      const response = await fetch(
        'https://api.github.com/repos/crossswift/crossswift/releases?per_page=30',
        {
          headers: {
            Accept: 'application/vnd.github+json',
            'User-Agent': 'crossswift-website',
          },
          // @ts-expect-error `cf` is a Cloudflare Workers-only fetch option
          cf: { cacheTtl: 600, cacheEverything: true },
        }
      )

      if (!response.ok) {
        return {
          releases: [],
          error: `Failed to load releases (${response.status}).`,
        }
      }

      const raw = (await response.json()) as GithubRelease[]
      const published = raw.filter(item => !item.draft)

      const releases = await Promise.all(
        published.map(async release => {
          const body = release.body ?? ''
          return {
            id: release.id,
            tag: release.tag_name,
            version: release.tag_name.replace(/^v/i, ''),
            name: release.name || release.tag_name,
            body,
            bodyHtml: await renderReleaseMarkdown(body),
            prerelease: release.prerelease,
            publishedAt: release.published_at,
            htmlUrl: release.html_url,
            assets: (release.assets ?? []).map(asset => {
              const info = classifyAsset(asset.name)
              return {
                name: asset.name,
                size: asset.size,
                contentType: asset.content_type,
                downloadUrl: asset.browser_download_url,
                downloadCount: asset.download_count,
                ...info,
              }
            }),
          }
        })
      )

      return { releases, error: null }
    } catch {
      return {
        releases: [],
        error: 'Unable to reach GitHub Releases right now.',
      }
    }
  }
)
