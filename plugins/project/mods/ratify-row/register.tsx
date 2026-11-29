import type { EngineInterface as Engine } from 'claude-code'

import { ratifyDecision } from '../ledger-pane/actions'
import { challengePrompt } from '../ledger-pane/model'
import { refresh } from '../ledger-pane/register'
import { CHALLENGE, RATIFY, notePrompt, readAnswer, reviewQuestion } from './model'
import type { LedgerDecision } from '../../types'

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

// Ratifies every unratified call, one `ledger.sh ratify` each, then refreshes the view.
export async function ratifyAll($: Engine, slug: string, unratified: readonly LedgerDecision[]): Promise<void> {
  for (const d of unratified) await ratifyDecision($, slug, d)
  await refresh($)
}
