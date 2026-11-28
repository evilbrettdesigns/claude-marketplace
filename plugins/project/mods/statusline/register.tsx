import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register } from 'claude-code'

import { SESSION_LINK, contextLine, formatTokens, lineFor, parseChildren, parseLeads, thresholdOf } from './model'
import type { StatusLine } from '../../types'

const compacting = atom({ plugin: 'project', key: 'compacting' } as const, false, { shape: 'flag-1' })
const line = atom({ plugin: 'project', key: 'statusLine' } as const, null as StatusLine | null, { shape: 'line-1' })

export const register: Register = (on, options) => {
  // Writes the lead's size to <ledger>/CONTEXT.<sid> for `status` and `doctor`, and redraws the line.
  on('session.measure', async ($, e, next) => {
    try {
      await refresh($, e.context.tokens, e.context.percent, thresholdOf(options?.leadCompactTokens))
    } catch {
      // A failed read or write must not break measurement.
    }

    return next(e)
  })

  // Every compaction (the button, a typed /compact, the engine's own) passes here, so the line shows it running and redraws with the
  // engine's own post-compaction size when it ends. session.usage() and session.measure stay at the old size until the next turn.
  on('session.compact', async ($, e, next) => {
    if (e.trigger === 'precompute' || e.agentId !== undefined) return next(e)
    await update($, compacting, () => true)
    try {
      const result = await next(e)
      const after = result.skip === undefined ? result.tokensAfter : undefined
      await refresh($, after, undefined, thresholdOf(options?.leadCompactTokens)).catch(() => undefined)

      return result
    } finally {
      await update($, compacting, () => false)
    }
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const current = await read($, line)
    if (!current || e.props.hasSurvey) return next(e)
    const { Box, Button, Link, Text } = $.ui.resolve(e)
    const rest = await next(e)
    const target = current.kind === 'child' ? current.leadDesktopId : current.kind === 'lead' ? current.parentDesktopId : undefined
    // The desktop surface draws only https links, so there the slug stays plain text.
    const slug = target && e.surface !== 'desktop' ? <Link href={`${SESSION_LINK}${target}`} label={`${current.slug} ↗`} /> : <Text>{current.slug}</Text>
    const busy = await read($, compacting)
    // command.run can return before the compaction ends; the session.compact hook above clears the flag when it really does.
    const press = async () => {
      await update($, compacting, () => true)
      if (!(await compact($).catch(() => false))) await update($, compacting, () => false)
    }
    const name = current.kind === 'child' ? 'CHILD' : current.role === 'sub-lead' ? 'SUB' : 'LEAD'

    return (
      <Box flexDirection="column" paddingX={1}>
        <Box justifyContent="space-between" gap={16} alignItems="center">
          <Box gap={2} alignItems="center">
            <Text size="caption" bold dimColor>{name}</Text>
            <Text size="caption">{slug}</Text>
          </Box>
          {current.kind === 'child' ? (
            <Text size="caption" bold dimColor>{current.state}</Text>
          ) : (
            <Box gap={2} alignItems="center">
              {current.tokens === undefined ? null : current.isOver ? <Text size="caption" color="error">{formatTokens(current.tokens)}</Text> : <Text size="caption" dimColor>{formatTokens(current.tokens)}</Text>}
              {busy ? <Text size="caption" dimColor>Compacting...</Text> : <Button key="compact" onPress={press}>Compact</Button>}
            </Box>
          )}
        </Box>
        {rest}
      </Box>
    )
  })
}

// session.compact() is rejected in desktop sessions and a submitted "/compact" is dropped there, so the button runs the
// slash command as if typed; when that is refused it leaves /compact in the prompt box for the user to send.
// Resolves true when the command ran, false when it only filled the prompt.
export async function compact($: Engine): Promise<boolean> {
  const ran = await $.command.run({ command: 'compact' }).then(() => true, () => false)
  if (ran) return true
  await $.prompt.fill({ text: '/compact' }).catch(() => undefined)

  return false
}

async function ledgerRoot($: Engine): Promise<string> {
  const custom = await $.env.get('PROJECT_LEDGER_ROOT')
  if (custom) return custom

  return `${await $.env.get('HOME')}/.claude/ledgers`
}

// A resumed lead has no measurement until its first turn ends; the last one written to CONTEXT.<sid> stands in.
async function lastMeasured($: Engine, path: string): Promise<number | undefined> {
  const n = Number((await $.fs.read(path).catch(() => '')).split('\t')[0])

  return Number.isFinite(n) && n > 0 ? n : undefined
}

export async function refresh($: Engine, measured: number | undefined, percent: number | undefined, threshold: number): Promise<void> {
  const sid = await $.session.id()
  const desktopId = (await $.env.get('CLAUDE_CODE_HOST_SESSION_ID')) || undefined
  const root = await ledgerRoot($)
  let found: StatusLine | undefined
  for (const entry of await $.fs.list(root).catch(() => [])) {
    if (entry.kind !== 'dir') continue
    const dir = `${root}/${entry.name}`
    const leads = parseLeads(await $.fs.read(`${dir}/leads`).catch(() => ''))
    const children = parseChildren(await $.fs.read(`${dir}/children.tsv`).catch(() => ''))
    const isLead = leads.some(l => l.sid === sid && l.role === 'lead')
    const tokens = isLead ? (measured ?? (await $.session.usage().catch(() => undefined))?.context.tokens ?? (await lastMeasured($, `${dir}/CONTEXT.${sid}`))) : undefined
    found = lineFor(entry.name, sid, desktopId, leads, children, tokens, threshold)
    if (found) {
      if (isLead && tokens !== undefined && measured !== undefined) {
        await $.fs.write(`${dir}/CONTEXT.${sid}`, contextLine(tokens, percent, new Date().toISOString()))
      }
      break
    }
  }
  await update($, line, () => found ?? null)
}
