export function thresholdOf(raw: unknown): number {
  const n = Number(raw ?? 0)

  return Number.isFinite(n) && n > 0 ? n : 0
}

export function contextLine(tokens: number, percent: number | undefined, at: string): string {
  return `${tokens}\t${percent ?? ''}\t${at}\n`
}

// leads rows are: sid, desktop id, role, name.
// A fifth column, written by `join --parent`, holds the parent lead's session id; older rows have four.
export type LeadRow = { sid: string; desktopId: string; role: string; parent: string }

export function parseLeads(leads: string): LeadRow[] {
  return leads
    .split('\n')
    .filter(Boolean)
    .map(line => {
      const [sid = '', desktopId = '', role = '', , parent = ''] = line.split('\t')

      return { sid, desktopId, role, parent: parent === '-' ? '' : parent }
    })
}

// children.tsv rows are: session (desktop id), repo, ticket, branch, pr, model, state; a header starts with #.
export const SESSION_LINK = 'claude://claude.ai/epitaxy/'

export type ChildRow = { session: string; state: string }

export function parseChildren(tsv: string): ChildRow[] {
  return tsv
    .split('\n')
    .filter(line => line && !line.startsWith('#'))
    .map(line => {
      const f = line.split('\t')

      return { session: f[0] ?? '', state: f[6] ?? '' }
    })
}

function usableId(id: string | undefined): string | undefined {
  return id && id !== '-' ? id : undefined
}

export type Line =
  | { kind: 'lead'; slug: string; role: 'lead' | 'sub-lead'; tokens: number | undefined; isOver: boolean; parentDesktopId: string | undefined }
  | { kind: 'child'; slug: string; state: string; leadDesktopId: string | undefined }

// A lead with a parent recorded is a sub-lead; a lead row with no parent is a lead.
// A child is a children.tsv row that is not a lead; its link goes to the ledger's first lead.
export function lineFor(
  slug: string,
  sid: string,
  desktopId: string | undefined,
  leads: LeadRow[],
  children: ChildRow[],
  tokens: number | undefined,
  threshold: number,
): Line | undefined {
  const own = children.find(c => c.session === sid || (desktopId !== undefined && c.session === desktopId))
  const lead = leads.find(l => l.sid === sid && l.role === 'lead')
  if (lead) {
    return {
      kind: 'lead',
      slug,
      role: lead.parent ? 'sub-lead' : 'lead',
      tokens,
      isOver: threshold > 0 && tokens !== undefined && tokens >= threshold,
      parentDesktopId: lead.parent ? usableId(leads.find(l => l.sid === lead.parent)?.desktopId) : undefined,
    }
  }
  if (own) {
    const first = leads.find(l => l.role === 'lead' && usableId(l.desktopId))

    return { kind: 'child', slug, state: own.state || 'running', leadDesktopId: first?.desktopId }
  }

  return undefined
}

export function formatTokens(tokens: number | undefined): string {
  if (tokens === undefined) return '…'

  return tokens >= 1000 ? `${Math.round(tokens / 1000)}k` : String(tokens)
}
