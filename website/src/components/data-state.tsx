import { AlertCircleIcon, DatabaseIcon, LoaderCircleIcon } from 'lucide-react'
import type { ReactNode } from 'react'

export function LoadingState({ label = '正在加载数据' }: { label?: string }) {
  return (
    <div className="flex min-h-48 items-center justify-center gap-2 text-sm text-muted-foreground">
      <LoaderCircleIcon className="size-4 animate-spin" />
      {label}
    </div>
  )
}

export function EmptyState({
  title,
  description,
  action,
}: {
  title: string
  description: string
  action?: ReactNode
}) {
  return (
    <div className="flex min-h-48 flex-col items-center justify-center px-6 text-center">
      <DatabaseIcon className="mb-3 size-7 text-muted-foreground/60" />
      <p className="text-sm font-medium">{title}</p>
      <p className="mt-1 max-w-md text-sm text-muted-foreground">
        {description}
      </p>
      {action && <div className="mt-4">{action}</div>}
    </div>
  )
}

export function ErrorState({ error: _error }: { error: unknown }) {
  return (
    <div className="flex min-h-48 flex-col items-center justify-center px-6 text-center">
      <AlertCircleIcon className="mb-3 size-7 text-destructive" />
      <p className="text-sm font-medium">无法读取数据</p>
      <p className="mt-1 max-w-lg text-sm text-muted-foreground">
        请检查 API 服务与数据库连接后重试。
      </p>
    </div>
  )
}
