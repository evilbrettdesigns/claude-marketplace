export type LedgerDecision = { id: string; date: string; kind: string; decision: string; accountable: string }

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
  openQuestions: string[]
  publishedUrl: string
  guard: boolean
  mtimeMs: number
}

// What the person toggled in the pane: the tab and the collapsed groups.
export type LedgerPaneUi = { tab: 'children' | 'context'; collapsed: string[] }

export type StatusLine =
  | { kind: 'lead'; slug: string; role: 'lead' | 'sub-lead'; parentDesktopId: string | undefined }
  | { kind: 'child'; slug: string; state: string; leadDesktopId: string | undefined }

declare module 'claude-code' {
  interface PluginState {
    'project': { ledgerView: Shaped<LedgerView | null>; ledgerPaneUi: Shaped<LedgerPaneUi>; statusLine: Shaped<StatusLine | null> }
  }
}
