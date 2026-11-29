import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register, RenderChildren } from 'claude-code'

import { DEFAULT_COLLAPSED, age, childLabel, currentDecisions, groupChildren, openQuestions, parseChildRows, parseMemoryIndex, subLeads, unratifiedDecisions } from './model'
import type { LedgerPaneUi, LedgerView } from '../../types'

const PANE = 'ledger'
const FILES = ['MEMORY.md', 'LEDGER.md', 'decisions.jsonl', 'children.tsv', 'leads', 'publish', 'purity-guard']
const SESSION_LINK = 'claude://claude.ai/epitaxy/'
const view = atom({ plugin: 'project', key: 'ledgerView' } as const, null as LedgerView | null, { shape: 'view-4' })
const paneUi = atom({ plugin: 'project', key: 'ledgerPaneUi' } as const, { tab: 'children', collapsed: DEFAULT_COLLAPSED } as LedgerPaneUi, { shape: 'ui-1' })

// The engine has no file-watch event, so the pane refreshes when something that can change the ledger happens:
// load and turn end (hooked once in mods/register.tsx, since two mods cannot both hook them), a tool call that may write it, and the pane command. Nothing polls.
export const register: Register = on => {
  on('tool.call', { tool: /^(Bash|Write|Edit|MultiEdit)$/ }, async ($, e, next) => {
    const result = await next(e)
    await refresh($)

    return result
  })

  // `/project:ledger` toggles the pane here, so the skill never reaches the model.
  on('command.run', async ($, e, next) => {
    if (!/^project:ledger$/.test(e.command)) return next(e)
    await refresh($)
    const current = await read($, view)
    if (!current) return { text: 'This session is not bound to a ledger. Run /project:init or /project:join first.' }
    const isOpen = (await $.ui.panes()).some(pane => pane.id === PANE)
    if (isOpen) {
      await $.ui.close({ id: PANE })

      return { text: 'Ledger pane closed.' }
    }
    const opened = await $.ui.open({ id: PANE, title: `Ledger · ${current.slug}` })
    if (!opened.isPlaced) {
      await $.ui.close({ id: PANE })

      return { text: `Ledger pane not placed: ${opened.reason}` }
    }

    return { text: `Ledger pane opened for ${current.slug}.` }
  })

  // Two tabs, as the Projects Threads and Context panes: children grouped by state, and the project's context.
  // Each group is a header Button that collapses it; the tab and the collapsed groups live in an atom.
  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button, Link, Markdown } = $.ui.resolve(e)
    const current = await read($, view)
    if (!current) return <Text dimColor>No ledger bound to this session.</Text>
    const ui = await read($, paneUi)
    const setTab = (tab: LedgerPaneUi['tab']) => () => update($, paneUi, u => ({ ...u, tab }))
    const toggle = (name: string) => () =>
      update($, paneUi, u => ({ ...u, collapsed: u.collapsed.includes(name) ? u.collapsed.filter(n => n !== name) : [...u.collapsed, name] }))
    const group = (name: string, count: number, body: () => RenderChildren) => {
      const open = !ui.collapsed.includes(name)

      return (
        <Box flexDirection="column">
          <Button key={`group:${name}`} plain onPress={toggle(name)}>
            {open ? '▾' : '▸'} {name} <Text dimColor>· {count}</Text>
          </Button>
          {open && <Box flexDirection="column" paddingLeft={2}>{body()}</Box>}
        </Box>
      )
    }
    const lines = (items: string[]) => (items.length ? <Markdown text={items.join('\n')} /> : <Text dimColor>none</Text>)
    const live = current.children.filter(c => c.state !== 'archived')
    const links = e.surface !== 'desktop'
    const now = await $.clock.now()

    const children = (
      <Box flexDirection="column" gap={1}>
        {live.length === 0 && <Text dimColor>No children yet. Delegate with /project:delegate.</Text>}
        {groupChildren(current.children).map(g =>
          group(g.name, g.items.length, () =>
            g.items.map(c => (
              <Box key={c.session} gap={1}>
                {links ? <Link href={`${SESSION_LINK}${c.session}`} label={childLabel(c)} /> : <Text>{childLabel(c)}</Text>}
                <Text dimColor>{[c.title && c.ticket, c.model].filter(Boolean).join(' · ')}</Text>
              </Box>
            )),
          ),
        )}
        {current.subLeads.length > 0 &&
          group('Sub-leads', current.subLeads.length, () =>
            current.subLeads.map(l => (links ? <Link key={l.sid} href={`${SESSION_LINK}${l.sid}`} label={l.name} /> : <Text key={l.sid}>{l.name}</Text>)),
          )}
      </Box>
    )

    const context = (
      <Box flexDirection="column" gap={1}>
        {group('Memory', current.memory.length, () =>
          current.memory.length ? (
            current.memory.map(m => (
              <Box key={m.path} gap={1}>
                <Text>{m.path}</Text>
                <Text dimColor>
                  {m.type} · {m.mtimeMs ? age(m.mtimeMs, now) : '—'}
                </Text>
              </Box>
            ))
          ) : (
            <Text dimColor>No MEMORY.md. Run `ledger.sh memory`.</Text>
          ),
        )}
        {group('Unratified lead calls', current.unratified.length, () => lines(current.unratified))}
        {group('Open questions', current.openQuestions.length, () => lines(current.openQuestions.map(q => `- ${q}`)))}
        {group('Current decisions', current.decisions.length, () => lines(current.decisions))}
        {group('Ledger', 1, () => (
          <Box flexDirection="column" gap={1}>
            <Text dimColor>
              {current.dir} · guard {current.guard ? 'on' : 'off'} · updated {new Date(current.mtimeMs).toLocaleString()}
            </Text>
            {current.publishedUrl ? <Link href={current.publishedUrl} label="Published page" /> : <Text dimColor>Not published.</Text>}
            <Markdown text={current.ledger} />
          </Box>
        ))}
      </Box>
    )

    return (
      <Box flexDirection="column" gap={1}>
        <Box gap={1}>
          <Button key="tab:children" variant={ui.tab === 'children' ? 'primary' : 'secondary'} onPress={setTab('children')}>
            Children · {live.length}
          </Button>
          <Button key="tab:context" variant={ui.tab === 'context' ? 'primary' : 'secondary'} onPress={setTab('context')}>
            Context
          </Button>
        </Box>
        {ui.tab === 'children' ? children : context}
      </Box>
    )
  })
}

async function ledgerRoot($: Engine): Promise<string> {
  const custom = await $.env.get('PROJECT_LEDGER_ROOT')
  if (custom) return custom
  const home = await $.env.get('HOME')

  return `${home}/.claude/ledgers`
}

async function slugFor($: Engine, root: string, sid: string): Promise<string | undefined> {
  const entries = await $.fs.list(root).catch(() => [])
  for (const entry of entries) {
    if (entry.kind !== 'dir') continue
    const leads = await $.fs.read(`${root}/${entry.name}/leads`).catch(() => '')
    if (leads.split('\n').some(line => line.split('\t')[0] === sid)) return entry.name
  }

  return undefined
}

let openedSlug = ''

export async function refresh($: Engine): Promise<void> {
  try {
    const sid = await $.session.id()
    const root = await ledgerRoot($)
    const slug = await slugFor($, root, sid)
    if (!slug) {
      if ((await read($, view)) !== null) await update($, view, () => null)

      return
    }
    const dir = `${root}/${slug}`
    const stats = await Promise.all(FILES.map(f => $.fs.stat(`${dir}/${f}`).catch(() => undefined)))
    const memoryFiles = (await $.fs.list(`${dir}/memory`).catch(() => [])).filter(f => f.kind === 'file' && f.name.endsWith('.md'))
    const memoryStats = new Map<string, number>()
    for (const f of memoryFiles) memoryStats.set(`memory/${f.name}`, (await $.fs.stat(`${dir}/memory/${f.name}`).catch(() => undefined))?.mtimeMs ?? 0)
    const mtimeMs = Math.max(0, ...stats.map(s => s?.mtimeMs ?? 0), ...memoryStats.values())
    const current = await read($, view)
    if (!current || current.slug !== slug || current.mtimeMs !== mtimeMs) {
      const text = (f: string, fallback = '') => $.fs.read(`${dir}/${f}`).catch(() => fallback)
      const decisionsText = await text('decisions.jsonl')
      const ledger = await text('LEDGER.md', '_LEDGER.md missing_')
      const next: LedgerView = {
        slug,
        dir,
        ledger,
        memory: parseMemoryIndex(await text('MEMORY.md')).map(m => ({
          ...m,
          mtimeMs: memoryStats.get(m.path) ?? stats[FILES.indexOf(m.path)]?.mtimeMs ?? (m.path === 'DECISIONS.md' ? (stats[FILES.indexOf('decisions.jsonl')]?.mtimeMs ?? 0) : 0),
        })),
        children: parseChildRows(await text('children.tsv')),
        subLeads: subLeads(await text('leads')),
        decisions: currentDecisions(decisionsText),
        unratified: unratifiedDecisions(decisionsText),
        openQuestions: openQuestions(ledger),
        publishedUrl: (await text('publish')).trim(),
        guard: stats[FILES.indexOf('purity-guard')] !== undefined,
        mtimeMs,
      }
      await update($, view, () => next)
    }
    if (openedSlug !== slug) {
      openedSlug = slug
      void $.ui.open({ id: PANE, title: `Ledger · ${slug}` })
    }
  } catch {
    // A failed read must not break the turn; the next event retries.
  }
}
