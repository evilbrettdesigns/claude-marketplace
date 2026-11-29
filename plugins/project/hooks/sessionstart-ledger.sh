#!/usr/bin/env bash
# SessionStart (startup, resume, compact): inject the project memory. A bound lead gets MEMORY.md, LEDGER.md,
# requirements, gotchas and the newest current decisions; a child listed in children.tsv gets the memory index
# and where to send new facts.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0

if slug=$(ledger_slug_for_session "$session_id"); then
  context=$(ledger_context "$slug") || exit 0
elif slug=$(ledger_slug_for_child "${CLAUDE_CODE_HOST_SESSION_ID:-}"); then
  context=$(ledger_child_context "$slug") || exit 0
else
  exit 0
fi
[ -n "$context" ] || exit 0
jq -n --arg body "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $body}}'
exit 0
