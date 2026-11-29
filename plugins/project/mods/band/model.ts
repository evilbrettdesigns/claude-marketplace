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
  | { kind: 'lead'; slug: string; role: 'lead' | 'sub-lead'; parentDesktopId: string | undefined }
  | { kind: 'child'; slug: string; state: string; leadDesktopId: string | undefined }

// A lead with a parent recorded is a sub-lead; a lead row with no parent is a lead.
// A child is a children.tsv row that is not a lead; its link goes to the ledger's first lead.
export function lineFor(
  slug: string,
  sid: string,
  desktopId: string | undefined,
  leads: LeadRow[],
  children: ChildRow[],
): Line | undefined {
  const own = children.find(c => c.session === sid || (desktopId !== undefined && c.session === desktopId))
  const lead = leads.find(l => l.sid === sid && l.role === 'lead')
  if (lead) {
    return {
      kind: 'lead',
      slug,
      role: lead.parent ? 'sub-lead' : 'lead',
      parentDesktopId: lead.parent ? usableId(leads.find(l => l.sid === lead.parent)?.desktopId) : undefined,
    }
  }
  if (own) {
    const first = leads.find(l => l.role === 'lead' && usableId(l.desktopId))

    return { kind: 'child', slug, state: own.state || 'running', leadDesktopId: first?.desktopId }
  }

  return undefined
}

// The role as every surface names it: LEAD, SUB or CHILD.
export const roleName = (l: Line) => (l.kind === 'child' ? 'CHILD' : l.role === 'sub-lead' ? 'SUB' : 'LEAD')

// The band's left side: `slug | ROLE`, a child's state after its role.
export const bandLabel = (l: Line) => `${l.slug} | ${roleName(l)}${l.kind === 'child' && l.state ? ` · ${l.state}` : ''}`
