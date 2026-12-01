#!/usr/bin/env bash
# Read-only /decisions:ask turns: ask-mode.sh marks and clears the turn, and pretooluse-ask.sh holds it to reads.
# Run: bash plugins/decisions/tests/ask.test.sh

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
guard="$here/hooks/pretooluse-ask.sh"
mode="$here/hooks/ask-mode.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unset CLAUDE_CODE_PROJECTS_SESSION DECISIONS_IN_PROJECTS DECISIONS_PROJECT_FILES
export HOME="$tmp/home" DECISIONS_ROOT="$tmp/home/.claude/decisions" CLAUDE_PLUGIN_ROOT="$tmp/root"
mkdir -p "$tmp/repo"

me="aaaaaaaa-1111-2222-3333-444444444444"
other="bbbbbbbb-1111-2222-3333-444444444444"
CLAUDE_CODE_SESSION_ID="$me" bash "$here/bin/decisions.sh" init demo "Demo" >/dev/null
marker() { printf '%s/.ask/%s' "$DECISIONS_ROOT" "$1"; }

event() { # <session> <event> [prompt]
  jq -n --arg s "$1" --arg e "$2" --arg p "${3:-}" '{session_id: $s, hook_event_name: $e} + (if $p == "" then {} else {prompt: $p} end)' | bash "$mode"
}
decide() { # <session> <tool> <tool_input json>
  local out
  out=$(jq -n --arg s "$1" --arg t "$2" --argjson i "$3" --arg c "$tmp/repo" \
    '{session_id: $s, tool_name: $t, tool_input: $i, cwd: $c, hook_event_name: "PreToolUse"}' | bash "$guard")
  [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null)" = deny ] && echo deny || echo allow
}
expect() { # <want> <label> <decide args...>
  local want="$1" label="$2" got
  shift 2
  got=$(decide "$@")
  [ "$got" = "$want" ] && pass "$label" || fail "$label: want $want, got $got"
}
check() { local label="$1"; shift; if "$@"; then pass "$label"; else fail "$label"; fi; }
edit() { jq -n --arg p "$1" '{file_path: $p, old_string: "a", new_string: "b"}'; }
sh_() { jq -n --arg c "$1" '{command: $c}'; }
cli() { printf 'bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh" %s' "$1"; }

# Marking and clearing.
event "$me" UserPromptSubmit "/decisions:ask why did we pick the queue?"
check "typed /decisions:ask marks the turn" test -f "$(marker "$me")"
event "$me" Stop
check "Stop clears the mark" test ! -f "$(marker "$me")"
event "$me" UserPromptSubmit "/ask what is open?"
check "typed /ask marks the turn" test -f "$(marker "$me")"
event "$me" UserPromptSubmit "now fix it"
check "any other prompt clears the mark" test ! -f "$(marker "$me")"
event "$me" UserPromptSubmit "<command-name>/decisions:ask</command-name> what is open?"
check "an expanded command marks the turn" test -f "$(marker "$me")"
event "$me" Stop
event "$me" UserPromptSubmit "/decisions:asked nothing"
check "a longer command name does not mark" test ! -f "$(marker "$me")"
event "$me" UserPromptSubmit "please /ask later"
check "/ask mid-prompt does not mark" test ! -f "$(marker "$me")"
expect allow "outside an ask turn: Edit" "$me" Edit "$(edit "$tmp/repo/a.ts")"
decide "$me" Skill '{"skill": "decisions:ask", "args": "what is open?"}' >/dev/null
check "the Skill tool marks the turn" test -f "$(marker "$me")"

# In the ask turn: writes denied everywhere.
expect deny "ask: Edit in the repo" "$me" Edit "$(edit "$tmp/repo/a.ts")"
expect deny "ask: Edit the log" "$me" Edit "$(edit "$DECISIONS_ROOT/demo/decisions.jsonl")"
expect deny "ask: NotebookEdit" "$me" NotebookEdit "$(jq -n --arg p "$tmp/repo/n.ipynb" '{notebook_path: $p}')"
expect deny "ask: TodoWrite" "$me" TodoWrite '{"todos": []}'
expect deny "ask: message a session" "$me" SendMessage '{"to": "x", "message": "y"}'
expect deny "ask: connector create" "$me" mcp__github__create_pull_request '{}'
expect deny "ask: connector get-or-create" "$me" mcp__vendor__get_or_create_drive '{}'
expect deny "ask: connector camelCase update" "$me" mcp__tracker__updateIssue '{}'
expect deny "ask: Agent in a worktree" "$me" Agent '{"prompt": "x", "isolation": "worktree"}'
expect deny "ask: rm" "$me" Bash "$(sh_ 'rm -f a.ts')"
expect deny "ask: redirect into a file" "$me" Bash "$(sh_ 'echo x > a.md')"
expect deny "ask: tee" "$me" Bash "$(sh_ 'git log | tee out.txt')"
expect deny "ask: BASH_ENV in front of the CLI" "$me" Bash "$(sh_ "env BASH_ENV=/tmp/x bash $here/bin/decisions.sh which")"
expect deny "ask: GIT_PAGER in front of git" "$me" Bash "$(sh_ 'GIT_PAGER=evil git log')"
expect deny "ask: sort -uo" "$me" Bash "$(sh_ 'sort -uo rows rows')"
expect deny "ask: sort --out abbreviation" "$me" Bash "$(sh_ 'sort --out=rows rows')"
expect deny "ask: git diff --out abbreviation" "$me" Bash "$(sh_ 'git diff --out=x')"
expect deny "ask: sed -i" "$me" Bash "$(sh_ "sed -i 's/a/b/' a.ts")"
expect deny "ask: git commit" "$me" Bash "$(sh_ 'git commit -m x')"
expect deny "ask: git -c alias" "$me" Bash "$(sh_ 'git -c alias.l=!rm log')"
expect deny "ask: find -delete" "$me" Bash "$(sh_ 'find . -name "*.tmp" -delete')"
expect deny "ask: command substitution" "$me" Bash "$(sh_ 'echo $(rm a)')"
expect deny "ask: backticks" "$me" Bash "$(sh_ 'echo `touch a`')"
expect deny "ask: bash -c" "$me" Bash "$(sh_ 'bash -c "rm a"')"
expect deny "ask: gh api with fields" "$me" Bash "$(sh_ 'gh api repos/o/r/issues -f title=x')"
expect deny "ask: decisions.sh record" "$me" Bash "$(sh_ "$(cli 'record --by lead "x" "y"')")"
expect deny "ask: decisions.sh ratify" "$me" Bash "$(sh_ "$(cli 'ratify D1 --by Robin')")"
expect deny "ask: decisions.sh publish" "$me" Bash "$(sh_ "$(cli 'publish')")"
expect deny "ask: a look-alike decisions.sh" "$me" Bash "$(sh_ 'bash ./decisions.sh list')"

# Reads allowed.
expect allow "ask: Read" "$me" Read "$(jq -n --arg p "$DECISIONS_ROOT/demo/DECISIONS.md" '{file_path: $p}')"
expect allow "ask: Grep" "$me" Grep '{"pattern": "x"}'
expect allow "ask: Agent lookup" "$me" Agent '{"prompt": "find x"}'
expect allow "ask: connector fetch" "$me" mcp__vendor__notion-fetch '{"id": "x"}'
expect allow "ask: cat and grep" "$me" Bash "$(sh_ 'cat DECISIONS.md | grep -n "D3"')"
expect allow "ask: stderr to /dev/null" "$me" Bash "$(sh_ 'ls x 2>/dev/null || true')"
expect allow "ask: git log with -C" "$me" Bash "$(sh_ 'git -C /r log --oneline -5')"
expect allow "ask: gh pr view" "$me" Bash "$(sh_ 'gh pr view 9 --json state')"
expect allow "ask: decisions.sh list" "$me" Bash "$(sh_ "$(cli 'list --all')")"
expect allow "ask: decisions.sh path" "$me" Bash "$(sh_ "$(cli 'path')")"
expect allow "ask: the expanded CLI path" "$me" Bash "$(sh_ "bash $here/bin/decisions.sh which")"
expect allow "ask: a session id in front of the CLI" "$me" Bash "$(sh_ "CLAUDE_CODE_SESSION_ID=x bash $here/bin/decisions.sh which")"
expect allow "ask: sort -u" "$me" Bash "$(sh_ 'sort -u rows')"

# Other sessions are untouched, and the turn ends.
expect allow "another session: Edit" "$other" Edit "$(edit "$tmp/repo/a.ts")"
event "$me" Stop
expect allow "after the turn: Edit" "$me" Edit "$(edit "$tmp/repo/a.ts")"

msg=$(jq -n --arg s "$me" '{session_id: $s, tool_name: "Skill", tool_input: {skill: "ask"}}' | bash "$guard"
  jq -n --arg s "$me" '{session_id: $s, tool_name: "Write", tool_input: {file_path: "/x"}}' | bash "$guard" |
  jq -r '.hookSpecificOutput.permissionDecisionReason')
[[ "$msg" == *"read-only /decisions:ask turn"* ]] && pass "the denial names the read-only turn" || fail "denial message: $msg"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
