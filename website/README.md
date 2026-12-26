# CrossSwift Website

Official website and documentation portal for [CrossSwift](https://github.com/crossswift/crossswift), built with TanStack Start, Tailwind CSS, and Cloudflare Workers.

## Development

```bash
pnpm install
pnpm dev
```

Documentation pages are compiled directly from the parent repository's Markdown files (`../README.md`, `../README-ZH.md`, `../docs/`, `../Sources/SwiftCompose/README.md`, `../Sources/SwiftArkUI/README.md`, and `../skills/`) by `scripts/build-docs.mjs`. Blog posts live under `content/blog/` and are compiled by `scripts/build-blog.mjs`.

## Validation & Deployment

```bash
pnpm check-types
pnpm lint
pnpm build
pnpm deploy
```
