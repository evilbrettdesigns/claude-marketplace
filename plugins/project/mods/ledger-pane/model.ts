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

const format = (d: Decision) => `- **${d.id}** · ${d.date} · ${d.kind ? `${d.kind} · ` : ''}${d.decision} Accountable: ${d.accountable}.`

// Current decisions only, newest first, capped.
export function currentDecisions(text: string, limit = DECISION_LIMIT): string[] {
  const { decisions, superseded } = parse(text)

  return decisions
    .filter(d => !superseded.has(d.id))
    .slice(-limit)
    .reverse()
    .map(format)
}

// Lead calls the user has not confirmed: Accountable lead, not ratified, not superseded.
export function unratifiedDecisions(text: string): string[] {
  const { decisions, ratified, superseded } = parse(text)

  return decisions.filter(d => d.accountable === 'lead' && !ratified.has(d.id) && !superseded.has(d.id)).map(format)
}

export function paneMarkdown(v: { status: string; decisions: string[]; unratified: string[]; publishedUrl: string }): string {
  const parts: string[] = []
  parts.push(v.publishedUrl ? `Published: ${v.publishedUrl}` : '_Not published._')
  parts.push(v.status.trim() ? v.status.trim() : '_STATUS.md missing. Run `ledger.sh status`._')
  parts.push(`## Unratified lead calls\n\n${v.unratified.length ? v.unratified.join('\n') : '_none_'}`)
  parts.push(`## Current decisions\n\n${v.decisions.length ? v.decisions.join('\n') : '_none_'}`)

  return parts.join('\n\n')
}
