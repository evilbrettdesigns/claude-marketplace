import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

import { compact } from '../register'

const SID = 'sid-1'
const ROOT = '/ledgers'

let usageTokens: number | null = 100_000

function stage(on: On, files: Record<string, string>, host: string, tokens: number | null = 100_000) {
  usageTokens = tokens
  mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT, CLAUDE_CODE_HOST_SESSION_ID: host })
  on('session.id', () => ({ value: SID }) as never)
  on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
  on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
  on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
  on('fs.write', ($, e) => {
    files[(e as { path: string }).path] = (e as { text: string }).text

    return { value: undefined } as never
  })
  on('session.usage', () => ({ value: { startedAt: 0, context: usageTokens === null ? {} : { tokens: usageTokens, window: 1_000_000, percent: 30 }, rateLimits: [] } }) as never)
  on('ui.panes', () => ({ value: [] }) as never)
  on('ui.open', () => ({ value: { isPlaced: true } }) as never)
  on('session.measure', ($, e) => ({ changed: (e as { changed: string[] }).changed }) as never)
}

const BAND = { plugin: 'project', component: 'AbovePrompt', props: { hasSurvey: false } } as const

async function measure($: any, tokens: number) {
  await $.session.measure({ context: { tokens, window: 1_000_000, percent: 30 }, rateLimits: [], changed: ['context'] })
}

describe('statusline', () => {
  test('a lead sees LEAD, its slug and the count; CONTEXT is still written', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 186_000)
    expect(files[`${ROOT}/demo/CONTEXT.${SID}`]).toMatch(/^186000\t30\t/)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /LEAD/ })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: /demo/ })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: /186k/ })).toBeTruthy()
    expect(await ui.find({ type: 'Button' })).toBeTruthy() // Compact is offered below the threshold too
    await ui.unmount()
  })

  test('at the threshold the count is red and a Compact button follows it', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 310_000)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect((await ui.find({ type: 'Text', text: /310k/ }))?.props?.color).toBe('error')
    expect(await ui.find({ type: 'Button' })).toBeTruthy()
    await ui.unmount()
  })

  // The harness skips the test's own prompt.submit hooks (the caller's are skipped) and has no live session to
  // accept the prompt, so it reaches the prompt.fill fallback; the submit path itself is unverified here.
  test('pressing Compact puts /compact where the user can send it when the submit is not accepted', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l')
    const filled: string[] = []
    on('prompt.fill', ($, e) => {
      filled.push((e as { text: string }).text)

      return { isFilled: true } as never
    })
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 310_000)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    await ui.press({ key: 'compact' })
    expect(filled).toEqual(['/compact'])
    await ui.unmount()
  })

  test('any compaction shows Compacting... while it runs, then redraws with the engine\'s tokensAfter and clears the cue', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l', 310_000)
    let release: () => void = () => undefined
    const gate = new Promise<void>(r => (release = r))
    on('session.compact', async () => {
      await gate

      return { messages: [{ role: 'user', text: 'summary', toolUses: [] }], tokensBefore: 310_000, tokensAfter: 40_000 } as never
    })
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 310_000)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect((await ui.find({ type: 'Text', text: /310k/ }))?.props?.color).toBe('error')
    const done = $.session.compact({ trigger: 'manual', messages: [{ role: 'user', text: 'x', toolUses: [] }] } as never)
    await new Promise(r => setTimeout(r, 0))
    expect(await ui.find({ type: 'Text', text: /Compacting\.\.\./ })).toBeTruthy()
    expect(await ui.find({ type: 'Button' })).toBeFalsy()
    release()
    await done
    // No measure event ran and usage() is stale: the line redrew from tokensAfter alone.
    expect(await ui.find({ type: 'Text', text: /40k/ })).toBeTruthy()
    expect((await ui.find({ type: 'Text', text: /40k/ }))?.props?.color).not.toBe('error')
    expect(files[`${ROOT}/demo/CONTEXT.${SID}`]).toMatch(/^40000\t/)
    expect(await ui.find({ type: 'Text', text: /Compacting/ })).toBeFalsy()
    expect(await ui.find({ type: 'Button' })).toBeTruthy()
    await ui.unmount()
  })

  test('a sub-lead shows SUB and links to the parent lead session', async ($, on) => {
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

  test('a child shows CHILD, a link to its lead and its state; no session.compact is ever called', async ($, on) => {
    const files: Record<string, string> = {
      [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n',
      [`${ROOT}/demo/children.tsv`]: '# h\nlocal_kid\tr\t\tb\t\topus\tmerged\n',
    }
    stage(on, files, 'local_kid')
    let compacts = 0
    on('session.compact', () => {
      compacts += 1

      return { skip: 'x' } as never
    })
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 999_000)
    const ui = await $.ui.mount({ ...BAND, surface: 'terminal' } as never)
    expect(await ui.find({ type: 'Text', text: /CHILD/ })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: /merged/ })).toBeTruthy()
    expect((await ui.find({ type: 'Link' }))?.props?.href).toBe('claude://claude.ai/epitaxy/local_boss')
    expect(await ui.find({ type: 'Button' })).toBeFalsy()
    expect(compacts).toBe(0)
    expect(Object.keys(files).some(f => f.includes('COMPACT.'))).toBe(false)
    await ui.unmount()
  })

  test('anything else, or a survey, draws nothing', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: 'other\tlocal_boss\tlead\tdemo\n' }
    stage(on, files, 'local_nobody')
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 5_000)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /demo/ })).toBeFalsy()
    await ui.unmount()
  })

  test('a survey hides the row', async ($, on) => {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n` }
    stage(on, files, 'local_l')
    await $.session.start({ cwd: '/w' } as never)
    await measure($, 100_000)
    const ui = await $.ui.mount({ ...BAND, props: { hasSurvey: true }, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /LEAD/ })).toBeFalsy()
    await ui.unmount()
  })

  test('desktop draws the sub-lead slug as plain text, not a link', async ($, on) => {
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
})

describe('statusline unknown tokens', () => {
  test('a lead with no measurement yet shows the last CONTEXT value, or no count at all', async ($, on) => {
    const files: Record<string, string> = {
      [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n`,
      [`${ROOT}/demo/CONTEXT.${SID}`]: '186000\t30\tt\n',
    }
    stage(on, files, 'local_l', null)
    await $.session.start({ cwd: '/w' } as never)
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await ui.find({ type: 'Text', text: /186k/ })).toBeTruthy()
    await ui.unmount()
    delete files[`${ROOT}/demo/CONTEXT.${SID}`]
    await $.session.start({ cwd: '/w' } as never)
    const bare = await $.ui.mount({ ...BAND, surface: 'desktop' } as never)
    expect(await bare.find({ type: 'Text', text: /…/ })).toBeFalsy()
    await bare.unmount()
  })
})

describe('compact', () => {
  const fake = (run: (a: { command: string }) => Promise<unknown>, fill: string[]) =>
    ({ command: { run }, prompt: { fill: async (a: { text: string }) => void fill.push(a.text) } }) as never

  test('a command run that works does not fill the prompt', async () => {
    const fill: string[] = []
    const ran: string[] = []
    await compact(
      fake(async a => {
        ran.push(a.command)

        return { text: '' }
      }, fill),
    )
    expect(ran).toEqual(['compact'])
    expect(fill).toEqual([])
  })

  test('a refused command run fills the prompt', async () => {
    const fill: string[] = []
    await compact(fake(async () => Promise.reject(new Error('refused')), fill))
    expect(fill).toEqual(['/compact'])
  })
})
