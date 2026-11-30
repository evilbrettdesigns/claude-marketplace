import { describe, expect, test } from 'claude-code/testing'

import { PREVIEW_MAX, questionMarkdown, age, challengePrompt, childLabel, decisionsTable, decisionMeta, fileLink, previewText, parseMemoryIndex, currentDecisions, groupChildren, openQuestions, parseChildRows, subLeads, unratifiedDecisions, widgetGlance } from '../model'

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
    expect(currentDecisions(text).map(d => d.id)).toEqual(['D5', 'D4', 'D3', 'D2'])
  })

  test('limit caps the list', () => {
    expect(currentDecisions(text, 1)).toHaveLength(1)
  })

  test('unratified lists lead calls with no ratification', () => {
    expect(unratifiedDecisions(text).map(d => d.id)).toEqual(['D2'])
    expect(decisionMeta(unratifiedDecisions(text)[0]!)).toBe('2026-11-16 · Accountable: lead')
  })

  test('a torn or blank line is skipped', () => {
    expect(currentDecisions(`${row('D1', 'Robin')}\n\n{"id": "D2", "dec`)).toHaveLength(1)
  })

  test('children group by state in action order, archived left out', () => {
    const tsv = [
      '# session\trepo\tticket\tbranch\tpr\tmodel\tstate\ttitle',
      'a\to/r\tT-1\tb\t\tsonnet\trunning\tBuild the importer',
      'b\to/r\tT-2\tb\t\thaiku\tdone\t',
      'c\to/r\t\tb\t\t\twaiting',
      'd\to/r\t\tb\t\t\tarchived\tOld',
      'e\to/r\t\tb\t\t\tstuck\tOdd',
    ].join('\n')
    const groups = groupChildren(parseChildRows(tsv))
    expect(groups.map(g => `${g.name}:${g.items.length}`)).toEqual(['Waiting on you:1', 'Working:1', 'Done:1', 'Other:1'])
    expect(groups.map(g => g.items.map(childLabel).join())).toEqual(['c', 'Build the importer', 'T-2', 'Odd'])
  })

  test('a 1.x row with no title column still parses', () => {
    expect(parseChildRows('a\to/r\tT-1\tb\t\tsonnet\trunning')[0]?.title).toBe('')
  })

  test('open questions are the first cells of that table only', () => {
    const md = '# L\n\n## Open questions\n\n| Question | Ask whom |\n|---|---|\n| Ship Friday? | Robin |\n| Which DB? | lead |\n\n## Relay gaps\n\n| Gap |\n|---|\n| x |\n'
    expect(openQuestions(md)).toEqual(['Ship Friday?', 'Which DB?'])
    expect(openQuestions('# L')).toEqual([])
  })

  test('sub-leads are lead rows with a parent', () => {
    expect(subLeads('s1\td1\tlead\tmain\ns2\td2\tlead\tphase two\ts1\ns3\td3\tlead\tx\t-\n')).toEqual([{ sid: 'd2', name: 'phase two' }])
  })

  test('memory index lines parse; other lines are skipped', () => {
    const md = '# Project memory: d\n\nGenerated.\n\n- [LEDGER.md](LEDGER.md) (state): living state: goal\n- [memory/api.md](memory/api.md) (reference): How (and why) it pages\n'
    expect(parseMemoryIndex(md)).toEqual([
      { path: 'LEDGER.md', type: 'state', description: 'living state: goal' },
      { path: 'memory/api.md', type: 'reference', description: 'How (and why) it pages' },
    ])
  })

  test('ages read in minutes, hours and days', () => {
    expect([age(0, 30_000), age(0, 7_200_000), age(0, 3 * 86_400_000)]).toEqual(['1m', '2h', '3d'])
  })

  test('file links are file URLs, with spaces and parentheses escaped', () => {
    expect(fileLink('gotchas.md', '/Users/x/My Ledgers/demo (1)/memory/gotchas.md')).toBe('[gotchas.md](file:///Users/x/My%20Ledgers/demo%20%281%29/memory/gotchas.md)')
  })

  test('a preview drops frontmatter and caps its length', () => {
    expect(previewText('---\nname: g\ntype: gotcha\n---\n\nBody.\n')).toBe('Body.\n')
    expect(previewText('No frontmatter.')).toBe('No frontmatter.')
    expect(previewText('x'.repeat(PREVIEW_MAX + 5))).toContain('cut at')
  })

  test('the decisions table escapes pipes and flags unratified calls', () => {
    const table = decisionsTable(currentDecisions(text), new Set(['D2']))
    expect(table.split('\n').slice(0, 2)).toEqual(['| ID | Decision | Accountable | Date |', '|---|---|---|---|'])
    expect(table).toContain('| **D2** ⚑ | D2. | lead | 2026-11-16 |')
    expect(decisionsTable([{ id: 'D9', date: 'd', kind: '', decision: 'a | b', why: '', accountable: 'x', supersedes: '' }], new Set())).toContain('a \\| b')
  })

  test('the challenge prompt names the call, its why, and asks for context first', () => {
    const p = challengePrompt(unratifiedDecisions(text)[0]!)
    expect(p).toContain('challenge D2')
    expect(p).toContain('Recorded why: x.')
    expect(p).toContain('Do not ratify or supersede it')
  })

  test('an open question shows its stable ID in bold', () => {
    expect(questionMarkdown('Q3 Ship Friday?')).toBe('**Q3** Ship Friday?')
    expect(questionMarkdown('Q12: Which DB?')).toBe('**Q12** Which DB?')
    expect(questionMarkdown('Not labeled yet')).toBe('Not labeled yet')
    expect(questionMarkdown('Quarterly review?')).toBe('Quarterly review?')
  })
})

describe('widget glance', () => {
  test('counts what needs the person', () => {
    const c = (state: string) => ({ session: state, ticket: '', model: '', state, title: '' })
    const g = widgetGlance({ slug: 'demo', children: [c('done'), c('waiting'), c('running'), c('archived')], unratified: [{ id: 'D1' } as never], openQuestions: [] })
    expect(g).toEqual({ title: 'demo', detail: '1/3 done · 1 waiting on you · 1 unratified' })
  })
})
