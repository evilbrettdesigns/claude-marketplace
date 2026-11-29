import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const SID = 'sid-1'
const ROOT = '/ledgers'

function stage(on: On, files: Record<string, string>, host: string) {
  const lines: (string | undefined)[] = []
  mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT, CLAUDE_CODE_HOST_SESSION_ID: host })
  on('session.id', () => ({ value: SID }) as never)
  on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
  on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
  on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
  on('fs.write', () => ({ value: undefined }) as never)
  on('ui.panes', () => ({ value: [] }) as never)
  on('ui.open', () => ({ value: { isPlaced: true } }) as never)
  on('ui.status', ($, e) => {
    lines.push((e as { text?: string }).text)

    return { value: undefined } as never
  })

  return lines
}

const TURN = { answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' } as never

describe('statusline', () => {
  test('a lead pins LEAD and its slug as the status line', async ($, on) => {
    const lines = stage(on, { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    expect(lines.at(-1)).toBe('LEAD · demo')
  })

  test('a sub-lead pins SUB', async ($, on) => {
    const lines = stage(on, { [`${ROOT}/demo/leads`]: `boss-sid\tlocal_boss\tlead\tboss\n${SID}\tlocal_l\tlead\tdemo\tboss-sid\n` }, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    expect(lines.at(-1)).toBe('SUB · demo')
  })

  test('a child pins CHILD, the slug and its state', async ($, on) => {
    const lines = stage(
      on,
      { [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n', [`${ROOT}/demo/children.tsv`]: '# h\nlocal_kid\tr\t\tb\t\topus\treview\n' },
      'local_kid',
    )
    await $.session.start({ cwd: '/w' } as never)
    expect(lines.at(-1)).toBe('CHILD · demo · review')
  })

  test('a session in no ledger clears the line, and an unchanged line is not pinned again', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    const lines = stage(on, files, 'local_l')
    on('turn.complete', () => ({ text: '' }) as never)
    await $.session.start({ cwd: '/w' } as never)
    const pinned = lines.length
    await $.turn.complete(TURN)
    expect(lines.length).toBe(pinned)
    files[`${ROOT}/demo/leads`] = 'other\tlocal_o\tlead\tdemo\n'
    await $.turn.complete(TURN)
    expect(lines.at(-1)).toBeUndefined()
    expect(lines.length).toBe(pinned + 1)
  })
})
