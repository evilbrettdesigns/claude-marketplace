import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine } from 'claude-code'

import { lineFor, parseChildren, parseLeads, statusText } from './model'
import type { StatusLine } from '../../types'

const line = atom({ plugin: 'project', key: 'statusLine' } as const, null as StatusLine | null, { shape: 'line-2' })

async function ledgerRoot($: Engine): Promise<string> {
  const custom = await $.env.get('PROJECT_LEDGER_ROOT')
  if (custom) return custom

  return `${await $.env.get('HOME')}/.claude/ledgers`
}

// The session's role in its ledger, pinned as the plugin's status line under the prompt (`LEAD · slug`),
// which every surface draws, the desktop app included. Cleared when the session is bound to no ledger.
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
  const before = await read($, line)
  await update($, line, () => found ?? null)
  const text = found ? statusText(found) : undefined
  // A reload starts the module over, so the line is pinned again on every start; otherwise only when it changes.
  if (!pinned || text !== (before ? statusText(before) : undefined)) {
    $.ui.status(text)
    pinned = true
  }
}

let pinned = false
