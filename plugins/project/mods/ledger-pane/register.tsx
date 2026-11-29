import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register } from 'claude-code'

import { currentDecisions, paneMarkdown, unratifiedDecisions } from './model'
import type { LedgerView } from '../../types'

const PANE = 'ledger'
const FILES = ['LEDGER.md', 'decisions.jsonl', 'STATUS.md', 'publish']
const view = atom({ plugin: 'project', key: 'ledgerView' } as const, null as LedgerView | null, { shape: 'view-2' })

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

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Markdown } = $.ui.resolve(e)
    const current = await read($, view)
    if (!current) return <Text dimColor>No ledger bound to this session.</Text>

    return (
      <Box flexDirection="column" gap={1}>
        <Text dimColor>
          {current.dir} · updated {new Date(current.mtimeMs).toLocaleString()}
        </Text>
        <Markdown text={paneMarkdown(current)} />
        <Markdown text={current.ledger} />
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
    const mtimeMs = Math.max(0, ...stats.map(s => s?.mtimeMs ?? 0))
    const current = await read($, view)
    if (!current || current.slug !== slug || current.mtimeMs !== mtimeMs) {
      const text = (f: string, fallback = '') => $.fs.read(`${dir}/${f}`).catch(() => fallback)
      const decisionsText = await text('decisions.jsonl')
      const next: LedgerView = {
        slug,
        dir,
        ledger: await text('LEDGER.md', '_LEDGER.md missing_'),
        status: await text('STATUS.md'),
        decisions: currentDecisions(decisionsText),
        unratified: unratifiedDecisions(decisionsText),
        publishedUrl: (await text('publish')).trim(),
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
