#!/usr/bin/env bash
# Stop in a lead: after a turn that began with subordinate messages, log whether the lead posted
# text, against what the relay hook told it (post or silent). What it posted is excerpted only
# when it was told to stay silent.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
# Inside a Claude Project the coordinator and its threads do this job.
ledger_deferred && exit 0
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
chars=- text=""
if [ -f "$transcript" ]; then
  text=$(tail -n 400 "$transcript" | jq -rs --arg t "$since" '
    [.[] | select(.type == "assistant" and (.timestamp // "") >= $t) | .message.content[]? | select(.type == "text") | .text]
    | join("\n")' 2>/dev/null) && chars=${#text}
fi
relay_log "$dir" outcome lead - "$expect" "$chars" "$transcript" "$([ "$expect" = silent ] && printf '%s' "$text")"
exit 0
