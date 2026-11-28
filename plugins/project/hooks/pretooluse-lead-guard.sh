#!/usr/bin/env bash
# Leads coordinate: a bound lead (and its subagents, which share its session_id) may not edit source or open a PR;
# a lead may bind, track and arm auto-fix on a PR, but fixes go to children.
# A bound lead's own calls (no agent_id) are further limited to coordination tools; lookups go to lead-runner.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"

DELEGATE_MSG="This session is a project lead, and leads coordinate rather than build. Delegate this to a child session (start_session with a brief) and let the child edit, commit and open the PR. Writes stay allowed in the ledger root, .claude/plans/, .claude/handoffs/, the session scratchpad and the memory directory. \`ledger.sh leave\` turns this guard off."

RUNNER_MSG="This session is a project lead, and a lead's own calls are limited to ledger.sh, starting sessions and agents, messaging, asking the user, the task list, and reads inside the ledger root and .claude/plans/. Send this to \`lead-runner\` (Agent with subagent_type lead-runner and the question) and act on its answer; build work goes to a child session. \`ledger.sh leave\` turns this guard off."

# Coordination tools a bound lead calls itself. The ccd and plan-mode entries are the
# app plumbing the project skill itself uses (status, join, wrap-up), plus session title and sidebar state.
LEAD_TOOLS=" mcp__ccd_session__start_session mcp__ccd_session__dismiss_task Agent Task SendMessage AskUserQuestion \
TodoWrite TaskCreate TaskUpdate TaskList TaskGet TaskStop mcp__ccd_turn__update_plan mcp__ccd_turn__wrap_up \
ToolSearch Skill EnterPlanMode ExitPlanMode mcp__ccd_session_mgmt__list_sessions mcp__ccd_view__show_pane \
mcp__ccd_directory__request_directory mcp__ccd_session_mgmt__send_message mcp__ccd_session_mgmt__get_session \
mcp__ccd_pr__get_status mcp__ccd_pr__unbind_pr mcp__ccd_pr__bind_pr mcp__ccd_pr__set_monitor mcp__ccd_session__mark_chapter mcp__ccd_session_mgmt__archive_session \
mcp__ccd_session_mgmt__stop_session mcp__ccd_session_mgmt__set_session_title mcp__ccd_sidebar__mark_completed \
mcp__ccd_sidebar__set_unread mcp__ccd_sidebar__set_pinned mcp__ccd_sidebar__move_sessions "

deny() {
  jq -n --arg why "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
  exit 0
}

# Lexical, because the target of a Write may not exist yet.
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
  printf '/%s' "${out[*]-}"
}

# macOS reaches /tmp and /var through /private; compare on one spelling.
canon() {
  case "$1" in
    /private/tmp/* | /private/var/*) printf '%s' "${1#/private}" ;;
    *) printf '%s' "$1" ;;
  esac
}

under() { [[ "$1" == "$2"/* ]]; }

write_allowed() { # <normalized path> <session_id>
  local p sid="$2" root projects
  p=$(canon "$1")
  root=$(canon "$(normalize_path "$(ledger_root)" /)")
  projects=$(canon "$(normalize_path "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" /)")
  under "$p" "$root" && return 0
  [[ "$p" == */.claude/plans/* || "$p" == */.claude/handoffs/* ]] && return 0
  under "$p" "$projects" && [[ "${p#"$projects"/}" =~ ^[^/]+/memory/ ]] && return 0
  [[ "$p" =~ ^/tmp/claude-[0-9]+/[^/]+/$sid/scratchpad/ ]] && return 0
  return 1
}

# Only this plugin's own ledger.sh, by the forms the skill and tests use.
# Install paths are matched by shape, not just $here: a session keeps the hook dir it started with,
# so after an update the skill's newer cache path would otherwise be denied.
is_trusted_ledger() {
  local p="$1" cfg mkt=evilbrettdesigns seg='[A-Za-z0-9._-]+'
  case "$p" in
    '${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh' | '$CLAUDE_PLUGIN_ROOT/hooks/ledger.sh' | "$here/ledger.sh") return 0 ;;
  esac
  [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ "$p" = "$CLAUDE_PLUGIN_ROOT/hooks/ledger.sh" ] && return 0
  [[ "$p" == *'/../'* || "$p" == *'/./'* ]] && return 1
  # No ~ forms: the lexer drops quotes, and a quoted ~ is not expanded by bash.
  if [[ "$here" =~ /plugins/cache/($seg)/project/ || "$here" =~ /plugins/marketplaces/($seg)/plugins/project/ ]]; then
    mkt="${BASH_REMATCH[1]}"
  fi
  cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  cfg="${cfg%/}"
  for base in "$cfg" "$HOME/.claude"; do
    [[ "$p" =~ ^"$base"/plugins/cache/"$mkt"/project/$seg/hooks/ledger\.sh$ ]] && return 0
    [[ "$p" =~ ^"$base"/plugins/marketplaces/"$mkt"/plugins/project/hooks/ledger\.sh$ ]] && return 0
  done
  return 1
}

# True when every simple command in $1 runs ledger.sh (directly or through bash/sh), with output
# redirected nowhere but /dev/null or another descriptor. Quote-aware; command and process
# substitutions and heredocs fail, since their inner commands cannot be checked lexically.
bash_is_ledger() {
  local c="$1" i ch nx q="" word="" have=0 redir=0 n=${#1}
  local -a w=()
  _word_end() {
    if [ "$have" = 1 ]; then
      if [ "$redir" = 1 ]; then
        [ "$word" = /dev/null ] || return 1
        redir=0
      else
        w+=("$word")
      fi
    fi
    word="" have=0
  }
  _seg_end() {
    _word_end || return 1
    [ "$redir" = 0 ] || return 1
    local k=0 m=${#w[@]}
    if [ "$m" -gt 0 ]; then
      # No variable assignments: BASH_ENV, ENV or PATH would run other code around ledger.sh.
      if [[ "${w[$k]:-}" =~ ^(/bin/|/usr/bin/|/opt/homebrew/bin/|/usr/local/bin/)?(bash|sh)$ ]]; then
        k=$((k + 1))
        while [ "$k" -lt "$m" ] && [[ "${w[$k]}" =~ ^-[eux]+$ ]]; do k=$((k + 1)); done
      fi
      is_trusted_ledger "${w[$k]:-}" || return 1
    fi
    w=()
  }
  for ((i = 0; i < n; i++)); do
    ch="${c:i:1}" nx="${c:i+1:1}"
    if [ "$q" = "'" ]; then
      [ "$ch" = "'" ] && q="" || word+="$ch"
      continue
    fi
    if [ "$ch" = "\\" ]; then
      [ "$nx" = $'\n' ] || { word+="$nx"; have=1; }
      i=$((i + 1))
      continue
    fi
    [ "$ch" = '`' ] && return 1
    [ "$ch" = '$' ] && [ "$nx" = "(" ] && return 1
    if [ "$q" = '"' ]; then
      [ "$ch" = '"' ] && q="" || word+="$ch"
      continue
    fi
    case "$ch" in
      "'" | '"') q="$ch"; have=1 ;;
      ' ' | $'\t') _word_end || return 1 ;;
      ';' | '|' | '(' | ')' | $'\n') _seg_end || return 1 ;;
      '&')
        if [ "$nx" = ">" ]; then # &> or &>> file
          _word_end || return 1
          i=$((i + 1)); [ "${c:i+1:1}" = ">" ] && i=$((i + 1))
          redir=1
        else
          _seg_end || return 1
        fi
        ;;
      '<' | '>')
        [ "$nx" = "(" ] && return 1
        [ "$ch$nx" = "<<" ] && return 1
        # A bare descriptor number before the operator belongs to it.
        [[ "$have" = 1 && "$word" =~ ^[0-9]+$ ]] && { word="" have=0; }
        _word_end || return 1
        [ "$nx" = ">" ] || [ "$nx" = "|" ] && i=$((i + 1))
        if [ "${c:i+1:1}" = "&" ]; then # >&2, <&0, >&-
          i=$((i + 1))
          while [[ "${c:i+1:1}" =~ [0-9-] ]]; do i=$((i + 1)); done
        elif [ "$ch" = ">" ]; then
          redir=1
        else
          redir=1 # input from anything but /dev/null could be a lookup
        fi
        ;;
      *) word+="$ch"; have=1 ;;
    esac
  done
  [ -z "$q" ] || return 1
  _seg_end
}

# Reads follow the write allowances: ledger root, plans, handoffs, scratchpad, memory.
read_allowed() { write_allowed "$@"; }

# Child reports land in the shared notes folder of the lead's desktop session (column 2 of leads).
# Compared on physical paths only, so `..`, symlinks and other spellings of HOME all resolve first.
physical() { # existing path -> physical path, or fail
  if command -v realpath >/dev/null 2>&1; then realpath "$1" 2>/dev/null; return; fi
  [ -L "$1" ] && return 1 # without realpath, refuse a symlinked last component
  local d
  d=$(cd -P "$(dirname "$1")" 2>/dev/null && pwd -P) || return 1
  printf '%s/%s' "${d%/}" "$(basename "$1")"
}
notes_read_allowed() { # <raw path> <cwd> <slug> <session_id>
  local p="$1" host realbase real
  host=$(awk -F'\t' -v s="$4" '$1 == s && $3 == "lead" { print $2; exit }' "$(ledger_root)/$3/leads" 2>/dev/null)
  [[ "$host" =~ ^local_[A-Za-z0-9-]+$ ]] || return 1
  realbase=$(cd -P "$HOME/Library/Application Support/Claude/side-session-notes/$host" 2>/dev/null && pwd -P) || return 1
  [[ "$p" == /* ]] || p="$2/$p"
  [ -e "$p" ] || return 1
  real=$(physical "$p") || return 1
  under "$real" "$realbase"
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
  local cmd="${w[$i]##*/}"
  case "${cmd//\\/}" in
    git)
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ "${w[$i]}" == -* ]]; do
        [[ "${w[$i]}" =~ ^(-C|-c|--git-dir|--work-tree|--namespace)$ ]] && i=$((i + 1))
        i=$((i + 1))
      done
      [[ "${w[$i]:-}" =~ ^(commit|push)$ ]]
      ;;
    gh)
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ "${w[$i]}" == -* ]]; do
        [[ "${w[$i]}" =~ ^(-R|--repo|--hostname)$ ]] && i=$((i + 1))
        i=$((i + 1))
      done
      [ "${w[$i]:-}" = pr ] && [ "${w[$((i + 1))]:-}" = create ]
      ;;
    glab)
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ "${w[$i]}" == -* ]]; do
        [[ "${w[$i]}" =~ ^(-R|--repo)$ ]] && i=$((i + 1))
        i=$((i + 1))
      done
      [ "${w[$i]:-}" = mr ] && [ "${w[$((i + 1))]:-}" = create ]
      ;;
    *) return 1 ;;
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

tool=$(jq -r '.tool_name // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cwd" ] || cwd="$PWD"

case "$tool" in
  Edit | MultiEdit | Write | NotebookEdit)
    target=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
    [ -n "$target" ] || exit 0
    write_allowed "$(normalize_path "$target" "$cwd")" "$session_id" || deny "$DELEGATE_MSG"
    ;;
  Bash)
    bash_forbidden "$(jq -r '.tool_input.command // empty' <<<"$input")" && deny "$DELEGATE_MSG"
    ;;
esac

# Wider guard: the lead's own calls only. Subagents carry an agent_id and keep their lookups.
[ -z "$(jq -r '.agent_id // empty' <<<"$input")" ] || exit 0
ledger_is_lead "$(ledger_root)/$slug" "$session_id" || exit 0

case "$tool" in
  Edit | MultiEdit | Write | NotebookEdit) exit 0 ;; # write_allowed above already decided
  Read)
    target=$(jq -r '.tool_input.file_path // empty' <<<"$input")
    if [ -n "$target" ]; then
      read_allowed "$(normalize_path "$target" "$cwd")" "$session_id" && exit 0
      notes_read_allowed "$target" "$cwd" "$slug" "$session_id" && exit 0
    fi
    ;;
  Bash)
    bash_is_ledger "$(jq -r '.tool_input.command // empty' <<<"$input")" && exit 0
    ;;
  *) [[ "$LEAD_TOOLS" == *" $tool "* ]] && exit 0 ;;
esac
deny "$RUNNER_MSG"
