const DECISION = /^- \*\*D\d+\*\* /
const RATIFIED = /^- Ratified · [^·]+· (D\d+) · /
const LEAD_CALL = /^lead([ (,.]|$)/

export const DECISION_LIMIT = 10

export function decisionId(line: string): string | undefined {
  return /^- \*\*(D\d+)\*\*/.exec(line)?.[1]
}

const MARKER = ' Accountable: '
const num = (id: string) => Number(id.slice(1))

// Same rule as ledger.sh: structured fields sit after the last " Accountable: "; a row without one is all tail (legacy).
function tail(row: string): { text: string; isLegacy: boolean } {
  const i = row.lastIndexOf(MARKER)

  return i < 0 ? { text: row, isLegacy: true } : { text: row.slice(i + 1), isLegacy: false }
}

function accountable(row: string): string {
  const t = tail(row)
  if (t.isLegacy) return ''

  return /^Accountable: ([^.]*)/.exec(t.text)?.[1] ?? ''
}

// Legacy rows count only a trailing Supersedes, as in ledger.sh.
function superseded(lines: string[]): Set<string> {
  const ids = new Set<string>()
  const list = String.raw`D\d+(?:(?: *, *| and | *; *)D\d+)*`
  for (const line of lines) {
    const t = tail(line)
    const re = t.isLegacy ? new RegExp(String.raw`Supersedes (${list})\.? *$`) : new RegExp(`Supersedes (${list})`)
    const id = decisionId(line)
    for (const d of re.exec(t.text)?.[1]?.match(/D\d+/g) ?? []) {
      if (id && num(id) > num(d)) ids.add(d)
    }
  }

  return ids
}

// Current decisions only, newest first, capped.
export function currentDecisions(text: string, limit = DECISION_LIMIT): string[] {
  const rows = text.split('\n').filter(line => DECISION.test(line))
  const gone = superseded(rows)

  return rows
    .filter(row => !gone.has(decisionId(row) ?? ''))
    .slice(-limit)
    .reverse()
}

// Lead calls the user has not confirmed: Accountable: lead, with no later Ratified line.
export function unratifiedDecisions(text: string): string[] {
  const lines = text.split('\n')
  const ratified = new Set<string>()
  for (const line of lines) {
    const id = RATIFIED.exec(line)?.[1]
    if (id) ratified.add(id)
  }
  const rows = lines.filter(line => DECISION.test(line))
  const gone = superseded(rows)

  return rows.filter(row => {
    const id = decisionId(row) ?? ''

    return LEAD_CALL.test(accountable(row)) && !ratified.has(id) && !gone.has(id)
  })
}

export function paneMarkdown(v: { status: string; decisions: string[]; unratified: string[]; publishedUrl: string }): string {
  const parts: string[] = []
  parts.push(v.publishedUrl ? `Published: ${v.publishedUrl}` : '_Not published._')
  parts.push(v.status.trim() ? v.status.trim() : '_STATUS.md missing. Run `ledger.sh status`._')
  parts.push(`## Unratified lead calls\n\n${v.unratified.length ? v.unratified.join('\n') : '_none_'}`)
  parts.push(`## Current decisions\n\n${v.decisions.length ? v.decisions.join('\n') : '_none_'}`)

  return parts.join('\n\n')
}
