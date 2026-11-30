#!/usr/bin/env bash
# Relay policy: what a child or sub-lead may send its lead. Sourced by pretooluse-lead-guard.sh, not executed.
# A message to a lead of the sender's ledger opens with one line, `<icon> <title>: <status>`, and carries
# only what the user must act on or know. Pure progress ("Working", "Waiting on CI") is refused: the
# sender sets its children.tsv state instead, which the pane and band already show. Spec: references/relay-lines.md.

RELAY_STATUSES='Needs you|Decided:|PR opened:|Done|Blocked:|Failed:|Noted:|Reply:'
RELAY_PROGRESS='Working|Researching|Investigating|Waiting|In progress|Started|Starting|Still|Progress|Running|Looking|Checking|Ack|Acknowledged|Got it|Thanks|OK'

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
  # By desktop id when the hook sees it, else by session id through children.sessions.
  local row
  for f in "$(ledger_root)"/*/children.tsv; do
    [ -f "$f" ] || continue
    row="$host"; [ -n "$row" ] || row=$(ledger_child_row "$(dirname "$f")" "$sid")
    if awk -F'\t' -v s="$row" '!/^#/ && $1 == s && $7 != "archived" && $7 != "done" { f = 1 } END { exit !f }' "$f"; then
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

# Prints why <message> may not go to the lead, or nothing when it may.
relay_refusal() { # <child|sublead> <slug> <message>
  local role="$1" slug="$2" line icon=🅲 other=🆂 body
  [ "$role" = sublead ] && { icon=🆂; other=🅲; }
  line="${3%%$'\n'*}"
  line="${line#"${line%%[![:space:]]*}"}"
  local how="Messages to the lead open with one line: \`$icon <your session title>: <status>\`, where status is Needs you, Decided: <D#> <short>, PR opened: <link>, Done: <PR link>, Blocked: <why>, Failed: <why>, Noted: <fact> or Reply: <answer>. See references/relay-lines.md in the project plugin."
  body="${line#"$icon" }"
  if [ "$body" = "$line" ]; then
    [[ "$line" == "$other "* || "$line" == "🅻 "* ]] && { printf 'This session reports as %s, not %s. %s' "$icon" "${line%% *}" "$how"; return; }
    body="$line"
  fi
  local progress="(^|: )($RELAY_PROGRESS)([[:space:][:punct:]]|$)" ok=": ($RELAY_STATUSES)([[:space:][:punct:]]|$)"
  if [[ "$body" =~ $ok ]] && [ "$body" != "$line" ]; then return; fi
  if [[ "$body" =~ $progress ]]; then
    printf 'Progress is not sent to the lead: set your row instead, `bash "%s/ledger.sh" child state %s "$CLAUDE_CODE_HOST_SESSION_ID" running|review|waiting`, which the pane shows. Message the lead only when the user must act or know. %s' \
      "$ASK_HOOKS" "$slug" "$how"
    return
  fi
  printf '%s' "$how"
}

# The status a message's first line carries, ignoring the icon: needs, decided, pr, done, blocked,
# failed, noted, reply, progress, or none when it has no relay line.
relay_status() { # <message>
  local line="${1%%$'\n'*}" s
  line="${line#"${line%%[![:space:]]*}"}"
  case "$line" in "🅲 "* | "🆂 "* | "🅻 "*) ;; *)
    [[ "$line" =~ ^($RELAY_PROGRESS)([[:space:][:punct:]]|$) ]] && { echo progress; return; }
    echo none; return ;;
  esac
  if [[ "$line" =~ :\ ($RELAY_STATUSES)([[:space:][:punct:]]|$) ]]; then
    s="${BASH_REMATCH[1]}"
    case "$s" in
      "Needs you") echo needs ;; Decided:) echo decided ;; "PR opened:") echo pr ;; Done) echo done ;;
      Blocked:) echo blocked ;; Failed:) echo failed ;; Noted:) echo noted ;; Reply:) echo reply ;;
    esac
    return
  fi
  [[ "$line" =~ :\ ($RELAY_PROGRESS)([[:space:][:punct:]]|$) ]] && { echo progress; return; }
  echo none
}
