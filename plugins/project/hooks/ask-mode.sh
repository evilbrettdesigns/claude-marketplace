#!/usr/bin/env bash
# UserPromptSubmit, Stop and SessionStart: mark a session's /project:ask turn so the guard holds
# it to reads, and clear the mark when the turn ends or any other prompt arrives.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
. "$here/ask-policy.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[[ "$session_id" =~ ^[A-Za-z0-9-]+$ ]] || exit 0

if [ "$(jq -r '.hook_event_name // empty' <<<"$input")" = UserPromptSubmit ] &&
  ask_prompt "$(jq -r '.prompt // empty' <<<"$input")"; then
  ask_mark "$session_id"
else
  ask_unmark "$session_id"
fi
exit 0
