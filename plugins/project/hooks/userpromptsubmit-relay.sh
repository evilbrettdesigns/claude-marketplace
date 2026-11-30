#!/usr/bin/env bash
# UserPromptSubmit in a lead: a message from a child or sub-lead arrives as a prompt wrapped in
# <cross-session-message from="..." ...>. Standing rules alone did not keep the lead quiet, so this
# tells the lead, for that one message, exactly what to post: one line, or nothing. Pure progress
# also sets the sender's row here, so the lead has nothing to do. Any other prompt passes untouched.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
. "$here/relay-policy.sh"

input=$(cat)
prompt=$(jq -r '.prompt // empty' <<<"$input" 2>/dev/null) || exit 0
[[ "$prompt" == *"<cross-session-message"* ]] || exit 0
session_id=$(jq -r '.session_id // empty' <<<"$input")
slug=$(ledger_slug_for_session "$session_id") || exit 0
dir="$(ledger_root)/$slug"
ledger_is_lead "$dir" "$session_id" || exit 0

head="${prompt#*<cross-session-message}"; head="${head%%>*}"
attr() { [[ "$head" =~ (^|[[:space:]])$1=\"([^\"]*)\" ]] && printf '%s' "${BASH_REMATCH[2]}"; }
body="${prompt#*<cross-session-message*>}"; body="${body%%</cross-session-message>*}"
body="${body#"${body%%[![:space:]]*}"}"

# Who sent it: a child row (by desktop id) or a lead row with a parent, by from or from-session.
role="" sender="" title=""
for id in "$(attr from)" "$(attr from-session)"; do
  [ -n "$id" ] || continue
  bare=$(ledger_child_row "$dir" "$id"); bare="${bare#local_}"
  row=$(awk -F'\t' -v t="$bare" '!/^#/ { h = $1; sub(/^local_/, "", h); if (h == t) { print; exit } }' "$dir/children.tsv" 2>/dev/null)
  if [ -n "$row" ]; then role=child; sender=$(cut -f1 <<<"$row"); title=$(cut -f8 <<<"$row"); break; fi
  bare="${id#local_}"
  row=$(awk -F'\t' -v t="$bare" '$3 == "lead" && $5 != "" && $5 != "-" { h = $2; sub(/^local_/, "", h); if ($1 == t || h == t) { print; exit } }' "$dir/leads" 2>/dev/null)
  if [ -n "$row" ]; then role=sublead; sender=$(cut -f1 <<<"$row"); title=$(cut -f4 <<<"$row"); break; fi
done
[ -n "$role" ] || exit 0
[ -n "$title" ] || title=$(attr from-name)
icon=🅲; [ "$role" = sublead ] && icon=🆂
line="${body%%$'\n'*}"

silent="Then end this turn with no text at all: nothing to the user, no reply or acknowledgement to the sender."
status=$(relay_status "$body")
# Proof the hook fires for messages from other sessions; ledger.sh doctor shows it.
printf '%s\t%s\t%s\n' "$(date '+%Y-%m-%d %H:%M')" "$title" "$status" >"$dir/.relay-last" 2>/dev/null
case "$status" in
  progress)
    [ "$role" = child ] && { if [[ "$line" =~ Waiting ]]; then st=review; else st=running; fi
      ( ledger_child_upsert "$slug" "$sender" "" "" "" "" "" "$st" ) >/dev/null 2>&1; }
    say="Relay: pure progress from $icon $title; its row is already updated. Do nothing. $silent" ;;
  pr) say="Relay: PR opened by $icon $title. Bind it (set_monitor, auto_fix false) and record it in children.tsv. $silent" ;;
  noted) say="Relay: a fact from $icon $title. Record it in the project memory and run ledger.sh memory. $silent" ;;
  reply) say="Relay: an answer from $icon $title to your own question. Use it. $silent" ;;
  needs) say="Relay: $icon $title needs the user. Post only the relay-template ask, opening with \`$line\`. No other text." ;;
  decided) say="Relay: a decision from $icon $title. $([ "$role" = child ] && echo "Record it with ledger.sh decide --from $sender. ")Post exactly one line, \`$icon $title: Decided: D<n> <short>\`, and nothing else." ;;
  done | blocked | failed) say="Relay: set the row of $icon $title, then post exactly this one line and nothing else: \`$line\`." ;;
  *) say="Relay: a message from $icon $title with no relay line. Record any fact or state change silently. If, and only if, the user must act or decide, post one line \`$icon $title: Needs you\` with the relay-template ask; otherwise $silent" ;;
esac
jq -n --arg c "$say" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $c}}'
exit 0
