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
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" PROJECT_LEDGER_ROOT="$tmp/home/.claude/ledgers"
export CLAUDE_PLUGIN_ROOT="$tmp/root"
mkdir -p "$CLAUDE_CONFIG_DIR" "$tmp/repo"

lead="aaaaaaaa-1111-2222-3333-444444444444"
other="bbbbbbbb-1111-2222-3333-444444444444"
CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" init demo-proj "Demo" >/dev/null
CLAUDE_CODE_SESSION_ID="$lead" CLAUDE_CODE_HOST_SESSION_ID="local_$lead" bash "$hooks/ledger.sh" join demo-proj lead >/dev/null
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
expect allow "lead: Write in .claude/handoffs/" "$lead" Write "$(edit "$tmp/repo/.claude/handoffs/LATEST.md")"
expect allow "lead: Write in its scratchpad" "$lead" Write "$(edit "$scratch/page.html")"
expect allow "lead: Write in its scratchpad via /tmp" "$lead" Write "$(edit "${scratch#/private}/page.html")"
expect allow "lead: Write in the memory directory" "$lead" Write "$(edit "$memory/fact.md")"

# Wider guard: a bound lead's own calls are limited; lookups go to lead-runner.
rd() { jq -n --arg p "$1" '{file_path: $p}'; }
L='bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh"'
for t in mcp__ccd_session_mgmt__set_session_title mcp__ccd_sidebar__mark_completed mcp__ccd_sidebar__set_unread \
  mcp__ccd_sidebar__set_pinned mcp__ccd_sidebar__move_sessions mcp__ccd_session__mark_chapter mcp__ccd_turn__wrap_up; do
  expect allow "lead: $t" "$lead" "$t" '{"title": "x"}'
done
for t in mcp__ccd_sidebar__create_group mcp__ccd_sidebar__delete_section mcp__ccd_sidebar__set_view \
  mcp__ccd_session_mgmt__set_session_model mcp__ccd_session_mgmt__search_session_transcripts mcp__ccd_session_mgmt__export_transcript; do
  expect deny "lead: $t" "$lead" "$t" '{}'
done
expect deny "lead: gh pr view" "$lead" Bash "$(sh_ 'gh pr view 244')"
expect deny "lead: git status and log" "$lead" Bash "$(sh_ 'git status && git log --grep commit')"
expect deny "lead: Notion fetch" "$lead" mcp__00000000-0000-4000-8000-00000000000a__notion-fetch '{"id": "abc"}'
expect deny "lead: Linear get_issue" "$lead" mcp__00000000-0000-4000-8000-00000000000b__get_issue '{"id": "ABC-1"}'
expect deny "lead: Grep" "$lead" Grep '{"pattern": "x"}'
expect deny "lead: Glob" "$lead" Glob '{"pattern": "**/*.ts"}'
expect deny "lead: WebFetch" "$lead" WebFetch '{"url": "https://example.com"}'
expect deny "lead: Read in the repo" "$lead" Read "$(rd "$tmp/repo/a.ts")"
expect deny "lead: Read .. escape from the ledger root" "$lead" Read "$(rd "$PROJECT_LEDGER_ROOT/demo-proj/../../x.md")"
expect deny "lead: ledger.sh then a lookup" "$lead" Bash "$(sh_ "$L status demo-proj && gh pr list")"
expect deny "lead: ledger.sh piped to a lookup" "$lead" Bash "$(sh_ "$L status demo-proj | xargs gh pr view")"
expect deny "lead: ledger.sh with a command substitution" "$lead" Bash "$(sh_ "$L decide demo-proj \"\$(gh pr view 1)\" --by lead")"
expect deny "lead: ledger.sh with backticks" "$lead" Bash "$(sh_ "$L decide demo-proj \`cat x\` --by lead")"
expect deny "lead: ledger.sh redirected into the repo" "$lead" Bash "$(sh_ "$L status demo-proj > $tmp/repo/out.md")"
expect deny "lead: cat a ledger file" "$lead" Bash "$(sh_ "cat $PROJECT_LEDGER_ROOT/demo-proj/LEDGER.md")"
expect deny "lead: a script named like ledger.sh's argument" "$lead" Bash "$(sh_ 'bash other.sh ledger.sh')"
expect deny "lead: denial names lead-runner even for a lookup" "$lead" Bash "$(sh_ 'ls')"
expect allow "lead: ledger.sh status" "$lead" Bash "$(sh_ "$L status demo-proj")"
expect allow "lead: ledger.sh chained with ledger.sh" "$lead" Bash "$(sh_ "$L status demo-proj && $L decisions demo-proj --unratified")"
expect allow "lead: ledger.sh decide with parens and ; in the text" "$lead" Bash "$(sh_ "$L decide demo-proj 'Use X (Q8); not Y | Z' --by Robin")"
expect allow "lead: ledger.sh with stderr to stdout" "$lead" Bash "$(sh_ "$L status demo-proj 2>&1")"
expect allow "lead: ledger.sh to /dev/null" "$lead" Bash "$(sh_ "$L join demo-proj lead >/dev/null 2>&1")"
expect allow "lead: ledger.sh by absolute path" "$lead" Bash "$(sh_ "$hooks/ledger.sh path demo-proj")"
expect allow "lead: decide with backslash-newline continuation" "$lead" Bash "$(sh_ "$L decide demo-proj \\
  --by Robin \\
  \"Use X\" \"why\"")"
expect allow "lead: decide with escaped quotes" "$lead" Bash "$(sh_ "$L decide demo-proj \"say \\\"hi\\\"\" --by lead")"
expect allow "lead: decide with a newline in quoted text" "$lead" Bash "$(sh_ "$L decide demo-proj \"line one
line two\" --by lead")"
expect allow "lead: decide text that looks like redirects" "$lead" Bash "$(sh_ "$L decide demo-proj '> 50% want it' \"3>2 options\" '&>1' --by lead")"
expect allow "lead: decide with \$( and backticks in single quotes" "$lead" Bash "$(sh_ "$L decide demo-proj 'run \$(x) and \`y\`' --by lead")"
expect deny "lead: BASH_ENV before bash ledger.sh" "$lead" Bash "$(sh_ "BASH_ENV=$tmp/evil $L status demo-proj")"
expect deny "lead: PATH override with bare ledger.sh" "$lead" Bash "$(sh_ "PATH=$tmp/x ledger.sh status")"
expect deny "lead: someone else's ledger.sh" "$lead" Bash "$(sh_ "bash $tmp/attacker/ledger.sh status")"
expect deny "lead: ledger.sh reading stdin from a file" "$lead" Bash "$(sh_ "$L status demo-proj < /etc/passwd")"
expect allow "lead: homebrew bash ledger.sh" "$lead" Bash "$(sh_ "/opt/homebrew/bin/bash $hooks/ledger.sh status demo-proj")"
expect allow "lead: ledger.sh reading stdin from a file" "$lead" Bash "$(sh_ "$L status demo-proj < /dev/null")"
expect allow "lead: unquoted \$CLAUDE_PLUGIN_ROOT form" "$lead" Bash "$(sh_ 'bash $CLAUDE_PLUGIN_ROOT/hooks/ledger.sh status demo-proj')"
expect deny "lead: ledger.sh with a heredoc" "$lead" Bash "$(sh_ "$L decide demo-proj <<EOF
x
EOF")"
expect deny "lead: ledger.sh with process substitution" "$lead" Bash "$(sh_ "$L decide demo-proj < <(gh pr view 1)")"
expect deny "lead: ledger.sh appended into the repo" "$lead" Bash "$(sh_ "$L status demo-proj >> $tmp/repo/out.md")"
expect deny "lead: ledger.sh &> into the repo" "$lead" Bash "$(sh_ "$L status demo-proj &> $tmp/repo/out.md")"
expect deny "lead: ledger.sh 2> into the repo" "$lead" Bash "$(sh_ "$L status demo-proj 2>$tmp/repo/err")"
expect deny "lead: unbalanced quote" "$lead" Bash "$(sh_ "$L decide demo-proj \"oops")"
expect deny "lead: ledger.sh then a lookup after a newline" "$lead" Bash "$(sh_ "$L status demo-proj
gh pr list")"
C="$CLAUDE_CONFIG_DIR/plugins/cache/evilbrettdesigns/project"
# Installed paths: a session keeps the hook dir it started with, so any version's cache path is the plugin's own.
cache="$CLAUDE_CONFIG_DIR/plugins/cache/evilbrettdesigns/project/9.9.9/hooks/ledger.sh"
mkt="$CLAUDE_CONFIG_DIR/plugins/marketplaces/evilbrettdesigns/plugins/project/hooks/ledger.sh"
expect allow "lead: cache-path doctor" "$lead" Bash "$(sh_ "bash $cache doctor demo-proj")"
expect allow "lead: cache-path decide" "$lead" Bash "$(sh_ "bash $cache decide demo-proj 'Use X' --by lead")"
expect allow "lead: cache-path ratify" "$lead" Bash "$(sh_ "bash $cache ratify demo-proj D1")"
expect allow "lead: cache-path join" "$lead" Bash "$(sh_ "bash $cache join demo-proj lead")"
expect allow "lead: cache-path child add" "$lead" Bash "$(sh_ "bash $cache child add demo-proj local_x name")"
expect deny "lead: ~/ cache path" "$lead" Bash "$(sh_ 'bash ~/.claude/plugins/cache/evilbrettdesigns/project/1.9.0/hooks/ledger.sh doctor demo-proj')"
expect allow "lead: marketplace path" "$lead" Bash "$(sh_ "bash $mkt status demo-proj")"
expect allow "lead: expanded \$CLAUDE_PLUGIN_ROOT" "$lead" Bash "$(sh_ "bash $tmp/root/hooks/ledger.sh status demo-proj")"
expect deny "lead: another plugin's cache ledger.sh" "$lead" Bash "$(sh_ "bash $CLAUDE_CONFIG_DIR/plugins/cache/evilbrettdesigns/evil/1.0.0/hooks/ledger.sh status")"
expect deny "lead: .. out of the cache path" "$lead" Bash "$(sh_ "bash $CLAUDE_CONFIG_DIR/plugins/cache/evilbrettdesigns/project/1.9.0/../../../../../../x/hooks/ledger.sh status")"
expect deny "lead: cache path nested deeper" "$lead" Bash "$(sh_ "bash $CLAUDE_CONFIG_DIR/plugins/cache/evilbrettdesigns/project/1.9.0/x/hooks/ledger.sh status")"
expect deny "lead: cache path under another root" "$lead" Bash "$(sh_ "bash $tmp/evil/.claude/plugins/cache/evilbrettdesigns/project/1.9.0/hooks/ledger.sh status")"
expect deny "lead: cache ledger.sh then a lookup" "$lead" Bash "$(sh_ "bash $cache doctor demo-proj; gh pr list")"
expect deny "lead: cache ledger.sh && a lookup" "$lead" Bash "$(sh_ "bash $cache doctor demo-proj && cat /etc/passwd")"
expect deny "lead: cache ledger.sh piped" "$lead" Bash "$(sh_ "bash $cache doctor demo-proj | sh")"
expect deny "lead: cache ledger.sh with \$( )" "$lead" Bash "$(sh_ "bash $cache decide demo-proj \"\$(gh pr view 1)\"")"
expect deny "lead: cache ledger.sh redirected into the repo" "$lead" Bash "$(sh_ "bash $cache doctor demo-proj > $tmp/repo/x")"
expect deny "lead: quoted ~/ cache path" "$lead" Bash "$(sh_ "bash '~/.claude/plugins/cache/evilbrettdesigns/project/1.9.1/hooks/ledger.sh' status")"
expect deny "lead: escaped ~/ cache path" "$lead" Bash "$(sh_ 'bash \~/.claude/plugins/cache/evilbrettdesigns/project/1.9.1/hooks/ledger.sh status')"
expect deny "lead: another marketplace's project" "$lead" Bash "$(sh_ "bash $CLAUDE_CONFIG_DIR/plugins/cache/other/project/1.0.0/hooks/ledger.sh status")"
expect deny "lead: suffix look-alike" "$lead" Bash "$(sh_ "bash $CLAUDE_CONFIG_DIR/plugins/cache/evilbrettdesigns/project/1.9.0/hooks/ledger.sh.evil status")"
# Guard loaded from another marketplace's checkout pins that marketplace, not evilbrettdesigns.
alt="$CLAUDE_CONFIG_DIR/plugins/marketplaces/alt/plugins/project/hooks"
mkdir -p "$alt" && cp "$hooks"/*.sh "$alt"/
guard_saved="$guard" guard="$alt/pretooluse-lead-guard.sh"
expect allow "alt checkout: own cache path" "$lead" Bash "$(sh_ "bash $CLAUDE_CONFIG_DIR/plugins/cache/alt/project/2.0.0/hooks/ledger.sh status demo-proj")"
expect deny "alt checkout: evilbrettdesigns cache path" "$lead" Bash "$(sh_ "bash $C/1.9.1/hooks/ledger.sh status demo-proj")"
guard="$guard_saved"
expect allow "lead: send_message to a child" "$lead" mcp__ccd_session_mgmt__send_message '{"to": "x"}'
expect allow "lead: unbind_pr" "$lead" mcp__ccd_pr__unbind_pr '{}'
expect allow "lead: bind_pr" "$lead" mcp__ccd_pr__bind_pr '{}'
expect allow "lead: set_monitor" "$lead" mcp__ccd_pr__set_monitor '{"auto_fix": true}'
expect deny "lead: set_auto_merge" "$lead" mcp__ccd_pr__set_auto_merge '{}'
expect allow "lead: get_status" "$lead" mcp__ccd_pr__get_status '{}'
expect allow "lead: Read its scratchpad" "$lead" Read "$(rd "$scratch/a.md")"
expect allow "lead: start_session" "$lead" mcp__ccd_session__start_session '{"title": "x"}'
expect allow "lead: Agent" "$lead" Agent '{"subagent_type": "lead-runner", "prompt": "x"}'
expect allow "lead: SendMessage" "$lead" SendMessage '{"to": "local_x", "message": "x"}'
expect allow "lead: AskUserQuestion" "$lead" AskUserQuestion '{"questions": []}'
expect allow "lead: TaskCreate" "$lead" TaskCreate '{}'
expect allow "lead: request_directory on the ledger root" "$lead" mcp__ccd_directory__request_directory "$(jq -n --arg p "$PROJECT_LEDGER_ROOT" '{path: $p}')"
expect allow "lead: update_plan" "$lead" mcp__ccd_turn__update_plan '{"advance": true}'
expect allow "lead: wrap_up" "$lead" mcp__ccd_turn__wrap_up '{"recap": "x"}'
expect allow "lead: ToolSearch" "$lead" ToolSearch '{"query": "select:SendMessage"}'
expect allow "lead: archive_session" "$lead" mcp__ccd_session_mgmt__archive_session '{"session_id": "local_x"}'
expect allow "lead: ledger.sh archived" "$lead" Bash "$(sh_ "bash $hooks/ledger.sh archived demo-proj --date 2026-11-16 child-a")"
expect allow "lead: list_sessions" "$lead" mcp__ccd_session_mgmt__list_sessions '{"linked": true}'
expect allow "lead: Read in the ledger root" "$lead" Read "$(rd "$PROJECT_LEDGER_ROOT/demo-proj/STATUS.md")"
expect allow "lead: Read in .claude/plans/" "$lead" Read "$(rd "$HOME/.claude/plans/p.md")"
expect allow "lead: Read in repo .claude/plans/" "$lead" Read "$(rd ".claude/plans/p.md")"
# Shared notes folder of the lead's own desktop session: Read only, resolved through symlinks.
sn="$HOME/Library/Application Support/Claude/side-session-notes"
notes="$sn/local_$lead"
mkdir -p "$notes/sub" "$sn/local_$other" "$tmp/outside"
echo r >"$notes/REPORT.md"; echo r >"$notes/sub/a.md"; echo s >"$sn/local_$other/x.md"; echo s >"$tmp/outside/secret"
ln -s "$tmp/outside/secret" "$notes/link-out"
ln -s "$tmp/outside" "$notes/dir-out"
ln -s "$notes/REPORT.md" "$notes/link-in"
expect allow "lead: Read a child report in its shared notes" "$lead" Read "$(rd "$notes/REPORT.md")"
expect allow "lead: Read a nested shared note" "$lead" Read "$(rd "$notes/sub/a.md")"
expect allow "lead: Read a symlink that stays inside its notes" "$lead" Read "$(rd "$notes/link-in")"
expect deny "lead: Read another session's shared notes" "$lead" Read "$(rd "$sn/local_$other/x.md")"
expect deny "lead: Read .. out of its shared notes" "$lead" Read "$(rd "$notes/../local_$other/x.md")"
expect deny "lead: Read .. out of side-session-notes" "$lead" Read "$(rd "$notes/../../../../../outside/secret")"
expect deny "lead: Read a symlinked file out of its notes" "$lead" Read "$(rd "$notes/link-out")"
expect deny "lead: Read through a symlinked dir out of its notes" "$lead" Read "$(rd "$notes/dir-out/secret")"
expect deny "lead: Read a sibling prefix of its notes folder" "$lead" Read "$(rd "${notes}x/a.md")"
mkdir -p "$tmp/outside/deep"; echo s >"$tmp/outside/REPORT.md"; ln -s "$tmp/outside/deep" "$notes/deep-out"
expect deny "lead: Read .. after a symlinked dir out of its notes" "$lead" Read "$(rd "$notes/deep-out/../REPORT.md")"
ln -s "$HOME" "$tmp/homelink"
expect allow "lead: Read its notes through another spelling of HOME" "$lead" Read "$(rd "$tmp/homelink/Library/Application Support/Claude/side-session-notes/local_$lead/REPORT.md")"
expect allow "lead: Read its notes via HOME with a trailing slash" "$lead" Read "$(rd "$HOME//Library/Application Support/Claude/side-session-notes/local_$lead/REPORT.md")"
expect deny "lead: Write in its shared notes" "$lead" Write "$(edit "$notes/new.md")"
expect allow "lead: stop_session" "$lead" mcp__ccd_session_mgmt__stop_session '{"session_id": "local_x"}'
expect allow "lead: Edit LEDGER.md (rule 12)" "$lead" Edit "$(edit "$PROJECT_LEDGER_ROOT/demo-proj/LEDGER.md")"

# Bound lead's subagent (agent_id set): keeps its lookups.
expect allow "subagent: gh pr view" "$lead" Bash "$(sh_ 'gh pr view 244')" agent-123
expect allow "subagent: Notion fetch" "$lead" mcp__00000000-0000-4000-8000-00000000000a__notion-fetch '{"id": "abc"}' agent-123
expect allow "subagent: Read in the repo" "$lead" Read "$(rd "$tmp/repo/a.ts")" agent-123
expect allow "subagent: Grep" "$lead" Grep '{"pattern": "x"}' agent-123

# A lead bound without a desktop id gets no shared-notes allowance.
CLAUDE_CODE_SESSION_ID="$other" bash "$hooks/ledger.sh" join demo-proj lead >/dev/null
mkdir -p "$sn/-"; echo x >"$sn/-/a.md"
expect deny "lead with no desktop id: Read side-session-notes/-" "$other" Read "$(rd "$sn/-/a.md")"
expect deny "lead with no desktop id: Read its would-be notes" "$other" Read "$(rd "$sn/local_$other/x.md")"
CLAUDE_CODE_SESSION_ID="$other" bash "$hooks/ledger.sh" leave >/dev/null

# A session bound in a non-lead role keeps D's rules only.
CLAUDE_CODE_SESSION_ID="$other" bash "$hooks/ledger.sh" join demo-proj observer >/dev/null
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

msg=$(CLAUDE_CODE_SESSION_ID="$lead" bash "$hooks/ledger.sh" join demo-proj lead >/dev/null
  bash "$guard" <<<"$(jq -n --arg s "$lead" '{session_id: $s, tool_name: "Bash", tool_input: {command: "git push"}}')" |
  jq -r '.hookSpecificOutput.permissionDecisionReason')
[[ "$msg" == *"Delegate this to a child session"* ]] && pass "denial says to delegate to a child" || fail "denial message: $msg"
msg=$(bash "$guard" <<<"$(jq -n --arg s "$lead" '{session_id: $s, tool_name: "Grep", tool_input: {pattern: "x"}}')" |
  jq -r '.hookSpecificOutput.permissionDecisionReason')
[[ "$msg" == *'send this to `lead-runner`'* || "$msg" == *'Send this to `lead-runner`'* ]] && pass "lookup denial says send this to lead-runner" || fail "runner message: $msg"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
