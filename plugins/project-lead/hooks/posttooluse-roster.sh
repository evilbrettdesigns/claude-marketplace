#!/usr/bin/env bash
# PostToolUse (start_session): a bound lead's started child lands in children.tsv without a lead turn.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
# Inside a Claude Project the coordinator and its threads do this job.
ledger_deferred && exit 0

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
ledger_is_lead "$(ledger_root)/$slug" "$session_id" || exit 0

# Proposals and offers return a task_id; only a started session carries a session_id.
response=$(jq -r '[.tool_response | .. | strings] | join("\n")' <<<"$input" 2>/dev/null)
child=$(grep -oE 'session_id: local_[0-9a-fA-F-]+' <<<"$response" | head -1 | sed 's/^session_id: //')
[ -n "$child" ] || exit 0

field() { jq -r --arg k "$1" '.tool_input[$k] // empty | tostring' <<<"$input" 2>/dev/null; }

title=$(field title)
[ -n "$title" ] || title=$(sed -nE 's/.*Started session "([^"]*)".*/\1/p' <<<"$response" | head -1)
ticket=$(grep -oE '[A-Z][A-Z0-9]+-[0-9]+' <<<"$title" | head -1)

repo=$(field repository)
if [ -z "$repo" ]; then
  dir=$(field cwd)
  [ -n "$dir" ] || dir=$(jq -r '.cwd // empty' <<<"$input")
  dir="${dir/#\~/$HOME}"
  # owner/name for github.com (what gh expects); host/path for any other code host.
  repo=$(git -C "${dir:-.}" remote get-url origin 2>/dev/null | sed -E 's#^[a-z+]+://##; s#^[^@/]+@##; s#:([^0-9])#/\1#; s#\.git$##; s#^github\.com/##')
fi

ledger_child_upsert "$slug" "$child" "$repo" "$ticket" "$(field branch_name)" "" "$(field model)" running "$title" >/dev/null 2>&1
exit 0
