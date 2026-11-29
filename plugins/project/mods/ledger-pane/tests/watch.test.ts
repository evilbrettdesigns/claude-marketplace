import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const SID = 'sid-1'
const ROOT = '/ledgers'

function stage(on: On, files: Record<string, string>, opts: { failList?: () => boolean } = {}) {
  const clock = mock.clock(on)
  const opened: string[] = []
  const count = { reads: 0 }
  let mtime = 1
  mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT })
  on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
  on('session.id', () => ({ value: SID }) as never)
  on('fs.list', () => {
    if (opts.failList?.()) return { deny: 'EIO' } as never

    return { value: [{ name: 'demo', kind: 'dir' }] } as never
  })
  on('fs.read', ($, e) => {
    count.reads += 1

    return (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never
  })
  on('fs.stat', ($, e) => (Object.hasOwn(files, e.path) ? { value: { mtimeMs: mtime } } : { deny: 'ENOENT' }) as never)
  on('ui.panes', () => ({ value: [] }) as never)
  on('ui.open', ($, e) => {
    opened.push((e as { id: string }).id)

    return { value: { isPlaced: true } } as never
  })

  return { clock, opened, count, touch: () => void (mtime += 1) }
}

const TURN = { answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' } as never

describe('ledger pane refresh', () => {
  test('loads on start, opens the pane once, refreshes on events and never on a timer', async ($, on) => {
    const files: Record<string, string> = {
      [`${ROOT}/demo/leads`]: `${SID}\t\tlead\tdemo\n`,
      [`${ROOT}/demo/LEDGER.md`]: '# Ledger',
      [`${ROOT}/demo/decisions.jsonl`]: '{"id":"D1","date":"2026-11-16","kind":"","decision":"a.","why":"x.","accountable":"lead","supersedes":""}\n',
    }
    const s = stage(on, files)
    on('turn.complete', () => ({ text: '' }) as never)
    await $.session.start({ cwd: '/work' } as never)
    expect(s.opened).toEqual(['ledger', 'ledger-context'])

    const afterLoad = s.count.reads
    await s.clock.advance(60_000)
    expect(s.count.reads).toBe(afterLoad)

    files[`${ROOT}/demo/decisions.jsonl`] += '{"ratify":"D1","by":"Robin","date":"2026-11-17"}\n'
    s.touch()
    await $.turn.complete(TURN)
    expect(s.count.reads).toBeGreaterThan(afterLoad)
    expect(s.opened).toEqual(['ledger', 'ledger-context'])
  })

  test('a read error is retried at the next event', async ($, on) => {
    let fail = true
    const files = { [`${ROOT}/demo/leads`]: `${SID}\t\tlead\tdemo\n`, [`${ROOT}/demo/LEDGER.md`]: '# L' }
    const s = stage(on, files, { failList: () => fail })
    on('turn.complete', () => ({ text: '' }) as never)
    await $.session.start({ cwd: '/work' } as never)
    expect(s.opened).toEqual([])
    fail = false
    await $.turn.complete(TURN)
    expect(s.opened).toEqual(['ledger', 'ledger-context'])
  })
})
