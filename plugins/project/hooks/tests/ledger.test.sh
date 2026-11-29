#!/usr/bin/env bash
# Run: bash plugins/project/hooks/tests/ledger.test.sh

set -uo pipefail

hooks="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cli="$hooks/ledger.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
check() { local label="$1"; shift; if "$@"; then pass "$label"; else fail "$label"; fi; }
has() { grep -qF -- "$2" <<<"$1"; }
lacks() { ! grep -qF -- "$2" <<<"$1"; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PROJECT_LEDGER_ROOT="$tmp/ledgers"
mkdir -p "$HOME"
lead="aaaaaaaa-1111-2222-3333-444444444444"
child="bbbbbbbb-1111-2222-3333-444444444444"
L() { CLAUDE_CODE_SESSION_ID="$lead" bash "$cli" "$@"; }
C() { CLAUDE_CODE_SESSION_ID="$child" bash "$cli" "$@"; }
root="$PROJECT_LEDGER_ROOT"

L init demo "Demo" >/dev/null
L join demo lead "demo lead" >/dev/null
dir="$root/demo"; dec="$dir/DECISIONS.md"
check "init writes children.tsv header" grep -q '^# session' "$dir/children.tsv"
check "init writes decisions.jsonl and DECISIONS.md" [ -f "$dir/decisions.jsonl" -a -f "$dec" ]
check "DECISIONS.md is a table" grep -q "^| ID | Date | Kind | Decision | Why | Accountable | Status |$" "$dec"
check "init writes no INBOX.md" [ ! -e "$dir/INBOX.md" ]

# --- leads, roles and the purity-guard marker ---
g="$dir/purity-guard"
check "join as lead creates purity-guard" [ -f "$g" ]
CLAUDE_CODE_SESSION_ID="$lead" CLAUDE_CODE_HOST_SESSION_ID=local_new bash "$cli" join demo lead >/dev/null
check "rejoin refreshes the desktop id" grep -q "^$lead"$'\t'"local_new"$'\t'lead "$dir/leads"
check "rejoin adds no row" [ "$(grep -c "^$lead" "$dir/leads")" = 1 ]
CLAUDE_CODE_SESSION_ID=cccc bash "$cli" join demo lead >/dev/null
CLAUDE_CODE_SESSION_ID=dddd bash "$cli" join demo observer >/dev/null
CLAUDE_CODE_SESSION_ID=cccc bash "$cli" leave >/dev/null
check "leave keeps marker while a lead remains" [ -f "$g" ]
L leave >/dev/null
check "leave of last lead removes marker" [ ! -f "$g" ]
L join demo lead >/dev/null
check "observer decide refused" bash -c "! CLAUDE_CODE_SESSION_ID=dddd bash '$cli' decide demo --by Robin 'X.' 'Observers read only.' 2>/dev/null"
CLAUDE_CODE_SESSION_ID=dddd bash "$cli" leave >/dev/null

# Sub-leads: join --parent records the parent lead in the fifth column.
CLAUDE_CODE_SESSION_ID=pppp1111 bash "$cli" join demo lead "boss" >/dev/null
CLAUDE_CODE_SESSION_ID=ssss1111 bash "$cli" join demo lead "phase b" --parent pppp1111 >/dev/null
check "join --parent writes the parent column" [ "$(awk -F'\t' '$1 == "ssss1111" { print $5 }' "$dir/leads")" = pppp1111 ]
check "join without --parent writes a dash" [ "$(awk -F'\t' '$1 == "pppp1111" { print $5 }' "$dir/leads")" = - ]
check "join --parent rejects a bad id" bash -c "! CLAUDE_CODE_SESSION_ID=tttt1111 bash '$cli' join demo lead x --parent 'a b;c' >/dev/null 2>&1"
check "a sub-lead may decide" bash -c "CLAUDE_CODE_SESSION_ID=ssss1111 bash '$cli' decide demo --by lead 'Phase B uses a queue.' 'Decouples the phases.' >/dev/null 2>&1"
CLAUDE_CODE_SESSION_ID=pppp1111 bash "$cli" leave >/dev/null
CLAUDE_CODE_SESSION_ID=ssss1111 bash "$cli" leave >/dev/null

# --- delegate, child join and leave ---
L init kid "Kid" >/dev/null
CLAUDE_CODE_SESSION_ID=eeee bash "$cli" delegate kid local_kid owner/repo ABC-1 feat/x sonnet >/dev/null
check "delegate from a non-lead records the child" grep -q $'^local_kid\towner/repo\tABC-1\tfeat/x\t\tsonnet\trunning\t' "$root/kid/children.tsv"
L delegate kid local_kid >/dev/null
check "delegate again keeps one row" [ "$(grep -c '^local_kid' "$root/kid/children.tsv")" = 1 ]
err=$(CLAUDE_CODE_SESSION_ID=kkkk CLAUDE_CODE_HOST_SESSION_ID=local_kid bash "$cli" join kid lead 2>&1 >/dev/null)
check "join refuses a child in children.tsv" has "$err" "--force"
CLAUDE_CODE_SESSION_ID=kkkk CLAUDE_CODE_HOST_SESSION_ID=local_kid bash "$cli" join kid lead --force >/dev/null
check "join --force adds the child as a lead" grep -q $'^kkkk\tlocal_kid\tlead' "$root/kid/leads"
CLAUDE_CODE_SESSION_ID=kkkk bash "$cli" leave >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=jjjj CLAUDE_CODE_HOST_SESSION_ID=local_jj bash "$cli" join kid child)
check "join as child adds a children.tsv row" grep -q $'^local_jj\t' "$root/kid/children.tsv"
check "join as child adds no leads row" bash -c "! grep -q '^jjjj' '$root/kid/leads'"
out=$(CLAUDE_CODE_SESSION_ID=jjjj CLAUDE_CODE_HOST_SESSION_ID=local_jj bash "$cli" leave)
check "child leave says so" has "$out" "as a child"
check "child row is gone after leave" bash -c "! grep -q '^local_jj' '$root/kid/children.tsv'"

# --- decide ---
out=$(L decide demo --by Robin --kind product --consulted "Sam https://example.com/x" --from local_1234-abcd "Ship weekly." "Smaller batches cut rollback risk.")
check "decide prints the next id" [ "$out" = D2 ]
row=$(grep '^- \*\*D2\*\*' <(L decisions demo --all))
check "D2 renders kind, why and accountable" has "$row" "· product · Ship weekly. Why: Smaller batches cut rollback risk. Accountable: Robin."
check "D2 renders Consulted with link" has "$row" "Consulted: Sam (https://example.com/x)."
check "D2 renders Settled in" has "$row" "Settled in: local_1234-abcd."
check "jsonl holds one object per decision" [ "$(jq -s 'map(select(.id)) | length' "$dir/decisions.jsonl")" = 2 ]
L decide demo --by lead "Use tabs" "Matches the existing files" >/dev/null
check "--by lead is an unratified lead call" grep -q '^- \*\*D3\*\* .*Accountable: lead\. (unratified lead call)$' <(L decisions demo --all)
check "decision and why gain a period" grep -q 'Use tabs\. Why: Matches the existing files\.' <(L decisions demo --all)
L decide demo --by Robin --supersedes D2 "Ship daily." "CI is fast enough now" >/dev/null
check "D4 names D2" grep -q '^- \*\*D4\*\* .*Supersedes D2\.$' <(L decisions demo --all)
check "D2 is marked superseded" grep -q '^- \*\*D2\*\* .*Superseded by D4\.$' <(L decisions demo --all)
cur=$(L decisions demo)
check "current hides superseded D2" lacks "$cur" "**D2**"
check "current keeps D4" has "$cur" "**D4**"
check "--all keeps D2" has "$(L decisions demo --all)" "**D2**"
check "text may quote Accountable: and Supersedes D1" bash -c "CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decide demo --by Robin 'Keep the word Accountable: in prose.' 'It says Supersedes D1 but is not one.' >/dev/null"
check "quoted Supersedes does not supersede D1" has "$(L decisions demo)" "**D1**"
out=$(L decide demo --by Robin --id D40 --date 2026-01-02 "Imported." "Seeded from an older log.")
check "--id and --date seed an existing decision" [ "$out" = D40 ]
check "seeded row keeps its date" grep -q '^- \*\*D40\*\* · 2026-01-02 · ' <(L decisions demo --all)
check "next id follows the highest" [ "$(L decide demo --by Robin "Next." "After the import.")" = D41 ]

rej() { local label="$1"; shift; if L "$@" >/dev/null 2>&1; then fail "$label"; else pass "$label"; fi; }
rej "missing --by" decide demo "X." "Y."
rej "empty why" decide demo --by Robin "X." ""
rej "why repeats who" decide demo --by Robin "X." "robin"
rej "bad kind" decide demo --by Robin --kind vibes "X." "Y."
rej "unknown supersedes" decide demo --by Robin --supersedes D99 "X." "Y."
rej "bad supersedes" decide demo --by Robin --supersedes 7 "X." "Y."
rej "newline in decision" decide demo --by Robin $'X\nY' "Z."
rej "tab in why" decide demo --by Robin "X." $'a\tb'
rej "too many args" decide demo --by Robin "X." "Y." "Z."
rej "bad slug" decide ../x --by Robin "X." "Y."
rej "duplicate --id" decide demo --by Robin --id D40 "X." "Y."
rej "bad --date" decide demo --by Robin --id D90 --date yesterday "X." "Y."
rej "unknown flag" decide demo --by Robin --nope "X." "Y."
check "child decide refused" bash -c "! CLAUDE_CODE_SESSION_ID=$child bash '$cli' decide demo --by Robin 'X.' 'Y.' 2>/dev/null"

# --- ratify ---
check "D3 is listed unratified" has "$(L decisions demo --unratified)" "**D3**"
rej "ratify --by lead" ratify demo D3 --by lead
rej "ratify a decided row" ratify demo D4 --by Robin
check "ratify D3" [ "$(L ratify demo D3 --by Robin)" = "ratified D3" ]
check "ratify renders on the row" grep -q '^- \*\*D3\*\* .*Ratified by Robin on [0-9-]*\.$' <(L decisions demo --all)
check "the table row shows the ratification" grep -q '^| \*\*D3\*\* | .* | lead | Ratified by Robin on [0-9-]* |$' "$dec"
check "the table row shows superseded" grep -q '^| \*\*D2\*\* | .* | Superseded by D4 |$' "$dec"
check "ratified row leaves --unratified" lacks "$(L decisions demo --unratified)" "**D3**"
rej "ratify twice" ratify demo D3 --by Robin
check "ratify does not bump ids" [ "$(L decide demo --by Robin "After ratify." "Ids skip ratify lines.")" = D42 ]

# --- concurrency ---
L init race "Race" >/dev/null
L join race lead >/dev/null 2>&1 || { L leave >/dev/null; L join race lead >/dev/null; }
for i in $(seq 1 12); do L decide race --by Robin "Race $i." "Parallel writers." >/dev/null & done; wait
check "12 parallel decides get 12 distinct ids" [ "$(jq -rs 'map(.id) | unique | length' "$root/race/decisions.jsonl")" = 12 ]
L decide race --by lead "Lead call." "Needs a yes." >/dev/null
for i in 1 2 3 4; do L ratify race D13 --by Robin >/dev/null 2>&1 & done; wait
check "parallel ratify lands once" [ "$(jq -s 'map(select(.ratify == "D13")) | length' "$root/race/decisions.jsonl")" = 1 ]
L leave >/dev/null; L join demo lead >/dev/null

# --- publish ---
check "pending lists every decision at first" [ "$(L publish demo --pending | grep -c .)" = "$(jq -s 'map(select(.id)) | length' "$dir/decisions.jsonl")" ]
check "pending rows have eight tab fields" [ "$(L publish demo --pending | head -1 | awk -F'\t' '{ print NF }')" = 8 ]
L publish demo --mark D1 D2 >/dev/null
check "marked rows leave pending" lacks "$(L publish demo --pending | cut -f1)" "D2"
check "stale lists a published superseded row" [ "$(L publish demo --stale | cut -f1)" = D2 ]
L publish demo --mark-superseded D2 >/dev/null
check "stale clears after --mark-superseded" [ -z "$(L publish demo --stale)" ]
rej "mark unknown id" publish demo --mark D99
rej "set-url needs https" publish demo --set-url http://x
check "set-url and url" [ "$(L publish demo --set-url https://example.com/p >/dev/null; L publish demo --url)" = https://example.com/p ]
out=$(L publish demo)
check "disk publish writes PUBLISHED.md" [ -f "$dir/PUBLISHED.md" ]
check "PUBLISHED.md has the decisions table" grep -q '^| D4 | ' "$dir/PUBLISHED.md"
check "PUBLISHED.md escapes pipes" bash -c "CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decide demo --by Robin 'Use a | b.' 'Pipes are text.' >/dev/null && CLAUDE_CODE_SESSION_ID=$lead bash '$cli' publish demo >/dev/null && grep -qF 'Use a \| b.' '$dir/PUBLISHED.md'"

# Publish hint: stderr only, and only for a non-disk target with a parent.
printf 'publishTarget=notion\nledgerPublishParent=https://example.com/parent\n' >"$root/config"
err=$(L decide demo --by Robin "Hinted." "Target is notion." 2>&1 >/dev/null)
check "decide hints the publisher for notion" has "$err" "project:ledger-publisher"
check "decide stdout stays the id" bash -c "[[ \$(CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decide demo --by Robin 'Quiet.' 'Stdout is the id.' 2>/dev/null) =~ ^D[0-9]+\$ ]]"
printf 'publishTarget=disk\n' >"$root/config"
check "no hint for disk" [ -z "$(L decide demo --by Robin "Disk." "No publisher." 2>&1 >/dev/null)" ]

# --- memory ---
check "init seeds the typed memory files" bash -c "[ -f '$dir/memory/requirements.md' ] && [ -f '$dir/memory/gotchas.md' ] && [ -f '$dir/memory/reference.md' ]"
check "MEMORY.md indexes LEDGER.md and DECISIONS.md" bash -c "grep -q '(state)' '$dir/MEMORY.md' && grep -q '(decision)' '$dir/MEMORY.md'"
check "MEMORY.md counts current decisions" bash -c "grep -qE 'DECISIONS.md\\) \\(decision\\): [1-9][0-9]* current' '$dir/MEMORY.md'"
printf -- '---\nname: api\ndescription: How the billing API pages\ntype: reference\n---\n\nCursor paging.\n' >"$dir/memory/api.md"
printf 'no frontmatter\n' >"$dir/memory/loose.md"
idx=$(L memory demo)
check "memory indexes a new typed file" has "$idx" "[memory/api.md](memory/api.md) (reference): How the billing API pages"
check "memory flags a file without frontmatter" has "$idx" "(untyped: add frontmatter)"
rm -f "$dir/memory/loose.md"; L memory demo >/dev/null
rm -f "$dir/memory/gotchas.md"; L memory demo >/dev/null
check "memory re-seeds a missing typed file" [ -f "$dir/memory/gotchas.md" ]
qd="$root/qq"; L init qq Q >/dev/null
cat >>"$qd/LEDGER.md" <<'MD'

## Open questions

| Question | Ask whom |
|---|---|
| Long-term goal? | Robin |
| Q1 CRON_SECRET unset: fail or keep | lead |
| Q7 audit table | lead |
| Ratify disk-only? | Robin |

## Relay gaps

| Date | Child |
|---|---|
| 2026-01-01 | x |
MD
L memory qq >/dev/null
check "questions without an ID get the next Q after the highest" grep -q '^| Q8 Long-term goal? | Robin |$' "$qd/LEDGER.md"
check "a second unlabeled question gets Q9" grep -q '^| Q9 Ratify disk-only? | Robin |$' "$qd/LEDGER.md"
check "labeled questions keep their IDs" grep -q '^| Q1 CRON_SECRET' "$qd/LEDGER.md"
check "other tables are left alone" grep -q '^| 2026-01-01 | x |$' "$qd/LEDGER.md"
sed -i.bak '/Q9 Ratify/d; /Q8 Long-term/d' "$qd/LEDGER.md"; rm -f "$qd/LEDGER.md.bak"
awk '{ print } /^\| Q7 audit table/ { print "| New one? | lead |" }' "$qd/LEDGER.md" >"$qd/x" && mv "$qd/x" "$qd/LEDGER.md"
L memory qq >/dev/null
check "a closed ID is never reused" grep -q '^| Q10 New one? | lead |$' "$qd/LEDGER.md"
before=$(cat "$qd/LEDGER.md"); L memory qq >/dev/null
check "labeling is idempotent" [ "$before" = "$(cat "$qd/LEDGER.md")" ]
printf -- '- **D1** · old line layout\n' >"$dec"; L memory demo >/dev/null
check "memory re-renders an old DECISIONS.md as a table" grep -q '^| ID | Date |' "$dec"
printf -- '- **D1** · old line layout\n' >"$dec"; L context demo >/dev/null
check "a lead start re-renders an old DECISIONS.md" grep -q '^| ID | Date |' "$dec"

# --- children, archived, status ---
L child add demo local_c1 owner/repo T-1 feat/a "" sonnet >/dev/null
check "child add writes a row" grep -q $'^local_c1\towner/repo\tT-1\tfeat/a' "$dir/children.tsv"
L child done demo local_c1 >/dev/null
check "child done sets the state" grep -q $'^local_c1\t.*\tdone\t[^\t]*$' "$dir/children.tsv"
L child state demo local_c1 waiting >/dev/null
check "child state sets waiting" grep -q $'^local_c1\t.*\twaiting\t[^\t]*$' "$dir/children.tsv"
rej "child state refuses an unknown state" child state demo local_c1 bogus
L child done demo local_c1 >/dev/null
check "child is lead-only" bash -c "! CLAUDE_CODE_SESSION_ID=$child bash '$cli' child add demo local_x 2>/dev/null"
check "archived marks the row" bash -c "CLAUDE_CODE_SESSION_ID=$lead bash '$cli' archived demo local_c1 >/dev/null && grep -q $'^local_c1\t.*\tarchived\t[^\t]*$' '$dir/children.tsv'"
rej "archived refuses a lead" archived demo "$lead"
rej "archived refuses an unknown id" archived demo local_nope

L child add demo local_c2 owner/repo T-2 feat/b "" haiku "Build the importer" >/dev/null
L child done demo local_c2 >/dev/null
out=$(L status demo 2>&1)
check "status lists a child with its title" has "$out" "| \`local_c2\` | Build the importer |"
check "status lists done children to archive" has "$out" "- \`local_c2\` Build the importer"
check "status never reads PR state" lacks "$out" "gh"
check "status lists unratified decisions" has "$(cat "$dir/STATUS.md")" "## Unratified decisions"
L delegate demo local_t1 o/r TCK-9 b9 "" "Write the docs" >/dev/null
check "delegate records a title" grep -q $'^local_t1\to/r\tTCK-9\tb9\t\t\trunning\tWrite the docs$' "$dir/children.tsv"

# --- roster hook ---
jq -n --arg s "$lead" '{session_id: $s, cwd: "/", tool_input: {title: "TCK-12 build", repository: "o/r", branch_name: "b1", model: "opus"},
  tool_response: [{type: "text", text: "Started session \"TCK-12 build\" (session_id: local_00000000-0000-0000-0000-0000000000aa)."}]}' |
  bash "$hooks/posttooluse-roster.sh"
check "roster hook records a started child" grep -q $'^local_00000000-0000-0000-0000-0000000000aa\to/r\tTCK-12\tb1\t\topus\trunning\tTCK-12 build$' "$dir/children.tsv"
jq -n --arg s "$child" '{session_id: $s, cwd: "/", tool_input: {}, tool_response: "Started session \"O\" (session_id: local_00000000-0000-0000-0000-0000000000bb)."}' |
  bash "$hooks/posttooluse-roster.sh"
check "roster hook ignores a non-lead" bash -c "! grep -q 0000000000bb '$dir/children.tsv'"

# --- injection hooks ---
ctx=$(jq -n --arg s "$lead" '{session_id: $s, source: "compact", cwd: "/"}' | bash "$hooks/sessionstart-ledger.sh" | jq -r '.hookSpecificOutput.additionalContext')
check "compact re-injects LEDGER.md" has "$ctx" "--- LEDGER.md ---"
check "compact re-injects current decisions" has "$ctx" "**D4**"
check "compact hides superseded decisions" lacks "$ctx" "**D2** "
check "compact never mentions INBOX" lacks "$ctx" "INBOX"
start=$(jq -n --arg s "$lead" '{session_id: $s, source: "startup"}' | bash "$hooks/sessionstart-ledger.sh" | jq -r '.hookSpecificOutput.additionalContext')
check "startup injects the memory for a lead" has "$start" "--- MEMORY.md ---"
check "lead context carries gotchas" has "$start" "--- memory/gotchas.md ---"
check "lead context strips frontmatter" lacks "$start" "type: gotcha"
kidctx=$(jq -n '{session_id: "unbound", source: "startup"}' | CLAUDE_CODE_HOST_SESSION_ID=local_t1 bash "$hooks/sessionstart-ledger.sh" | jq -r '.hookSpecificOutput.additionalContext')
check "a listed child gets the memory index" has "$kidctx" "child session of the project ledger \`demo\`"
check "a child is told to send facts to the lead" has "$kidctx" "send new facts"
check "a child does not get LEDGER.md inlined" lacks "$kidctx" "--- LEDGER.md ---"
check "an archived child gets nothing" [ -z "$(jq -n '{session_id: "unbound"}' | CLAUDE_CODE_HOST_SESSION_ID=local_c1 bash "$hooks/sessionstart-ledger.sh")" ]
check "an unknown session gets nothing" [ -z "$(jq -n '{session_id: "unbound"}' | CLAUDE_CODE_HOST_SESSION_ID=nobody bash "$hooks/sessionstart-ledger.sh")" ]
small=$(PROJECT_LEDGER_INJECT_MAX=4000 L context demo)
check "context stays under its cap" [ "${#small}" -le 4000 ]
check "context counts kept of total" bash -c "grep -qE '^--- Latest [0-9]+ of [0-9]+ current decisions' <<<\"\$1\"" _ "$small"
rules=$(jq -n --arg s "$lead" '{session_id: $s, source: "startup"}' | bash "$hooks/sessionstart-rules.sh" | jq -r '.hookSpecificOutput.additionalContext')
check "rules are injected for a lead" has "$rules" "Standing rules for this lead"
check "rules fill the references path" lacks "$rules" "{refs}"
check "rules are not injected for a child" [ -z "$(jq -n --arg s "$child" '{session_id: $s}' | bash "$hooks/sessionstart-rules.sh")" ]
pre=$(jq -n --arg s "$lead" '{session_id: $s}' | bash "$hooks/precompact-ledger.sh")
check "precompact steers the summary" has "$pre" "Preserve only the live thread"

# --- config and doctor ---
CLAUDE_PLUGIN_OPTION_PUBLISHTARGET=notion CLAUDE_PLUGIN_OPTION_CONSULTCHANNELS='comment,#proj' bash "$hooks/write-config.sh" </dev/null
check "config: publishTarget" [ "$(L config publishTarget)" = notion ]
check "config: consultChannels" [ "$(L config consultChannels)" = 'comment,#proj' ]
check "config: no leadCompactTokens" bash -c "! grep -q leadCompactTokens '$root/config'"
out=$(L doctor demo 2>&1)
check "doctor reports jq" has "$out" "jq: ok"
check "doctor does not check gh" lacks "$out" "gh:"
check "doctor reports the guard" has "$out" "guard: on"
check "doctor counts decisions" bash -c "grep -qE 'decisions.jsonl: [0-9]+ decisions' <<<\"\$1\"" _ "$out"
mkdir -p "$root/old"; printf '# Ledger: Old\n' >"$root/old/LEDGER.md"; printf -- '- **D1** · 2026-01-01 · x. Why: y. Accountable: Robin.\n' >"$root/old/DECISIONS.md"
check "doctor flags a 1.x ledger" has "$(L doctor old)" "DECISIONS.md has 1.x rows"
check "no handoff gate line" lacks "$out" "handoff"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
