import type { EngineInterface as Engine } from 'claude-code'

import type { LedgerDecision } from '../../types'

// Runs `ledger.sh ratify` as this lead session, by the name git knows the person by, and toasts the outcome.
// The caller refreshes the view afterwards.
export async function ratifyDecision($: Engine, slug: string, d: LedgerDecision): Promise<boolean> {
  const env = await $.process.hookEnv()
  const cli = `${env.CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh`
  const who = (await $.process.run(['git', 'config', 'user.name']).catch(() => undefined))?.stdout.trim() || 'user'
  const out = await $.process.run(['bash', cli, 'ratify', slug, d.id, '--by', who], { env }).catch(err => ({ exitCode: 1, stdout: '', stderr: String(err) }))
  $.ui.toast(out.exitCode === 0 ? `Ratified ${d.id} by ${who}.` : `Could not ratify ${d.id}: ${out.stderr.trim() || out.stdout.trim()}`)

  return out.exitCode === 0
}
