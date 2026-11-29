// What a right-click row hands the lead: the picked text as a quote, and how to file it.
export type MemoryKind = 'decision' | 'gotcha' | 'requirement'

export const MENU_ROWS: readonly { kind: MemoryKind; label: string; hint: string }[] = [
  { kind: 'decision', label: 'Record as decision', hint: 'project · decisions.jsonl' },
  { kind: 'gotcha', label: 'Save as gotcha', hint: 'project · memory/gotchas.md' },
  { kind: 'requirement', label: 'Save as requirement', hint: 'project · memory/requirements.md' },
]

// A quote longer than this is cut, so a whole transcript selected by accident does not become one prompt.
export const QUOTE_MAX = 4000

export function quote(text: string): string {
  const cut = text.length > QUOTE_MAX ? `${text.slice(0, QUOTE_MAX)} …` : text

  return cut
    .trim()
    .split('\n')
    .map(l => `> ${l}`)
    .join('\n')
}

const ASK = {
  decision:
    'Record this as a settled decision in the project ledger with `ledger.sh decide`. Take the why, the kind and who is accountable from our conversation; if any of them is unclear, ask me before recording, and do not record it as mine unless I said it.',
  gotcha:
    'Save this as a gotcha in project memory (memory/gotchas.md): one bullet with what goes wrong, the cause and the way around it. Re-read the file just before writing and add only the bullet, then run `ledger.sh memory`.',
  requirement:
    'Save this as a requirement in project memory (memory/requirements.md): one bullet with what, who asked and a link to where it was asked, if there is one. Re-read the file just before writing and add only the bullet, then run `ledger.sh memory`.',
} as const

export function memoryPrompt(kind: MemoryKind, text: string): string {
  return `${ASK[kind]}\n\n${quote(text)}`
}
