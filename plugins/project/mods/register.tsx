import type { Register } from 'claude-code'

import { refresh as refreshPane, register as ledgerPane } from './ledger-pane/register'
import { refresh as refreshLine, register as statusline } from './statusline/register'
import { thresholdOf } from './statusline/model'

// The engine loads one module per plugin and takes one unmatched hook per event, so the load and turn-end hooks live here
// and call each mod's refresh; each mod registers the rest of its own hooks.
export const register: Register = (on, options) => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    await refreshPane($)
    await refreshLine($, undefined, undefined, thresholdOf(options?.leadCompactTokens)).catch(() => undefined)

    return result
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId === undefined) {
      await refreshPane($)
      // Redraws the line so it clears after a leave and picks up a join or a new child row.
      await refreshLine($, undefined, undefined, thresholdOf(options?.leadCompactTokens)).catch(() => undefined)
    }

    return result
  })

  ledgerPane(on, options)
  statusline(on, options)
}
