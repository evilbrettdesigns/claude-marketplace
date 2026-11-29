import { describe, expect, test } from 'claude-code/testing'

import { contextLine, formatTokens, lineFor, parseChildren, parseLeads, thresholdOf } from '../model'

const leads = parseLeads('s-parent\tlocal_p\tlead\tparent\ns-sub\tlocal_s\tlead\tsub\ts-parent\ns-dash\tlocal_d\tlead\tdash\t-\n')
const children = parseChildren('# session\trepo\tticket\tbranch\tpr\tmodel\tstate\nlocal_s\tr\t\tb\t\topus\trunning\nlocal_c\tr\t\tb\t\topus\tmerged\n')

describe('statusline model', () => {
  test('thresholdOf treats junk and 0 as off', () => {
    expect(thresholdOf('300000')).toBe(300000)
    expect(thresholdOf(0)).toBe(0)
    expect(thresholdOf('x')).toBe(0)
    expect(thresholdOf(undefined)).toBe(0)
  })

  test('a four-column or dash-parent row is a lead; a row with a parent is a sub-lead', () => {
    expect(lineFor('demo', 's-parent', 'local_p', leads, children, 1000, 300000)).toMatchObject({ kind: 'lead', role: 'lead' })
    expect(lineFor('demo', 's-dash', 'local_d', leads, children, 1000, 300000)).toMatchObject({ kind: 'lead', role: 'lead' })
    expect(lineFor('demo', 's-sub', 'local_s', leads, children, 1000, 300000)).toMatchObject({ kind: 'lead', role: 'sub-lead' })
  })

  test('COMPACT at or above the threshold, never when the threshold is 0', () => {
    expect(lineFor('demo', 's-parent', 'local_p', leads, children, 299_999, 300000)).toMatchObject({ isOver: false })
    expect(lineFor('demo', 's-parent', 'local_p', leads, children, 300_000, 300000)).toMatchObject({ isOver: true })
    expect(lineFor('demo', 's-parent', 'local_p', leads, children, 900_000, 0)).toMatchObject({ isOver: false })
  })

  test('a sub-lead carries its parent lead desktop id', () => {
    expect(lineFor('demo', 's-sub', 'local_s', leads, children, 1000, 300000)).toMatchObject({ parentDesktopId: 'local_p' })
    expect(lineFor('demo', 's-parent', 'local_p', leads, children, 1000, 300000)).toMatchObject({ parentDesktopId: undefined })
  })

  test('a child links to the first lead and shows its state', () => {
    expect(lineFor('demo', 's-x', 'local_c', leads, children, undefined, 300000)).toEqual({
      kind: 'child',
      slug: 'demo',
      state: 'merged',
      leadDesktopId: 'local_p',
    })
  })

  test('a session in neither file draws nothing', () => {
    expect(lineFor('demo', 's-x', 'local_zz', leads, children, undefined, 300000)).toBeUndefined()
    expect(lineFor('demo', 's-x', undefined, leads, children, undefined, 300000)).toBeUndefined()
  })

  test('a non-lead role is not a lead line', () => {
    const l = parseLeads('s-r\tlocal_r\treviewer\tn\n')
    expect(lineFor('demo', 's-r', 'local_r', l, [], 5, 300000)).toBeUndefined()
  })

  test('formatting', () => {
    expect(formatTokens(undefined)).toBe('…')
    expect(formatTokens(950)).toBe('950')
    expect(formatTokens(186_400)).toBe('186k')
    expect(contextLine(10, undefined, 't')).toBe('10\t\tt\n')
  })
})
