// decisions.jsonl lines are a decision {id, date, kind, decision, why, accountable, ...} or a ratification {ratify, by, date}.
type Decision = { id: string; date: string; kind: string; decision: string; why: string; accountable: string; supersedes: string }
type Ratify = { ratify: string; by: string }

export const DECISION_LIMIT = 10

function parse(text: string): { decisions: Decision[]; ratified: Set<string>; superseded: Set<string> } {
  const decisions: Decision[] = []
  const ratified = new Set<string>()
  for (const line of text.split('\n')) {
    if (!line.trim()) continue
    try {
      const row = JSON.parse(line) as Partial<Decision & Ratify>
      if (row.ratify) ratified.add(row.ratify)
      else if (row.id) decisions.push({ id: row.id, date: row.date ?? '', kind: row.kind ?? '', decision: row.decision ?? '', why: row.why ?? '', accountable: row.accountable ?? '', supersedes: row.supersedes ?? '' })
    } catch {
      // A torn last line (a write in progress) is skipped; the next refresh reads it whole.
    }
  }

  return { decisions, ratified, superseded: new Set(decisions.map(d => d.supersedes).filter(Boolean)) }
}

// What a pane row shows of a decision.
export type DecisionItem = { id: string; date: string; kind: string; decision: string; why: string; accountable: string; supersedes: string }

const item = (d: Decision): DecisionItem => ({ id: d.id, date: d.date, kind: d.kind, decision: d.decision, why: d.why, accountable: d.accountable, supersedes: d.supersedes })

// The dim second line of a decision row.
export const decisionMeta = (d: DecisionItem) => [d.date, d.kind, `Accountable: ${d.accountable}`].filter(Boolean).join(' · ')

// Current decisions only, newest first, capped.
export function currentDecisions(text: string, limit = DECISION_LIMIT): DecisionItem[] {
  const { decisions, superseded } = parse(text)

  return decisions
    .filter(d => !superseded.has(d.id))
    .slice(-limit)
    .reverse()
    .map(item)
}

// Lead calls the user has not confirmed: Accountable lead, not ratified, not superseded.
export function unratifiedDecisions(text: string): DecisionItem[] {
  const { decisions, ratified, superseded } = parse(text)

  return decisions.filter(d => d.accountable === 'lead' && !ratified.has(d.id) && !superseded.has(d.id)).map(item)
}

// The text of each decision an unratified call replaces, by ID, so a review can show what the call changes.
export function replacedDecisions(text: string): Record<string, string> {
  const { decisions } = parse(text)
  const wanted = new Set(unratifiedDecisions(text).map(d => d.supersedes).filter(Boolean))

  return Object.fromEntries(decisions.filter(d => wanted.has(d.id)).map(d => [d.id, d.decision]))
}

// children.tsv rows: session, repo, ticket, branch, pr, model, state, title; a header starts with #.
export type ChildItem = { session: string; ticket: string; model: string; state: string; title: string }

export function parseChildRows(tsv: string): ChildItem[] {
  return tsv
    .split('\n')
    .filter(line => line.trim() && !line.startsWith('#'))
    .map(line => {
      const f = line.split('\t')

      return { session: f[0] ?? '', ticket: f[2] ?? '', model: f[5] ?? '', state: f[6] ?? '', title: f[7] ?? '' }
    })
}

// The Children tab's groups, in the order a person acts on them. Archived rows are left out.
export const CHILD_GROUPS = [
  { name: 'Waiting on you', states: ['waiting'] },
  { name: 'Working', states: ['running', ''] },
  { name: 'Ready for review', states: ['review'] },
  { name: 'Done', states: ['done'] },
] as const

export const DEFAULT_COLLAPSED = ['Done']

export type Group<T> = { name: string; items: T[] }

export function groupChildren(children: ChildItem[]): Group<ChildItem>[] {
  const known = new Set<string>(CHILD_GROUPS.flatMap(g => [...g.states]))
  const groups: Group<ChildItem>[] = CHILD_GROUPS.map(g => ({
    name: g.name,
    items: children.filter(c => (g.states as readonly string[]).includes(c.state)),
  }))
  const other = children.filter(c => c.state !== 'archived' && !known.has(c.state))
  if (other.length) groups.push({ name: 'Other', items: other })

  return groups.filter(g => g.items.length > 0)
}

export const childLabel = (c: ChildItem) => c.title || c.ticket || c.session

// The data rows of LEDGER.md's "Open questions" table: its first cell, the question.
export function openQuestions(ledger: string): string[] {
  const lines = ledger.split('\n')
  const start = lines.findIndex(l => /^##\s+Open questions\s*$/i.test(l))
  if (start < 0) return []
  const out: string[] = []
  for (const line of lines.slice(start + 1)) {
    if (/^#{1,2}\s/.test(line)) break
    if (!line.startsWith('|')) continue
    const cells = line.split('|').slice(1, -1).map(c => c.trim())
    const first = cells[0] ?? ''
    if (!first || /^:?-{2,}:?$/.test(first) || /^question$/i.test(first)) continue
    out.push(first)
  }

  return out
}

// A sub-lead is a leads row with a parent. sid is its desktop id when known (what a session link opens); name is the fourth column.
export function subLeads(leads: string): { sid: string; name: string }[] {
  return leads
    .split('\n')
    .map(l => l.split('\t'))
    .filter(f => f[2] === 'lead' && f[4] && f[4] !== '-')
    .map(f => ({ sid: f[1] && f[1] !== '-' ? f[1] : f[0] ?? '', name: f[3] || f[0] || '' }))
}

// MEMORY.md's index lines: `- [path](path) (type): description`.
export type MemoryEntry = { path: string; type: string; description: string }

export function parseMemoryIndex(text: string): MemoryEntry[] {
  const out: MemoryEntry[] = []
  for (const line of text.split('\n')) {
    const m = /^- \[([^\]]+)\]\([^)]*\) \(([^)]*)\): (.*)$/.exec(line)
    if (m) out.push({ path: m[1] ?? '', type: m[2] ?? '', description: m[3] ?? '' })
  }

  return out
}

// A file's age as the Context pane shows it: 3m, 5h, 2d.
export function age(mtimeMs: number, now: number): string {
  const s = Math.max(0, Math.round((now - mtimeMs) / 1000))
  if (s < 3600) return `${Math.max(1, Math.round(s / 60))}m`
  if (s < 86_400) return `${Math.round(s / 3600)}h`

  return `${Math.round(s / 86_400)}d`
}

// A markdown link to a file on disk: Markdown draws `file:` links on every surface; Link draws only `https:` on the desktop.
export function fileLink(label: string, path: string): string {
  const safe = label.replace(/[[\]\\]/g, '\\$&')

  return `[${safe}](${encodeURI(`file://${path}`).replace(/[()]/g, c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`)})`
}

// A memory file as the preview shows it: frontmatter dropped, capped to what one drawing holds.
export const PREVIEW_MAX = 60_000

export function previewText(text: string): string {
  const body = text.replace(/^---\n[\s\S]*?\n---\n+/, '')

  return body.length > PREVIEW_MAX ? `${body.slice(0, PREVIEW_MAX)}\n\n_… cut at ${PREVIEW_MAX} characters._` : body
}

const cell = (v: string) => v.replace(/[\r\n]+/g, ' ').replace(/\|/g, '\\|')

// Current decisions as a markdown table, newest first; unratified lead calls flagged in the ID cell.
export function decisionsTable(decisions: DecisionItem[], unratified: ReadonlySet<string>): string {
  const rows = decisions.map(d => `| **${d.id}**${unratified.has(d.id) ? ' ⚑' : ''} | ${cell(d.decision)} | ${cell(d.accountable)} | ${d.date} |`)

  return ['| ID | Decision | Accountable | Date |', '|---|---|---|---|', ...rows].join('\n')
}

// What Challenge submits to the lead: the call and its recorded reason, and a request for the context behind it.
export function challengePrompt(d: DecisionItem): string {
  return [
    `I want to challenge ${d.id}, your unratified lead call: "${d.decision}"`,
    `Recorded why: ${d.why || 'none'}${d.kind ? ` (${d.kind})` : ''}, ${d.date}.`,
    'Before I decide, lay out the context: what led to the call, the options you weighed, and what already depends on it. Then ask me what I would change. Do not ratify or supersede it until I answer.',
  ].join('\n')
}

// An open question's stable ID (Q<n>, given by `ledger.sh`) and its text, as the pane shows it: `**Q3** text`.
export function questionMarkdown(q: string): string {
  const m = /^(Q\d+)\b[\s:.·-]*(.*)$/.exec(q)

  return m ? `**${m[1]}** ${m[2]}` : q
}

// The two lines a minimized pane (a desktop widget) shows: the slug, then the sections' counts that need the person.
export function widgetGlance(v: { slug: string; children: ChildItem[]; unratified: DecisionItem[]; openQuestions: string[] }): { title: string; detail: string } {
  const live = v.children.filter(c => c.state !== 'archived')
  const done = live.filter(c => c.state === 'done').length
  const waiting = live.filter(c => c.state === 'waiting').length
  const parts = [
    `${done}/${live.length} done`,
    waiting ? `${waiting} waiting on you` : '',
    v.unratified.length ? `${v.unratified.length} unratified` : '',
    v.openQuestions.length ? `${v.openQuestions.length} open questions` : '',
  ]

  return { title: v.slug, detail: parts.filter(Boolean).join(' · ') }
}
