import { cn } from '@/lib/utils'
import { BrandMark } from './brand-icon'

interface BrandLockupProps {
  className?: string
}

export function BrandLockup({ className }: BrandLockupProps) {
  return (
    <svg
      viewBox="0 0 560 128"
      className={cn('text-foreground dark:text-slate-200', className)}
      role="img"
      aria-label="CrossSwift"
    >
      <title>CrossSwift</title>
      <BrandMark />
      <text
        x="134"
        y="96"
        fontFamily="system-ui, -apple-system, sans-serif"
        fontWeight="800"
        fontSize="88"
        letterSpacing="-0.058em"
        fill="currentColor"
      >
        crossswift
      </text>
    </svg>
  )
}
