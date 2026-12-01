#!/usr/bin/env bash
# Run: bash plugins/project-lead/hooks/tests/ledger.test.sh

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
unset CLAUDE_CODE_PROJECTS_SESSION PROJECT_LEAD_IN_PROJECTS
export HOME="$tmp/home" PROJECT_LEDGER_ROOT="$tmp/ledgers"
# The decisions plugin, as its SessionStart hook would leave it: project-lead finds the CLI through this file.
export DECISIONS_ROOT="$tmp/decisions"
mkdir -p "$DECISIONS_ROOT" && (cd "$(dirname "${BASH_SOURCE[0]}")/../../../decisions/bin" && pwd | sed 's#$#/decisions.sh#') >"$DECISIONS_ROOT/cli"
mkdir -p "$HOME"
lead="aaaaaaaa-1111-2222-3333-444444444444"
child="bbbbbbbb-1111-2222-3333-444444444444"
L() { CLAUDE_CODE_SESSION_ID="$lead" bash "$cli" "$@"; }
C() { CLAUDE_CODE_SESSION_ID="$child" bash "$cli" "$@"; }
root="$PROJECT_LEDGER_ROOT"

L init demo "Demo" >/dev/null
L own demo lead "demo lead" >/dev/null
dir="$root/demo"; ddir="$DECISIONS_ROOT/demo"; dec="$ddir/DECISIONS.md"
D() { CLAUDE_CODE_SESSION_ID="${2:-$lead}" bash "$(cat "$DECISIONS_ROOT/cli")" record demo --by "${3:-Robin}" "$1" "Because."; }
check "init writes children.tsv header" grep -q '^# session' "$dir/children.tsv"
check "init starts the decision log of the same slug" [ -f "$ddir/decisions.jsonl" -a -f "$dec" ]
check "the ledger keeps no decisions of its own" [ ! -e "$dir/decisions.jsonl" ]
check "the decision log takes the ledger's title" [ "$(cat "$ddir/title")" = Demo ]
check "own as lead binds the lead to the log" grep -qx "$lead" "$ddir/sessions"
check "own as lead makes it a writer" grep -qx "$lead" "$ddir/writers"
check "a lead records through ledger.sh decisions" [ "$(L decisions record demo --by Robin "Ship weekly." "Smaller batches.")" = D1 ]
check "init writes no INBOX.md" [ ! -e "$dir/INBOX.md" ]

# --- leads, roles and the purity-guard marker ---
g="$dir/purity-guard"
check "own as lead creates purity-guard" [ -f "$g" ]
CLAUDE_CODE_SESSION_ID="$lead" CLAUDE_CODE_HOST_SESSION_ID=local_new bash "$cli" own demo lead >/dev/null
check "rejoin refreshes the desktop id" grep -q "^$lead"$'\t'"local_new"$'\t'lead "$dir/leads"
check "rejoin adds no row" [ "$(grep -c "^$lead" "$dir/leads")" = 1 ]
CLAUDE_CODE_SESSION_ID=cccc bash "$cli" own demo lead >/dev/null
CLAUDE_CODE_SESSION_ID=dddd bash "$cli" own demo observer >/dev/null
CLAUDE_CODE_SESSION_ID=cccc bash "$cli" leave >/dev/null
check "leave keeps marker while a lead remains" [ -f "$g" ]
L leave >/dev/null
check "leave of last lead removes marker" [ ! -f "$g" ]
check "with no lead left, the log takes records from anyone" [ ! -f "$ddir/writers" ]
check "leave unbinds the lead from the decision log" bash -c "! grep -qx '$lead' '$ddir/sessions'"
L own demo lead >/dev/null
check "an observer may not record" bash -c "! CLAUDE_CODE_SESSION_ID=dddd bash '$cli' decisions record demo --by Robin 'X.' 'Observers read only.' 2>/dev/null"
CLAUDE_CODE_SESSION_ID=dddd bash "$cli" leave >/dev/null

# Sub-leads: own --parent records the parent lead in the fifth column.
CLAUDE_CODE_SESSION_ID=pppp1111 bash "$cli" own demo lead "boss" >/dev/null
CLAUDE_CODE_SESSION_ID=ssss1111 bash "$cli" own demo lead "phase b" --parent pppp1111 >/dev/null
check "own --parent writes the parent column" [ "$(awk -F'\t' '$1 == "ssss1111" { print $5 }' "$dir/leads")" = pppp1111 ]
check "own without --parent writes a dash" [ "$(awk -F'\t' '$1 == "pppp1111" { print $5 }' "$dir/leads")" = - ]
check "own --parent rejects a bad id" bash -c "! CLAUDE_CODE_SESSION_ID=tttt1111 bash '$cli' own demo lead x --parent 'a b;c' >/dev/null 2>&1"
check "a sub-lead may record" bash -c "CLAUDE_CODE_SESSION_ID=ssss1111 bash '$cli' decisions record demo --by lead 'Phase B uses a queue.' 'Decouples the phases.' >/dev/null 2>&1"
CLAUDE_CODE_SESSION_ID=pppp1111 bash "$cli" leave >/dev/null
CLAUDE_CODE_SESSION_ID=ssss1111 bash "$cli" leave >/dev/null

# --- delegate, child join and leave ---
L init kid "Kid" >/dev/null
CLAUDE_CODE_SESSION_ID=eeee bash "$cli" delegate kid local_kid owner/repo ABC-1 feat/x sonnet >/dev/null
check "delegate from a non-lead records the child" grep -q $'^local_kid\towner/repo\tABC-1\tfeat/x\t\tsonnet\trunning\t' "$root/kid/children.tsv"
L delegate kid local_kid >/dev/null
check "delegate again keeps one row" [ "$(grep -c '^local_kid' "$root/kid/children.tsv")" = 1 ]
err=$(CLAUDE_CODE_SESSION_ID=kkkk CLAUDE_CODE_HOST_SESSION_ID=local_kid bash "$cli" own kid lead 2>&1 >/dev/null)
check "own refuses a child in children.tsv" has "$err" "--force"
CLAUDE_CODE_SESSION_ID=kkkk CLAUDE_CODE_HOST_SESSION_ID=local_kid bash "$cli" own kid lead --force >/dev/null
check "join --force adds the child as a lead" grep -q $'^kkkk\tlocal_kid\tlead' "$root/kid/leads"
CLAUDE_CODE_SESSION_ID=kkkk bash "$cli" leave >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=jjjj CLAUDE_CODE_HOST_SESSION_ID=local_jj bash "$cli" own kid child)
check "join as child adds a children.tsv row" grep -q $'^local_jj\t' "$root/kid/children.tsv"
check "join as child adds no leads row" bash -c "! grep -q '^jjjj' '$root/kid/leads'"
out=$(CLAUDE_CODE_SESSION_ID=jjjj CLAUDE_CODE_HOST_SESSION_ID=local_jj bash "$cli" leave)
check "child leave says so" has "$out" "as a child"
check "child row is gone after leave" bash -c "! grep -q '^local_jj' '$root/kid/children.tsv'"

rej() { local label="$1"; shift; if L "$@" >/dev/null 2>&1; then fail "$label"; else pass "$label"; fi; }

# --- decisions through the decisions plugin ---
check "a child may not record" bash -c "! CLAUDE_CODE_SESSION_ID=$child bash '$cli' decisions record demo --by Robin 'X.' 'Y.' 2>/dev/null"
check "decisions list passes through" has "$(L decisions list demo)" "**D1**"
check "a missing decisions plugin is named" bash -c "DECISIONS_ROOT='$tmp/none' CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decisions list demo 2>&1 | grep -q 'install decisions@gtibrett'"

# A 2.x ledger: its decisions move to the decision log on the first lead start, and its leads become writers.
old="$root/old"; mkdir -p "$old"; printf '# Ledger: Old one\n' >"$old/LEDGER.md"
printf '%s\toldlocal\tlead\told\t-\n' oooo1111 >"$old/leads"
printf '%s\n' '{"id":"D1","date":"2026-01-01","kind":"","decision":"Old call.","why":"Old why.","accountable":"Robin","supersedes":""}' >"$old/decisions.jsonl"
printf 'D1\n' >"$old/published"; printf 'https://example.com/old\n' >"$old/publish"; printf '# Status\n' >"$old/STATUS.md"
CLAUDE_CODE_SESSION_ID=oooo1111 bash "$cli" context old >/dev/null
check "migration moves decisions.jsonl" grep -q 'Old call.' "$DECISIONS_ROOT/old/decisions.jsonl"
check "migration carries the publish state" [ "$(cat "$DECISIONS_ROOT/old/publish")" = https://example.com/old ]
check "migration renders DECISIONS.md" grep -q 'Old call.' "$DECISIONS_ROOT/old/DECISIONS.md"
check "migration keeps the old files aside" [ -f "$old/.pre-split.decisions.jsonl" -a ! -f "$old/decisions.jsonl" -a ! -f "$old/STATUS.md" ]
check "migration makes the leads writers" grep -qx oooo1111 "$DECISIONS_ROOT/old/writers"
check "migration takes the ledger's title" [ "$(cat "$DECISIONS_ROOT/old/title")" = "Old one" ]
printf '%s\n' '{"id":"D1","date":"2026-01-01","kind":"","decision":"Other.","why":"x.","accountable":"Robin","supersedes":""}' >"$old/decisions.jsonl"
ctx=$(CLAUDE_CODE_SESSION_ID=oooo1111 bash "$cli" context old 2>/dev/null)
check "migration never merges into a log that has decisions" [ -f "$old/decisions.jsonl" ] && check "the log is untouched" bash -c "! grep -q Other '$DECISIONS_ROOT/old/decisions.jsonl'"
check "a refused migration warns the lead" has "$ctx" "were not moved"
check "and says the log is not the complete record" has "$ctx" "not the complete record"
empty="$root/empty"; mkdir -p "$empty"; printf '# Ledger: Empty\n' >"$empty/LEDGER.md"
printf '%s\temptylocal\tlead\te\t-\n' eeee1111 >"$empty/leads"; : >"$empty/decisions.jsonl"
ctx=$(CLAUDE_CODE_SESSION_ID=eeee1111 bash "$cli" context empty 2>/dev/null)
check "an empty 2.x log still migrates" bash -c "[ -d '$DECISIONS_ROOT/empty' ] && [ -f '$empty/.pre-split.decisions.jsonl' ]"
check "and its leads become writers" grep -qx eeee1111 "$DECISIONS_ROOT/empty/writers"
check "a clean migration gives no warning" lacks "$ctx" "were not moved"

# --- memory ---
check "init seeds the typed memory files" bash -c "[ -f '$dir/memory/requirements.md' ] && [ -f '$dir/memory/gotchas.md' ] && [ -f '$dir/memory/reference.md' ]"
check "MEMORY.md indexes LEDGER.md and DECISIONS.md" bash -c "grep -q '(state)' '$dir/MEMORY.md' && grep -q '(decision)' '$dir/MEMORY.md'"
check "MEMORY.md points at the decision log" grep -qF "[DECISIONS.md]($dec) (decision)" "$dir/MEMORY.md"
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
# --- children and archived ---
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
check "compact points at the decision log" has "$ctx" "decision log \`demo\`"
check "compact leaves decisions to the decisions plugin" lacks "$ctx" "**D1**"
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
rules=$(jq -n --arg s "$lead" '{session_id: $s, source: "startup"}' | bash "$hooks/sessionstart-rules.sh" | jq -r '.hookSpecificOutput.additionalContext')
check "rules are injected for a lead" has "$rules" "Standing rules for this lead"
check "rules fill the references path" lacks "$rules" "{refs}"
check "rules are not injected for a child" [ -z "$(jq -n --arg s "$child" '{session_id: $s}' | bash "$hooks/sessionstart-rules.sh")" ]
pre=$(jq -n --arg s "$lead" '{session_id: $s}' | bash "$hooks/precompact-ledger.sh")
check "precompact steers the summary" has "$pre" "Preserve only the live thread"

# --- inside a Claude Project ---
P() { CLAUDE_CODE_PROJECTS_SESSION=1 "$@"; }
check "init is refused in a project" bash -c "! CLAUDE_CODE_PROJECTS_SESSION=1 CLAUDE_CODE_SESSION_ID=$lead bash '$cli' init proj P 2>/dev/null"
check "the refusal says why" bash -c "CLAUDE_CODE_PROJECTS_SESSION=1 bash '$cli' own demo lead 2>&1 | grep -q 'inside a Claude Project'"
check "reads still work in a project" [ "$(P bash "$cli" path demo)" = "$dir" ]
check "no injection in a project" [ -z "$(jq -n --arg s "$lead" '{session_id: $s, source: "startup"}' | P bash "$hooks/sessionstart-ledger.sh")" ]
check "no rules in a project" [ -z "$(jq -n --arg s "$lead" '{session_id: $s, source: "startup"}' | P bash "$hooks/sessionstart-rules.sh")" ]
check "the guard stays out of a project" [ -z "$(jq -n --arg s "$lead" '{session_id: $s, tool_name: "Bash", tool_input: {command: "git commit -m x"}}' | P bash "$hooks/pretooluse-lead-guard.sh")" ]
check "PROJECT_LEAD_IN_PROJECTS=1 keeps it on" has "$(jq -n --arg s "$lead" '{session_id: $s, source: "startup"}' | P env PROJECT_LEAD_IN_PROJECTS=1 bash "$hooks/sessionstart-ledger.sh")" "MEMORY.md"
check "PROJECT_LEAD_IN_PROJECTS=0 turns it off anywhere" bash -c "! PROJECT_LEAD_IN_PROJECTS=0 CLAUDE_CODE_SESSION_ID=$lead bash '$cli' init off X 2>/dev/null"

# --- jq ---
nojqbin="$tmp/nojq"; mkdir -p "$nojqbin"
for t in bash cat dirname date sed awk grep tr stat mkdir rmdir; do ln -s "$(command -v "$t")" "$nojqbin/$t"; done
nojq=$(printf '{}' | PATH="$nojqbin" bash "$hooks/sessionstart-ledger.sh")
check "a start without jq warns once" has "$nojq" "jq is not installed"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
