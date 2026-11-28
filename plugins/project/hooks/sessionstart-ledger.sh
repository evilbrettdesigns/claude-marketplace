#!/usr/bin/env bash
# SessionStart (compact): for a bound lead, capture the compaction's handoff into INBOX.md and
# re-inject the ledger.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib.sh"
. "$here/ledger.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
[ -n "$cwd" ] || cwd="$PWD"
[ "$(jq -r '.source // "compact"' <<<"$input" 2>/dev/null)" = compact ] || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0

# utilities' compact-with-handoff leaves this session's vouched handoff as .handoff-<session>;
# consuming it keeps a later compaction from capturing it twice.
snapshot="$(handoff_dir "$cwd")/.handoff-$session_id"
if [ -f "$snapshot" ]; then
  # Kept on a failed append so the next SessionStart retries; stale ones are dropped.
  if ! is_fresh "$snapshot" || ledger_inbox_from_handoff "$slug" "$snapshot"; then
    rm -f "$snapshot"
  fi
fi

context=$(ledger_context "$slug") || exit 0
[ -n "$context" ] || exit 0
jq -n --arg body "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $body}}'
exit 0
