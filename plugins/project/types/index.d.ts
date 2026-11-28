export type LedgerView = {
  slug: string
  dir: string
  ledger: string
  status: string
  decisions: string[]
  unratified: string[]
  publishedUrl: string
  mtimeMs: number
}

export type StatusLine =
  | { kind: 'lead'; slug: string; role: 'lead' | 'sub-lead'; tokens: number | undefined; isOver: boolean; parentDesktopId: string | undefined }
  | { kind: 'child'; slug: string; state: string; leadDesktopId: string | undefined }

declare module 'claude-code' {
  interface PluginState {
    'project': { ledgerView: Shaped<LedgerView | null>; statusLine: Shaped<StatusLine | null>; compacting: Shaped<boolean> }
  }
}
