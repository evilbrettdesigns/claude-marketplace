#!/usr/bin/env bash
# Project ledger: a durable, cumulative record a long-lived lead session re-reads after every compaction.
# Sourced by the hooks; run directly as the CLI behind the project skills.

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

ledger_root() { printf '%s' "${PROJECT_LEDGER_ROOT:-$HOME/.claude/ledgers}"; }

# Slugs become path segments under the root, so only kebab-case names are accepted.
ledger_valid_slug() { [[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]{1,48}$ ]]; }

ledger_slug_error() { echo "invalid ledger slug '${1:-}': use kebab-case, 2-49 chars" >&2; return 2; }

LEDGER_DECIDE_USAGE='usage: ledger.sh decide <slug> --by <name|lead> [--consulted "<name> <link>"]... [--kind product|architecture|process] [--supersedes D<n>] [--from <child session id>] [--id D<n> --date YYYY-MM-DD] "<decision>" "<why>"'
LEDGER_CHILD_COLUMNS='# session	repo	ticket	branch	pr	model	state	title'

# Prints the slug of the ledger this session is listed in (any role), or nothing.
ledger_slug_for_session() {
  local sid="$1" f
  [ -n "$sid" ] || return 1
  for f in "$(ledger_root)"/*/leads; do
    [ -f "$f" ] || continue
    if awk -v s="$sid" '$1 == s { found = 1 } END { exit !found }' "$f"; then
      basename "$(dirname "$f")"
      return 0
    fi
  done
  return 1
}

ledger_is_lead() { [ -n "$2" ] && [ -f "$1/leads" ] && awk -F'\t' -v s="$2" '$1 == s && $3 == "lead" { f = 1 } END { exit !f }' "$1/leads"; }

# A lead's subagents share its session id, so this stops children, not delegates.
ledger_require_lead() {
  local dir="$1" sid="${CLAUDE_CODE_SESSION_ID:-}"
  ledger_is_lead "$dir" "$sid" && return 0
  echo "refused: only a lead listed in $dir/leads writes this ledger (this session: ${sid:-unset}). Send the answer to the lead instead." >&2
  return 3
}

ledger_has_ctl() { [[ "$1" == *$'\n'* || "$1" == *$'\t'* || "$1" == *$'\r'* ]]; }

ledger_trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }

ledger_config_value() {
  [ -f "$(ledger_root)/config" ] || return 1
  awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; f = 1 } END { exit !f }' "$(ledger_root)/config"
}

# --- decisions ---
# decisions.jsonl is the append-only source of truth. Each line is a decision
# {id, date, kind, decision, why, accountable, consulted, from, supersedes} or a ratification
# {ratify, by, date}. DECISIONS.md is rendered from it after every write.

LEDGER_JQ='
def view:
  (map(select(.ratify != null)) | map({key: .ratify, value: "\(.by) on \(.date)"}) | from_entries) as $rat
  | (map(select(.id != null and (.supersedes // "") != "")) | reduce .[] as $d ({}; .[$d.supersedes] += [$d.id])) as $sup
  | map(select(.id != null)
    | . + {status: (if $sup[.id] then "Superseded by " + ($sup[.id] | join(", "))
                    elif $rat[.id] then "Ratified"
                    elif .accountable == "lead" then "Unratified"
                    else "Decided" end),
           ratified: ($rat[.id] // "")});
def current: map(select(.status | startswith("Superseded") | not));
def line:
  "- **\(.id)** · \(.date) · " + (if .kind != "" then .kind + " · " else "" end)
  + "\(.decision) Why: \(.why) Accountable: \(.accountable)."
  + (if .consulted != "" then " Consulted: \(.consulted)." else "" end)
  + (if .from != "" then " Settled in: \(.from)." else "" end)
  + (if .supersedes != "" then " Supersedes \(.supersedes)." else "" end)
  + (if .status == "Ratified" then " Ratified by \(.ratified)."
     elif .status == "Unratified" then " (unratified lead call)"
     elif (.status | startswith("Superseded")) then " \(.status)."
     else "" end);
def fields: [.id, .date, .kind, .decision, .why, .accountable, .consulted, .status] | @tsv;
def cell: tostring | gsub("[\\r\\n]+"; " ") | gsub("\\|"; "\\|");
def row:
  "| **\(.id)** | \(.date) | \(.kind | cell) | \(.decision | cell) | \(.why | cell) | "
  + (.accountable | cell)
  + (if .consulted != "" then " (consulted: \(.consulted | cell))" else "" end)
  + (if .from != "" then " (settled in \(.from | cell))" else "" end)
  + " | "
  + (if .status == "Ratified" then "Ratified by \(.ratified | cell)" else .status end)
  + (if .supersedes != "" then "; supersedes \(.supersedes)" else "" end)
  + " |";
'

# ledger_jq <dir> <filter> [jq options...]: runs the filter over decisions.jsonl as one array.
ledger_jq() {
  local file="$1/decisions.jsonl" filter="$2"
  shift 2
  [ -f "$file" ] || { echo "[]" | jq -r "$@" "$LEDGER_JQ $filter"; return; }
  jq -rs "$@" "$LEDGER_JQ $filter" "$file"
}

# Prints decisions as Markdown lines. Modes: current (default), unratified, all.
ledger_decisions() {
  case "${2:-current}" in
    all) ledger_jq "$1" 'view | .[] | line' ;;
    unratified) ledger_jq "$1" 'view | map(select(.status == "Unratified")) | .[] | line' ;;
    *) ledger_jq "$1" 'view | current | .[] | line' ;;
  esac
}

ledger_has_decision() { ledger_jq "$1" 'any(.[]; .id == $id)' -e --arg id "$2" >/dev/null; }

ledger_render_decisions() {
  local dir="$1" tmp="$1/DECISIONS.md.tmp.$$"
  {
    printf '# Decisions: %s\n\nGenerated from decisions.jsonl by `ledger.sh`. Do not edit; use `ledger.sh decide` and `ratify`.\n\n' "$(basename "$dir")"
    printf '| ID | Date | Kind | Decision | Why | Accountable | Status |\n|---|---|---|---|---|---|---|\n'
    ledger_jq "$dir" 'view | .[] | row'
  } >"$tmp" && mv "$tmp" "$dir/DECISIONS.md"
  # MEMORY.md carries the current-decision count.
  ledger_memory_index "$dir" >/dev/null 2>&1 || true
}

# Tells the lead to dispatch the publisher when a non-disk target is set. On stderr, so stdout stays the D-number.
ledger_publish_hint() {
  local slug="$1" target
  target=$(ledger_config_value publishTarget 2>/dev/null)
  [ -n "$target" ] && [ "$target" != disk ] || return 0
  [ -n "$(ledger_config_value ledgerPublishParent 2>/dev/null)" ] || return 0
  echo "publishTarget is $target: dispatch Agent with subagent_type project:ledger-publisher, model haiku and prompt \"push $slug\". Relay nothing unless it reports an error." >&2
}

ledger_decide() {
  local slug="" by="" kind="" sup="" from="" consulted="" decision="" why="" id="" date="" npos=0 c name link
  while [ $# -gt 0 ]; do
    case "$1" in
      --by|--kind|--supersedes|--from|--consulted|--id|--date)
        [ $# -ge 2 ] || { echo "$1 needs a value" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
        case "$1" in
          --by) by="$2" ;; --kind) kind="$2" ;; --supersedes) sup="$2" ;; --from) from="$2" ;;
          --id) id="$2" ;; --date) date="$2" ;;
          --consulted) c=$(ledger_trim "$2"); name="${c% *}"; link="${c##* }"
            if [ "$name" != "$c" ] && [[ "$link" == *://* || "$link" == local_* || "$link" == \#* ]]; then c="$name ($link)"; fi
            consulted="${consulted:+$consulted; }$c" ;;
        esac
        shift 2 ;;
      --*) echo "unknown flag $1" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2 ;;
      *)
        npos=$((npos + 1))
        case $npos in 1) slug="$1" ;; 2) decision="$1" ;; 3) why="$1" ;;
          *) echo "too many arguments; quote the decision and the why" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2 ;;
        esac
        shift ;;
    esac
  done
  ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
  local dir; dir="$(ledger_root)/$slug"
  [ -f "$dir/LEDGER.md" ] || { echo "no ledger named $slug under $(ledger_root); run init first" >&2; return 1; }
  decision=$(ledger_trim "$decision"); why=$(ledger_trim "$why"); by=$(ledger_trim "$by")
  [ -n "$by" ] || { echo "--by is required: who is Accountable (a name, or lead for an unratified lead call)" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
  [ -n "$decision" ] || { echo "the decision is empty" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
  [ -n "$why" ] || { echo "the why is empty: say what made this the right call" >&2; return 2; }
  [ "$(tr '[:upper:]' '[:lower:]' <<<"$why")" != "$(tr '[:upper:]' '[:lower:]' <<<"$by")" ] ||
    { echo "the why only repeats who decided; say what made this the right call" >&2; return 2; }
  for c in "$by" "$kind" "$sup" "$from" "$consulted" "$decision" "$why"; do
    ledger_has_ctl "$c" && { echo "decision fields must be one line (no newlines or tabs)" >&2; return 2; }
  done
  case "$kind" in ""|product|architecture|process) ;; *) echo "--kind must be product, architecture or process" >&2; return 2 ;; esac
  if [ -n "$sup" ]; then
    [[ "$sup" =~ ^D[0-9]+$ ]] || { echo "--supersedes takes one D-number, e.g. D7" >&2; return 2; }
    ledger_has_decision "$dir" "$sup" || { echo "$sup is not in $slug's decisions" >&2; return 2; }
  fi
  if [ -n "$from" ] && ! [[ "$from" =~ ^[A-Za-z0-9_.:-]+$ ]]; then
    echo "--from takes a session id, e.g. local_1234…" >&2; return 2
  fi
  [ -z "$id" ] || [[ "$id" =~ ^D[0-9]+$ ]] || { echo "--id takes a D-number, e.g. D7" >&2; return 2; }
  [ -z "$date" ] || [[ "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ || "$date" = pre-ledger ]] || { echo "--date takes YYYY-MM-DD or pre-ledger" >&2; return 2; }
  ledger_require_lead "$dir" || return $?
  [[ "$decision" =~ [.!?]$ ]] || decision="$decision."
  [[ "$why" =~ [.!?]$ ]] || why="$why."
  ledger_lock "$dir/.decide.lock" || return 1
  if [ -n "$id" ]; then
    ledger_has_decision "$dir" "$id" && { ledger_unlock "$dir/.decide.lock"; echo "$id is already in $slug's decisions" >&2; return 2; }
  else
    id="D$(( $(ledger_jq "$dir" 'map(select(.id) | .id[1:] | tonumber) | max // 0') + 1 ))"
  fi
  jq -nc --arg id "$id" --arg date "${date:-$(date +%F)}" --arg kind "$kind" --arg decision "$decision" --arg why "$why" \
    --arg accountable "$by" --arg consulted "$consulted" --arg from "$from" --arg supersedes "$sup" \
    '{id: $id, date: $date, kind: $kind, decision: $decision, why: $why, accountable: $accountable, consulted: $consulted, from: $from, supersedes: $supersedes}' \
    >>"$dir/decisions.jsonl"
  ledger_render_decisions "$dir"
  ledger_unlock "$dir/.decide.lock"
  ledger_publish_hint "$slug"
  echo "$id"
}

ledger_ratify() {
  local slug="" id="" by="" npos=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --by) [ $# -ge 2 ] || { echo "--by needs a value" >&2; return 2; }; by="$2"; shift 2 ;;
      --*) echo "unknown flag $1" >&2; return 2 ;;
      *) npos=$((npos + 1)); case $npos in 1) slug="$1" ;; 2) id="$1" ;; *) echo "too many arguments" >&2; return 2 ;; esac; shift ;;
    esac
  done
  local usage='usage: ledger.sh ratify <slug> D<n> --by <name>'
  ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; echo "$usage" >&2; return 2; }
  local dir; dir="$(ledger_root)/$slug"
  by=$(ledger_trim "$by")
  [[ "$id" =~ ^D[0-9]+$ ]] && [ -n "$by" ] || { echo "$usage" >&2; return 2; }
  [ "$by" != "lead" ] || { echo "a lead cannot ratify its own call; name the person who confirmed it" >&2; return 2; }
  ledger_has_ctl "$by" && { echo "--by must be a plain name" >&2; return 2; }
  ledger_require_lead "$dir" || return $?
  ledger_lock "$dir/.decide.lock" || return 1
  if ! ledger_jq "$dir" 'view | any(.[]; .id == $id and .status == "Unratified")' -e --arg id "$id" >/dev/null; then
    ledger_unlock "$dir/.decide.lock"
    echo "$id is not an unratified lead decision (missing, already ratified, superseded, or not Accountable: lead)" >&2; return 2
  fi
  jq -nc --arg id "$id" --arg by "$by" --arg date "$(date +%F)" '{ratify: $id, by: $by, date: $date}' >>"$dir/decisions.jsonl"
  ledger_render_decisions "$dir"
  ledger_unlock "$dir/.decide.lock"
  echo "ratified $id"
}

# --- injection ---

# Text for the summarizer: settled facts live on disk, so the summary only carries the live thread.
ledger_compact_instructions() {
  cat <<EOF
This session is a lead for the project ledger at $(ledger_root)/$1. LEDGER.md and DECISIONS.md there hold the
project's settled decisions and state, and they are re-injected after this compaction. Do not spend
the summary restating them. Preserve only the live thread: work in flight and who is doing it,
uncommitted or unpushed state, questions waiting on the user or on child sessions, anything decided in
this stretch that is not yet recorded (quote it exactly), and the next action.
EOF
}

# --- project memory ---
# The ledger is the project's memory, laid out like Claude's own: MEMORY.md indexes one file per subject.
# LEDGER.md (state) and DECISIONS.md (decision) are fixed entries; memory/*.md carry frontmatter
# (name, description, type: requirement|gotcha|reference|state). MEMORY.md is generated; never edit it.
LEDGER_MEMORY_TYPES='requirement|gotcha|reference|state'

# Writes memory/<file> with frontmatter unless it exists.
ledger_memory_seed_one() {
  local dir="$1" file="$2" type="$3" desc="$4" body="$5"
  [ -f "$dir/memory/$file" ] && return 0
  printf -- '---\nname: %s\ndescription: %s\ntype: %s\n---\n\n%s\n' "${file%.md}" "$desc" "$type" "$body" >"$dir/memory/$file"
}

ledger_memory_seed() {
  local dir="$1"
  mkdir -p "$dir/memory" || return 1
  ledger_memory_seed_one "$dir" requirements.md requirement "What the project must do and the bar for done, as the people accountable stated it" \
    "One bullet per requirement: what, who asked, and a link to where it was asked."
  ledger_memory_seed_one "$dir" gotchas.md gotcha "Traps the project has hit: what fails, why, and how to avoid it" \
    "One bullet per gotcha: what goes wrong, the cause, and the way around it."
  ledger_memory_seed_one "$dir" reference.md reference "Glossary, links and where things live" \
    "## Glossary

_none_

## Links

_none_"
}

# One frontmatter field of a memory file.
ledger_memory_field() {
  awk -v k="$2" 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 && index($0, k ": ") == 1 { print substr($0, length(k) + 3); exit }' "$1"
}

# Gives every row of LEDGER.md's "Open questions" table a stable ID (Q<n>) at the start of its first cell.
# IDs are never reused: questions-seq keeps the highest ever given, so a closed Q3 stays Q3 in old messages.
ledger_label_questions() {
  local dir="$1" f="$1/LEDGER.md" seq tmp n
  [ -f "$f" ] || return 0
  # Nothing to do unless some row lacks an ID.
  awk '/^##[ \t]+Open questions[ \t]*$/ { t = 1; next } t && /^##? / { t = 0 } t && /^\|/ {
      c = $0; sub(/^\|[ \t]*/, "", c); split(c, a, "|"); q = a[1]; sub(/[ \t]+$/, "", q)
      if (q == "" || q ~ /^:?-+:?$/ || tolower(q) == "question" || q ~ /^Q[0-9]+([^0-9]|$)/) next; found = 1 }
    END { exit !found }' "$f" || return 0
  ledger_lock "$dir/.ledger.lock" || return 1
  seq=$(cat "$dir/questions-seq" 2>/dev/null); seq=${seq:-0}
  n=$(grep -oE '(^|[^A-Za-z0-9])Q[0-9]+' "$f" | grep -oE '[0-9]+' | sort -n | tail -1); n=${n:-0}
  [ "$n" -gt "$seq" ] && seq=$n
  tmp="$f.tmp.$$"
  awk -v seq="$seq" -v out="$dir/questions-seq.tmp.$$" '
    /^##[ \t]+Open questions[ \t]*$/ { t = 1; print; next }
    t && /^##? / { t = 0 }
    t && /^\|/ {
      c = $0; sub(/^\|[ \t]*/, "", c); split(c, a, "|"); q = a[1]; sub(/[ \t]+$/, "", q)
      if (!(q == "" || q ~ /^:?-+:?$/ || tolower(q) == "question" || q ~ /^Q[0-9]+([^0-9]|$)/)) {
        seq++; sub(/^\|[ \t]*/, "| Q" seq " ")
      }
    }
    { print }
    END { print seq > out }' "$f" >"$tmp" && mv "$tmp" "$f" && mv "$dir/questions-seq.tmp.$$" "$dir/questions-seq"
  rm -f "$dir/questions-seq.tmp.$$"
  ledger_unlock "$dir/.ledger.lock"
}

# Regenerates MEMORY.md and prints it. Seeds the typed files a 2.0 ledger lacks.
ledger_memory_index() {
  local dir="$1" slug f type desc n out
  slug=$(basename "$dir")
  ledger_memory_seed "$dir" || return 1
  n=$( [ -s "$dir/decisions.jsonl" ] && ledger_jq "$dir" '[view | current | .[]] | length' || echo 0)
  out="# Project memory: $slug

Generated by \`ledger.sh memory\`; never edit it. One line per file, paths relative to $dir. Read a file when it bears on the work.

- [LEDGER.md](LEDGER.md) (state): living state: goal, workstreams, open questions, relay gaps
- [DECISIONS.md](DECISIONS.md) (decision): ${n:-0} current decisions, generated from decisions.jsonl"
  for f in "$dir"/memory/*.md; do
    [ -f "$f" ] || continue
    type=$(ledger_memory_field "$f" type); desc=$(ledger_memory_field "$f" description)
    [[ "$type" =~ ^($LEDGER_MEMORY_TYPES)$ ]] || type="untyped: add frontmatter"
    out="$out
- [memory/${f##*/}](memory/${f##*/}) ($type): ${desc:-no description}"
  done
  printf '%s\n' "$out" >"$dir/MEMORY.md.tmp.$$" && mv "$dir/MEMORY.md.tmp.$$" "$dir/MEMORY.md"
  printf '%s\n' "$out"
}

# A memory file's body, without its frontmatter.
ledger_memory_body() {
  awk 'NR == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { fm = 0; next } !fm' "$1" 2>/dev/null
}

# The ledger a child belongs to, by its desktop session id in children.tsv.
ledger_slug_for_child() {
  local id="$1" f
  [ -n "$id" ] || return 1
  for f in "$(ledger_root)"/*/children.tsv; do
    [ -f "$f" ] || continue
    if awk -F'\t' -v s="$id" '$1 == s && $7 != "archived" { found = 1 } END { exit !found }' "$f"; then
      basename "$(dirname "$f")"; return 0
    fi
  done
  return 1
}

# How a subordinate (child or sub-lead) messages its lead; the full spec is references/relay-lines.md.
ledger_relay_rules() { # <child|sublead> <slug>
  local icon=🅲 cli refs
  [ "$1" = sublead ] && icon=🆂
  cli="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ledger.sh"
  refs="$(cd "$(dirname "${BASH_SOURCE[0]}")/../references" 2>/dev/null && pwd || echo references)"
  printf 'Message the lead only for what the user must act on or know, in this shape: a header line `%s <your session title>` (the title as a link only when this session has an https URL), at most three sentences of summary, then one label line: `◆ Decide <question>` (options below), `👀 Review <what>`, `⇥ Merge <PR link>`, `✎ Apply <step>`, `⊘ Blocked <why>`, `‼️ Failed <why>`, `🖈 Decided <short>`, `ⓘ FYI <fact>` or `✓ Done <what>`. For the lead only, end with a bare `PR opened <link>`, `Noted <requirement|gotcha|reference> <fact>` or `Reply <answer>`. Your last reply also reaches the lead, so after sending a relay message end the turn with no text, never a recap. Never message the lead to say you are working, researching, investigating, or waiting on CI or review: set your row instead, `bash "%s" child state %s "$CLAUDE_CODE_HOST_SESSION_ID" running|review|waiting|done`. Spec: %s/relay-lines.md.' \
    "$icon" "$cli" "$2" "$refs"
}

# What a child sees at startup: where the memory is, its index, and that facts go to the lead.
ledger_child_context() {
  local slug="$1" dir
  dir="$(ledger_root)/$slug"
  [ -f "$dir/MEMORY.md" ] || ledger_memory_index "$dir" >/dev/null 2>&1
  printf 'You are a child session of the project ledger `%s`. Its memory is at `%s`, shared by every session in the project; read the files below by absolute path when they bear on your work. Never write to it: send new facts (a requirement, a gotcha, a decision or question) to the lead, who records them.\n\n%s\n\n--- MEMORY.md ---\n%s' \
    "$slug" "$dir" "$(ledger_relay_rules child "$slug")" "$(cut -c1-300 "$dir/MEMORY.md" 2>/dev/null | head -40)"
}

ledger_inject_max() { printf '%s' "${PROJECT_LEDGER_INJECT_MAX:-12000}"; }

# LEDGER.md's fixed share of the injection, then the memory files' (index, requirements, gotchas); current decisions get the rest.
ledger_share() { printf '%s' "$(( $(ledger_inject_max) * ${PROJECT_LEDGER_SHARE_PCT:-40} / 100 ))"; }
ledger_memory_share() { printf '%s' "$(( $(ledger_inject_max) * ${PROJECT_LEDGER_MEMORY_PCT:-25} / 100 ))"; }

# additionalContext for SessionStart(compact). Capped; the files themselves stay authoritative.
ledger_context() {
  local slug="$1" dir max share ledger cli head budget decisions total kept body cut memory mshare f
  ledger_valid_slug "$slug" || return 1
  dir="$(ledger_root)/$slug"
  max=$(ledger_inject_max); share=$(ledger_share); mshare=$(ledger_memory_share)
  # Every lead start re-renders DECISIONS.md, so a file an older version wrote takes the current layout.
  [ -f "$dir/decisions.jsonl" ] && ledger_render_decisions "$dir" 2>/dev/null
  ledger_label_questions "$dir" 2>/dev/null
  ledger=$(cat "$dir/LEDGER.md" 2>/dev/null)
  memory=$(ledger_memory_index "$dir" 2>/dev/null)
  for f in requirements gotchas; do
    [ -s "$dir/memory/$f.md" ] && memory="$memory

--- memory/$f.md ---
$(ledger_memory_body "$dir/memory/$f.md")"
  done
  if [ "${#memory}" -gt "$mshare" ]; then
    memory="${memory:0:mshare}
[… memory is over its $mshare-character share; Read $dir/MEMORY.md and the files it lists.]"
  fi
  cli="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ledger.sh"
  head="You are a lead session for the project ledger \`$slug\` at \`$dir\`. It is the project's memory and the source of truth for requirements, settled decisions, gotchas and state; trust it over your own summary. Before answering the user or a child session about a settled decision, run: bash \"$cli\" decisions $slug. Record each new settled decision the turn it is settled with: bash \"$cli\" decide $slug --by <name|lead> [--consulted \"<name> <link>\"] [--kind product|architecture|process] [--supersedes D<n>] [--from <child session id>] \"<decision>\" \"<why>\". When the user confirms a lead decision: bash \"$cli\" ratify $slug D<n> --by <name>."
  if [ "${#ledger}" -gt "$share" ]; then
    ledger="${ledger:0:share}
[… LEDGER.md is over its $share-character share; Read $dir/LEDGER.md for the rest.]"
  fi
  budget=$(( max - ${#head} - ${#ledger} - ${#memory} - 300 ))
  # Newest current decisions that fit the budget, printed oldest to newest.
  decisions=$(ledger_jq "$dir" '
    [view | current | .[] | line | if length > 240 then .[:239] + "…" else . end] as $l
    | reduce ($l | reverse)[] as $x ({used: 0, out: [], full: false};
        if .full or .used + ($x | length) + 1 > $b then .full = true else .used += ($x | length) + 1 | .out = [$x] + .out end)
    | "\($l | length)\n" + (.out | join("\n"))' --argjson b "$budget")
  total="${decisions%%$'\n'*}"; decisions="${decisions#*$'\n'}"
  kept=$(grep -c . <<<"$decisions")
  body="$head

--- MEMORY.md ---
$memory

--- LEDGER.md ---
$ledger

--- Latest $kept of $total current decisions (superseded rows hidden; full text in DECISIONS.md) ---
$decisions"
  # Backstop for multibyte miscounts between jq and bash.
  cut="

[… truncated: Read $dir/MEMORY.md and the files it lists for the rest.]"
  [ "${#body}" -le "$max" ] || body="${body:0:$(( max - ${#cut} ))}$cut"
  printf '%s' "$body"
}

ledger_rules_max() { printf '%s' "${PROJECT_LEDGER_RULES_MAX:-4000}"; }

# The standing rules with the references path filled in; separate from ledger_context's budget.
ledger_rules_text() {
  local here refs text
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [ -f "$here/lead-rules.md" ] || return 1
  refs="$(cd "$here/../references" 2>/dev/null && pwd || echo references)/"
  text=$(cat "$here/lead-rules.md")
  printf '%s' "${text//\{refs\}/$refs}"
}

# additionalContext for a lead's SessionStart (startup, resume, compact): the rules, capped.
ledger_rules() {
  local rules max
  rules=$(ledger_rules_text) || return 1
  max=$(ledger_rules_max)
  [ "${#rules}" -le "$max" ] || rules="${rules:0:max}
[… rules over their $max-character cap; Read hooks/lead-rules.md in the project plugin.]"
  printf '%s' "$rules"
}

# --- children ---

# children.sessions maps a child's row id (its desktop id) to its CLI session id, because hooks see the
# session id and may not see CLAUDE_CODE_HOST_SESSION_ID. Written by the child itself; never by a lead.
ledger_child_alias() { # <dir> <row id> <session id>
  [ -n "$2" ] && [ -n "$3" ] && [ "$2" != "$3" ] || return 0
  grep -qs "^$2"$'\t'"$3\$" "$1/children.sessions" || printf '%s\t%s\n' "$2" "$3" >>"$1/children.sessions"
}

# The children.tsv row id for a session id, through children.sessions; the id itself when it is a row.
ledger_child_row() { # <dir> <id>
  local t="${2#local_}"
  awk -F'\t' -v t="$t" '{ a = $1; b = $2; sub(/^local_/, "", a); sub(/^local_/, "", b); if (a == t || b == t) { print $1; exit } }' "$1/children.sessions" 2>/dev/null | grep . || printf '%s' "$2"
}

# Args: <slug> <session> [repo] [ticket] [branch] [pr] [model] [state] [title]; empty or "-" keeps the old value.
ledger_child_upsert() {
  local slug="$1" sid="$2" dir tsv tmp f
  dir="$(ledger_root)/$slug"; tsv="$dir/children.tsv"
  [ -n "$sid" ] && [ -d "$dir" ] || return 1
  for f in "$@"; do ledger_has_ctl "$f" && { echo "children.tsv fields must be one line with no tabs" >&2; return 2; }; done
  ledger_lock "$dir/.children.lock" || return 1
  [ -s "$tsv" ] || printf '%s\n' "$LEDGER_CHILD_COLUMNS" >"$tsv"
  tmp="$tsv.tmp.$$"
  awk -F'\t' -v OFS='\t' -v s="$sid" -v r="${3:-}" -v t="${4:-}" -v b="${5:-}" -v p="${6:-}" -v m="${7:-}" -v st="${8:-}" -v ti="${9:-}" '
    function pick(new, old) { return (new == "" || new == "-") ? old : new }
    $1 == s && !/^#/ { $2 = pick(r, $2); $3 = pick(t, $3); $4 = pick(b, $4); $5 = pick(p, $5); $6 = pick(m, $6); $7 = pick(st, $7); $8 = pick(ti, $8); found = 1 }
    { print }
    END { if (!found) print s, pick(r, ""), pick(t, ""), pick(b, ""), pick(p, ""), pick(m, ""), pick(st, "running"), pick(ti, "") }
  ' "$tsv" >"$tmp" && mv "$tmp" "$tsv"
  ledger_unlock "$dir/.children.lock"
}

# Marks children.tsv rows archived. Never a lead's own row.
ledger_archived() {
  local slug="$1" dir n bad=0
  shift
  dir="$(ledger_root)/$slug"
  for n in "$@"; do
    if awk -F'\t' -v s="$n" '$1 == s { f = 1 } END { exit !f }' "$dir/leads" 2>/dev/null; then
      echo "refused: $n is a lead of $slug" >&2; return 2
    fi
  done
  for n in "$@"; do
    if ! awk -F'\t' -v s="$n" '$1 == s && !/^#/ { f = 1 } END { exit !f }' "$dir/children.tsv" 2>/dev/null; then
      echo "$n is not in $slug/children.tsv" >&2; bad=1; continue
    fi
    ( ledger_child_upsert "$slug" "$n" "" "" "" "" "" archived ) >/dev/null 2>&1 || { echo "could not mark $n archived" >&2; bad=1; }
  done
  [ "$bad" -eq 0 ] && echo "marked $# archived"
  return "$bad"
}

# --- status and doctor ---

# Writes STATUS.md from children.tsv, decisions and the publish state. Generated, never edited.
# PR state is not tracked here: the lead binds each child's PR, and the app's CI pane follows it.
ledger_status() {
  local slug="$1" dir tsv out warn="" share len rows="" done_rows=""
  dir="$(ledger_root)/$slug"; tsv="$dir/children.tsv"; out="$dir/STATUS.md"
  [ -d "$dir" ] || { echo "no ledger named $slug under $(ledger_root)" >&2; return 1; }
  share=$(ledger_share); len=$(wc -m <"$dir/LEDGER.md" 2>/dev/null | tr -d ' ')
  [ "${len:-0}" -gt "$share" ] && warn="$warn- LEDGER.md is $len characters, over its $share-character injection share: trim it."$'\n'
  local sid repo ticket branch pr model state title
  if [ -f "$tsv" ]; then
    # Tab is IFS whitespace, so empty fields would collapse; a unit separator keeps them.
    while IFS=$'\x1f' read -r sid repo ticket branch pr model state title; do
      case "$sid" in ''|'#'*) continue ;; esac
      rows="$rows| \`$sid\` | ${title:-—} | ${ticket:-—} | ${model:-—} | ${repo:-—} | ${branch:-—} | ${pr:-—} | ${state:-—} |"$'\n'
      [ "$state" = done ] && done_rows="$done_rows- \`$sid\` ${title:-${ticket:-}}"$'\n'
    done < <(tr '\t' '\037' <"$tsv")
  fi
  local unrat unpub="" target
  target=$(ledger_config_value publishTarget 2>/dev/null)
  [ -n "$target" ] && [ "$target" != disk ] &&
    unpub="$(ledger_pending "$dir" | grep -c .) decisions unpublished to $target (\`ledger.sh publish $slug --pending\`)"
  unrat=$(ledger_decisions "$dir" unratified | cut -c1-200)
  {
    # shellcheck disable=SC2016 # literal backticks
    printf '# Status: %s\n\nGenerated %s by `ledger.sh status`. Do not edit; run it again instead.\n\n## Children\n\n' "$slug" "$(date '+%F %H:%M')"
    if [ -n "$rows" ]; then
      printf '| Session | Title | Ticket | Model | Repo | Branch | PR | State |\n|---|---|---|---|---|---|---|---|\n%s' "$rows"
    else
      printf '_none in children.tsv_\n'
    fi
    printf "\n## Done: archive on the user's yes\n\n%s\n" "${done_rows:-_none_$'\n'}"
    printf '## Unratified decisions\n\n%s\n' "${unrat:-_none_}"
    [ -n "$unpub" ] && printf '\n## Publishing\n\n%s\n' "$unpub"
    [ -n "$warn" ] && printf '\n## Warnings\n\n%s' "$warn"
  } >"$out"
  [ -n "$warn" ] && printf '%s' "$warn" >&2
  cat "$out"
}

# Dependencies, printed once by `doctor`. Read-only; a missing dependency is a line, never a failure.
# One line from relay-log.tsv: messages in, sends refused, and lead turns that posted when told not to.
ledger_relay_summary() { # <log>
  awk -F'\t' '$2 == "inbound" { i++ } $2 == "refused" { r++ } $2 == "outcome" { o++; if ($5 == "silent" && $6 + 0 > 0) n++ }
    END { printf "%d messages in, %d sends refused, %d of %d lead turns posted when told to stay silent", i, r, n, o }' "$1"
}

# Counts from relay-log.tsv for reflection over many sessions: by event and status, then lead outcomes.
ledger_relay_report() { # <slug> [--cases]
  local log="$(ledger_root)/$1/relay-log.tsv"
  [ -s "$log" ] || { echo "nothing logged yet in $log"; return 0; }
  if [ "${2:-}" = --cases ]; then
    # The cases worth tuning on, with their excerpts and the transcript that holds the full text.
    awk -F'\t' '$8 != "" { printf "%s  %s %s %s %s\n    %s\n    transcript: %s\n", $1, $2, $3, ($4 == "-" ? "" : $4), $5, $8, $7 }' "$log"
    return 0
  fi
  echo "relay log: $log ($(grep -c . "$log") rows since $(head -1 "$log" | cut -f1))"
  echo "  by event and status:"
  awk -F'\t' '$2 != "outcome" { c[$2 " " $3 " " $5]++ } END { for (k in c) printf "    %5d  %s\n", c[k], k }' "$log" | sort -k2
  echo "  lead turns after relayed messages:"
  awk -F'\t' '$2 == "outcome" { k = $5 " / " (($6 + 0 > 0) ? "posted" : "silent"); c[k]++; if ($6 + 0 > 0) { s[$5] += $6; m[$5]++ } }
    END { for (k in c) printf "    %5d  told %s\n", c[k], k; for (k in m) printf "    avg chars when told %s and posted: %d\n", k, s[k] / m[k] }' "$log" | sort -k2
}

ledger_doctor_deps() {
  echo "dependencies"
  if command -v jq >/dev/null 2>&1; then
    echo "  jq: ok"
  else
    echo "  jq: missing. Every hook silently does nothing without it (no guard, no re-injection), and decide fails. Fix: install jq"
  fi
  local probe="$(ledger_root)/.relay-probe"
  if [ -f "$probe" ]; then
    echo "  last send by any session: $(cut -f1 "$probe"), tool $(cut -f2 "$probe"), fields $(cut -f3 "$probe"), sender $(cut -f4 "$probe") ($(cut -f5 "$probe"))"
  else
    echo "  last send by any session: none seen (no tool named like *message* or *send* has run since this version)"
  fi
}

# Read-only health check for one ledger.
ledger_doctor() {
  local slug="$1" dir share len rules
  dir="$(ledger_root)/$slug"
  [ -d "$dir" ] || { echo "no ledger named $slug under $(ledger_root)" >&2; return 1; }
  share=$(ledger_share); len=$(wc -m <"$dir/LEDGER.md" 2>/dev/null | tr -d ' ')
  printf '%s\n' "$slug"
  if [ -f "$dir/purity-guard" ]; then echo "  guard: on"; else echo "  guard: off"; fi
  if [ -f "$dir/LEDGER.md" ]; then
    printf '  LEDGER.md: %s of %s characters%s\n' "$len" "$share" "$([ "${len:-0}" -gt "$share" ] && echo ', OVER its share: trim it')"
  else
    echo "  LEDGER.md: missing"
  fi
  if [ -f "$dir/decisions.jsonl" ]; then
    echo "  decisions.jsonl: $(ledger_jq "$dir" 'map(select(.id)) | length') decisions"
  elif grep -q '^- \*\*D[0-9]' "$dir/DECISIONS.md" 2>/dev/null; then
    echo "  decisions.jsonl: missing, but DECISIONS.md has 1.x rows. Fix: have the lead re-record each with decide --id D<n> --date <date>"
  else
    echo "  decisions.jsonl: none yet"
  fi
  if [ -f "$dir/MEMORY.md" ]; then
    echo "  memory: $(grep -c '^- \[' "$dir/MEMORY.md") files indexed$(grep -q 'untyped' "$dir/MEMORY.md" && echo ', some without frontmatter: add name, description and type')"
  else
    echo "  memory: no MEMORY.md. Fix: ledger.sh memory $slug"
  fi
  share=$(ledger_rules_max)
  if rules=$(ledger_rules_text); then
    printf '  standing rules: %s of %s characters%s\n' "${#rules}" "$share" "$([ "${#rules}" -gt "$share" ] && echo ', OVER its cap: truncated on injection')"
  else
    echo "  standing rules: missing (hooks/lead-rules.md)"
  fi
  if [ -f "$dir/children.tsv" ]; then echo "  children.tsv: $(grep -vc '^#' "$dir/children.tsv") rows, $(grep -c . "$dir/children.sessions" 2>/dev/null || echo 0) with a recorded session id (a fallback, needed only when hooks cannot see a child's desktop id)"; else echo "  children.tsv: missing"; fi
  local log="$dir/relay-log.tsv"
  if [ -s "$log" ]; then
    echo "  relay: $(ledger_relay_summary "$log") (ledger.sh relay-report $slug for the breakdown)"
  else
    echo "  relay: nothing logged yet"
  fi
}

# --- publishing ---

LEDGER_PUBLISH_USAGE='usage: ledger.sh publish <slug> [--pending|--stale|--mark D<n>...|--mark-superseded D<n>...|--url|--set-url <url>]  (no flag renders PUBLISHED.md)'

# Every decision not yet in <dir>/published, as tab-separated fields:
# id, date, kind, decision, why, accountable, consulted, status.
ledger_pending() {
  ledger_jq "$1" '($pub | split("\n")) as $p | view | .[] | select(.id | IN($p[]) | not) | fields' \
    --arg pub "$(cat "$1/published" 2>/dev/null)"
}

# Published rows that are now superseded and whose published status has not been updated yet.
ledger_stale() {
  ledger_jq "$1" '($pub | split("\n")) as $p | view | .[]
    | select((.status | startswith("Superseded")) and (.id | IN($p[])) and ((.id + " superseded") | IN($p[]) | not)) | fields' \
    --arg pub "$(cat "$1/published" 2>/dev/null)"
}

ledger_section() { awk -v h="$2" '$0 == "## " h { p = 1; next } /^## / { p = 0 } p' "$1"; }

# Renders <dir>/PUBLISHED.md: goal, open questions, decisions table, status. Generated, never edited.
ledger_publish_disk() {
  local dir="$1" slug="$2" out="$1/PUBLISHED.md" tmp title
  tmp="$out.tmp.$$"
  title=$(sed -n '1s/^# Ledger: //p' "$dir/LEDGER.md" 2>/dev/null)
  {
    printf '# %s\n\nGenerated %s by `ledger.sh publish`. Do not edit; settled decisions live in decisions.jsonl.\n\n' "${title:-$slug}" "$(date '+%F %H:%M')"
    printf '## Goal and bar for done\n\n%s\n\n## Scope and non-goals\n\n%s\n\n' \
      "$(ledger_section "$dir/LEDGER.md" "Goal and bar for done")" "$(ledger_section "$dir/LEDGER.md" "Scope and non-goals")"
    printf '## Open questions\n\n%s\n\n' "$(ledger_section "$dir/LEDGER.md" "Open questions")"
    printf '## Decisions\n\n| ID | Date | Kind | Decision | Why | Accountable | Consulted | Status |\n|---|---|---|---|---|---|---|---|\n'
    ledger_jq "$dir" 'def cell: gsub("\\|"; "\\|") | if . == "" then "—" else . end;
      view | .[] | "| \(.id) | \(.date) | \(.kind | cell) | \(.decision | cell) | \(.why | cell) | \(.accountable | cell) | \(.consulted | cell) | \(.status) |"'
    printf '\n## Status\n\n'
    if [ -f "$dir/STATUS.md" ]; then sed -n '/^## Children/,$p' "$dir/STATUS.md"; else printf '_Run `ledger.sh status %s` to generate it._\n' "$slug"; fi
  } >"$tmp" && mv "$tmp" "$out" || { rm -f "$tmp"; echo "could not write $out" >&2; return 1; }
  echo "$out"
}

ledger_publish() {
  local slug="${1:-}" dir id
  ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; echo "$LEDGER_PUBLISH_USAGE" >&2; return 2; }
  shift
  dir="$(ledger_root)/$slug"
  [ -f "$dir/LEDGER.md" ] || { echo "no ledger named $slug under $(ledger_root)" >&2; return 1; }
  case "${1:-}" in
    "") ledger_require_lead "$dir" || return $?; ledger_publish_disk "$dir" "$slug" ;;
    --pending) ledger_pending "$dir" ;;
    --stale) ledger_stale "$dir" ;;
    --url) if [ -s "$dir/publish" ]; then cat "$dir/publish"; else echo "$slug has no published page yet" >&2; return 1; fi ;;
    --set-url)
      if [[ "${2:-}" != https://* ]] || ledger_has_ctl "$2"; then echo "--set-url takes one https URL" >&2; return 2; fi
      ledger_require_lead "$dir" || return $?
      printf '%s\n' "$2" >"$dir/publish"; echo "$2" ;;
    --mark|--mark-superseded)
      local suffix=""; [ "$1" = "--mark-superseded" ] && suffix=" superseded"
      shift; [ $# -gt 0 ] || { echo "--mark takes D-numbers" >&2; return 2; }
      for id in "$@"; do
        [[ "$id" =~ ^D[0-9]+$ ]] && ledger_has_decision "$dir" "$id" || { echo "$id is not in $slug's decisions" >&2; return 2; }
      done
      ledger_require_lead "$dir" || return $?
      ledger_lock "$dir/.published.lock" || return 1
      for id in "$@"; do
        grep -qxF "$id$suffix" "$dir/published" 2>/dev/null || echo "$id$suffix" >>"$dir/published" || { ledger_unlock "$dir/.published.lock"; echo "could not write $dir/published" >&2; return 1; }
      done
      ledger_unlock "$dir/.published.lock"
      echo "marked $# published" ;;
    *) echo "$LEDGER_PUBLISH_USAGE" >&2; return 2 ;;
  esac
}

# --- CLI ---

ledger_cli() {
  local cmd="${1:-}" root slug dir sid host
  root="$(ledger_root)"
  sid="${CLAUDE_CODE_SESSION_ID:-}"
  host="${CLAUDE_CODE_HOST_SESSION_ID:-}"
  shift || true
  case "$cmd" in
    init)
      slug="${1:-}"; shift || true
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; echo "usage: ledger.sh init <slug> <title>" >&2; return 2; }
      dir="$root/$slug"
      mkdir -p "$dir" || return 1
      if [ ! -f "$dir/LEDGER.md" ]; then
        local title
        title=$(printf '%s' "${*:-$slug}" | sed 's/[\/&]/\\&/g')
        sed -e "s/{{TITLE}}/$title/" -e "s/{{DATE}}/$(date +%F)/" \
          "$(dirname "${BASH_SOURCE[0]}")/../references/ledger-template.md" >"$dir/LEDGER.md"
      fi
      [ -f "$dir/children.tsv" ] || printf '%s\n' "$LEDGER_CHILD_COLUMNS" >"$dir/children.tsv"
      touch "$dir/decisions.jsonl" "$dir/leads"
      [ -f "$dir/DECISIONS.md" ] || ledger_render_decisions "$dir"
      [ -f "$dir/MEMORY.md" ] || ledger_memory_index "$dir" >/dev/null
      echo "$dir"
      ;;
    join)
      local force=0 a args=() parent="" want_parent=0
      for a in "$@"; do
        if [ "$want_parent" = 1 ]; then parent="$a"; want_parent=0
        elif [ "$a" = "--force" ]; then force=1
        elif [ "$a" = "--parent" ]; then want_parent=1
        else args+=("$a"); fi
      done
      [ "$want_parent" = 0 ] || { echo "--parent takes the parent lead's session id" >&2; return 2; }
      [ -z "$parent" ] || [[ "$parent" =~ ^[A-Za-z0-9-]+$ ]] || { echo "--parent takes the parent lead's session id" >&2; return 2; }
      set -- "${args[@]+"${args[@]}"}"
      slug="${1:-}"; local role="${2:-lead}"; shift 2 2>/dev/null || shift || true
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      dir="$root/$slug"
      [ -d "$dir" ] || { echo "no ledger named $slug under $root; run init first" >&2; return 1; }
      [ -n "$sid" ] || { echo "CLAUDE_CODE_SESSION_ID is not set; run this from inside a Claude Code session" >&2; return 1; }
      if [ "$role" != "child" ] && [ "$force" -eq 0 ] && [ -f "$dir/children.tsv" ] && awk -F'\t' -v s="$sid" -v h="$host" '!/^#/ && ($1 == s || (h != "" && $1 == h)) { f = 1 } END { exit !f }' "$dir/children.tsv"; then
        echo "refused: this session is a child of $slug in children.tsv, and a child that joins as a lead would write decisions and be stopped by the guard. Pass --force to join anyway." >&2; return 1
      fi
      if [ "$role" = "child" ]; then
        # A child is a children.tsv row keyed by its desktop id (the CLI id without one), never a leads row.
        [ -z "$(ledger_slug_for_session "$sid")" ] || { echo "this session leads a ledger; run leave first" >&2; return 1; }
        ( ledger_child_upsert "$slug" "${host:-$sid}" "" "" "" "" "" running ) || return $?
        ledger_child_alias "$dir" "${host:-$sid}" "$sid"
        echo "joined ${host:-$sid} to $slug as child"
        return 0
      fi
      local current
      current=$(ledger_slug_for_session "$sid")
      if [ -n "$current" ] && [ "$current" != "$slug" ]; then
        echo "this session already leads $current; run leave first" >&2; return 1
      fi
      # leads columns: session id, desktop id, role, name, parent lead's session id (a sub-lead).
      if [ "$current" != "$slug" ]; then
        printf '%s\t%s\t%s\t%s\t%s\n' "$sid" "${host:--}" "$role" "${*:-}" "${parent:--}" >>"$dir/leads"
      elif [ -n "$host" ] || [ -n "$parent" ]; then
        awk -F'\t' -v OFS='\t' -v s="$sid" -v h="$host" -v p="$parent" '$1 == s { if (h != "") $2 = h; if (p != "") { while (NF < 4) $(NF + 1) = ""; $5 = p } } 1' "$dir/leads" >"$dir/leads.tmp" && mv "$dir/leads.tmp" "$dir/leads"
      fi
      # The lead-purity guard enforces only while this marker exists.
      [ "$role" = "lead" ] && touch "$dir/purity-guard"
      echo "joined $sid (${host:-no desktop id}) to $slug as $role"
      ;;
    leave)
      if ! slug=$(ledger_slug_for_session "$sid"); then
        local cdir
        for cdir in "$root"/*/; do
          [ -f "${cdir}children.tsv" ] || continue
          if awk -F'\t' -v s="$sid" -v h="$host" '!/^#/ && ($1 == s || (h != "" && $1 == h)) { f = 1 } END { exit !f }' "${cdir}children.tsv"; then
            slug=$(basename "$cdir")
            ledger_lock "${cdir}.children.lock" || return 1
            awk -F'\t' -v s="$sid" -v h="$host" '/^#/ || !($1 == s || (h != "" && $1 == h))' "${cdir}children.tsv" >"${cdir}children.tsv.tmp" && mv "${cdir}children.tsv.tmp" "${cdir}children.tsv"
            ledger_unlock "${cdir}.children.lock"
            echo "left $slug as a child"
            return 0
          fi
        done
        echo "this session is not bound to a ledger"; return 0
      fi
      awk -v s="$sid" '$1 != s' "$root/$slug/leads" >"$root/$slug/leads.tmp" && mv "$root/$slug/leads.tmp" "$root/$slug/leads"
      awk -F'\t' '$3 == "lead" { f = 1 } END { exit !f }' "$root/$slug/leads" || rm -f "$root/$slug/purity-guard"
      echo "left $slug"
      ;;
    delegate)
      # Any session may record a child it started (the human or a lead); `child` stays lead-only.
      slug="${1:-}"
      ledger_valid_slug "$slug" && [ -n "${2:-}" ] || { echo "usage: ledger.sh delegate <slug> <child session> [repo] [ticket] [branch] [model] [title]" >&2; return 2; }
      [ -d "$root/$slug" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      ( ledger_child_upsert "$slug" "$2" "${3:-}" "${4:-}" "${5:-}" "" "${6:-}" "" "${7:-}" ) || return $?
      [ "$2" != "${CLAUDE_CODE_HOST_SESSION_ID:-}" ] || ledger_child_alias "$root/$slug" "$2" "$sid"
      echo "recorded $2 in $slug/children.tsv"
      ;;
    which)
      ledger_slug_for_session "$sid" || true
      ;;
    publish) ( ledger_publish "$@" ) ;;
    decide) ( ledger_decide "$@" ) ;;
    ratify) ( ledger_ratify "$@" ) ;;
    decisions)
      local mode=current a
      slug=""
      for a in "$@"; do
        case "$a" in --current) mode=current ;; --unratified) mode=unratified ;; --all) mode=all ;;
          --*) echo "usage: ledger.sh decisions [slug] [--current|--unratified|--all]" >&2; return 2 ;; *) slug="$a" ;; esac
      done
      [ -n "$slug" ] || slug=$(ledger_slug_for_session "$sid") || { echo "no ledger given and this session is not bound" >&2; return 1; }
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      ledger_decisions "$root/$slug" "$mode"
      ;;
    child)
      local sub="${1:-}"; slug="${2:-}"
      local usage='usage: ledger.sh child add <slug> <session> [repo] [ticket] [branch] [pr] [model] [title] | child done <slug> <session> | child state <slug> <session> running|waiting|review|done'
      ledger_valid_slug "$slug" && [ -n "${3:-}" ] || { echo "$usage" >&2; return 2; }
      dir="$root/$slug"
      [ -d "$dir" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      # A child may set the state of its own row, so pure status lands in the pane, not in a message to the lead.
      local own=""
      if [ "$sub" = state ] && [ -n "${CLAUDE_CODE_HOST_SESSION_ID:-}" ] && [ "${3#local_}" = "${CLAUDE_CODE_HOST_SESSION_ID#local_}" ]; then
        own=$(awk -F'\t' -v s="${3#local_}" '!/^#/ { k = $1; sub(/^local_/, "", k); if (k == s) { print $1; exit } }' "$dir/children.tsv" 2>/dev/null)
      fi
      if [ -n "$own" ]; then
        set -- "$1" "$2" "$own" "${@:4}"
        ledger_child_alias "$dir" "$own" "$sid"
      else ledger_require_lead "$dir" || return $?
      fi
      case "$sub" in
        add) ( ledger_child_upsert "$slug" "$3" "${4:-}" "${5:-}" "${6:-}" "${7:-}" "${8:-}" "" "${9:-}" ) ;;
        done) ( ledger_child_upsert "$slug" "$3" "" "" "" "" "" "done" ) ;;
        state)
          case "${4:-}" in running|waiting|review|done) ;; *) echo "$usage" >&2; return 2 ;; esac
          ( ledger_child_upsert "$slug" "$3" "" "" "" "" "" "$4" ) ;;
        *) echo "$usage" >&2; return 2 ;;
      esac
      ;;
    archived)
      slug="${1:-}"; shift || true
      ledger_valid_slug "$slug" && [ $# -gt 0 ] || { echo "usage: ledger.sh archived <slug> <child session id>..." >&2; return 2; }
      dir="$root/$slug"
      [ -d "$dir" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      ledger_require_lead "$dir" || return $?
      ledger_archived "$slug" "$@"
      ;;
    status)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      [ -n "$slug" ] || { echo "no ledger given and this session is not bound" >&2; return 1; }
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      ledger_status "$slug"
      ;;
    relay-report)
      [ "${1:-}" = --cases ] && set -- "$(ledger_slug_for_session "$sid")" --cases
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      ledger_relay_report "$slug" "${2:-}"
      ;;
    doctor)
      ledger_doctor_deps; echo
      if [ -n "${1:-}" ]; then
        ledger_valid_slug "$1" || { ledger_slug_error "$1"; return 2; }
        ledger_doctor "$1"
      else
        local d any=0
        for d in "$root"/*/; do
          [ -f "$d/LEDGER.md" ] && ledger_valid_slug "$(basename "$d")" || continue
          any=1; ledger_doctor "$(basename "$d")"
        done
        [ "$any" = 1 ] || echo "no ledgers under $root"
      fi
      ;;
    context)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      [ -n "$slug" ] || { echo "no ledger given and this session is not bound" >&2; return 1; }
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      ledger_context "$slug"; echo
      ;;
    memory)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      [ -d "$root/$slug" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      # Re-render DECISIONS.md too, so a file written by an older version takes the current layout.
      [ -f "$root/$slug/decisions.jsonl" ] && ledger_render_decisions "$root/$slug"
      ledger_label_questions "$root/$slug"
      ledger_memory_index "$root/$slug"
      ;;
    path)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      printf '%s/%s\n' "$root" "$slug"
      ;;
    config)
      # Written by write-config.sh at session start from the plugin's options.
      [ -f "$root/config" ] || { echo "no $root/config yet; it is written at the next session start" >&2; return 1; }
      if [ -n "${1:-}" ]; then ledger_config_value "$1"; else cat "$root/config"; fi
      ;;
    list)
      for f in "$root"/*/leads; do [ -f "$f" ] && printf '%s\t%s lead(s)\n' "$(basename "$(dirname "$f")")" "$(grep -c . "$f")"; done
      ;;
    *)
      echo "usage: ledger.sh init|join|leave|delegate|which|decide|ratify|decisions|child|archived|publish|status|relay-report|doctor|context|memory|path|config|list" >&2
      return 2
      ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -uo pipefail
  ledger_cli "$@"
fi
