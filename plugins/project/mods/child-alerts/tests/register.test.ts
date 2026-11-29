import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

import { alertsFor, snapshot } from '../model'

const SID = 'sid-1'
const ROOT = '/ledgers'
const HEAD = '# session\trepo\tticket\tbranch\tpr\tmodel\tstate\ttitle\n'
const row = (sid: string, state: string, title: string) => `${sid}\to/r\t\tb\t\tsonnet\t${state}\t${title}\n`

describe('child alerts model', () => {
  test('only moves into waiting or done alert, and the first read is a baseline', () => {
    const before = snapshot(HEAD + row('a', 'running', 'Importer') + row('b', 'review', 'Docs'))
    const after = HEAD + row('a', 'waiting', 'Importer') + row('b', 'review', 'Docs') + row('c', 'done', 'Spike')
    expect(alertsFor(before, after).map(a => a.text)).toEqual(['"Importer" is blocked and waiting on you.', '"Spike" is done.'])
    expect(alertsFor(undefined, after)).toEqual([])
    expect(alertsFor(snapshot(after), after)).toEqual([])
  })
})

describe('child alerts', () => {
  function stage(on: On, files: Record<string, string>) {
    const clock = mock.clock(on)
    const sent: { text: string; title?: string }[] = []
    let mtime = 1
    mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT })
    on('session.id', () => ({ value: SID }) as never)
    on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
    on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
    on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
    on('fs.stat', ($, e) => (Object.hasOwn(files, e.path) ? { value: { mtimeMs: mtime } } : { deny: 'ENOENT' }) as never)
    on('ui.panes', () => ({ value: [] }) as never)
    on('ui.open', () => ({ value: { isPlaced: true } }) as never)
    on('ui.notify', ($, e) => {
      sent.push(e as never)

      return { value: { isSent: true, channel: 'terminal' } } as never
    })

    return { clock, sent, touch: () => void (mtime += 1) }
  }

  const files = () => ({
    [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n`,
    [`${ROOT}/demo/LEDGER.md`]: '# L\n',
    [`${ROOT}/demo/children.tsv`]: HEAD + row('local_a', 'running', 'Importer'),
  })

  test('the primary lead is notified when a child turns blocked, even while idle', async ($, on) => {
    const f = files()
    const s = stage(on, f)
    await $.session.start({ cwd: '/w' } as never)
    expect(s.sent).toEqual([])
    f[`${ROOT}/demo/children.tsv`] = HEAD + row('local_a', 'waiting', 'Importer')
    s.touch()
    await s.clock.advance(20_000)
    expect(s.sent.map(n => n.text)).toEqual(['"Importer" is blocked and waiting on you.'])
    expect(s.sent[0]!.title).toBe('Project · demo')
    await s.clock.advance(20_000)
    expect(s.sent).toHaveLength(1)
  })

  test('turned off in the settings, nothing is raised', { options: { childAlerts: false } }, async ($, on) => {
    const f = files()
    const s = stage(on, f)
    await $.session.start({ cwd: '/w' } as never)
    f[`${ROOT}/demo/children.tsv`] = HEAD + row('local_a', 'done', 'Importer')
    s.touch()
    await s.clock.advance(60_000)
    expect(s.sent).toEqual([])
  })

  test('a sub-lead raises none, so a click always lands on the primary lead', async ($, on) => {
    const f = { ...files(), [`${ROOT}/demo/leads`]: `boss\tlocal_b\tlead\tboss\n${SID}\tlocal_l\tlead\tphase\tboss\n` }
    const s = stage(on, f)
    await $.session.start({ cwd: '/w' } as never)
    f[`${ROOT}/demo/children.tsv`] = HEAD + row('local_a', 'done', 'Importer')
    s.touch()
    await s.clock.advance(60_000)
    expect(s.sent).toEqual([])
  })
})
