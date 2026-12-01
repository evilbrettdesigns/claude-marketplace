import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const SID = 'sid-1'
const ROOT = '/ledgers'
const BAND = { plugin: 'project-lead', component: 'AbovePrompt', props: { hasSurvey: false } } as const

function stage(on: On, files: Record<string, string>, host: string, extra: Record<string, string> = {}) {
  const status: (string | undefined)[] = []
  mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT, CLAUDE_CODE_HOST_SESSION_ID: host, ...extra })
  on('session.id', () => ({ value: SID }) as never)
  on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
  on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
  on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
  on('fs.write', () => ({ value: undefined }) as never)
  on('ui.panes', () => ({ value: [] }) as never)
  on('ui.open', () => ({ value: { isPlaced: true } }) as never)
  on('ui.status', ($, e) => {
    status.push((e as { text?: string }).text)

    return { value: undefined } as never
  })

  return status
}

describe('band', () => {
  for (const surface of ['terminal', 'desktop', 'mobile'] as const) {
    test(`a lead sees LEAD then its slug on the ${surface}`, async ($, on) => {
      stage(on, { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }, 'local_l')
      await $.session.start({ cwd: '/w' } as never)
      const ui = await $.ui.mount({ ...BAND, surface } as never)
      expect(await ui.find({ type: 'Text', text: 'LEAD' })).toBeTruthy()
      expect(await ui.find({ type: 'Text', text: 'demo' })).toBeTruthy()
      expect(await ui.find({ type: 'Button' })).toBeFalsy()
      await ui.unmount()
    })
  }

  test('inside a Claude Project the band stays off', async ($, on) => {
    stage(on, { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }, 'local_l', { CLAUDE_CODE_PROJECTS_SESSION: '1' })
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: 'LEAD' })).toBeFalsy()
    await ui.unmount()
  })

  test('a sub-lead shows SUB', async ($, on) => {
    stage(on, { [`${ROOT}/demo/leads`]: `boss-sid\tlocal_boss\tlead\tboss\n${SID}\tlocal_l\tlead\tdemo\tboss-sid\n` }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'terminal' } as never)
    expect(await ui.find({ type: 'Text', text: 'SUB' })).toBeTruthy()
    expect((await ui.find({ type: 'Link' }))?.props?.href).toBe('claude://claude.ai/epitaxy/local_boss')
    await ui.unmount()
  })

  test('a child shows CHILD and its state', async ($, on) => {
    stage(on, { [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n', [`${ROOT}/demo/children.tsv`]: '# h\nlocal_kid\tr\t\tb\t\topus\treview\n' }, 'local_kid')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: 'CHILD' })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: 'review' })).toBeTruthy()
    expect(await ui.find({ type: 'Link' })).toBeFalsy()
    await ui.unmount()
  })

  test('anything else draws nothing, and no status line is pinned', async ($, on) => {
    const status = stage(on, { [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n' }, 'local_nobody')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /demo/ })).toBeFalsy()
    expect(status.every(s => s === undefined)).toBe(true)
    await ui.unmount()
  })

  test('a survey hides the row', async ($, on) => {
    stage(on, { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, props: { hasSurvey: true }, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /LEAD/ })).toBeFalsy()
    await ui.unmount()
  })
})
