import { describe, expect, test } from 'claude-code/testing'

import { currentDecisions, paneMarkdown, unratifiedDecisions } from '../model'

const text = [
  '# Decisions',
  '- **D1** · 2026-11-16 · a. Why: x. Accountable: Robin.',
  '- **D2** · 2026-11-16 · b. Why: y. Accountable: lead (unratified).',
  '- **D3** · 2026-11-16 · c. Why: z. Accountable: Robin. Supersedes D1.',
  '- **D4** · 2026-11-16 · d. Why: w. Accountable: lead (unratified, pending the user).',
  '- **D5** · 2026-11-16 · e. Why: quotes Supersedes D2 in prose. Accountable: Robin.',
  '- Ratified · 2026-11-17 · D4 · Accountable: Robin.',
].join('\n')

describe('ledger pane model', () => {
  test('current decisions hide superseded rows, newest first', () => {
    expect(currentDecisions(text).map(l => l.slice(0, 8))).toEqual(['- **D5**', '- **D4**', '- **D3**', '- **D2**'])
  })

  test('legacy rows: trailing multi-ID Supersedes counts, one without a marker still parses', () => {
    const legacy = ['- **D1** · x', '- **D2** · y', '- **D3** · z', '- **D4** · legacy Supersedes D1 and D2.', '- **D5** · note about Supersedes D3 here'].join('\n')
    expect(currentDecisions(legacy).map(l => l.slice(0, 8))).toEqual(['- **D5**', '- **D4**', '- **D3**'])
  })

  test('a row cannot supersede a later one', () => {
    const rows = ['- **D1** · a. Accountable: Robin. Supersedes D2.', '- **D2** · b. Accountable: Robin.'].join('\n')
    expect(currentDecisions(rows)).toHaveLength(2)
  })

  test('limit caps the list', () => {
    expect(currentDecisions(text, 1)).toHaveLength(1)
  })

  test('unratified lists lead calls with no Ratified line', () => {
    expect(unratifiedDecisions(text).map(l => l.slice(0, 8))).toEqual(['- **D2**'])
  })

  test('markdown covers each section and the missing cases', () => {
    const md = paneMarkdown({ status: '', decisions: [], unratified: [], publishedUrl: '' })
    expect(md).toContain('_Not published._')
    expect(md).toContain('STATUS.md missing')
    expect(md).toContain('## Unratified lead calls\n\n_none_')
    expect(paneMarkdown({ status: '# S', decisions: ['- **D1** x'], unratified: [], publishedUrl: 'https://n/p' })).toContain('Published: https://n/p')
  })
})
