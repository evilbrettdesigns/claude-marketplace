import { childLabel, parseChildRows } from '../ledger-pane/model'

// The states a lead hears about: a child blocked on the person, and a child that finished.
export const ALERT_STATES: Readonly<Record<string, string>> = { waiting: 'is blocked and waiting on you', done: 'is done' }

export type Snapshot = Record<string, string>

export function snapshot(tsv: string): Snapshot {
  return Object.fromEntries(parseChildRows(tsv).map(c => [c.session, c.state]))
}

export type Alert = { session: string; state: string; text: string }

// The children whose state moved into an alert state since the last snapshot. A child seen for the first time
// alerts too, unless there was no snapshot at all: the first read after a start or reload only sets the baseline.
export function alertsFor(before: Snapshot | undefined, tsv: string): Alert[] {
  if (!before) return []

  return parseChildRows(tsv)
    .filter(c => ALERT_STATES[c.state] && before[c.session] !== c.state)
    .map(c => ({ session: c.session, state: c.state, text: `"${childLabel(c)}" ${ALERT_STATES[c.state]}.` }))
}
