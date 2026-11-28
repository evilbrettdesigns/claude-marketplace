#!/usr/bin/env bash
# The utilities/project hook seam: with only utilities, a bound lead gets the install
# warning; with both, each ledger hook fires once and the handoff lands in INBOX.md once.
# Run: bash plugins/project/hooks/tests/plugin-split.test.sh

set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
utilities="$repo/plugins/utilities"
project_lead="$repo/plugins/project"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
expect_count() { # <want> <got> <label>
  [ "$1" = "$2" ] && pass "$3 ($2)" || fail "$3: want $1, got $2"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" PROJECT_LEDGER_ROOT="$tmp/home/.claude/ledgers"
mkdir -p "$CLAUDE_CONFIG_DIR/plugins" "$tmp/work" "$tmp/bin"
git -C "$tmp/work" init -q

sid="11111111-2222-3333-4444-555555555555"
CLAUDE_CODE_SESSION_ID="$sid" bash "$project_lead/hooks/ledger.sh" init demo-proj "Demo" >/dev/null
CLAUDE_CODE_SESSION_ID="$sid" bash "$project_lead/hooks/ledger.sh" join demo-proj lead "demo" >/dev/null
printf '%s\n' '{"type":"user","message":{"role":"user","content":"build the demo"}}' '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"done"}]}}' >"$tmp/transcript.jsonl"

# Fake headless claude for utilities' PreCompact: a valid seven-section handoff.
cat >"$tmp/bin/claude" <<'FAKE'
#!/usr/bin/env bash
cat >/dev/null
printf '# Handoff: demo\n\n## 1. Goal and success criteria\ngoal\n## 2. Decisions already made\n- picked option B-unique-marker\n## 3. Files changed or read\n_none_\n## 4. Sources and citations\n_none_\n## 5. Commands run and results\n_none_\n## 6. Open risks and TODOs\n_none_\n## 7. Next action\nEdit a.sh.\n'
FAKE
chmod +x "$tmp/bin/claude"
export PATH="$tmp/bin:$PATH" COMPACT_HANDOFF_GATE_AUTO=1

# Runs every hook command a plugin registers for <event> whose matcher fits <source>; prints stdout.
run_hooks() { # <plugin dir> <event> <source> <payload>
  local root="$1" event="$2" source="$3" payload="$4" cmd
  [ -z "$source" ] || payload=$(jq -c --arg s "$source" '.source = $s' <<<"$payload")
  jq -r --arg e "$event" --arg s "$source" '.hooks[$e][]? | select((.matcher // "") == "" or (.matcher | split("|") | index($s))) | .hooks[].command' \
    "$root/hooks/hooks.json" | while IFS= read -r cmd; do
    cmd=${cmd//\$\{CLAUDE_PLUGIN_ROOT\}/$root}
    CLAUDE_PLUGIN_ROOT="$root" bash -c "$cmd" <<<"$payload"
  done
}
payload=$(jq -nc --arg s "$sid" --arg c "$tmp/work" --arg t "$tmp/transcript.jsonl" \
  '{session_id: $s, cwd: $c, transcript_path: $t, trigger: "auto", source: "compact"}')

# 1. Only utilities installed: warning on startup.
out=$(run_hooks "$utilities" SessionStart startup "$payload")
expect_count 1 "$(grep -c 'project plugin is not installed' <<<"$out")" "utilities only: bound lead warned"
out=$(run_hooks "$utilities" PreCompact "" "$payload"; run_hooks "$utilities" SessionStart compact "$payload")
expect_count 0 "$(grep -c 'lead for the project ledger\|You are a lead session' <<<"$out")" "utilities only: no ledger output"

# Unbound sessions are never warned.
other=$(jq -c '.session_id = "99999999-0000-0000-0000-000000000000"' <<<"$payload")
expect_count 0 "$(run_hooks "$utilities" SessionStart startup "$other" | grep -c 'not installed')" "utilities only: unbound session not warned"

# 2. Both installed.
printf '{"version":2,"plugins":{"project@evilbrettdesigns":[{"scope":"user"}],"utilities@evilbrettdesigns":[{"scope":"user"}]}}' \
  >"$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
start=$(run_hooks "$utilities" SessionStart startup "$payload"; run_hooks "$project_lead" SessionStart startup "$payload")
expect_count 0 "$(grep -c 'not installed' <<<"$start")" "both: no warning"
[ -f "$PROJECT_LEDGER_ROOT/config" ] && pass "both: config written" || fail "both: config not written"

pre=$(run_hooks "$project_lead" PreCompact "" "$payload"; run_hooks "$utilities" PreCompact "" "$payload")
expect_count 1 "$(grep -c 'This session is the lead for the project ledger' <<<"$pre")" "both: compact instructions once"
post=$(run_hooks "$utilities" SessionStart compact "$payload"; run_hooks "$project_lead" SessionStart compact "$payload")
expect_count 1 "$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$post" | grep -c 'You are a lead session for the project ledger')" "both: ledger re-injected once"
expect_count 1 "$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$post" | grep -c '^Handoff written just before this compaction')" "both: handoff re-injected once"
expect_count 1 "$(grep -c 'B-unique-marker' "$PROJECT_LEDGER_ROOT/demo-proj/INBOX.md")" "both: handoff captured to INBOX once"
[ ! -e "$tmp/work/.claude/handoffs/.handoff-$sid" ] && pass "both: handoff snapshot consumed" || fail "both: snapshot left behind"

# Another session's handoff in the same checkout is never captured.
other_sid="99999999-0000-0000-0000-000000000000"
run_hooks "$utilities" PreCompact "" "$(jq -c --arg s "$other_sid" '.session_id = $s' <<<"$payload")" >/dev/null
run_hooks "$project_lead" SessionStart compact "$payload" >/dev/null
expect_count 1 "$(grep -c 'B-unique-marker' "$PROJECT_LEDGER_ROOT/demo-proj/INBOX.md")" "both: other session's handoff not captured"

# A second compaction with no new handoff captures nothing new.
run_hooks "$project_lead" PreCompact "" "$payload" >/dev/null
COMPACT_HANDOFF_GATE_AUTO=0 run_hooks "$utilities" PreCompact "" "$payload" >/dev/null
run_hooks "$project_lead" SessionStart compact "$payload" >/dev/null
expect_count 1 "$(grep -c 'B-unique-marker' "$PROJECT_LEDGER_ROOT/demo-proj/INBOX.md")" "both: stale handoff not recaptured"

# 3. ledger.sh config and the shim.
CLAUDE_PLUGIN_OPTION_PUBLISHTARGET=notion CLAUDE_PLUGIN_OPTION_CONSULTCHANNELS="comment,#proj" \
  run_hooks "$project_lead" SessionStart startup "$payload" >/dev/null
expect_count notion "$(bash "$project_lead/hooks/ledger.sh" config publishTarget)" "config: publishTarget"
expect_count "comment,#proj" "$(bash "$project_lead/hooks/ledger.sh" config consultChannels)" "config: consultChannels"
bash "$utilities/hooks/ledger.sh" decide demo-proj x y 2>"$tmp/shim.err" && fail "shim: exited 0" ||
  { grep -q '/plugin install project@evilbrettdesigns' "$tmp/shim.err" && pass "shim: prints install instruction" || fail "shim: no instruction"; }

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
