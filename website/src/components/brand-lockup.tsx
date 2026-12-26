import { cn } from '@/lib/utils'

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
      <defs>
        <linearGradient id="cs-gradient-lockup" x1="0" y1="0" x2="1" y2="1">
          <stop stopColor="#D92D20" />
          <stop offset=".38" stopColor="#F05138" />
          <stop offset=".74" stopColor="#FB7136" />
          <stop offset="1" stopColor="#FF9F43" />
        </linearGradient>
      </defs>
      <title>CrossSwift</title>
      <g fill="url(#cs-gradient-lockup)">
        <path d="M16,108 L86,20 L112,20 L42,108 Z" />
        <path d="M16,20 L42,20 L58.89,41.23 L45.89,57.57 Z" />
        <path d="M69.11,86.77 L82.11,70.43 L112,108 L86,108 Z" />
      </g>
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
