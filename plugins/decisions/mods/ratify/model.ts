import type { Decision, RatifyView } from '../../types'

export const RATIFY = 'Ratify'
export const CHALLENGE = 'Challenge'

type Ratification = { ratify: string }

function parse(text: string): { decisions: Decision[]; ratified: Set<string>; superseded: Set<string> } {
  const decisions: Decision[] = []
  const ratified = new Set<string>()
  for (const line of text.split('\n')) {
    if (!line.trim()) continue
    try {
      const row = JSON.parse(line) as Partial<Decision & Ratification>
      if (row.ratify) ratified.add(row.ratify)
      else if (row.id) decisions.push({ id: row.id, date: row.date ?? '', kind: row.kind ?? '', decision: row.decision ?? '', why: row.why ?? '', accountable: row.accountable ?? '', supersedes: row.supersedes ?? '' })
    } catch {
      // A torn last line (a write in progress) is skipped; the next refresh reads it whole.
    }
  }

  return { decisions, ratified, superseded: new Set(decisions.map(d => d.supersedes).filter(Boolean)) }
}

// Calls Claude made that the user has not confirmed (Accountable lead, not ratified, not superseded), and the
// text of each decision they replace.
export function ratifyView(slug: string, text: string): RatifyView {
  const { decisions, ratified, superseded } = parse(text)
  const unratified = decisions.filter(d => d.accountable === 'lead' && !ratified.has(d.id) && !superseded.has(d.id))
  const wanted = new Set(unratified.map(d => d.supersedes).filter(Boolean))

  return { slug, unratified, replaced: Object.fromEntries(decisions.filter(d => wanted.has(d.id)).map(d => [d.id, d.decision])) }
}

// The log this session is bound to: the first log whose sessions file lists it.
export function boundSlug(sessions: Record<string, string>, sid: string): string | undefined {
  return Object.keys(sessions).find(slug => sessions[slug]!.split('\n').includes(sid))
}

// A log with a writers file takes ratifications only from the sessions in it.
export const mayWrite = (writers: string | undefined, sid: string) => writers === undefined || writers.split('\n').includes(sid)

export const unratifiedLabel = (n: number) => `${n} unratified`

const oneLine = (s: string) => s.replace(/\s+/g, ' ').trim()

// One AskUserQuestion per decision, holding what the person needs to decide without opening the log:
// the call, its recorded reason, its kind, who is accountable, its date, and what it replaces.
export function reviewQuestion(d: Decision, replaced: string | undefined, index: number, total: number): string {
  const meta = [d.kind ? `${d.kind} call` : 'call', `accountable: ${d.accountable || 'unknown'}`, d.date ? `recorded ${d.date}` : ''].filter(Boolean).join(', ')
  const lines = [
    `${d.id} (${index + 1} of ${total}): ${oneLine(d.decision)}`,
    `Why: ${oneLine(d.why) || 'no reason recorded'}`,
    `${meta.charAt(0).toUpperCase()}${meta.slice(1)}.`,
  ]
  if (d.supersedes) lines.push(`Replaces ${d.supersedes}${replaced ? `: ${oneLine(replaced)}` : ''}.`)
  lines.push(`Skipping leaves ${d.id} unratified for the user to decide later; Claude must not decide it.`)
  lines.push(`Ratify ${d.id}?`)

  return lines.join('\n')
}

export type ReviewAnswer = { kind: 'ratify' } | { kind: 'challenge' } | { kind: 'skip' } | { kind: 'note'; text: string }

// The dialog answers with a label, or the text typed under Other: that text is a note to Claude about this call.
// No answer (the dialog's own Skip button) leaves the call unratified for the person to come back to.
export function readAnswer(answer: string | undefined): ReviewAnswer {
  if (answer === RATIFY) return { kind: 'ratify' }
  if (answer === CHALLENGE) return { kind: 'challenge' }
  if (!answer?.trim() || /^skip(ped)?$/i.test(answer.trim())) return { kind: 'skip' }

  return { kind: 'note', text: answer.trim() }
}

export function challengePrompt(d: Decision): string {
  return [
    `I want to challenge ${d.id}, your unratified call: "${oneLine(d.decision)}"`,
    `Recorded why: ${oneLine(d.why) || 'none'}${d.kind ? ` (${d.kind})` : ''}, ${d.date}.`,
    'Before I decide, lay out the context: what led to the call, the options you weighed, and what already depends on it. Then ask me what I would change. Do not ratify or supersede it until I answer.',
  ].join('\n')
}

// Inside a Claude Project the coordinator's decisions.md memory file is how threads see the log.
export function memoryPrompt(ids: string[]): string {
  return `I ratified ${ids.join(', ')} from the ratify row. Rewrite the decisions.md project memory file from \`decisions.sh list\` so threads see ${ids.length === 1 ? 'it' : 'them'} as ratified.`
}

export function notePrompt(d: Decision, note: string): string {
  return [
    `About ${d.id}, your unratified call: "${oneLine(d.decision)}"`,
    `My answer when reviewing it: ${note}`,
    'Act on that: ratify, supersede or keep it open as my answer says, and ask me if it is unclear.',
  ].join('\n')
}
