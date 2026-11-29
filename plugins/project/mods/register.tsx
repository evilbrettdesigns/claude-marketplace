import type { Register } from 'claude-code'

import { check as checkAlerts, register as childAlerts, start as startAlerts } from './child-alerts/register'
import { refresh as refreshPane, register as ledgerPane } from './ledger-pane/register'
import { register as memoryMenu } from './memory-menu/register'
import { register as ratifyRow } from './ratify-row/register'
import { refresh as refreshLine, register as statusline } from './statusline/register'

// The engine loads one module per plugin and takes one unmatched hook per event, so the load and turn-end hooks live here
// and call each mod's refresh; each mod registers the rest of its own hooks.
export const register: Register = (on, options) => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    await refreshPane($)
    await refreshLine($).catch(() => undefined)
    // The first check only takes a baseline, so a start never replays old states as alerts.
    await checkAlerts($)
    startAlerts($, options)

    return result
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId === undefined) {
      await refreshPane($)
      // Redraws the line so it clears after a leave and picks up a join or a new child row.
      await refreshLine($).catch(() => undefined)
      await checkAlerts($)
    }

    return result
  })

  // The band draws the ratify row above the role row; each passes to the next when it has nothing to show.
  ledgerPane(on, options)
  ratifyRow(on, options)
  statusline(on, options)
  memoryMenu(on, options)
  childAlerts(on, options)
}
