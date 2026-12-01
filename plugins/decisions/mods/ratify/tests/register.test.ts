import { describe, expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

import { boundSlug, mayWrite, memoryPrompt, ratifyView, readAnswer, reviewQuestion, unratifiedLabel } from '../model'

const SID = 'sid-1'
const ROOT = '/decisions'
const D = (id: string, extra = '', accountable = 'lead') =>
  `{"id":"${id}","date":"2026-11-2${id.slice(1)}","kind":"architecture","decision":"Call ${id}.","why":"Reason ${id}.","accountable":"${accountable}","supersedes":"${extra}"}\n`

describe('ratify model', () => {
  const d = { id: 'D14', date: '2026-11-27', kind: 'architecture', decision: 'Keep the legacy tax API.', why: 'Phase 3 replaces it.', accountable: 'lead', supersedes: 'D9' }

  test('a review question carries the call, its why, kind, owner, date and what it replaces', () => {
    const q = reviewQuestion(d, 'Use the new tax API.', 0, 2)
    for (const part of ['D14 (1 of 2): Keep the legacy tax API.', 'Why: Phase 3 replaces it.', 'Architecture call', 'accountable: lead', 'recorded 2026-11-27', 'Replaces D9: Use the new tax API.']) expect(q).toContain(part)
    expect(q.endsWith('Ratify D14?')).toBe(true)
  })

  test('answers map to ratify, challenge, skip, or a typed note', () => {
    expect(readAnswer('Ratify')).toEqual({ kind: 'ratify' })
    expect(readAnswer('Challenge')).toEqual({ kind: 'challenge' })
    expect(readAnswer('')).toEqual({ kind: 'skip' })
    expect(readAnswer(undefined)).toEqual({ kind: 'skip' })
    expect(readAnswer(' only for EU ')).toEqual({ kind: 'note', text: 'only for EU' })
  })

  test('only unratified, unsuperseded lead calls count, with the text they replace', () => {
    const v = ratifyView('demo', D('D1', '', 'Robin') + D('D2') + D('D3', 'D1') + D('D4') + D('D5', 'D4') + '{"ratify":"D2","by":"Robin","date":"d"}\n{"torn')
    expect(v.unratified.map(x => x.id)).toEqual(['D3', 'D5'])
    expect(v.replaced).toEqual({ D1: 'Call D1.', D4: 'Call D4.' })
    expect(unratifiedLabel(2)).toBe('2 unratified')
  })

  test('the memory prompt names the ratified calls and decisions.md', () => {
    expect(memoryPrompt(['D3'])).toContain('I ratified D3')
    expect(memoryPrompt(['D3', 'D5'])).toContain('D3, D5')
    expect(memoryPrompt(['D3'])).toContain('decisions.md')
  })

  test('the bound log and the writers file', () => {
    expect(boundSlug({ a: 'x\n', b: `y\n${SID}\n` }, SID)).toBe('b')
    expect(boundSlug({ a: 'x\n' }, SID)).toBeUndefined()
    expect(mayWrite(undefined, SID)).toBe(true)
    expect(mayWrite('other\n', SID)).toBe(false)
  })
})

describe('ratify row', () => {
  const files: Record<string, string> = {}
  let runs: string[][] = []
  let asked: { question: string; header?: string }[] = []
  let prompts: string[] = []

  async function stage(...[$, on, decisions, answers, extra, project]: [...Parameters<TestBody>, string, string[], Record<string, string>?, { mode: string; root: string }?]) {
    for (const k of Object.keys(files)) delete files[k]
    const root = project?.root ?? ROOT
    Object.assign(files, { [`${root}/demo/sessions`]: `${SID}\n`, [`${root}/demo/decisions.jsonl`]: decisions }, extra ?? {})
    runs = []
    asked = []
    prompts = []
    mock.clock(on)
    mock.env(on, project ? { HOME: '/home/x', CLAUDE_CODE_PROJECTS_SESSION: '1', DECISIONS_PROJECT_FILES: '/pf' } : { HOME: '/home/x', DECISIONS_ROOT: ROOT })
    on('session.id', () => ({ value: SID }) as never)
    on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
    on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
    on('ui.toast', () => ({ value: undefined }) as never)
    on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
    on('process.hookEnv', () => ({ value: { CLAUDE_PLUGIN_ROOT: '/plugin' } }) as never)
    on('process.run', ($, e) => {
      const argv = (e as { argv: string[] }).argv
      runs.push(argv)

      const stdout = argv[0] === 'git' ? 'Robin\n' : argv[2] === 'mode' ? `${project?.mode ?? 'local'}\n` : ''

      return { value: { exitCode: 0, stdout, stderr: '' } } as never
    })
    on('tool.call', { tool: 'AskUserQuestion' }, ($, e) => {
      const q = (e as unknown as { questions: { question: string; header?: string }[] }).questions[0]!
      asked.push(q)
      const answer = answers.shift()

      return (answer === undefined ? { deny: 'dismissed' } : { result: { questions: [q], answers: { [q.question]: answer } } }) as never
    })
    on('prompt.submit', ($, e) => {
      prompts.push((e as { text: string }).text)

      return { drop: 'test' } as never
    })
    await $.session.start({ cwd: '/w' } as never)

    return $.ui.mount({ plugin: 'decisions', surface: 'desktop', component: 'AbovePrompt', props: { hasSurvey: false } } as never)
  }

  test('no unratified calls, no row', async ($, on) => {
    const ui = await stage($, on, D('D1', '', 'Robin'), [])
    expect(await ui.find({ type: 'Button', text: 'Review' })).toBeFalsy()
    expect(await ui.find({ type: 'Text', text: 'DECISIONS' })).toBeFalsy()
    await ui.unmount()
  })

  test('a session that is not a writer gets no row', async ($, on) => {
    const ui = await stage($, on, D('D1'), [], { [`${ROOT}/demo/writers`]: 'someone-else\n' })
    expect(await ui.find({ type: 'Button', text: 'Review' })).toBeFalsy()
    await ui.unmount()
  })

  test('Ratify all ratifies every unratified call', async ($, on) => {
    const ui = await stage($, on, D('D1') + D('D2'), [])
    expect(await ui.find({ type: 'Text', text: 'demo' })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: '2 unratified' })).toBeTruthy()
    await ui.press({ key: 'decisions:ratify-all' })
    expect(runs).toContainEqual(['bash', '/plugin/bin/decisions.sh', 'ratify', 'demo', 'D1', '--by', 'Robin'])
    expect(runs).toContainEqual(['bash', '/plugin/bin/decisions.sh', 'ratify', 'demo', 'D2', '--by', 'Robin'])
    await ui.unmount()
  })

  test('Review asks one question per call, offers no Skip option, and a skip sends nothing', async ($, on) => {
    const ui = await stage($, on, D('D1') + D('D2') + D('D3'), ['Ratify', '', 'Ratify'])
    await ui.press({ key: 'decisions:review' })
    expect(asked.map(q => q.header)).toEqual(['D1', 'D2', 'D3'])
    expect(asked.every(q => !(q as unknown as { options: { label: string }[] }).options.some(o => /skip/i.test(o.label)))).toBe(true)
    expect(prompts).toEqual([])
    expect(runs.filter(r => r[2] === 'ratify').map(r => r[4])).toEqual(['D1', 'D3'])
    await ui.unmount()
  })

  test('Challenge hands that call to Claude and ends the review', async ($, on) => {
    const ui = await stage($, on, D('D1') + D('D2'), ['Challenge', 'Ratify'])
    await ui.press({ key: 'decisions:review' })
    expect(asked).toHaveLength(1)
    expect(prompts[0]).toContain('challenge D1')
    expect(runs.some(r => r[2] === 'ratify')).toBe(false)
    await ui.unmount()
  })

  test('a typed note goes to Claude and ends the review', async ($, on) => {
    const ui = await stage($, on, D('D1') + D('D2'), ['only for EU'])
    await ui.press({ key: 'decisions:review' })
    expect(prompts[0]).toContain('My answer when reviewing it: only for EU')
    expect(asked).toHaveLength(1)
    await ui.unmount()
  })

  test('in a project whose shared files the CLI cannot write, the row reads the home log like the CLI', async ($, on) => {
    const ui = await stage($, on, D('D1'), [], {}, { mode: 'local', root: '/home/x/.claude/decisions' })
    expect(runs).toContainEqual(['bash', '/plugin/bin/decisions.sh', 'mode'])
    expect(await ui.find({ type: 'Text', text: '1 unratified' })).toBeTruthy()
    await ui.unmount()
  })

  test('in a project, ratifying from the row asks Claude to rewrite decisions.md', async ($, on) => {
    const ui = await stage($, on, D('D1') + D('D2'), [], {}, { mode: 'project', root: '/pf/decisions' })
    expect(await ui.find({ type: 'Text', text: '2 unratified' })).toBeTruthy()
    await ui.press({ key: 'decisions:ratify-all' })
    expect(prompts).toHaveLength(1)
    expect(prompts[0]).toContain('I ratified D1, D2')
    await ui.unmount()
  })

  test('in a project, a challenge after a ratify carries the memory refresh in the same turn', async ($, on) => {
    const ui = await stage($, on, D('D1') + D('D2'), ['Ratify', 'Challenge'], {}, { mode: 'project', root: '/pf/decisions' })
    await ui.press({ key: 'decisions:review' })
    expect(prompts).toHaveLength(1)
    expect(prompts[0]).toContain('challenge D2')
    expect(prompts[0]).toContain('I ratified D1')
    await ui.unmount()
  })

  test('outside a project, ratifying sends Claude nothing', async ($, on) => {
    const ui = await stage($, on, D('D1'), [])
    await ui.press({ key: 'decisions:ratify-all' })
    expect(prompts).toEqual([])
    expect(runs.some(r => r[2] === 'mode')).toBe(false)
    await ui.unmount()
  })
})
