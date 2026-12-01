#!/usr/bin/env bash
# Lead-purity guard: bound leads and their subagents are denied source edits and commits/pushes/PRs.
# Run: bash plugins/project/hooks/tests/lead-guard.test.sh

set -uo pipefail

hooks="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
guard="$hooks/pretooluse-lead-guard.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unset CLAUDE_CODE_PROJECTS_SESSION PROJECT_LEAD_IN_PROJECTS
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" PROJECT_LEDGER_ROOT="$tmp/home/.claude/ledgers"
# The decisions plugin, as its SessionStart hook would leave it: project-lead finds the CLI through this file.
export DECISIONS_ROOT="$tmp/decisions"
mkdir -p "$DECISIONS_ROOT" && (cd "$(dirname "${BASH_SOURCE[0]}")/../../../decisions/bin" && pwd | sed 's#$#/decisions.sh#') >"$DECISIONS_ROOT/cli"
export CLAUDE_PLUGIN_ROOT="$tmp/root"
mkdir -p "$CLAUDE_CONFIG_DIR" "$tmp/repo"

lead="aaaaaaaa-1111-2222-3333-444444444444"
other="bbbbbbbb-1111-2222-3333-444444444444"
CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" init demo-proj "Demo" >/dev/null
CLAUDE_CODE_SESSION_ID="$lead" CLAUDE_CODE_HOST_SESSION_ID="local_$lead" bash "$hooks/ledger.sh" own demo-proj lead >/dev/null
touch "$PROJECT_LEDGER_ROOT/demo-proj/purity-guard"
scratch="/private/tmp/claude-501/-Users-x-repo/$lead/scratchpad"
memory="$CLAUDE_CONFIG_DIR/projects/-Users-x-repo/memory"

# Prints "deny" or "allow" for one PreToolUse payload.
decide() { # <session> <tool> <tool_input json> [agent_id]
  local payload out
  payload=$(jq -n --arg s "$1" --arg t "$2" --argjson i "$3" --arg a "${4:-}" --arg c "$tmp/repo" \
    '{session_id: $s, tool_name: $t, tool_input: $i, cwd: $c, hook_event_name: "PreToolUse"} + (if $a == "" then {} else {agent_id: $a} end)')
  out=$(bash "$guard" <<<"$payload")
  [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null)" = deny ] && echo deny || echo allow
}
expect() { # <want> <label> <decide args...>
  local want="$1" label="$2" got
  shift 2
  got=$(decide "$@")
  [ "$got" = "$want" ] && pass "$label" || fail "$label: want $want, got $got"
}
edit() { jq -n --arg p "$1" '{file_path: $p, old_string: "a", new_string: "b"}'; }
sh_() { jq -n --arg c "$1" '{command: $c}'; }

# Bound lead: denied.
expect deny "lead: Edit outside the ledger root" "$lead" Edit "$(edit "$tmp/repo/src/app.ts")"
expect deny "lead: relative Write in the repo" "$lead" Write "$(edit "src/new.ts")"
expect deny "lead: .. escape from the ledger root" "$lead" Edit "$(edit "$PROJECT_LEDGER_ROOT/demo-proj/../../../repo/a.ts")"
expect deny "lead: NotebookEdit in the repo" "$lead" NotebookEdit "$(jq -n --arg p "$tmp/repo/n.ipynb" '{notebook_path: $p}')"
expect deny "lead: another session's scratchpad" "$lead" Write "$(edit "/private/tmp/claude-501/-Users-x-repo/$other/scratchpad/a.html")"
expect deny "lead: git commit" "$lead" Bash "$(sh_ 'git commit -m wip')"
expect deny "lead: git -C dir push" "$lead" Bash "$(sh_ 'cd x && git -C /r push origin HEAD')"
expect deny "lead: env-prefixed git commit" "$lead" Bash "$(sh_ 'GIT_AUTHOR_NAME=x git commit -am y')"
expect deny "lead: gh pr create in a pipeline" "$lead" Bash "$(sh_ 'echo body | gh pr create --fill')"
expect deny "lead: git push inside if" "$lead" Bash "$(sh_ 'if git push; then echo; fi')"
expect deny "lead: git push inside a for loop" "$lead" Bash "$(sh_ 'for i in 1; do git push; done')"
expect deny "lead: negated git push" "$lead" Bash "$(sh_ '! git push')"
expect deny "lead: env -u git commit" "$lead" Bash "$(sh_ 'env -u X git commit -m a')"
expect deny "lead: gh -R pr create" "$lead" Bash "$(sh_ 'gh -R owner/repo pr create --fill')"
expect deny "lead: glab mr create" "$lead" Bash "$(sh_ 'glab -R group/repo mr create --fill')"
expect deny "lead: MultiEdit in the repo" "$lead" MultiEdit "$(edit "$tmp/repo/a.ts")"
expect deny "lead: quoted git commit" "$lead" Bash "$(sh_ '"git" commit -m x')"
expect deny "lead: backslashed git push" "$lead" Bash "$(sh_ '\git push')"
expect deny "lead: glob in a repo path" "$lead" Write "$(edit "$tmp/repo/*/a.ts")"
expect deny "lead: git -C quoted dir with a space" "$lead" Bash "$(sh_ 'git -C "/repo path" push')"
expect deny "lead: redirection before git commit" "$lead" Bash "$(sh_ '</dev/null git commit -m x')"
expect deny "lead: fd redirection before gh pr create" "$lead" Bash "$(sh_ '2>/dev/null gh pr create --fill')"
expect deny "lead: spaced redirection before git push" "$lead" Bash "$(sh_ '< /dev/null git push')"
expect deny "lead: unbalanced quote still caught" "$lead" Bash "$(sh_ 'git commit -m "wip')"
expect deny "lead: git commit in a subshell" "$lead" Bash "$(sh_ '(git commit -m x)')"

# Bound lead: allowed.
expect allow "lead: Edit in the ledger root" "$lead" Edit "$(edit "$PROJECT_LEDGER_ROOT/demo-proj/LEDGER.md")"
expect allow "lead: Write in .claude/plans/" "$lead" Write "$(edit "$HOME/.claude/plans/plan.md")"
expect allow "lead: Write in repo .claude/plans/" "$lead" Write "$(edit ".claude/plans/p.md")"
expect deny "lead: Write in .claude/handoffs/" "$lead" Write "$(edit "$tmp/repo/.claude/handoffs/LATEST.md")"
expect allow "lead: Write in its scratchpad" "$lead" Write "$(edit "$scratch/page.html")"
expect allow "lead: Write in its scratchpad via /tmp" "$lead" Write "$(edit "${scratch#/private}/page.html")"
expect allow "lead: Write in the memory directory" "$lead" Write "$(edit "$memory/fact.md")"


# Lookups are not guarded; the standing rules send them to lead-runner.
expect allow "lead: Read in the repo" "$lead" Read "$(jq -n --arg p "$tmp/repo/a.ts" '{file_path: $p}')"
expect allow "lead: gh pr view" "$lead" Bash "$(sh_ 'gh pr view 1')"
expect allow "lead: git log" "$lead" Bash "$(sh_ 'git log -1')"
expect allow "lead: ledger.sh decide" "$lead" Bash "$(sh_ 'bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" decide demo-proj --by lead "x" "y"')"
expect allow "lead: an app tool" "$lead" mcp__ccd_session__start_session '{"title": "x"}'

# A session bound in a non-lead role gets the same purity rules.
CLAUDE_CODE_SESSION_ID="$other" bash "$hooks/ledger.sh" own demo-proj observer >/dev/null
expect allow "non-lead role: gh pr view" "$other" Bash "$(sh_ 'gh pr view 1')"
expect deny "non-lead role: git commit" "$other" Bash "$(sh_ 'git commit -m x')"
CLAUDE_CODE_SESSION_ID="$other" bash "$hooks/ledger.sh" leave >/dev/null

# Bound lead's subagent: same rules.
expect deny "subagent: Edit outside the ledger root" "$lead" Edit "$(edit "$tmp/repo/src/app.ts")" agent-123
expect deny "subagent: git push" "$lead" Bash "$(sh_ 'git push')" agent-123
expect allow "subagent: Write in the lead's scratchpad" "$lead" Write "$(edit "$scratch/a.md")" agent-123

# Unbound session: allowed.
expect allow "unbound: Edit in the repo" "$other" Edit "$(edit "$tmp/repo/src/app.ts")"
expect allow "unbound: git commit" "$other" Bash "$(sh_ 'git commit -m x')"
expect allow "unbound: gh pr view" "$other" Bash "$(sh_ 'gh pr view 1')"
expect allow "unbound: Notion fetch" "$other" mcp__00000000-0000-4000-8000-00000000000a__notion-fetch '{"id": "abc"}'
expect allow "unbound: Read in the repo" "$other" Read "$(jq -n --arg p "$tmp/repo/a.ts" '{file_path: $p}')"

# Marker gates the guard per ledger; leave turns it off.
rm "$PROJECT_LEDGER_ROOT/demo-proj/purity-guard"
expect allow "lead without marker: Edit in the repo" "$lead" Edit "$(edit "$tmp/repo/src/app.ts")"
touch "$PROJECT_LEDGER_ROOT/demo-proj/purity-guard"
CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" leave >/dev/null
expect allow "after leave: git commit" "$lead" Bash "$(sh_ 'git commit -m x')"

msg=$(CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" own demo-proj lead >/dev/null
  bash "$guard" <<<"$(jq -n --arg s "$lead" '{session_id: $s, tool_name: "Bash", tool_input: {command: "git push"}}')" |
  jq -r '.hookSpecificOutput.permissionDecisionReason')
[[ "$msg" == *"Delegate this to a child session"* ]] && pass "denial says to delegate to a child" || fail "denial message: $msg"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
