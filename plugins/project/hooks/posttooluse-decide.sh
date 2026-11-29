#!/usr/bin/env bash
# PostToolUse (Bash): after a lead records any decision and publishTarget is not
# disk (for example notion), tell the lead to dispatch the Haiku ledger-publisher so the push
# needs no lead turn.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)
# Tokenize like the shell so flags-first calls and quoted text are read as the CLI reads them.
parsed=$(python3 -c '
import shlex, sys
try:
    t = shlex.split(sys.argv[1])
except ValueError:
    sys.exit(1)
i = next((n for n, w in enumerate(t) if w.endswith("ledger.sh") and n + 1 < len(t) and t[n + 1] == "decide"), None)
if i is None:
    sys.exit(1)
t = t[i + 2:]
vals = {"--by", "--kind", "--supersedes", "--from", "--consulted"}
slug, kind, sup, n = "", "", "", 0
while n < len(t):
    w = t[n]
    if w in vals and n + 1 < len(t):
        if w == "--kind": kind = t[n + 1]
        if w == "--supersedes": sup = t[n + 1]
        n += 2
        continue
    if not w.startswith("-") and not slug: slug = w
    n += 1
print(slug, kind or "-", "sup" if sup else "-")
' "$cmd" 2>/dev/null) || exit 0
read -r slug kind sup <<<"$parsed"
[ -n "$slug" ] || exit 0

# A recorded decision prints its D-number; a rejected one prints an error.
response=$(jq -r '[.tool_response | .. | strings] | join("\n")' <<<"$input" 2>/dev/null)
grep -qE '(^|[^A-Za-z0-9])D[0-9]+[[:space:]]*$' <<<"$response" || exit 0

ledger_valid_slug "$slug" || exit 0
dir="$(ledger_root)/$slug"
ledger_is_lead "$dir" "$session_id" || exit 0
target=$(ledger_config_value publishTarget 2>/dev/null)
[ -n "$target" ] && [ "$target" != disk ] || exit 0
[ -n "$(ledger_config_value ledgerPublishParent 2>/dev/null)" ] || exit 0

msg="A decision was recorded in $slug and publishTarget is $target. Now dispatch Agent with subagent_type project:ledger-publisher, model haiku and prompt \"push $slug\" (it runs init first when the ledger has no page). Relay nothing unless it reports an error."
jq -n --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
exit 0
