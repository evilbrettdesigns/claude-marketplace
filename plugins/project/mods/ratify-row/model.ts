import type { LedgerDecision } from '../../types'

export const RATIFY = 'Ratify'
export const CHALLENGE = 'Challenge'

// The row's summary: how many calls wait, and their IDs (at most four, then a count).
export function rowSummary(unratified: readonly LedgerDecision[]): { title: string; ids: string } {
  const ids = unratified.map(d => d.id)
  const shown = ids.length > 4 ? `${ids.slice(0, 4).join(', ')} +${ids.length - 4}` : ids.join(', ')

  return { title: `${ids.length} unratified ${ids.length === 1 ? 'decision' : 'decisions'}`, ids: shown }
}

const oneLine = (s: string) => s.replace(/\s+/g, ' ').trim()

// One AskUserQuestion per decision, holding what the person needs to decide without opening the ledger:
// the call, its recorded reason, its kind, who is accountable, its date, and what it replaces.
export function reviewQuestion(d: LedgerDecision, replaced: string | undefined, index: number, total: number): string {
  const meta = [d.kind ? `${d.kind} call` : 'call', `accountable: ${d.accountable || 'unknown'}`, d.date ? `recorded ${d.date}` : ''].filter(Boolean).join(', ')
  const lines = [
    `${d.id} (${index + 1} of ${total}): ${oneLine(d.decision)}`,
    `Why: ${oneLine(d.why) || 'no reason recorded'}`,
    `${meta.charAt(0).toUpperCase()}${meta.slice(1)}.`,
  ]
  if (d.supersedes) lines.push(`Replaces ${d.supersedes}${replaced ? `: ${oneLine(replaced)}` : ''}.`)
  lines.push(`Skipping leaves ${d.id} unratified for the user to decide later; the lead must not decide it.`)
  lines.push(`Ratify ${d.id}?`)

  return lines.join('\n')
}

export type ReviewAnswer = { kind: 'ratify' } | { kind: 'challenge' } | { kind: 'skip' } | { kind: 'note'; text: string }

// The dialog answers with a label, or the text typed under Other: that text is a note for the lead about this call.
// No answer (the dialog's own Skip button) leaves the call unratified for the person to come back to.
export function readAnswer(answer: string | undefined): ReviewAnswer {
  if (answer === RATIFY) return { kind: 'ratify' }
  if (answer === CHALLENGE) return { kind: 'challenge' }
  if (!answer?.trim() || /^skip(ped)?$/i.test(answer.trim())) return { kind: 'skip' }

  return { kind: 'note', text: answer.trim() }
}

export function notePrompt(d: LedgerDecision, note: string): string {
  return [
    `About ${d.id}, your unratified lead call: "${oneLine(d.decision)}"`,
    `My answer when reviewing it: ${note}`,
    'Act on that: ratify, supersede or keep it open as my answer says, and ask me if it is unclear.',
  ].join('\n')
}
