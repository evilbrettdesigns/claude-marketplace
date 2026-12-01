import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register } from 'claude-code'

import { SESSION_LINK, lineFor, parseChildren, parseLeads, roleName } from './model'
import type { StatusLine } from '../../types'

const line = atom({ plugin: 'project-lead', key: 'statusLine' } as const, null as StatusLine | null, { shape: 'line-2' })

// One row above the prompt: the role (dim, bold) then the slug on the left, the slug linking to the lead outside the
// desktop app; on the right, a child's state. Unratified decisions get their own row from the decisions plugin.
export const register: Register = on => {
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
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
          <Box gap={2} alignItems="center" flexShrink={1} minWidth={0}>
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

let cleared = false

export async function refresh($: Engine): Promise<void> {
  // An earlier 2.3 build pinned the role as the plugin's status line; take it down once per load.
  if (!cleared) {
    cleared = true
    $.ui.status(undefined)
  }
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
