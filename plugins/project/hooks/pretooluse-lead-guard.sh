#!/usr/bin/env bash
# Three policies. In a /project:ask turn (ask-policy.sh) any session reads only, deny by default.
# Otherwise leads coordinate: a session listed in a ledger's leads (and its subagents, which share its session_id) may not
# edit outside the ledger and its own notes, commit, push or open a PR while the ledger has a purity-guard marker.
# Lookups are not blocked; the standing rules send them to lead-runner. A child or sub-lead messaging its lead is
# held to relay-policy.sh: one status line, and no pure progress. This is a guard rail, not a sandbox:
# writes through other Bash routes (bash -c, make, scripts) are not caught.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
. "$here/ask-policy.sh"
. "$here/relay-policy.sh"
ASK_HOOKS="$here"

DELEGATE_MSG="This session is a project lead, and leads coordinate rather than build. Delegate this to a child session (start_session with a brief) and let the child edit, commit and open the PR. Writes stay allowed in the ledger root, .claude/plans/, the session scratchpad and the memory directory. \`ledger.sh leave\` turns this guard off."

deny() {
  jq -n --arg why "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
  exit 0
}

# Lexical, because the target of a Write may not exist yet. macOS reaches /tmp and /var through /private.
normalize_path() {
  local p="$1" cwd="$2" part out=()
  [[ "$p" == /* ]] || p="$cwd/$p"
  local IFS=/
  set -f
  for part in $p; do
    case "$part" in
      "" | .) ;;
      ..) [ "${#out[@]}" -gt 0 ] && unset 'out[${#out[@]}-1]' ;;
      *) out+=("$part") ;;
    esac
  done
  set +f
  p="/${out[*]-}"
  case "$p" in /private/tmp/* | /private/var/*) p="${p#/private}" ;; esac
  printf '%s' "$p"
}

write_allowed() { # <normalized path> <session_id>
  local p="$1" sid="$2" root projects
  root=$(normalize_path "$(ledger_root)" /)
  projects=$(normalize_path "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" /)
  [[ "$p" == "$root"/* ]] && return 0
  [[ "$p" == */.claude/plans/* ]] && return 0
  [[ "$p" == "$projects"/* && "${p#"$projects"/}" =~ ^[^/]+/memory/ ]] && return 0
  [[ "$p" =~ ^/tmp/claude-[0-9]+/[^/]+/$sid/scratchpad/ ]] && return 0
  return 1
}

# Splits one command segment into SEG_W and sets SEG_I to its command word, past redirections,
# assignments, keywords and wrappers. Globals, because bash 3.2 has no namerefs.
segment_words() {
  SEG_W=()
  local word
  # xargs does shell quote removal, so a quoted argument stays one word.
  while IFS= read -r word; do SEG_W+=("$word"); done < <(xargs printf '%s\n' <<<"$1" 2>/dev/null)
  [ "${#SEG_W[@]}" -gt 0 ] || read -r -a SEG_W <<<"${1//[\"\'\\]/}" || true
  local i=0 n=${#SEG_W[@]}
  while [ "$i" -lt "$n" ]; do
    if [[ "${SEG_W[$i]}" =~ ^[0-9]*[\<\>]+$ ]]; then
      i=$((i + 2))
    elif [[ "${SEG_W[$i]}" =~ ^[0-9]*[\<\>] || "${SEG_W[$i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= || "${SEG_W[$i]}" =~ ^(if|then|else|elif|do|while|until|!|time|nohup|exec)$ ]]; then
      i=$((i + 1))
    elif [[ "${SEG_W[$i]}" =~ ^(env|command|sudo)$ ]]; then
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ "${SEG_W[$i]}" == -* ]]; do
        [[ "${SEG_W[$i]}" =~ ^(-u|-C|-g)$ ]] && i=$((i + 1))
        i=$((i + 1))
      done
    else
      break
    fi
  done
  SEG_I=$i
}

# True when one command segment runs git commit, git push, or opens a PR with a code host's CLI
# (gh pr create for GitHub, glab mr create for GitLab).
segment_forbidden() {
  segment_words "$1"
  [ "${#SEG_W[@]}" -gt 0 ] || return 1
  local -a w=("${SEG_W[@]}")
  local i=$SEG_I n=${#SEG_W[@]}
  [ "$i" -lt "$n" ] || return 1
  local cmd="${w[$i]##*/}" opts
  cmd="${cmd//\\/}"
  case "$cmd" in
    git) opts='^(-C|-c|--git-dir|--work-tree|--namespace)$' ;;
    gh) opts='^(-R|--repo|--hostname)$' ;;
    glab) opts='^(-R|--repo)$' ;;
    *) return 1 ;;
  esac
  # Skip global options (and the value of those that take one) to reach the subcommand.
  i=$((i + 1))
  while [ "$i" -lt "$n" ] && [[ "${w[$i]}" == -* ]]; do
    [[ "${w[$i]}" =~ $opts ]] && i=$((i + 1))
    i=$((i + 1))
  done
  case "$cmd" in
    git) [[ "${w[$i]:-}" =~ ^(commit|push)$ ]] ;;
    gh) [ "${w[$i]:-} ${w[$((i + 1))]:-}" = "pr create" ] ;;
    glab) [ "${w[$i]:-} ${w[$((i + 1))]:-}" = "mr create" ] ;;
  esac
}

bash_forbidden() {
  local seg
  while IFS= read -r seg; do
    seg="${seg#"${seg%%[![:space:]({]*}"}"
    segment_forbidden "$seg" && return 0
  done < <(tr ';&|()\n' '\n\n\n\n\n\n' <<<"$1")
  return 1
}

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[[ "$session_id" =~ ^[A-Za-z0-9-]+$ ]] || exit 0
tool=$(jq -r '.tool_name // empty' <<<"$input")

# A /project:ask turn reads only, in any session; ask-mode.sh marks it from the prompt, and the
# Skill tool marks it here when the skill is invoked that way.
if [ "$tool" = Skill ] && [[ "$(jq -r '.tool_input.skill // empty' <<<"$input")" =~ ^(project:)?ask$ ]]; then
  ask_mark "$session_id"
  exit 0
fi
if [ -f "$(ask_marker "$session_id")" ]; then
  ask_allowed "$input" || deny "$ASK_MSG"
  exit 0
fi

# Any send by any session, recorded so ledger.sh doctor can show the app's send tool and whether the
# sender was recognized as a child or sub-lead. Only the tool name, field names and ids, never the text.
if [[ "$tool" == *[Mm]essage* || "$tool" == *[Ss]end* ]]; then
  who=$(relay_sender "$session_id") || who="unrecognized"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%d %H:%M')" "$tool" "$(jq -r '.tool_input | keys | join(",")' <<<"$input" 2>/dev/null)" \
    "${who%% *}" "session ${session_id:0:8}, desktop id $([ -n "${CLAUDE_CODE_HOST_SESSION_ID:-}" ] && echo set || echo unset)" >"$(ledger_root)/.relay-probe" 2>/dev/null
fi

# A child or sub-lead messaging its lead sends only what the user must act on or know.
if [[ "$tool" == *[Mm]essage* ]] && sender=$(relay_sender "$session_id"); then
  # What a subordinate's send looked like, so ledger.sh doctor can show which tool the app uses.
  target=$(jq -r '.tool_input.to // .tool_input.session_id // .tool_input.recipient // empty' <<<"$input")
  printf '%s\t%s\t%s\n' "$(date '+%Y-%m-%d %H:%M')" "$tool" "$(jq -r '.tool_input | keys | join(",")' <<<"$input" 2>/dev/null)" \
    >"$(ledger_root)/${sender#* }/.relay-send-last" 2>/dev/null
  if [[ "$tool" == SendMessage || "$tool" == *__send_message ]] && [ -n "$target" ] && relay_to_lead "${sender#* }" "$target"; then
    why=$(relay_refusal "${sender%% *}" "${sender#* }" "$(jq -r '.tool_input.message // .tool_input.text // .tool_input.content // empty' <<<"$input")")
    [ -z "$why" ] || deny "$why"
  fi
  exit 0
fi

# Cheap pre-check: this hook runs on every tool call in every session.
grep -qs "^$session_id"$'\t' "$(ledger_root)"/*/leads || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
[ -f "$(ledger_root)/$slug/purity-guard" ] || exit 0

case "$tool" in
  Edit | MultiEdit | Write | NotebookEdit)
    target=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
    [ -n "$target" ] || exit 0
    cwd=$(jq -r '.cwd // empty' <<<"$input")
    write_allowed "$(normalize_path "$target" "${cwd:-$PWD}")" "$session_id" || deny "$DELEGATE_MSG"
    ;;
  Bash)
    bash_forbidden "$(jq -r '.tool_input.command // empty' <<<"$input")" && deny "$DELEGATE_MSG"
    ;;
esac
exit 0
