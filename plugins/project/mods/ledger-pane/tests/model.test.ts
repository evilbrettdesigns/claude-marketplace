import { describe, expect, test } from 'claude-code/testing'

import { currentDecisions, paneMarkdown, unratifiedDecisions } from '../model'

const row = (id: string, accountable: string, extra: Record<string, string> = {}) =>
  JSON.stringify({ id, date: '2026-11-16', kind: '', decision: `${id}.`, why: 'x.', accountable, consulted: '', from: '', supersedes: '', ...extra })

const text = [
  row('D1', 'Robin'),
  row('D2', 'lead'),
  row('D3', 'Robin', { supersedes: 'D1' }),
  row('D4', 'lead'),
  row('D5', 'Robin', { why: 'quotes Supersedes D2 in prose.' }),
  JSON.stringify({ ratify: 'D4', by: 'Robin', date: '2026-11-17' }),
].join('\n')

describe('ledger pane model', () => {
  test('current decisions hide superseded rows, newest first', () => {
    expect(currentDecisions(text).map(l => l.slice(0, 8))).toEqual(['- **D5**', '- **D4**', '- **D3**', '- **D2**'])
  })

  test('limit caps the list', () => {
    expect(currentDecisions(text, 1)).toHaveLength(1)
  })

  test('unratified lists lead calls with no ratification', () => {
    expect(unratifiedDecisions(text).map(l => l.slice(0, 8))).toEqual(['- **D2**'])
  })

  test('a torn or blank line is skipped', () => {
    expect(currentDecisions(`${row('D1', 'Robin')}\n\n{"id": "D2", "dec`)).toHaveLength(1)
  })

  test('markdown covers each section and the missing cases', () => {
    const md = paneMarkdown({ status: '', decisions: [], unratified: [], publishedUrl: '' })
    expect(md).toContain('_Not published._')
    expect(md).toContain('STATUS.md missing')
    expect(md).toContain('## Unratified lead calls\n\n_none_')
    expect(paneMarkdown({ status: '# S', decisions: ['- **D1** x'], unratified: [], publishedUrl: 'https://n/p' })).toContain('Published: https://n/p')
  })
})
