#!/usr/bin/env bash
# Relay policy: what a child or sub-lead may send its lead. Sourced by pretooluse-lead-guard.sh, not executed.
# A message to a lead of the sender's ledger is a header (`<icon> <title>`), an optional short summary,
# and a label line (`<label icon> <Label> <object>`), and carries only what the user must act on or
# know. Pure progress ("Working", "Waiting on CI") is refused: the sender sets its children.tsv state
# instead, which the pane and band already show. Spec: references/relay-lines.md.

# Labels the lead posts, with their icons; then labels only the lead reads.
RELAY_POSTED='Decide|Review|Merge|Apply|Blocked|Failed|Decided|FYI|Done'
RELAY_SILENT='PR opened|Noted|Reply'
relay_label_icon() {
  case "$1" in
    Decide) printf '◆' ;; Review) printf '👀' ;; Merge) printf '⇥' ;; Apply) printf '✎' ;;
    Blocked) printf '⊘' ;; Failed) printf '‼️' ;; Decided) printf '🖈' ;; FYI) printf 'ⓘ' ;; Done) printf '✓' ;;
  esac
}
RELAY_PROGRESS='Idle|Working|Researching|Investigating|Waiting|In progress|Started|Starting|Still|Progress|Running|Looking|Checking|Ack|Acknowledged|Got it|Thanks|OK'

# Prints "<role> <slug>" for the sender: `child` when its desktop id is in a children.tsv, `sublead`
# when it is a lead with a parent. Fails for anyone else, whose messages this policy ignores.
relay_sender() { # <session_id>
  local sid="$1" host="${CLAUDE_CODE_HOST_SESSION_ID:-}" f
  for f in "$(ledger_root)"/*/leads; do
    [ -f "$f" ] || continue
    if awk -F'\t' -v s="$sid" '$1 == s && $3 == "lead" && $5 != "" && $5 != "-" { f = 1 } END { exit !f }' "$f"; then
      printf 'sublead %s' "$(basename "$(dirname "$f")")"; return 0
    fi
  done
  # By desktop id and by session id (through children.sessions), with or without `local_`: the
  # roster hook writes `local_<uuid>`, and the hook env may carry either form.
  local a b
  for f in "$(ledger_root)"/*/children.tsv; do
    [ -f "$f" ] || continue
    a="${host#local_}"; b=$(ledger_child_row "$(dirname "$f")" "$sid"); b="${b#local_}"
    if awk -F'\t' -v a="$a" -v b="$b" '!/^#/ { k = $1; sub(/^local_/, "", k); if ((a != "" && k == a) || k == b) if ($7 != "archived" && $7 != "done") f = 1 } END { exit !f }' "$f"; then
      printf 'child %s' "$(basename "$(dirname "$f")")"; return 0
    fi
  done
  return 1
}

# True when <target> names a lead of <slug>, by session id or desktop id, with or without `local_`.
relay_to_lead() { # <slug> <target>
  local t="${2#local_}"
  [ -n "$t" ] || return 1
  awk -F'\t' -v t="$t" '$3 == "lead" { h = $2; sub(/^local_/, "", h); if ($1 == t || h == t) f = 1 } END { exit !f }' "$(ledger_root)/$1/leads" 2>/dev/null
}

RELAY_HOW='A message to the lead is a header line, `%s <your session title>`, then at most three sentences of summary, then one label line: `◆ Decide <question>` (options below), `👀 Review <what>`, `⇥ Merge <PR link>`, `✎ Apply <step>`, `⊘ Blocked <why>`, `‼️ Failed <why>`, `🖈 Decided <D#> <short>`, `ⓘ FYI <fact>` or `✓ Done <what>`; or, for the lead only, `PR opened <link>`, `Noted <requirement|gotcha|reference> <fact>` or `Reply <answer>`. See references/relay-lines.md in the project plugin.'

# The label line of a message: a line after the header led by a label's icon, else a last line that
# starts with a bare label (how the lead-only labels are written). Prints "<Label>\t<line>", or fails.
relay_label_line() { # <message>
  local l first=1 last="" lab icon
  while IFS= read -r l; do
    [ "$first" = 1 ] && { first=0; continue; }
    l="${l#"${l%%[![:space:]]*}"}"
    [ -n "$l" ] || continue
    last="$l"
    for lab in ${RELAY_POSTED//|/ }; do
      icon=$(relay_label_icon "$lab")
      if [[ "$l" == "$icon $lab"* || "$l" == "${icon%️} $lab"* ]]; then printf '%s\t%s' "$lab" "$l"; return 0; fi
    done
  done <<<"$1"
  [[ "$last" =~ ^($RELAY_POSTED|$RELAY_SILENT)([[:space:][:punct:]]|$) ]] && { printf '%s\t%s' "${BASH_REMATCH[1]}" "$last"; return 0; }
  return 1
}

# The kind of a message: a lowercase label (decide, review, …, pr, noted, reply), progress, or none.
relay_status() { # <message>
  local header="${1%%$'\n'*}" rest l found
  header="${header#"${header%%[![:space:]]*}"}"
  case "$header" in "🅲 "* | "🆂 "* | "🅻 "*) ;; *)
    [[ "$header" =~ ^($RELAY_PROGRESS)([[:space:][:punct:]]|$) ]] && { echo progress; return; }
    echo none; return ;;
  esac
  if found=$(relay_label_line "$1"); then
    # Progress dressed as FYI ("ⓘ FYI Idle", "FYI still working") is still progress.
    if [ "${found%%$'\t'*}" = FYI ]; then
      l="${found#*$'\t'}"; l="${l#*FYI}"; l="${l#"${l%%[![:alnum:]]*}"}"; l="${l#"${l%%[[:alnum:]]*}"}"
      l=$(tr 'a-z' 'A-Z' <<<"${l:0:1}")"${l:1}"
      if [[ "$l" =~ ^($RELAY_PROGRESS)([[:space:][:punct:]]|$) || "$1" =~ (^|[^[:alpha:]])[Pp]rogress\ only ]]; then echo progress; return; fi
    fi
    case "${found%%$'\t'*}" in "PR opened") echo pr ;; *) tr 'A-Z' 'a-z' <<<"${found%%$'\t'*}" ;; esac
    return
  fi
  rest="${1#*$'\n'}"; [ "$rest" = "$1" ] && rest=""
  l=$(grep -m1 . <<<"$rest"); l="${l#"${l%%[![:space:]]*}"}"
  if [[ "$header" =~ :\ ($RELAY_PROGRESS)([[:space:][:punct:]]|$) || "$l" =~ ^([^[:space:]]+[[:space:]]+)?($RELAY_PROGRESS)([[:space:][:punct:]]|$) ]]; then
    echo progress; return
  fi
  echo none
}

# Prints why <message> may not go to the lead, or nothing when it may.
relay_refusal() { # <child|sublead> <slug> <message>
  local role="$1" slug="$2" header icon=🅲 how
  [ "$role" = sublead ] && icon=🆂
  header="${3%%$'\n'*}"; header="${header#"${header%%[![:space:]]*}"}"
  # shellcheck disable=SC2059
  how=$(printf "$RELAY_HOW" "$icon")
  if [[ "$header" == "🅲 "* || "$header" == "🆂 "* || "$header" == "🅻 "* ]] && [[ "$header" != "$icon "* ]]; then
    printf 'This session reports as %s, not %s. %s' "$icon" "${header%% *}" "$how"; return
  fi
  case "$(relay_status "$3")" in
    progress)
      printf 'Progress is not sent to the lead: set your row instead, `bash "%s/ledger.sh" child state %s "$CLAUDE_CODE_HOST_SESSION_ID" running|review|waiting`, which the pane shows. Message the lead only when the user must act or know. %s' \
        "$ASK_HOOKS" "$slug" "$how" ;;
    none) printf '%s' "$how" ;;
  esac
}
