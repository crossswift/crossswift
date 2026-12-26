import { cn } from '@/lib/utils'

export function BrandIcon({ className }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 128 128"
      className={cn(className)}
      aria-hidden="true"
    >
      <defs>
        <linearGradient id="cs-gradient" x1="0" y1="0" x2="1" y2="1">
          <stop stopColor="#D92D20" />
          <stop offset=".38" stopColor="#F05138" />
          <stop offset=".74" stopColor="#FB7136" />
          <stop offset="1" stopColor="#FF9F43" />
        </linearGradient>
        <symbol id="cs-mark" viewBox="0 0 128 128">
          <path d="M16,108 L86,20 L112,20 L42,108 Z" />
          <path d="M16,20 L42,20 L58.89,41.23 L45.89,57.57 Z" />
          <path d="M69.11,86.77 L82.11,70.43 L112,108 L86,108 Z" />
        </symbol>
      </defs>
      <use href="#cs-mark" fill="url(#cs-gradient)" />
    </svg>
  )
}
