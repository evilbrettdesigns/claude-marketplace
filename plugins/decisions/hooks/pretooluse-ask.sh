#!/usr/bin/env bash
# PreToolUse: in a /decisions:ask turn any session reads only, deny by default (ask-policy.sh). Subagents share
# the session id, so they meet the same policy. A guard rail, not a sandbox.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../bin/decisions.sh"
. "$here/ask-policy.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[[ "$session_id" =~ ^[A-Za-z0-9-]+$ ]] || exit 0
tool=$(jq -r '.tool_name // empty' <<<"$input")

# ask-mode.sh marks a typed /decisions:ask; the Skill tool marks it here when the skill is invoked that way.
if [ "$tool" = Skill ] && [[ "$(jq -r '.tool_input.skill // empty' <<<"$input")" =~ ^(decisions:)?ask$ ]]; then
  ask_mark "$session_id"
  exit 0
fi
[ -f "$(ask_marker "$session_id")" ] || exit 0
ask_allowed "$input" && exit 0
jq -n --arg why "$ASK_MSG" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
exit 0
