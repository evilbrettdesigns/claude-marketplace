import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const SID = 'sid-1'
const ROOT = '/ledgers'

function stage(on: On, files: Record<string, string>, host: string) {
  mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT, CLAUDE_CODE_HOST_SESSION_ID: host })
  on('session.id', () => ({ value: SID }) as never)
  on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
  on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
  on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
  on('fs.write', () => ({ value: undefined }) as never)
  on('ui.panes', () => ({ value: [] }) as never)
  on('ui.open', () => ({ value: { isPlaced: true } }) as never)
}

const BAND = { plugin: 'project', component: 'AbovePrompt', props: { hasSurvey: false } } as const
const BANDED = { options: { roleLabel: 'band' } }

describe('statusline', () => {
  test('a lead sees LEAD and its slug, with no count and no button', BANDED, async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /LEAD/ })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: /demo/ })).toBeTruthy()
    expect(await ui.find({ type: 'Button' })).toBeFalsy()
    expect(Object.keys(files).some(f => f.includes('CONTEXT.'))).toBe(false)
    await ui.unmount()
  })

  test('a sub-lead shows SUB and links to the parent lead session', BANDED, async ($, on) => {
    const files: Record<string, string> = {
      [`${ROOT}/demo/leads`]: `boss-sid\tlocal_boss\tlead\tboss\n${SID}\tlocal_l\tlead\tdemo\tboss-sid\n`,
    }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'terminal' } as never)
    expect(await ui.find({ type: 'Text', text: /SUB/ })).toBeTruthy()
    expect((await ui.find({ type: 'Link' }))?.props?.href).toBe('claude://claude.ai/epitaxy/local_boss')
    await ui.unmount()
  })

  test('desktop draws the sub-lead slug as plain text, not a link', BANDED, async ($, on) => {
    const files: Record<string, string> = {
      [`${ROOT}/demo/leads`]: `boss-sid\tlocal_boss\tlead\tboss\n${SID}\tlocal_l\tlead\tdemo\tboss-sid\n`,
    }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Link' })).toBeFalsy()
    expect(await ui.find({ type: 'Text', text: /demo/ })).toBeTruthy()
    await ui.unmount()
  })

  test('a child shows CHILD, a link to its lead and its state', BANDED, async ($, on) => {
    const files: Record<string, string> = {
      [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n',
      [`${ROOT}/demo/children.tsv`]: '# h\nlocal_kid\tr\t\tb\t\topus\tmerged\n',
    }
    stage(on, files, 'local_kid')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'terminal' } as never)
    expect(await ui.find({ type: 'Text', text: /CHILD/ })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: /merged/ })).toBeTruthy()
    expect((await ui.find({ type: 'Link' }))?.props?.href).toBe('claude://claude.ai/epitaxy/local_boss')
    await ui.unmount()
  })

  test('anything else draws nothing', BANDED, async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n' }
    stage(on, files, 'local_nobody')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /demo/ })).toBeFalsy()
    await ui.unmount()
  })

  test('a survey hides the row', BANDED, async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, props: { hasSurvey: true }, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /LEAD/ })).toBeFalsy()
    await ui.unmount()
  })

  const LEAD_FILES = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }

  for (const surface of ['terminal', 'desktop'] as const) {
    test(`by default the role is a cell beside the prompt on the ${surface}, and the band stays empty`, async ($, on) => {
      stage(on, { ...LEAD_FILES }, 'local_l')
      await $.session.start({ cwd: '/w' } as never)
      const cell = await $.ui.mount({ plugin: 'project', component: 'BesidePrompt', surface, props: { maxColumns: 20, floatRows: 0, floatColumns: 0, isWorking: false, view: {} } } as never)
      expect(await cell.find({ type: 'Text', text: 'LEAD' })).toBeTruthy()
      expect(await cell.find({ type: 'Text', text: /demo/ })).toBeFalsy()
      await cell.unmount()
      const band = await $.ui.mount({ ...BAND, surface } as never)
      expect(await band.find({ type: 'Text', text: /LEAD/ })).toBeFalsy()
      await band.unmount()
    })

    test(`the mode setting shows auto | LEAD in the footer on the ${surface}`, { options: { roleLabel: 'mode' } }, async ($, on) => {
      stage(on, { ...LEAD_FILES }, 'local_l')
      await $.session.start({ cwd: '/w' } as never)
      const modes = await $.ui.mount({ plugin: 'project', component: 'SessionMode', surface, props: { modes: ['auto'] } } as never)
      expect(await modes.find({ type: 'Text', text: 'auto | ' })).toBeTruthy()
      expect(await modes.find({ type: 'Text', text: 'LEAD' })).toBeTruthy()
      await modes.unmount()
      const cell = await $.ui.mount({ plugin: 'project', component: 'BesidePrompt', surface, props: { maxColumns: 20, floatRows: 0, floatColumns: 0, isWorking: false, view: {} } } as never)
      expect(await cell.find({ type: 'Text', text: 'LEAD' })).toBeFalsy()
      await cell.unmount()
    })
  }

  test('the desktop draws the cell even when it reports no spare columns', async ($, on) => {
    stage(on, { ...LEAD_FILES }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const cell = await $.ui.mount({ plugin: 'project', component: 'BesidePrompt', surface: 'desktop', props: { maxColumns: 0, floatRows: 0, floatColumns: 0, isWorking: false, view: {} } } as never)
    expect(await cell.find({ type: 'Text', text: 'LEAD' })).toBeTruthy()
    await cell.unmount()
  })

  test('a terminal cell with no room for the role draws nothing', async ($, on) => {
    stage(on, { ...LEAD_FILES }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const cell = await $.ui.mount({ plugin: 'project', component: 'BesidePrompt', surface: 'terminal', props: { maxColumns: 2, floatRows: 0, floatColumns: 0, isWorking: false, view: {} } } as never)
    expect(await cell.find({ type: 'Text', text: 'LEAD' })).toBeFalsy()
    await cell.unmount()
  })

  test('until the desktop draws the cell, the band row stands in for it', async ($, on) => {
    stage(on, { ...LEAD_FILES }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const band = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await band.find({ type: 'Text', text: /LEAD/ })).toBeTruthy()
    await band.unmount()
  })

  test('mobile keeps the band row whatever the setting', async ($, on) => {
    stage(on, { ...LEAD_FILES }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    const band = await $.ui.mount({ ...BAND, surface: 'mobile' } as never)
    expect(await band.find({ type: 'Text', text: /LEAD/ })).toBeTruthy()
    await band.unmount()
  })
})
