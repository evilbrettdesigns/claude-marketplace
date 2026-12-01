import type { Register } from 'claude-code'

import { refresh, register as ratify } from './ratify/register'

// The engine loads one module per plugin and takes one unmatched hook per event, so the load and turn-end hooks
// live here.
export const register: Register = (on, options) => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    await refresh($).catch(() => undefined)

    return result
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    // A record or ratify in this turn changes the count.
    if (e.agentId === undefined) await refresh($).catch(() => undefined)

    return result
  })

  ratify(on, options)
}
