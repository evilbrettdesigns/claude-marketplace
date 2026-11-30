export type LedgerDecision = { id: string; date: string; kind: string; decision: string; why: string; accountable: string; supersedes: string }

export type LedgerChild = { session: string; ticket: string; model: string; state: string; title: string }

export type LedgerView = {
  slug: string
  dir: string
  ledger: string
  memory: { path: string; type: string; description: string; mtimeMs: number }[]
  children: LedgerChild[]
  subLeads: { sid: string; name: string }[]
  decisions: LedgerDecision[]
  unratified: LedgerDecision[]
  // The decision text each unratified call replaces, by ID.
  replaced: Record<string, string>
  openQuestions: string[]
  publishedUrl: string
  guard: boolean
  mtimeMs: number
}

// What the person toggled in the pane: the tab and the collapsed groups.
export type LedgerPaneUi = {
  tab: 'children' | 'context'
  collapsed: string[]
  // A memory file read into the pane. The desktop refuses file: links outside the session's folders, and the ledger is under ~/.claude.
  preview: { title: string; path: string; text: string } | null
}

export type StatusLine =
  | { kind: 'lead'; slug: string; role: 'lead' | 'sub-lead'; parentDesktopId: string | undefined }
  | { kind: 'child'; slug: string; state: string; leadDesktopId: string | undefined }

declare module 'claude-code' {
  interface PluginState {
    'project': { ledgerView: Shaped<LedgerView | null>; ledgerPaneUi: Shaped<LedgerPaneUi>; statusLine: Shaped<StatusLine | null> }
  }
}
