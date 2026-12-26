import { cn } from '@/lib/utils'

export function BrandMark() {
  return (
    <g fill="#F44D29">
      <path d="M6 85 L38 33 Q48 16 68 16 H122 L100 44 H70 Z" />
      <path d="M122 43 L90 95 Q80 112 60 112 H6 L28 84 H58 Z" />
    </g>
  )
}

export function BrandIcon({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 128 128" className={cn(className)} aria-hidden="true">
      <BrandMark />
    </svg>
  )
}
