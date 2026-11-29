import { describe, expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

const presentation = { isFullscreen: true, columns: 160 } as never
const runOf = (command: string) => ({ command, args: '', origin: { kind: 'composer' }, presentation }) as never

describe('ledger pane command', () => {
  test('/project:ledger without a bound ledger says so', async ($, on) => {
    on('command.run', () => ({ text: 'not handled by project' }))
    expect((await $.command.run(runOf('project:ledger'))).text).toContain('not bound to a ledger')
  })

  test('other /project skills fall through', async ($, on) => {
    on('command.run', () => ({ text: 'not handled by project' }))
    expect((await $.command.run(runOf('project:status'))).text).toBe('not handled by project')
  })
})

describe('ledger pane drawing', () => {
  const SID = 'sid-1'
  const ROOT = '/ledgers'
  const files: Record<string, string> = {
    [`${ROOT}/demo/leads`]: `${SID}\tlocal_l\tlead\tdemo\n`,
    [`${ROOT}/demo/LEDGER.md`]: '# Ledger\n\n## Open questions\n\n| Question | Ask whom |\n|---|---|\n| Q1 Ship Friday? | Robin |\n',
    [`${ROOT}/demo/children.tsv`]: '# session\trepo\tticket\tbranch\tpr\tmodel\tstate\ttitle\nlocal_a\to/r\tT-1\tb\t\tsonnet\twaiting\tBuild the importer\nlocal_b\to/r\tT-2\tb\t\thaiku\tdone\tWrite docs\n',
    [`${ROOT}/demo/decisions.jsonl`]: '{"id":"D1","date":"2026-11-16","kind":"","decision":"Use JSONL.","why":"x.","accountable":"lead","supersedes":""}\n',
    [`${ROOT}/demo/purity-guard`]: '',
    [`${ROOT}/demo/memory/gotchas.md`]: '---\nname: gotchas\ndescription: Traps\ntype: gotcha\n---\n\n- The CI cache hides stale builds.\n',
    [`${ROOT}/demo/MEMORY.md`]: '# Project memory: demo\n\n- [LEDGER.md](LEDGER.md) (state): living state\n- [DECISIONS.md](DECISIONS.md) (decision): 1 current decisions\n- [memory/gotchas.md](memory/gotchas.md) (gotcha): Traps\n',
  }

  let runs: string[][] = []

  async function mount(...[$, on, surface = 'terminal', pane = 'ledger']: [...Parameters<TestBody>, ('terminal' | 'desktop')?, string?]) {
    mock.clock(on)
    runs = []
    on('session.id', () => ({ value: SID }) as never)
    on('env.get', ($, e) => ({ value: (e as { name: string }).name === 'PROJECT_LEDGER_ROOT' ? ROOT : '/home/x' }) as never)
    on('fs.list', () => ({ value: [{ name: 'demo', kind: 'dir' }] }) as never)
    on('fs.read', ($, e) => (Object.hasOwn(files, e.path) ? { value: files[e.path] } : { deny: 'ENOENT' }) as never)
    on('fs.stat', ($, e) => (Object.hasOwn(files, e.path) ? { value: { mtimeMs: 1 } } : { deny: 'ENOENT' }) as never)
    on('ui.panes', () => ({ value: [] }) as never)
    on('ui.open', () => ({ value: { isPlaced: true } }) as never)
    on('session.start', ($, e) => ({ cwd: (e as { cwd: string }).cwd }) as never)
    on('process.hookEnv', () => ({ value: { CLAUDE_PLUGIN_ROOT: '/plugin' } }) as never)
    on('process.run', ($, e) => {
      const argv = (e as { argv: string[] }).argv
      runs.push(argv)

      return { value: { exitCode: 0, stdout: argv[0] === 'git' ? 'Robin\n' : '', stderr: '' } } as never
    })
    await $.session.start({ cwd: '/w' } as never)

    return $.ui.mount({ plugin: 'project', surface, component: 'Pane', requestId: pane, props: {} } as never)
  }

  test('children tab groups by state, Done starts collapsed and opens on a press', async ($, on) => {
    const ui = await mount($, on)
    expect(await ui.find({ type: 'Button', text: /Children · 2/ })).toBeFalsy()
    expect(await ui.find({ type: 'Button', text: /Waiting on you/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: /\[Build the importer\]\(claude:\/\/claude.ai\/epitaxy\/local_a\)/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: /Write docs/ })).toBeFalsy()
    await ui.press({ key: 'group:Done' })
    expect(await ui.find({ type: 'Markdown', text: /Write docs/ })).toBeTruthy()
    await ui.unmount()
  })

  test('context tab shows unratified calls, open questions and the guard', async ($, on) => {
    const ui = await mount($, on, 'terminal', 'ledger-context')
    expect(await ui.find({ type: 'Button', text: /Unratified lead calls/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: '**Q1** Ship Friday?' })).toBeTruthy()
    expect(await ui.find({ type: 'Text', text: /guard on/ })).toBeTruthy()
    expect(await ui.find({ type: 'Button', text: /Memory · 3/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: '[gotchas.md](file:///ledgers/demo/memory/gotchas.md)' })).toBeTruthy()
    await ui.unmount()
  })

  test('on the desktop, groups collapse on a press, rows carry icons and files are file links', async ($, on) => {
    const ui = await mount($, on, 'desktop', 'ledger-context')
    expect(await ui.find({ type: 'Svg' })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: '[LEDGER.md](file:///ledgers/demo/LEDGER.md)' })).toBeTruthy()
    await ui.press({ key: 'file:memory/gotchas.md', link: { href: 'file:///ledgers/demo/memory/gotchas.md' } })
    expect(await ui.find({ type: 'Markdown', text: /CI cache hides stale builds/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: /type: gotcha/ })).toBeFalsy()
    await ui.press({ key: 'preview:back' })
    await ui.press({ key: 'group:Memory' })
    expect(await ui.find({ type: 'Button', text: /▸  Memory · 3/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: /^\| ID \| Decision \| Accountable \| Date \|/ })).toBeTruthy()
    expect(await ui.find({ type: 'Markdown', text: '[LEDGER.md](file:///ledgers/demo/LEDGER.md)' })).toBeFalsy()
    await ui.unmount()
    const kids = await $.ui.mount({ plugin: 'project', surface: 'desktop', component: 'Pane', requestId: 'ledger', props: {} } as never)
    expect(await kids.find({ type: 'Text', text: 'Build the importer' })).toBeTruthy()
    await kids.unmount()
  })

  test('Ratify runs ledger.sh ratify as the lead; Challenge submits the call to the lead', async ($, on) => {
    const prompts: string[] = []
    on('prompt.submit', ($, e) => {
      prompts.push((e as { text: string }).text)

      return { drop: 'test' } as never
    })
    on('ui.toast', () => ({ value: undefined }) as never)
    const ui = await mount($, on, 'desktop', 'ledger-context')
    await ui.press({ key: 'ratify:D1' })
    expect(runs).toContainEqual(['bash', '/plugin/hooks/ledger.sh', 'ratify', 'demo', 'D1', '--by', 'Robin'])
    await ui.press({ key: 'file:DECISIONS.md', link: { href: 'file:///ledgers/demo/DECISIONS.md' } })
    expect(runs).toContainEqual(['bash', '/plugin/hooks/ledger.sh', 'memory', 'demo'])
    await ui.press({ key: 'preview:back' })
    await ui.press({ key: 'challenge:D1' })
    expect(prompts[0]).toContain('challenge D1')
    expect(prompts[0]).toContain('Use JSONL.')
    expect(prompts[0]).toContain('Recorded why: x.')
    await ui.unmount()
  })

  test('an open question without an ID makes the pane label it through ledger.sh', async ($, on) => {
    const saved = files[`${ROOT}/demo/LEDGER.md`]
    files[`${ROOT}/demo/LEDGER.md`] = '# Ledger\n\n## Open questions\n\n| Question | Ask whom |\n|---|---|\n| New one? | Robin |\n'
    const ui = await mount($, on)
    expect(runs).toContainEqual(['bash', '/plugin/hooks/ledger.sh', 'memory', 'demo'])
    files[`${ROOT}/demo/LEDGER.md`] = saved!
    await ui.unmount()
  })
})
