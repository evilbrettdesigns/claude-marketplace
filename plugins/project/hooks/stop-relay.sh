#!/usr/bin/env bash
# Stop in a lead: after a turn that began with subordinate messages, log whether the lead posted
# text, against what the relay hook told it (post or silent). Only a character count is kept.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
. "$here/relay-policy.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
dir="$(ledger_root)/$slug"
pending="$dir/.relay-pending"
[ -f "$pending" ] || exit 0
IFS=$'\t' read -r since expect who <"$pending" || exit 0
[ "$who" = "$session_id" ] || exit 0
rm -f "$pending"

transcript=$(jq -r '.transcript_path // empty' <<<"$input")
chars=-
if [ -f "$transcript" ]; then
  chars=$(tail -n 400 "$transcript" | jq -rs --arg t "$since" '
    [.[] | select(.type == "assistant" and (.timestamp // "") >= $t) | .message.content[]? | select(.type == "text") | .text]
    | join("") | length' 2>/dev/null) || chars=-
fi
relay_log "$dir" outcome lead - "$expect" "$chars"
exit 0
