#!/usr/bin/env bash
# The decision log CLI and the SessionStart hook.
# Run: bash plugins/decisions/tests/decisions.test.sh

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cli="$here/bin/decisions.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
check() { local label="$1"; shift; if "$@"; then pass "$label"; else fail "$label"; fi; }
has() { [[ "$1" == *"$2"* ]]; }
lacks() { [[ "$1" != *"$2"* ]]; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unset CLAUDE_CODE_PROJECTS_SESSION DECISIONS_IN_PROJECTS DECISIONS_PROJECT_FILES
export HOME="$tmp/home" DECISIONS_ROOT="$tmp/home/.claude/decisions"
root="$DECISIONS_ROOT"
me="aaaaaaaa-1111-2222-3333-444444444444"
other="bbbbbbbb-1111-2222-3333-444444444444"
C() { CLAUDE_CODE_SESSION_ID="$me" bash "$cli" "$@"; }
rej() { local label="$1"; shift; if C "$@" >/dev/null 2>&1; then fail "rejects $label"; else pass "rejects $label"; fi; }

# --- init, use, which ---
dir=$(C init demo "Demo work")
check "init prints the directory" [ "$dir" = "$root/demo" ]
check "init writes the title" [ "$(cat "$dir/title")" = "Demo work" ]
check "init renders DECISIONS.md" grep -q '^# Decisions: Demo work' "$dir/DECISIONS.md"
check "init binds the session" [ "$(C which)" = demo ]
check "another session is unbound" [ -z "$(CLAUDE_CODE_SESSION_ID=$other bash "$cli" which)" ]
rej "a bad slug" init ../x
rej "use of a missing log" use nope
check "use binds another session by id" bash -c "bash '$cli' use demo cccc1111 >/dev/null && grep -qx cccc1111 '$root/demo/sessions'"
mkdir -p "$root/other"; : >"$root/other/decisions.jsonl"; echo cccc1111 >"$root/other/sessions"
check "use moves a session off its old log" bash -c "bash '$cli' use demo cccc1111 >/dev/null && ! grep -qx cccc1111 '$root/other/sessions'"
check "unbind drops a session" bash -c "bash '$cli' unbind demo cccc1111 >/dev/null && ! grep -qx cccc1111 '$root/demo/sessions'"
rm -rf "$root/other"
check "logs lists slug and title" [ "$(C logs)" = "demo"$'\t'"Demo work" ]

# --- record ---
out=$(C record --by Robin --kind product --consulted "Sam https://example.com/x" --from local_1234-abcd "Ship weekly." "Smaller batches cut rollback risk.")
check "record prints the first id" [ "$out" = D1 ]
check "record without a slug uses the bound log" [ "$(C record --by lead "Use tabs" "Matches the existing files")" = D2 ]
check "record adds the final period" grep -q '"decision":"Use tabs."' "$dir/decisions.jsonl"
check "consulted keeps its link" grep -q 'Sam (https://example.com/x)' "$dir/decisions.jsonl"
check "record with a slug" [ "$(C record demo --by Robin --supersedes D1 "Ship daily." "CI is fast enough now")" = D3 ]
check "superseded rows leave current" lacks "$(C list)" "**D1**"
check "--all keeps them" has "$(C list --all)" "Superseded by D3"
out=$(C record --by Robin --id D40 --date 2026-01-02 "Imported." "Seeded from an older log.")
check "an explicit id and date" [ "$out" = D40 ]
check "the next id follows the highest" [ "$(C record --by Robin "Next." "After the import.")" = D41 ]
rej "missing --by" record "X." "Y."
rej "an empty why" record --by Robin "X." ""
rej "a why that repeats who" record --by Robin "X." "robin"
rej "a bad kind" record --by Robin --kind vibes "X." "Y."
rej "an unknown supersedes" record --by Robin --supersedes D99 "X." "Y."
rej "a newline in the decision" record --by Robin $'X\nY' "Z."
rej "too many arguments" record demo --by Robin "X." "Y." "Z."
rej "a duplicate --id" record --by Robin --id D40 "X." "Y."
rej "an unknown flag" record --by Robin --nope "X." "Y."
check "an unbound session needs a slug" bash -c "! CLAUDE_CODE_SESSION_ID=$other bash '$cli' record --by Robin 'X.' 'Y.' 2>/dev/null"
check "record with a slug binds the session" bash -c "CLAUDE_CODE_SESSION_ID=$other bash '$cli' record demo --by Robin 'Bind.' 'Recording binds.' >/dev/null && [ \"\$(CLAUDE_CODE_SESSION_ID=$other bash '$cli' which)\" = demo ]"

# --- writers ---
C writer add demo "$me"
check "a writer records" bash -c "CLAUDE_CODE_SESSION_ID=$me bash '$cli' record --by Robin 'W.' 'Writers write.' >/dev/null"
check "a non-writer is refused" bash -c "! CLAUDE_CODE_SESSION_ID=$other bash '$cli' record --by Robin 'X.' 'Y.' 2>/dev/null"
C writer remove demo "$me"
check "an empty writers file refuses everyone" bash -c "! CLAUDE_CODE_SESSION_ID=$me bash '$cli' record --by Robin 'X.' 'Y.' 2>/dev/null"
rm -f "$dir/writers"

# --- ratify ---
rej "ratify --by lead" ratify D2 --by lead
rej "ratify of a decided row" ratify D3 --by Robin
check "ratify D2" [ "$(C ratify D2 --by Robin)" = "ratified D2" ]
check "the row shows who ratified" grep -q '^- \*\*D2\*\* .*Ratified by Robin on [0-9-]*\.$' <(C list)
rej "ratify twice" ratify D2 --by Robin
id=$(C record --by lead "Lead." "Needs a yes.")
check "ratify with a slug" [ "$(C ratify demo "$id" --by Robin)" = "ratified $id" ]
check "unratified lists nothing now" [ -z "$(C list --unratified)" ]

# --- parallel writers ---
C init race >/dev/null
for i in $(seq 1 12); do C record race --by Robin "Race $i." "Parallel writers." >/dev/null & done; wait
check "12 parallel records get 12 distinct ids" [ "$(jq -rs 'map(.id) | unique | length' "$root/race/decisions.jsonl")" = 12 ]
C use demo >/dev/null

# --- context ---
ctx=$(C context demo)
check "context names the log" has "$ctx" 'Decision log `demo` (Demo work)'
check "context leaves superseded rows out" lacks "$ctx" "**D1**"
check "context respects the cap" [ "$(DECISIONS_INJECT_MAX=300 C context demo | wc -c)" -lt 800 ]

# --- publish ---
check "pending lists every decision at first" [ "$(C publish --pending | grep -c .)" = "$(jq -s 'map(select(.id)) | length' "$dir/decisions.jsonl")" ]
check "pending rows have eight tab fields" [ "$(C publish --pending | head -1 | awk -F'\t' '{ print NF }')" = 8 ]
C publish --mark D3 >/dev/null
check "marked rows leave pending" lacks "$(C publish --pending | cut -f1)" "D3"
C record --by Robin --supersedes D3 "Ship hourly." "Even smaller batches." >/dev/null || fail "supersede D3"
check "stale lists a published superseded row" [ "$(C publish --stale | cut -f1)" = D3 ]
C publish --mark-superseded D3 >/dev/null
check "stale clears after --mark-superseded" [ -z "$(C publish --stale)" ]
rej "mark of an unknown id" publish --mark D99
rej "set-url without https" publish --set-url http://x
check "set-url and url" [ "$(C publish --set-url https://example.com/p >/dev/null; C publish --url)" = https://example.com/p ]
check "disk publish writes PUBLISHED.md" [ "$(C publish demo)" = "$dir/PUBLISHED.md" ]
check "PUBLISHED.md escapes pipes" bash -c "CLAUDE_CODE_SESSION_ID=$me bash '$cli' record --by Robin 'Use a | b.' 'Pipes are text.' >/dev/null && CLAUDE_CODE_SESSION_ID=$me bash '$cli' publish >/dev/null && grep -qF 'Use a \| b.' '$dir/PUBLISHED.md'"

printf 'publishTarget=notion\npublishParent=https://example.com/parent\n' >"$root/config"
err=$(C record --by Robin "Hinted." "Target is notion." 2>&1 >/dev/null)
check "record hints the publisher for notion" has "$err" "decisions:decisions-publisher"
check "the hint names the target" has "$err" '"notion push demo"'
printf 'publishTarget=disk\n' >"$root/config"
check "no hint for disk" [ -z "$(C record --by Robin "Disk." "No publisher." 2>&1 >/dev/null)" ]

rm "$dir/DECISIONS.md"
check "render rewrites DECISIONS.md" [ "$(C render demo)" = "$dir/DECISIONS.md" ]
check "the rendered file has the rows" grep -q '^| \*\*D1\*\*' "$dir/DECISIONS.md"

# --- SessionStart ---
start() { jq -n --arg s "$1" --arg src "$2" '{session_id: $s, source: $src, hook_event_name: "SessionStart"}' |
  CLAUDE_PLUGIN_OPTION_PUBLISHTARGET=notion CLAUDE_PLUGIN_OPTION_PUBLISHPARENT=https://example.com/p bash "$here/hooks/sessionstart.sh"; }
out=$(start "$me" startup)
check "start writes the options" [ "$(C config publishTarget)" = notion ]
check "start writes the CLI path" [ "$(cat "$root/cli")" = "$cli" ]
check "a bound session gets its decisions" has "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$out")" 'Decision log `demo`'
check "an unbound session gets nothing" [ -z "$(start cccccccc-1111-2222-3333-444444444444 startup)" ]
mkdir -p "$root/.ask"; : >"$root/.ask/$me"
start "$me" startup >/dev/null
check "a new start clears an ask mark" [ ! -f "$root/.ask/$me" ]

# --- inside a Claude Project ---
mkdir -p "$tmp/project-files"
Pj() { env -u DECISIONS_ROOT CLAUDE_CODE_PROJECTS_SESSION=1 DECISIONS_PROJECT_FILES="$tmp/project-files" CLAUDE_CODE_SESSION_ID="$me" bash "$cli" "$@"; }
check "mode is project in a project" [ "$(Pj mode)" = project ]
check "a project log lives in the shared files" [ "$(Pj init shared "Shared")" = "$tmp/project-files/decisions/shared" ]
pid=$(Pj record --by lead "Keep the shared log." "Every thread sees it.")
out=$(Pj ratify "$pid" --by Robin)
check "a project ratify asks for the memory file" has "$out" 'project memory: rewrite decisions.md'
check "mode is local outside one" [ "$(C mode)" = local ]
check "DECISIONS_IN_PROJECTS=0 keeps logs at home" [ "$(env -u DECISIONS_ROOT DECISIONS_IN_PROJECTS=0 CLAUDE_CODE_PROJECTS_SESSION=1 DECISIONS_PROJECT_FILES="$tmp/project-files" bash "$cli" mode)" = local ]
check "no shared files folder means home" [ "$(env -u DECISIONS_ROOT CLAUDE_CODE_PROJECTS_SESSION=1 DECISIONS_PROJECT_FILES="$tmp/nowhere" bash "$cli" mode)" = local ]

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
