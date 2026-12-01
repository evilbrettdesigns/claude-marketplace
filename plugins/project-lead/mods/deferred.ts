import type { EngineInterface as Engine } from 'claude-code'

// Inside a Claude Project the coordinator and its threads coordinate, so every mod stays off. Same rule as
// ledger_deferred in hooks/ledger.sh: PROJECT_LEAD_IN_PROJECTS=1 keeps the mods on, =0 turns them off anywhere.
export async function deferred($: Engine): Promise<boolean> {
  const override = await $.env.get('PROJECT_LEAD_IN_PROJECTS')
  if (override === '1') return false
  if (override === '0') return true

  return (await $.env.get('CLAUDE_CODE_PROJECTS_SESSION')) === '1'
}
