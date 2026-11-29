import { describe, expect, test } from 'claude-code/testing'

import { lineFor, parseChildren, parseLeads } from '../model'

const leads = parseLeads('s-parent\tlocal_p\tlead\tparent\ns-sub\tlocal_s\tlead\tsub\ts-parent\ns-dash\tlocal_d\tlead\tdash\t-\n')
const children = parseChildren('# session\trepo\tticket\tbranch\tpr\tmodel\tstate\nlocal_s\tr\t\tb\t\topus\trunning\nlocal_c\tr\t\tb\t\topus\tmerged\n')

describe('statusline model', () => {
  test('a four-column or dash-parent row is a lead; a row with a parent is a sub-lead', () => {
    expect(lineFor('demo', 's-parent', 'local_p', leads, children)).toMatchObject({ kind: 'lead', role: 'lead' })
    expect(lineFor('demo', 's-dash', 'local_d', leads, children)).toMatchObject({ kind: 'lead', role: 'lead' })
    expect(lineFor('demo', 's-sub', 'local_s', leads, children)).toMatchObject({ kind: 'lead', role: 'sub-lead' })
  })

  test('a sub-lead carries its parent lead desktop id', () => {
    expect(lineFor('demo', 's-sub', 'local_s', leads, children)).toMatchObject({ parentDesktopId: 'local_p' })
    expect(lineFor('demo', 's-parent', 'local_p', leads, children)).toMatchObject({ parentDesktopId: undefined })
  })

  test('a child links to the first lead and shows its state', () => {
    expect(lineFor('demo', 's-x', 'local_c', leads, children)).toEqual({
      kind: 'child',
      slug: 'demo',
      state: 'merged',
      leadDesktopId: 'local_p',
    })
  })

  test('a session in neither file draws nothing', () => {
    expect(lineFor('demo', 's-x', 'local_zz', leads, children)).toBeUndefined()
    expect(lineFor('demo', 's-x', undefined, leads, children)).toBeUndefined()
  })

  test('a non-lead role is not a lead line', () => {
    const l = parseLeads('s-r\tlocal_r\treviewer\tn\n')
    expect(lineFor('demo', 's-r', 'local_r', l, [])).toBeUndefined()
  })
})
