import { atom, read } from 'claude-code'
import type { EngineInterface as Engine, Register } from 'claude-code'

import { ratifyDecision } from '../ledger-pane/actions'
import { challengePrompt } from '../ledger-pane/model'
import { refresh } from '../ledger-pane/register'
import { CHALLENGE, RATIFY, notePrompt, readAnswer, reviewQuestion, rowSummary } from './model'
import type { LedgerDecision, LedgerView } from '../../types'

// The ledger pane's value (it owns and writes it).
const view = atom({ plugin: 'project', key: 'ledgerView' } as const, null as LedgerView | null, { shape: 'view-6' })

let reviewing = false

// Walks the unratified calls one AskUserQuestion at a time. The dialog's own Skip button (no answer, or a
// dismissed dialog) leaves that call unratified for the person and moves on; nothing reaches the lead for it.
// Challenge or a typed note hands that call to the lead and ends the review, so the conversation can take it up.
export async function review($: Engine, slug: string, unratified: readonly LedgerDecision[], replaced: Readonly<Record<string, string>>): Promise<void> {
  if (reviewing) return
  reviewing = true
  try {
    for (const [i, d] of unratified.entries()) {
      let answer: string | undefined
      try {
        answer = await $.ui.ask(reviewQuestion(d, replaced[d.supersedes], i, unratified.length), { header: d.id, options: [RATIFY, CHALLENGE] })
      } catch {
        answer = undefined
      }
      const a = readAnswer(answer)
      if (a.kind === 'ratify') await ratifyDecision($, slug, d)
      if (a.kind === 'challenge') {
        await $.prompt.submit({ text: challengePrompt(d) })
        break
      }
      if (a.kind === 'note') {
        await $.prompt.submit({ text: notePrompt(d, a.text) })
        break
      }
    }
  } finally {
    reviewing = false
    await refresh($)
  }
}

// A band row that shows only while lead calls wait on the person: Ratify all, or Review them one at a time.
// Button labels stay plain strings: styled text inside a Button can swallow the click.
export const register: Register = on => {
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const current = await read($, view)
    if (!current || current.unratified.length === 0 || e.props.hasSurvey) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const rest = await next(e)
    const { title, ids } = rowSummary(current.unratified)
    const ratifyAll = async () => {
      for (const d of current.unratified) await ratifyDecision($, current.slug, d)
      await refresh($)
    }

    return (
      <Box flexDirection="column">
        <Box justifyContent="space-between" alignItems="center" gap={2} paddingX={1}>
          <Box gap={1} alignItems="center" flexShrink={1} minWidth={0}>
            <Text size="caption" bold>{title}</Text>
            <Text size="caption" dimColor wrap="truncate-end">{ids}</Text>
          </Box>
          <Box gap={1} flexShrink={0}>
            <Button key="ratify-row:all" label="Ratify all" variant="primary" onPress={ratifyAll} />
            <Button key="ratify-row:review" label="Review" onPress={() => review($, current.slug, current.unratified, current.replaced)} />
          </Box>
        </Box>
        {rest}
      </Box>
    )
  })
}
