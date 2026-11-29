import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register, RenderChildren } from 'claude-code'

import { ratifyDecision } from './actions'
import { ICONS, STATE_ICON } from './icons'
import type { IconName } from './icons'
import { DEFAULT_COLLAPSED, age, widgetGlance, challengePrompt, childLabel, currentDecisions, decisionMeta, decisionsTable, fileLink, previewText, groupChildren, openQuestions, questionMarkdown, parseChildRows, parseMemoryIndex, replacedDecisions, subLeads, unratifiedDecisions } from './model'
import type { LedgerDecision, LedgerPaneUi, LedgerView } from '../../types'

// Two panes, which the surface draws as two tabs, as the Projects side pane draws Threads and Context.
const PANE = 'ledger'
const CONTEXT_PANE = 'ledger-context'
const PANES = [
  { id: PANE, tab: 'children', title: 'Children' },
  { id: CONTEXT_PANE, tab: 'context', title: 'Context' },
] as const

async function openPanes($: Engine): Promise<{ isPlaced: boolean; reason?: string }> {
  let first: { isPlaced: boolean; reason?: string } | undefined
  for (const p of PANES) {
    const opened = (await $.ui.open({ id: p.id, title: p.title })) as { isPlaced: boolean; reason?: string }
    first ??= opened
  }

  return first ?? { isPlaced: false }
}

async function closePanes($: Engine): Promise<void> {
  for (const p of PANES) await $.ui.close({ id: p.id }).catch(() => undefined)
}
const FILES = ['MEMORY.md', 'LEDGER.md', 'decisions.jsonl', 'children.tsv', 'leads', 'publish', 'purity-guard']
const SESSION_LINK = 'claude://claude.ai/epitaxy/'
const view = atom({ plugin: 'project', key: 'ledgerView' } as const, null as LedgerView | null, { shape: 'view-6' })
const paneUi = atom({ plugin: 'project', key: 'ledgerPaneUi' } as const, { tab: 'children', collapsed: DEFAULT_COLLAPSED, preview: null } as LedgerPaneUi, { shape: 'ui-2' })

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
    const isOpen = (await $.ui.panes()).some(pane => pane.id === PANE || pane.id === CONTEXT_PANE)
    if (isOpen) {
      await closePanes($)

      return { text: 'Ledger pane closed.' }
    }
    const opened = await openPanes($)
    if (!opened.isPlaced) {
      await closePanes($)

      return { text: `Ledger pane not placed: ${opened.reason}` }
    }

    return { text: `Ledger pane opened for ${current.slug}.` }
  })

  // Two panes, drawn as the surface's own tabs: children grouped by state, and the project's context.
  // A group's header is a Button that collapses it; the collapsed groups live in an atom.
  // Session links are markdown, since the desktop draws only https: Link elements. A memory file opens in the pane itself:
  // the desktop refuses a file: link outside the session's folders, and the ledger lives under ~/.claude.
  for (const pane of PANES) on('ui.render', { component: 'Pane', requestId: pane.id }, async ($, e) => {
    const tab = pane.tab

    const els = $.ui.resolve(e)
    const { Box, Text, Button, Markdown } = els
    const current = await read($, view)
    if (!current) return <Text dimColor>No ledger bound to this session.</Text>
    // Minimized on the desktop the pane is a widget, which clicks may not reach: a glance of the same sections, nothing to press.
    if (e.props.placement === 'widget') {
      const glance = widgetGlance(current)

      return (
        <Box flexDirection="column">
          <Text bold>{glance.title}</Text>
          <Text size="caption" dimColor>
            {glance.detail}
          </Text>
        </Box>
      )
    }
    const ui = await read($, paneUi)
    const now = await $.clock.now()
    const openFile = (title: string, path: string) => async () => {
      // DECISIONS.md is generated: re-render it first, so the reader never shows a layout an older version wrote.
      if (path.endsWith('/DECISIONS.md')) {
        const env = await $.process.hookEnv()
        await $.process.run(['bash', `${env.CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh`, 'memory', current.slug], { env }).catch(() => undefined)
      }
      const text = await $.fs.read(path).catch(() => `_Could not read ${path}._`)
      await update($, paneUi, u => ({ ...u, preview: { title, path, text: previewText(text) } }))
    }
    // A link that opens its file in the pane; the markdown keeps it styled as a link.
    const fileRow = (key: string, title: string, path: string) => (
      <Markdown key={key} text={fileLink(title, path)} onLinkPress={openFile(title, path)} />
    )

    if (tab === 'context' && ui.preview) {
      const p = ui.preview

      return (
        <Box flexDirection="column" gap={1}>
          <Box gap={1} alignItems="center">
            <Button key="preview:back" label="‹ Back" onPress={() => update($, paneUi, u => ({ ...u, preview: null }))} />
            <Button key="preview:reload" label="Reload" dimColor onPress={openFile(p.title, p.path)} />
            <Text bold>{p.title}</Text>
          </Box>
          <Text size="caption" dimColor wrap="truncate-middle">
            {p.path}
          </Text>
          <Markdown text={p.text.trim() ? p.text : '_empty_'} />
        </Box>
      )
    }
    const toggle = (name: string) => () =>
      update($, paneUi, u => ({ ...u, collapsed: u.collapsed.includes(name) ? u.collapsed.filter(n => n !== name) : [...u.collapsed, name] }))

    const icon = (name: IconName) => {
      const i = ICONS[name]
      if ('Svg' in els) {
        const { Svg } = els as typeof els & { Svg: (p: { source: string; alt: string; width: number; height: number }) => RenderChildren }

        return <Svg source={i.svg} alt={i.alt} width={16} height={16} />
      }

      return <Text dimColor>{i.glyph}</Text>
    }
    // One row: an icon, the main line and a dim second line, then any actions aligned right.
    // The icon never shrinks, so a long second line cannot squeeze it out.
    const row = (key: string, name: IconName, main: RenderChildren, meta?: string, actions?: RenderChildren) => (
      <Box key={key} gap={1} alignItems="flex-start">
        <Box paddingTop={0.25} flexShrink={0}>
          {icon(name)}
        </Box>
        <Box flexDirection="column" flexGrow={1} flexShrink={1} minWidth={0}>
          {main}
          {meta ? (
            <Text size="caption" dimColor wrap="truncate-end">
              {meta}
            </Text>
          ) : null}
        </Box>
        {actions ? (
          <Box gap={1} flexShrink={0} alignItems="center">
            {actions}
          </Box>
        ) : null}
      </Box>
    )
    const group = (name: string, count: number, body: () => RenderChildren) => {
      const open = !ui.collapsed.includes(name)

      return (
        <Box key={`g:${name}`} flexDirection="column" gap={0.5}>
          <Button key={`group:${name}`} plain label={`${open ? '▾' : '▸'}  ${name} · ${count}`} onPress={toggle(name)} />
          {open && (
            <Box flexDirection="column" gap={0.75} paddingLeft={2}>
              {count ? body() : <Text dimColor>none</Text>}
            </Box>
          )}
        </Box>
      )
    }
    const ratify = (d: LedgerDecision) => async () => {
      await ratifyDecision($, current.slug, d)
      await refresh($)
    }
    // Challenge hands the call to the lead in this session, so the person argues it there.
    const challenge = (d: LedgerDecision) => async () => {
      await $.prompt.submit({ text: challengePrompt(d) })
    }
    const unratifiedRow = (d: LedgerDecision) =>
      row(`d:${d.id}`, 'unratified', <Markdown text={`**${d.id}** ${d.decision}`} />, decisionMeta(d), [
        <Button key={`ratify:${d.id}`} label="✓" onPress={ratify(d)} />,
        <Button key={`challenge:${d.id}`} label="⨉" onPress={challenge(d)} />,
      ])
    const live = current.children.filter(c => c.state !== 'archived')
    const sessionLinks = e.surface !== 'desktop'
    const childMain = (label: string, session: string) =>
      sessionLinks ? <Markdown text={`[${label.replace(/[[\]\\]/g, '\\$&')}](${SESSION_LINK}${session})`} /> : <Text>{label}</Text>

    const children = (
      <Box flexDirection="column" gap={1}>
        {live.length === 0 && current.subLeads.length === 0 && <Text dimColor>No children yet. Delegate with /project:delegate.</Text>}
        {groupChildren(current.children).map(g =>
          group(g.name, g.items.length, () =>
            g.items.map(c => row(`c:${c.session}`, STATE_ICON[c.state] ?? 'other', childMain(childLabel(c), c.session), [c.title ? c.ticket : '', c.model, c.state].filter(Boolean).join(' · '))),
          ),
        )}
        {current.subLeads.length > 0 && group('Sub-leads', current.subLeads.length, () => current.subLeads.map(l => row(`s:${l.sid}`, 'sublead', childMain(l.name, l.sid))))}
      </Box>
    )

    const context = (
      <Box flexDirection="column" gap={1}>
        {group('Memory', current.memory.length, () =>
          current.memory.map(m =>
            row(`m:${m.path}`, 'file', fileRow(`file:${m.path}`, m.path.replace(/^memory\//, ''), `${current.dir}/${m.path}`), [m.type, m.mtimeMs ? age(m.mtimeMs, now) : '', m.description].filter(Boolean).join(' · ')),
          ),
        )}
        {group('Unratified lead calls', current.unratified.length, () => current.unratified.map(unratifiedRow))}
        {group('Open questions', current.openQuestions.length, () =>
          current.openQuestions.map((q, i) => row(`q:${i}`, 'question', <Markdown text={questionMarkdown(q)} />)),
        )}
        {group('Current decisions', current.decisions.length, () => (
          <Markdown text={decisionsTable(current.decisions, new Set(current.unratified.map(u => u.id)))} />
        ))}
        {group('Ledger', 1, () =>
          row(
            'ledger',
            'ledger',
            <Box gap={1}>
              {fileRow('ledger:LEDGER.md', current.slug, `${current.dir}/LEDGER.md`)}
              {current.publishedUrl ? <Markdown text={`· [Published page](${current.publishedUrl})`} /> : null}
            </Box>,
            `${current.dir} · guard ${current.guard ? 'on' : 'off'} · ${current.publishedUrl ? 'published' : 'not published'} · updated ${age(current.mtimeMs, now)} ago`,
          ),
        )}
      </Box>
    )

    return tab === 'children' ? children : context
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
      let ledger = await text('LEDGER.md', '_LEDGER.md missing_')
      // A question the lead added without an ID gets one now, so the pane never shows an unlabeled row.
      if (openQuestions(ledger).some(q => !/^Q\d+\b/.test(q))) {
        const env = await $.process.hookEnv()
        await $.process.run(['bash', `${env.CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh`, 'memory', slug], { env }).catch(() => undefined)
        ledger = await text('LEDGER.md', ledger)
      }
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
        replaced: replacedDecisions(decisionsText),
        openQuestions: openQuestions(ledger),
        publishedUrl: (await text('publish')).trim(),
        guard: stats[FILES.indexOf('purity-guard')] !== undefined,
        mtimeMs,
      }
      await update($, view, () => next)
    }
    if (openedSlug !== slug) {
      openedSlug = slug
      void openPanes($)
    }
  } catch {
    // A failed read must not break the turn; the next event retries.
  }
}
