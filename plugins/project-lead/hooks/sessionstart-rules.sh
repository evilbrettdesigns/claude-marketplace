#!/usr/bin/env bash
# SessionStart (startup, resume, compact): a bound lead's standing rules, as their own
# additionalContext so they never share the ledger's budget.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
# Inside a Claude Project the coordinator and its threads do this job.
ledger_deferred && exit 0

session_id=$(jq -r '.session_id // empty' 2>/dev/null) || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
ledger_is_lead "$(ledger_root)/$slug" "$session_id" || exit 0
rules=$(ledger_rules) || exit 0
jq -n --arg body "$rules" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $body}}'
exit 0
