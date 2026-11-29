#!/usr/bin/env bash
# Read-only /project:ask turns: ask-mode.sh marks and clears the turn, and the guard holds it to reads.
# Run: bash plugins/project/hooks/tests/ask-mode.test.sh

set -uo pipefail

hooks="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
guard="$hooks/pretooluse-lead-guard.sh"
mode="$hooks/ask-mode.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" PROJECT_LEDGER_ROOT="$tmp/home/.claude/ledgers"
export CLAUDE_PLUGIN_ROOT="$tmp/root"
mkdir -p "$CLAUDE_CONFIG_DIR" "$tmp/repo"

lead="aaaaaaaa-1111-2222-3333-444444444444"
other="bbbbbbbb-1111-2222-3333-444444444444"
CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" init demo-proj "Demo" >/dev/null
CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" join demo-proj lead >/dev/null
touch "$PROJECT_LEDGER_ROOT/demo-proj/purity-guard"
marker() { printf '%s/.ask/%s' "$PROJECT_LEDGER_ROOT" "$1"; }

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
ledger_cmd() { printf 'bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" %s' "$1"; }

# Marking and clearing.
event "$lead" UserPromptSubmit "/project:ask why did we pick the queue?"
check "typed /project:ask marks the turn" test -f "$(marker "$lead")"
event "$lead" Stop
check "Stop clears the mark" test ! -f "$(marker "$lead")"
event "$lead" UserPromptSubmit "/ask what is open?"
check "typed /ask marks the turn" test -f "$(marker "$lead")"
event "$lead" UserPromptSubmit "now fix it"
check "any other prompt clears the mark" test ! -f "$(marker "$lead")"
event "$lead" UserPromptSubmit "<command-name>/project:ask</command-name> what is open?"
check "an expanded command marks the turn" test -f "$(marker "$lead")"
event "$lead" SessionStart
check "a new start clears the mark" test ! -f "$(marker "$lead")"
event "$lead" UserPromptSubmit "/project:asked nothing"
check "a longer command name does not mark" test ! -f "$(marker "$lead")"
event "$lead" UserPromptSubmit "please /ask later"
check "/ask mid-prompt does not mark" test ! -f "$(marker "$lead")"
decide "$lead" Skill '{"skill": "project:ask", "args": "what is open?"}' >/dev/null
check "the Skill tool marks the turn" test -f "$(marker "$lead")"

# In the ask turn: writes denied everywhere, the ledger and memory included.
expect deny "ask: Edit in the repo" "$lead" Edit "$(edit "$tmp/repo/a.ts")"
expect deny "ask: Edit LEDGER.md" "$lead" Edit "$(edit "$PROJECT_LEDGER_ROOT/demo-proj/LEDGER.md")"
expect deny "ask: Write a memory file" "$lead" Write "$(edit "$PROJECT_LEDGER_ROOT/demo-proj/memory/gotchas.md")"
expect deny "ask: NotebookEdit" "$lead" NotebookEdit "$(jq -n --arg p "$tmp/repo/n.ipynb" '{notebook_path: $p}')"
expect deny "ask: TodoWrite" "$lead" TodoWrite '{"todos": []}'
expect deny "ask: start a child session" "$lead" mcp__ccd_session__start_session '{"title": "x"}'
expect deny "ask: message a session" "$lead" SendMessage '{"to": "x", "message": "y"}'
expect deny "ask: connector create" "$lead" mcp__github__create_pull_request '{}'
expect deny "ask: connector get-or-create" "$lead" mcp__vendor__get_or_create_drive '{}'
expect deny "ask: connector camelCase update" "$lead" mcp__tracker__updateIssue '{}'
expect deny "ask: Agent in a worktree" "$lead" Agent '{"prompt": "x", "isolation": "worktree"}'

# Bash: writes, deletes and state changes denied.
expect deny "ask: rm" "$lead" Bash "$(sh_ 'rm -f a.ts')"
expect deny "ask: redirect into a file" "$lead" Bash "$(sh_ 'echo x > LEDGER.md')"
expect deny "ask: append into a file" "$lead" Bash "$(sh_ 'cat a >>b')"
expect deny "ask: tee" "$lead" Bash "$(sh_ 'git log | tee out.txt')"
expect deny "ask: sed -i" "$lead" Bash "$(sh_ "sed -i 's/a/b/' a.ts")"
expect deny "ask: git commit" "$lead" Bash "$(sh_ 'git commit -m x')"
expect deny "ask: git checkout" "$lead" Bash "$(sh_ 'git checkout -b x')"
expect deny "ask: git -c alias" "$lead" Bash "$(sh_ 'git -c alias.l=!rm log')"
expect deny "ask: git diff --output" "$lead" Bash "$(sh_ 'git diff --output=x.patch')"
expect deny "ask: find -delete" "$lead" Bash "$(sh_ 'find . -name "*.tmp" -delete')"
expect deny "ask: find -exec" "$lead" Bash "$(sh_ 'find . -exec rm {} ;')"
expect deny "ask: xargs rm" "$lead" Bash "$(sh_ 'ls | xargs rm')"
expect deny "ask: command substitution" "$lead" Bash "$(sh_ 'echo $(rm a)')"
expect deny "ask: backticks" "$lead" Bash "$(sh_ 'echo `touch a`')"
expect deny "ask: bash -c" "$lead" Bash "$(sh_ 'bash -c "rm a"')"
expect deny "ask: gh pr create" "$lead" Bash "$(sh_ 'gh pr create --fill')"
expect deny "ask: gh pr merge" "$lead" Bash "$(sh_ 'gh pr merge 3')"
expect deny "ask: gh api with fields" "$lead" Bash "$(sh_ 'gh api repos/o/r/issues -f title=x')"
expect deny "ask: gh api POST" "$lead" Bash "$(sh_ 'gh api -X POST repos/o/r/labels')"
expect deny "ask: sort -o" "$lead" Bash "$(sh_ 'sort -o a.txt a.txt')"
expect deny "ask: ledger.sh decide" "$lead" Bash "$(sh_ "$(ledger_cmd 'decide demo-proj --by lead "x" "y"')")"
expect deny "ask: ledger.sh memory" "$lead" Bash "$(sh_ "$(ledger_cmd 'memory demo-proj')")"
expect deny "ask: ledger.sh status writes STATUS.md" "$lead" Bash "$(sh_ "$(ledger_cmd 'status demo-proj')")"
expect deny "ask: a look-alike ledger.sh" "$lead" Bash "$(sh_ 'bash ./ledger.sh decisions')"

# Reads allowed.
expect allow "ask: Read" "$lead" Read "$(jq -n --arg p "$PROJECT_LEDGER_ROOT/demo-proj/MEMORY.md" '{file_path: $p}')"
expect allow "ask: Grep" "$lead" Grep '{"pattern": "x"}'
expect allow "ask: Agent lookup" "$lead" Agent '{"prompt": "find x", "subagent_type": "lead-runner"}'
expect allow "ask: list sessions" "$lead" mcp__ccd_session_mgmt__list_sessions '{"linked": true}'
expect allow "ask: connector fetch" "$lead" mcp__vendor__notion-fetch '{"id": "x"}'
expect allow "ask: cat and grep" "$lead" Bash "$(sh_ 'cat LEDGER.md | grep -n "Q3"')"
expect allow "ask: stderr to /dev/null" "$lead" Bash "$(sh_ 'ls memory 2>/dev/null || true')"
expect allow "ask: quoted > in a pattern" "$lead" Bash "$(sh_ 'grep -n "a > b" LEDGER.md')"
expect allow "ask: git log with -C" "$lead" Bash "$(sh_ 'git -C /r log --oneline -5')"
expect allow "ask: git show" "$lead" Bash "$(sh_ 'git show HEAD:README.md | head -20')"
expect allow "ask: gh pr view" "$lead" Bash "$(sh_ 'gh pr view 9 --json state')"
expect allow "ask: gh api GET with fields" "$lead" Bash "$(sh_ 'gh api -X GET search/code -f q=x')"
expect allow "ask: find by name" "$lead" Bash "$(sh_ 'find . -name "*.md"')"
expect allow "ask: ledger.sh decisions" "$lead" Bash "$(sh_ "$(ledger_cmd 'decisions demo-proj --all')")"
expect allow "ask: ledger.sh path" "$lead" Bash "$(sh_ "$(ledger_cmd 'path')")"
expect allow "ask: assignment from a read" "$lead" Bash "$(sh_ 'd=$(git rev-parse HEAD); echo "$d"')"

# Other sessions are untouched, and the turn ends.
expect allow "another session: Edit" "$other" Edit "$(edit "$tmp/repo/a.ts")"
event "$lead" Stop
expect allow "after the turn: lead Edits the ledger" "$lead" Edit "$(edit "$PROJECT_LEDGER_ROOT/demo-proj/LEDGER.md")"
expect deny "after the turn: purity guard still denies repo edits" "$lead" Edit "$(edit "$tmp/repo/a.ts")"

# An unbound session gets the same read-only turn.
event "$other" UserPromptSubmit "/project:ask what is this?"
expect deny "unbound ask: Edit in the repo" "$other" Edit "$(edit "$tmp/repo/a.ts")"
expect allow "unbound ask: Read" "$other" Read "$(jq -n --arg p "$tmp/repo/a.ts" '{file_path: $p}')"

msg=$(jq -n --arg s "$other" '{session_id: $s, tool_name: "Write", tool_input: {file_path: "/x"}}' | bash "$guard" |
  jq -r '.hookSpecificOutput.permissionDecisionReason')
[[ "$msg" == *"read-only /project:ask turn"* ]] && pass "denial names the read-only turn" || fail "denial message: $msg"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
