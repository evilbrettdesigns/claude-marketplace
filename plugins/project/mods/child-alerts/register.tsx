import { atom, read } from 'claude-code'
import type { EngineInterface as Engine, PluginOptions, Register, Timer } from 'claude-code'

import { alertsFor, snapshot } from './model'
import type { Snapshot } from './model'
import type { StatusLine } from '../../types'

// The statusline mod's value (it owns and writes it); read here to know whether this session is the primary lead.
const line = atom({ plugin: 'project', key: 'statusLine' } as const, null as StatusLine | null, { shape: 'line-2' })

// How often a primary lead looks at children.tsv while it sits idle; a stat, and a read only when it changed.
export const ALERT_POLL_MS = 20_000

let before: Snapshot | undefined
let seenMtime = -1
let seenSlug = ''
let timer: Timer | undefined

export const enabled = (options: PluginOptions) => options.childAlerts !== false

async function ledgerRoot($: Engine): Promise<string> {
  return (await $.env.get('PROJECT_LEDGER_ROOT')) || `${await $.env.get('HOME')}/.claude/ledgers`
}

// Raises a native notification for each child that turned blocked or done. Only the primary lead raises them:
// a click on one brings the person to the session that raised it, which is the lead.
export async function check($: Engine): Promise<void> {
  try {
    const me = await read($, line)
    if (!me || me.kind !== 'lead' || me.role !== 'lead') {
      before = undefined
      seenSlug = ''

      return
    }
    const path = `${await ledgerRoot($)}/${me.slug}/children.tsv`
    const mtime = (await $.fs.stat(path).catch(() => undefined))?.mtimeMs ?? 0
    if (me.slug === seenSlug && mtime === seenMtime) return
    const tsv = mtime ? await $.fs.read(path).catch(() => '') : ''
    const alerts = me.slug === seenSlug ? alertsFor(before, tsv) : []
    before = snapshot(tsv)
    seenMtime = mtime
    seenSlug = me.slug
    for (const a of alerts) {
      const sent = await $.ui.notify(a.text, { title: `Project · ${me.slug}`, key: `child:${a.session}` }).catch(() => ({ isSent: false }))
      if (!sent.isSent) $.ui.toast(a.text)
    }
  } catch {
    // An alert must never break the turn; the next check retries.
  }
}

// Starts the idle check once per load. A reload starts the module over, and its old timer stops with it.
export function start($: Engine, options: PluginOptions): void {
  if (!enabled(options) || timer) return
  timer = $.clock.every(ALERT_POLL_MS, () => void check($))
}

export const register: Register = (on, options) => {
  if (!enabled(options)) return
  // The lead's own writes land through Bash (`ledger.sh child state`), so look right after one too.
  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const result = await next(e)
    await check($)

    return result
  })
}
