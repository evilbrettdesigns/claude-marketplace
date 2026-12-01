#!/usr/bin/env bash
# Project ledger: a durable, cumulative record a long-lived lead session re-reads after every compaction.
# Sourced by the hooks; run directly as the CLI behind the project skills.

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

ledger_root() { printf '%s' "${PROJECT_LEDGER_ROOT:-$HOME/.claude/ledgers}"; }

# True inside a Claude Project, whose coordinator, threads and project memory already do what this plugin does.
# Claude Code marks a project session with CLAUDE_CODE_PROJECTS_SESSION=1. It is not documented, so
# PROJECT_LEAD_IN_PROJECTS=1 keeps the plugin on regardless, and =0 turns it off anywhere.
ledger_deferred() {
  case "${PROJECT_LEAD_IN_PROJECTS:-}" in 1) return 1 ;; 0) return 0 ;; esac
  [ "${CLAUDE_CODE_PROJECTS_SESSION:-}" = 1 ]
}
LEDGER_DEFERRED_MSG="This session runs inside a Claude Project. The project's coordinator, threads and project memory coordinate the work there, so project-lead stays off; use the project's own tools. (PROJECT_LEAD_IN_PROJECTS=1 overrides.)"

# Slugs become path segments under the root, so only kebab-case names are accepted.
ledger_valid_slug() { [[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]{1,48}$ ]]; }

ledger_slug_error() { echo "invalid ledger slug '${1:-}': use kebab-case, 2-49 chars" >&2; return 2; }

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

# --- decisions ---
# A ledger's decisions live in the decisions plugin's log of the same slug. This plugin binds its leads to that
# log and keeps its writers file, so only leads record and ratify.

ledger_decisions_root() { printf '%s' "${DECISIONS_ROOT:-$HOME/.claude/decisions}"; }

# The decisions CLI, at the path the decisions plugin writes at every session start.
ledger_decisions_cli() {
  local cli
  cli=$(cat "$(ledger_decisions_root)/cli" 2>/dev/null)
  [ -n "$cli" ] && [ -f "$cli" ] && { printf '%s' "$cli"; return 0; }
  echo "the decisions plugin is missing or has not started yet: install decisions@gtibrett, then start a new session" >&2
  return 1
}

ledger_decisions() { local cli; cli=$(ledger_decisions_cli) || return 1; bash "$cli" "$@"; }

ledger_title() { sed -n '1s/^# Ledger: //p' "$1/LEDGER.md" 2>/dev/null | grep . || basename "$1"; }

# Binds a lead to the ledger's decision log and lets it write there.
ledger_decisions_grant() { # <slug> <session id>
  [ -n "$2" ] || return 0
  ledger_decisions use "$1" "$2" >/dev/null && ledger_decisions writer add "$1" "$2"
}

# Moves a 2.x ledger's decisions into the decision log of the same slug, once, and grants its leads.
# A log that already holds decisions is never merged into; the old files stay for the user to reconcile.
# The copy runs under the log's own .lock, the one the decisions CLI records under, so a record that
# lands between the check and the copy is never overwritten.
ledger_migrate_decisions() { # <dir>
  local dir="$1" slug ddir f sid
  [ -f "$dir/decisions.jsonl" ] || return 0
  slug=$(basename "$dir"); ddir="$(ledger_decisions_root)/$slug"
  ledger_decisions init "$slug" "$(ledger_title "$dir")" >/dev/null || return 1
  ledger_lock "$ddir/.lock" || return 1
  if [ ! -f "$dir/decisions.jsonl" ]; then ledger_unlock "$ddir/.lock"; return 0; fi
  if [ -s "$dir/decisions.jsonl" ] && [ -s "$ddir/decisions.jsonl" ]; then
    ledger_unlock "$ddir/.lock"
    echo "the ledger's 2.x decisions in $dir/decisions.jsonl were not moved: the decision log $ddir already has decisions" >&2; return 1
  fi
  if [ -s "$dir/decisions.jsonl" ]; then
    for f in decisions.jsonl published publish; do [ -f "$dir/$f" ] && cp "$dir/$f" "$ddir/$f"; done
  fi
  for f in decisions.jsonl published publish DECISIONS.md STATUS.md PUBLISHED.md; do
    [ -f "$dir/$f" ] && mv "$dir/$f" "$dir/.pre-split.$f"
  done
  ledger_unlock "$ddir/.lock"
  ledger_decisions render "$slug" >/dev/null
  awk -F'\t' '$3 == "lead" { print $1 }' "$dir/leads" 2>/dev/null | while read -r sid; do ledger_decisions_grant "$slug" "$sid"; done
}

# --- injection ---

# Text for the summarizer: settled facts live on disk, so the summary only carries the live thread.
ledger_compact_instructions() {
  cat <<EOF
This session is a lead for the project ledger at $(ledger_root)/$1. LEDGER.md there, and the decision log of the
same name, hold the project's state and settled decisions, and they are re-injected after this compaction. Do not spend
the summary restating them. Preserve only the live thread: work in flight and who is doing it,
uncommitted or unpushed state, questions waiting on the user or on child sessions, anything decided in
this stretch that is not yet recorded (quote it exactly), and the next action.
EOF
}

# --- project memory ---
# The ledger is the project's memory, laid out like Claude's own: MEMORY.md indexes one file per subject.
# LEDGER.md (state) and the decision log's DECISIONS.md (decision) are fixed entries; memory/*.md carry frontmatter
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
  out="# Project memory: $slug

Generated by \`ledger.sh memory\`; never edit it. One line per file, paths relative to $dir. Read a file when it bears on the work.

- [LEDGER.md](LEDGER.md) (state): living state: goal, workstreams, open questions, relay gaps
- [DECISIONS.md]($(ledger_decisions_root)/$slug/DECISIONS.md) (decision): the decision log, kept by the decisions plugin"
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

# LEDGER.md's share of the injection, then the memory files' (index, requirements, gotchas).
ledger_share() { printf '%s' "$(( $(ledger_inject_max) * ${PROJECT_LEDGER_SHARE_PCT:-40} / 100 ))"; }
ledger_memory_share() { printf '%s' "$(( $(ledger_inject_max) * ${PROJECT_LEDGER_MEMORY_PCT:-25} / 100 ))"; }

# additionalContext for SessionStart(compact). Capped; the files themselves stay authoritative.
ledger_context() {
  local slug="$1" dir max share ledger head body cut memory mshare f
  ledger_valid_slug "$slug" || return 1
  dir="$(ledger_root)/$slug"
  max=$(ledger_inject_max); share=$(ledger_share); mshare=$(ledger_memory_share)
  # A 2.x ledger's decisions move to the decision log on the first lead start after the split.
  local migrate
  migrate=$(ledger_migrate_decisions "$dir" 2>&1 >/dev/null) || true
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
  head="You are a lead session for the project ledger \`$slug\` at \`$dir\`. It is the project's memory and the source of truth for requirements, gotchas and state; trust it over your own summary. Its settled decisions are the decision log \`$slug\` (the decisions plugin injects the newest at every start): record a new one the turn it is settled with /decisions:record, and check \`decisions.sh list $slug\` before answering about one."
  # A failed move leaves the 2.x decisions where they were: the log is not the whole record until the user reconciles.
  [ -z "$migrate" ] || head="$head

Warning: $migrate. Until they are reconciled, the decision log \`$slug\` is not the complete record: read $dir/decisions.jsonl too, tell the user at your first reply, and ask how to reconcile the two."
  if [ "${#ledger}" -gt "$share" ]; then
    ledger="${ledger:0:share}
[… LEDGER.md is over its $share-character share; Read $dir/LEDGER.md for the rest.]"
  fi
  body="$head

--- MEMORY.md ---
$memory

--- LEDGER.md ---
$ledger"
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

# --- relay log ---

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


# --- CLI ---

ledger_cli() {
  local cmd="${1:-}" root slug dir sid host
  root="$(ledger_root)"
  sid="${CLAUDE_CODE_SESSION_ID:-}"
  host="${CLAUDE_CODE_HOST_SESSION_ID:-}"
  shift || true
  # Commands that make a session lead or delegate are refused in a project; reads and leave still work.
  case "$cmd" in init | own | delegate | child) ledger_deferred && { echo "$LEDGER_DEFERRED_MSG" >&2; return 4; } ;; esac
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
      touch "$dir/leads"
      # The ledger's decisions go in the decision log of the same slug, which this session is bound to.
      ledger_decisions init "$slug" "$(ledger_title "$dir")" >/dev/null || return 1
      [ -f "$dir/MEMORY.md" ] || ledger_memory_index "$dir" >/dev/null
      echo "$dir"
      ;;
    own)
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
        echo "refused: this session is a child of $slug in children.tsv, and a child that becomes a lead would write decisions and be stopped by the guard. Pass --force to make it a lead anyway." >&2; return 1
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
      if [ "$role" = "lead" ]; then
        touch "$dir/purity-guard"
        ledger_decisions_grant "$slug" "$sid" || echo "warning: $sid cannot record decisions until the decisions plugin is installed" >&2
      fi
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
      ledger_decisions writer remove "$slug" "$sid" >/dev/null 2>&1
      ledger_decisions unbind "$slug" "$sid" >/dev/null 2>&1
      if ! awk -F'\t' '$3 == "lead" { f = 1 } END { exit !f }' "$root/$slug/leads"; then
        rm -f "$root/$slug/purity-guard"
        # With no lead left, the decision log takes records from any session again.
        rm -f "$(ledger_decisions_root)/$slug/writers"
      fi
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
    decisions)
      # The decision log behind this ledger, through the decisions plugin's CLI: `decisions list|record|ratify ...`.
      ledger_decisions "$@"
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
    relay-report)
      [ "${1:-}" = --cases ] && set -- "$(ledger_slug_for_session "$sid")" --cases
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      ledger_relay_report "$slug" "${2:-}"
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
      ledger_label_questions "$root/$slug"
      ledger_memory_index "$root/$slug"
      ;;
    path)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      printf '%s/%s\n' "$root" "$slug"
      ;;
    list)
      for f in "$root"/*/leads; do [ -f "$f" ] && printf '%s\t%s lead(s)\n' "$(basename "$(dirname "$f")")" "$(grep -c . "$f")"; done
      ;;
    *)
      echo "usage: ledger.sh init|own|leave|delegate|which|decisions|child|archived|relay-report|context|memory|path|list" >&2
      return 2
      ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -uo pipefail
  ledger_cli "$@"
fi
