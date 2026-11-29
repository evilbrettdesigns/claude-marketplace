import { describe, expect, test } from 'claude-code/testing'

const presentation = { isFullscreen: true, columns: 160 } as never
const runOf = (command: string) => ({ command, args: '', origin: { kind: 'composer' }, presentation }) as never

describe('ledger pane command', () => {
  test('/project:ledger without a bound ledger says so', async ($, on) => {
    on('command.run', () => ({ text: 'not handled by project' }))
    expect((await $.command.run(runOf('project:ledger'))).text).toContain('not bound to a ledger')
  })

  test('other /project skills fall through', async ($, on) => {
    on('command.run', () => ({ text: 'not handled by project' }))
    expect((await $.command.run(runOf('project:status'))).text).toBe('not handled by project')
  })
})
