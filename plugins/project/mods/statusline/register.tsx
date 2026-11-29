import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, PluginOptions, Register } from 'claude-code'

import { SESSION_LINK, lineFor, modeLabel, parseChildren, parseLeads, roleName } from './model'
import type { StatusLine } from '../../types'

const line = atom({ plugin: 'project', key: 'statusLine' } as const, null as StatusLine | null, { shape: 'line-2' })

// Where the session's role shows. `beside` (the default) is a cell beside the prompt holding only the role;
// `mode` adds it to the footer's mode labels as `auto | LEAD`; `band` is the row above the prompt.
// Mobile and VS Code raise neither the cell nor the mode labels, so there the band row shows whatever the setting,
// as it does anywhere the chosen label has not drawn.
export const ROLE_LABELS = ['beside', 'mode', 'band'] as const
export type RoleLabel = (typeof ROLE_LABELS)[number]

export function roleLabel(options: PluginOptions): RoleLabel {
  const v = options.roleLabel

  return (ROLE_LABELS as readonly unknown[]).includes(v) ? (v as RoleLabel) : 'beside'
}

const hasFooter = (surface: string) => surface === 'terminal' || surface === 'desktop'

// The surfaces that have drawn the chosen label. Until one does, its band row stands in, so a surface that never
// raises the cell or the mode labels (an older desktop build, a terminal outside fullscreen) still shows the role.
const drawnOn = new Set<string>()

function markDrawn($: Engine, surface: string): void {
  if (drawnOn.has(surface)) return
  drawnOn.add(surface)
  // A render hook may not change what another draws, so redraw the band once this one settles.
  $.clock.after(0, () => $.ui.invalidate('ui.render'))
}

export const register: Register = (on, options) => {
  const where = roleLabel(options)

  // The cell beside the prompt: the role alone, a steady width, gone when there is no room for it.
  if (where === 'beside') {
    on('ui.render', { component: 'BesidePrompt' }, async ($, e, next) => {
      const current = await read($, line)
      if (!current) return next(e)
      const name = roleName(current)
      $.ui.log(`project: BesidePrompt on ${e.surface}, maxColumns ${e.props.maxColumns}, drawing ${name}`, { to: 'debug' })
      // The terminal gives the cell columns taken from the prompt, so it skips the cell when they run short.
      // The desktop draws it in the gutter beside the message box, which takes nothing from the prompt and
      // reports no spare columns, so there the cell always draws.
      if (e.surface === 'terminal' && e.props.maxColumns < name.length) return next(e)
      const { Text } = $.ui.resolve(e)
      markDrawn($, e.surface)

      return <Text bold dimColor>{name}</Text>
    })
  }

  // The footer's mode labels, as `auto | LEAD`: the engine's labels as it joins them, then the role.
  if (where === 'mode') {
    on('ui.render', { component: 'SessionMode' }, async ($, e, next) => {
      const current = await read($, line)
      if (!current) return next(e)
      const { Box, Text } = $.ui.resolve(e)
      const modes = modeLabel(e.props.modes)
      markDrawn($, e.surface)

      return (
        <Box>
          {modes ? <Text dimColor>{`${modes} | `}</Text> : null}
          <Text bold dimColor>{roleName(current)}</Text>
        </Box>
      )
    })
  }

  // One row above the prompt: the session's role in its ledger on the left (LEAD, SUB or CHILD) with the slug,
  // and a child's state on the right. A sub-lead's or child's slug links to its lead's session.
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (where !== 'band' && hasFooter(e.surface) && drawnOn.has(e.surface)) return next(e)
    const current = await read($, line)
    if (!current || e.props.hasSurvey) return next(e)
    const { Box, Link, Text } = $.ui.resolve(e)
    const rest = await next(e)
    const target = current.kind === 'child' ? current.leadDesktopId : current.parentDesktopId
    // The desktop surface draws only https links, so there the slug stays plain text.
    const slug = target && e.surface !== 'desktop' ? <Link href={`${SESSION_LINK}${target}`} label={`${current.slug} ↗`} /> : <Text>{current.slug}</Text>

    return (
      <Box flexDirection="column" paddingX={1}>
        <Box justifyContent="space-between" gap={16} alignItems="center">
          <Box gap={2} alignItems="center">
            <Text size="caption" bold dimColor>{roleName(current)}</Text>
            <Text size="caption">{slug}</Text>
          </Box>
          {current.kind === 'child' ? <Text size="caption" bold dimColor>{current.state}</Text> : null}
        </Box>
        {rest}
      </Box>
    )
  })
}

async function ledgerRoot($: Engine): Promise<string> {
  const custom = await $.env.get('PROJECT_LEDGER_ROOT')
  if (custom) return custom

  return `${await $.env.get('HOME')}/.claude/ledgers`
}

export async function refresh($: Engine): Promise<void> {
  const sid = await $.session.id()
  const desktopId = (await $.env.get('CLAUDE_CODE_HOST_SESSION_ID')) || undefined
  const root = await ledgerRoot($)
  let found: StatusLine | undefined
  for (const entry of await $.fs.list(root).catch(() => [])) {
    if (entry.kind !== 'dir') continue
    const dir = `${root}/${entry.name}`
    const leads = parseLeads(await $.fs.read(`${dir}/leads`).catch(() => ''))
    const children = parseChildren(await $.fs.read(`${dir}/children.tsv`).catch(() => ''))
    found = lineFor(entry.name, sid, desktopId, leads, children)
    if (found) break
  }
  await update($, line, () => found ?? null)
}
