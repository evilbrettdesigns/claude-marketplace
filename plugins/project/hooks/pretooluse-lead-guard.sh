#!/usr/bin/env bash
# Leads coordinate: a session listed in a ledger's leads (and its subagents, which share its session_id) may not
# edit outside the ledger and its own notes, commit, push or open a PR while the ledger has a purity-guard marker.
# Lookups are not blocked; the standing rules send them to lead-runner. This is a guard rail, not a sandbox:
# writes through other Bash routes (bash -c, make, scripts) are not caught.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"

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

# True when one command segment runs git commit, git push, or opens a PR with a code host's CLI
# (gh pr create for GitHub, glab mr create for GitLab).
segment_forbidden() {
  local -a w=()
  local word
  # xargs does shell quote removal, so a quoted argument stays one word.
  while IFS= read -r word; do w+=("$word"); done < <(xargs printf '%s\n' <<<"$1" 2>/dev/null)
  [ "${#w[@]}" -gt 0 ] || read -r -a w <<<"${1//[\"\'\\]/}" || true
  local i=0 n=${#w[@]}
  # Skip redirections, assignments, keywords and wrappers to reach the command word.
  while [ "$i" -lt "$n" ]; do
    if [[ "${w[$i]}" =~ ^[0-9]*[\<\>]+$ ]]; then
      i=$((i + 2))
    elif [[ "${w[$i]}" =~ ^[0-9]*[\<\>] || "${w[$i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= || "${w[$i]}" =~ ^(if|then|else|elif|do|while|until|!|time|nohup|exec)$ ]]; then
      i=$((i + 1))
    elif [[ "${w[$i]}" =~ ^(env|command|sudo)$ ]]; then
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ "${w[$i]}" == -* ]]; do
        [[ "${w[$i]}" =~ ^(-u|-C|-g)$ ]] && i=$((i + 1))
        i=$((i + 1))
      done
    else
      break
    fi
  done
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
# Cheap pre-check: this hook runs on every tool call in every session.
grep -qs "^$session_id"$'\t' "$(ledger_root)"/*/leads || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
[ -f "$(ledger_root)/$slug/purity-guard" ] || exit 0

case "$(jq -r '.tool_name // empty' <<<"$input")" in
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
