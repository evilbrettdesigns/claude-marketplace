import { describe, expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

import { memoryPrompt, quote } from '../model'

const SID = 'sid-1'
const ROOT = '/ledgers'

describe('memory menu model', () => {
  test('a prompt quotes the picked text under the ask for its kind', () => {
    const p = memoryPrompt('gotcha', 'line one\nline two')
    expect(p).toContain('memory/gotchas.md')
    expect(p.endsWith('> line one\n> line two')).toBe(true)
    expect(memoryPrompt('decision', 'x')).toContain('/decisions:record')
    expect(memoryPrompt('requirement', 'x')).toContain('memory/requirements.md')
  })

  test('a very long selection is cut', () => {
    expect(quote('a'.repeat(5000)).length).toBeLessThan(4100)
  })
})

describe('memory menu', () => {
  let prompts: string[] = []

  async function stage(...[$, on, leads]: [...Parameters<TestBody>, string]) {
    const files: Record<string, string> = { [`${ROOT}/demo/leads`]: leads, [`${ROOT}/demo/LEDGER.md`]: '# L\n' }
    prompts = []
    mock.clock(on)
    mock.env(on, { HOME: '/home/x', PROJECT_LEDGER_ROOT: ROOT })
    on('session.id', () => ({ value: SID }) as never)
    on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
    on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
    on('fs.stat', ($, e) => (Object.hasOwn(files, e.path) ? { value: { mtimeMs: 1 } } : { deny: 'ENOENT' }) as never)
    on('ui.panes', () => ({ value: [] }) as never)
    on('ui.open', () => ({ value: { isPlaced: true } }) as never)
    on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
    on('prompt.submit', ($, e) => {
      prompts.push((e as { text: string }).text)

      return { drop: 'test' } as never
    })
    await $.session.start({ cwd: '/w' } as never)
  }

  const menu = (props: object) => ({ plugin: 'project-lead', surface: 'desktop', component: 'ContextMenu', props }) as never

  test('a lead gets three rows on selected text, and a pick hands the quote to the lead', async ($, on) => {
    await stage($, on, `${SID}\tlocal_l\tlead\tdemo\n`)
    const ui = await $.ui.mount(menu({ selection: { text: 'Keep the legacy tax API until phase 3.' } }))
    for (const key of ['memory:decision', 'memory:gotcha', 'memory:requirement']) expect(await ui.find({ key })).toBeTruthy()
    await ui.press({ key: 'memory:decision' })
    expect(prompts[0]).toContain('/decisions:record')
    expect(prompts[0]).toContain('> Keep the legacy tax API until phase 3.')
    await ui.unmount()
  })

  test('no selection, or a session that is not a lead, adds no rows', async ($, on) => {
    await stage($, on, `other\tlocal_o\tlead\tdemo\n`)
    const ui = await $.ui.mount(menu({ selection: { text: 'x' } }))
    expect(await ui.find({ key: 'memory:decision' })).toBeFalsy()
    await ui.unmount()
    const bare = await $.ui.mount(menu({}))
    expect(await bare.find({ key: 'memory:decision' })).toBeFalsy()
    await bare.unmount()
  })
})
