import { atom, read } from 'claude-code'
import type { Register } from 'claude-code'

import { MENU_ROWS, memoryPrompt } from './model'
import type { LedgerView } from '../../types'

// The ledger pane's value (it owns and writes it).
const view = atom({ plugin: 'project-lead', key: 'ledgerView' } as const, null as LedgerView | null, { shape: 'view-7' })

// Right-click rows in the desktop app that file selected text into project memory. Only a session bound to a
// ledger as a lead gets them, since only a lead writes the ledger. A row hands the quote to the lead in this
// session, which records it with its usual tools and asks when the why or the owner is unclear.
export const register: Register = on => {
  on('ui.render', { component: 'ContextMenu' }, async ($, e, next) => {
    const text = e.props.selection?.text ?? e.props.code?.text
    if (!text?.trim()) return next(e)
    const current = await read($, view)
    if (!current) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)

    return (
      <Box flexDirection="column">
        {MENU_ROWS.map(row => (
          <Button key={`memory:${row.kind}`} onPress={() => $.prompt.submit({ text: memoryPrompt(row.kind, text) })}>
            {row.label} <Text dimColor>{row.hint}</Text>
          </Button>
        ))}
      </Box>
    )
  })
}
