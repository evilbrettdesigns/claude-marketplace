#!/usr/bin/env bash
# Project ledger: a durable, cumulative record a long-lived lead session re-reads after every compaction.
# Sourced by the compaction hooks; run directly as the CLI behind the project skill.

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

ledger_root() { printf '%s' "${PROJECT_LEDGER_ROOT:-$HOME/.claude/ledgers}"; }

# Slugs become path segments under the root, so only kebab-case names are accepted.
ledger_valid_slug() { [[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]{1,48}$ ]]; }

ledger_slug_error() { echo "invalid ledger slug '${1:-}': use kebab-case, 2-49 chars" >&2; return 2; }

LEDGER_DECIDE_USAGE='usage: ledger.sh decide <slug> --by <name|lead> [--consulted "<name> <link>"] [--kind product|architecture|process] [--supersedes D<n>] [--from <child session id>] "<decision>" "<why>"'
LEDGER_CHILD_COLUMNS='# session	repo	ticket	branch	pr	model	state'

# Prints the slug of the ledger this session leads, or nothing.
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

ledger_next_id() {
  local n
  n=$(grep -oE '^- \*\*D[0-9]+\*\*' "$1" 2>/dev/null | tr -dc '0-9\n' | sort -n | tail -1)
  printf 'D%s' "$(( ${n:-0} + 1 ))"
}

ledger_has_decision() { grep -qE "^- \\*\\*$2\\*\\* " "$1" 2>/dev/null; }

# Structured fields sit after the last " Accountable: ", so a Why quoting "Supersedes D3" never drops D3.
ledger_decisions() {
  local file="$1" mode="${2:-current}"
  [ -f "$file" ] || return 0
  awk -v mode="$mode" '
    function num(d) { return substr(d, 2) + 0 }
    function row_id(s) { match(s, /\*\*D[0-9]+\*\*/); return substr(s, RSTART + 2, RLENGTH - 4) }
    function tail_of(s,   i, last) {
      last = 0
      while ((i = index(substr(s, last + 1), " Accountable: ")) > 0) last += i
      return last ? substr(s, last + 1) : s
    }
    function accountable(s,   t) {
      t = tail_of(s)
      if (!match(t, /^ ?Accountable: /)) return ""
      t = substr(t, RLENGTH + 1)
      match(t, /^[^.]*/)
      return substr(t, 1, RLENGTH)
    }
    FNR == NR {
      if ($0 ~ /^- \*\*D[0-9]+\*\* /) {
        id = row_id($0); t = tail_of($0)
        # Rows without Accountable predate the structured tail; only a trailing Supersedes counts there.
        re = (t == $0) ? "Supersedes D[0-9]+(( *, *| and | *; *)D[0-9]+)*\\.? *$" : "Supersedes D[0-9]+(( *, *| and | *; *)D[0-9]+)*"
        if (match(t, re)) {
          s = substr(t, RSTART + 11, RLENGTH - 11)
          while (match(s, /D[0-9]+/)) {
            d = substr(s, RSTART, RLENGTH)
            if (num(id) > num(d)) dead[d] = id
            s = substr(s, RSTART + RLENGTH)
          }
        }
      } else if ($0 ~ /^- Ratified · /) {
        n = split($0, f, " · ")
        if (n >= 4) { by = f[4]; sub(/^Accountable: /, "", by); sub(/\.$/, "", by); ratified[f[3]] = by " on " f[2] }
      }
      next
    }
    /^- \*\*D[0-9]+\*\* / {
      id = row_id($0)
      if (mode == "all") { print; next }
      if (id in dead) next
      unrat = (accountable($0) ~ /^lead([ (,]|$)/) && !(id in ratified)
      if (mode == "unratified") { if (unrat) print; next }
      print $0 ((id in ratified) ? " Ratified by " ratified[id] "." : "")
    }
  ' "$file" "$file"
}

# Appends handoff sections 2 and 6 to INBOX.md, minus lines citing a recorded D-number.
ledger_inbox_from_handoff() {
  local slug="$1" handoff="$2" dir body ids
  ledger_valid_slug "$slug" || return 0
  dir="$(ledger_root)/$slug"
  [ -f "$handoff" ] && [ -d "$dir" ] || return 0
  ids=$(grep -oE '^- \*\*D[0-9]+\*\*' "$dir/DECISIONS.md" 2>/dev/null | tr -dc 'D0-9\n' | tr '\n' ' ')
  body=$(awk '/^## 2\. /{p=1} /^## 3\. /{p=0} /^## 6\. /{p=1} /^## 7\. /{p=0} p' "$handoff" | sed 's/^## /### /' |
    awk -v ids="$ids" '
      BEGIN { n = split(ids, a, " "); for (i = 1; i <= n; i++) known[a[i]] = 1 }
      /^#/ { print; next }
      {
        s = $0; cites = 0
        while (match(s, /D[0-9]+/)) {
          d = substr(s, RSTART, RLENGTH)
          before = RSTART > 1 ? substr(s, RSTART - 1, 1) : ""
          after = substr(s, RSTART + RLENGTH, 1)
          if (before !~ /[A-Za-z0-9_-]/ && after !~ /[A-Za-z_]/ && (d in known)) cites = 1
          s = substr(s, RSTART + RLENGTH)
        }
        if (!cites) print
      }')
  # Headings and _none_ alone are not a capture; appending them would flag a false unreconciled inbox.
  grep -vE '^###? |^_none_$|^[[:space:]]*$' <<<"$body" | grep -q . || return 0
  printf '\n## Captured at compaction %s\n\n%s\n' "$(date '+%F %H:%M')" "$body" >>"$dir/INBOX.md"
}

# Text for the summarizer: settled facts live on disk, so the summary only carries the live thread.
ledger_compact_instructions() {
  local dir
  dir="$(ledger_root)/$1"
  cat <<EOF
This session is the lead for the project ledger at $dir. LEDGER.md and DECISIONS.md there hold the
project's settled decisions and state, and they are re-injected after this compaction. Do not spend
the summary restating them. Preserve only the live thread: work in flight and who is doing it,
uncommitted or unpushed state, questions waiting on the user or on child sessions, anything decided in
this stretch that is not yet in DECISIONS.md (quote it exactly), and the next action.
EOF
}

ledger_inject_max() { printf '%s' "${PROJECT_LEDGER_INJECT_MAX:-9000}"; }

# LEDGER.md's fixed share of the injection; current decisions get the rest.
ledger_share() {
  local max pct
  max=$(ledger_inject_max)
  pct="${PROJECT_LEDGER_SHARE_PCT:-50}"
  printf '%s' "$(( max * pct / 100 ))"
}

# additionalContext for SessionStart(compact). Capped; the files themselves stay authoritative.
ledger_context() {
  local slug="$1" dir max share ledger decisions inbox_note="" cli head fixed budget total kept body
  ledger_valid_slug "$slug" || return 1
  dir="$(ledger_root)/$slug"
  max=$(ledger_inject_max)
  share=$(ledger_share)
  ledger=$(cat "$dir/LEDGER.md" 2>/dev/null)
  [ -s "$dir/INBOX.md" ] && grep -q '[^[:space:]]' "$dir/INBOX.md" &&
    inbox_note=" INBOX.md has unreconciled captures: run \`/project:sync\` before other work."
  cli="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ledger.sh"
  head="You are a lead session for the project ledger \`$slug\` at \`$dir\`. It is the source of truth for settled decisions and project state; trust it over your own summary. Before answering the user or a child session about a settled decision, run: bash \"$cli\" decisions $slug --current. Record each new settled decision the turn it is settled with: bash \"$cli\" decide $slug --by <name|lead> [--consulted \"<name> <link>\"] [--kind product|architecture|process] [--supersedes D<n>] [--from <child session id>] \"<decision>\" \"<why>\". When the user confirms a lead decision: bash \"$cli\" ratify $slug D<n> --by <name>.$inbox_note"
  if [ "${#ledger}" -gt "$share" ]; then
    ledger="${ledger:0:share}
[… LEDGER.md is over its $share-character share; Read $dir/LEDGER.md for the rest.]"
  fi
  decisions=$(ledger_decisions "$dir/DECISIONS.md" current | cut -c1-240)
  total=$(grep -c . <<<"$decisions")
  fixed="$head

--- LEDGER.md ---
$ledger

--- Latest NNN of NNN current decisions (superseded rows hidden; full text in DECISIONS.md) ---
"
  budget=$(( max - ${#fixed} ))
  # Newest first until the budget runs out, then printed oldest to newest.
  decisions=$(awk -v b="$budget" '{ l[NR] = $0 } END {
      used = 0; start = NR + 1
      for (i = NR; i >= 1; i--) { if (used + length(l[i]) + 1 > b) break; used += length(l[i]) + 1; start = i }
      for (i = start; i <= NR; i++) print l[i] }' <<<"$decisions")
  kept=$(grep -c . <<<"$decisions")
  body="$head

--- LEDGER.md ---
$ledger

--- Latest $kept of $total current decisions (superseded rows hidden; full text in DECISIONS.md) ---
$decisions"
  # Backstop for multibyte miscounts between awk and bash.
  if [ "${#body}" -gt "$max" ]; then
    body="${body:0:max}

[… truncated: Read $dir/LEDGER.md and $dir/DECISIONS.md for the rest.]"
  fi
  printf '%s' "$body"
}

ledger_rules_max() { printf '%s' "${PROJECT_LEDGER_RULES_MAX:-3000}"; }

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
  if [ "${#rules}" -gt "$max" ]; then
    rules="${rules:0:max}
[… rules over their $max-character cap; Read hooks/lead-rules.md in the project plugin.]"
  fi
  printf '%s' "$rules"
}

ledger_has_ctl() { [[ "$1" == *$'\n'* || "$1" == *$'\t'* || "$1" == *$'\r'* ]]; }

ledger_trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }

# Lowercased letters and digits only, minus filler, so "Alex decided." reduces to "alex".
ledger_norm() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' ' ' |
    awk '{ for (i = 1; i <= NF; i++) if ($i !~ /^(per|by|decided|decision|said|says|so|asked|approved|confirmed|call|choice|wants|because|the|a|s)$/) o = o $i } END { print o }'
}

ledger_decide() {
  local slug="" by="" kind="" sup="" from="" consulted="" decision="" why="" npos=0 c name link
  while [ $# -gt 0 ]; do
    case "$1" in
      --by|--kind|--supersedes|--from|--consulted)
        [ $# -ge 2 ] || { echo "$1 needs a value" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
        case "$1" in
          --by) by="$2" ;; --kind) kind="$2" ;; --supersedes) sup="$2" ;; --from) from="$2" ;;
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
  [ -f "$dir/DECISIONS.md" ] || { echo "no ledger named $slug under $(ledger_root); run init first" >&2; return 1; }
  decision=$(ledger_trim "$decision"); why=$(ledger_trim "$why"); by=$(ledger_trim "$by")
  [ -n "$by" ] || { echo "--by is required: who is Accountable (a name, or lead for an unratified lead call)" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
  [ -n "$decision" ] || { echo "the decision is empty" >&2; echo "$LEDGER_DECIDE_USAGE" >&2; return 2; }
  [ -n "$why" ] || { echo "the why is empty: say what made this the right call" >&2; return 2; }
  local nwhy; nwhy=$(ledger_norm "$why")
  if [ -z "$nwhy" ] || [ "$nwhy" = "$(ledger_norm "$by")" ]; then
    echo "the why only repeats who decided; say what made this the right call" >&2; return 2
  fi
  for c in "$by" "$kind" "$sup" "$from" "$consulted" "$decision" "$why"; do
    ledger_has_ctl "$c" && { echo "decision fields must be one line (no newlines or tabs)" >&2; return 2; }
  done
  [[ "$decision$why$consulted" == *"Accountable:"* || "$decision$why$consulted" =~ Supersedes\ D[0-9] ]] &&
    { echo "the text must not contain 'Accountable:' or 'Supersedes D<n>'; use --supersedes" >&2; return 2; }
  [[ "$by" == *.* ]] && { echo "--by must not contain a period" >&2; return 2; }
  case "$kind" in ""|product|architecture|process) ;; *) echo "--kind must be product, architecture or process" >&2; return 2 ;; esac
  if [ -n "$sup" ]; then
    [[ "$sup" =~ ^D[0-9]+$ ]] || { echo "--supersedes takes one D-number, e.g. D7" >&2; return 2; }
    ledger_has_decision "$dir/DECISIONS.md" "$sup" || { echo "$sup is not in $dir/DECISIONS.md" >&2; return 2; }
  fi
  if [ -n "$from" ] && ! [[ "$from" =~ ^[A-Za-z0-9_.:-]+$ ]]; then
    echo "--from takes a session id, e.g. local_1234…" >&2; return 2
  fi
  ledger_require_lead "$dir" || return $?
  local acct="$by" id line
  [ "$by" = "lead" ] && acct="lead (unratified)"
  [[ "$decision" =~ [.!?]$ ]] || decision="$decision."
  [[ "$why" =~ [.!?]$ ]] || why="$why."
  ledger_lock "$dir/.decide.lock" || return 1
  id=$(ledger_next_id "$dir/DECISIONS.md")
  line="- **$id** · $(date +%F) · ${kind:+$kind · }$decision Why: $why Accountable: $acct."
  [ -n "$consulted" ] && line="$line Consulted: $consulted."
  [ -n "$from" ] && line="$line Settled in: $from."
  [ -n "$sup" ] && line="$line Supersedes $sup."
  printf '%s\n' "$line" >>"$dir/DECISIONS.md"
  ledger_unlock "$dir/.decide.lock"
  ledger_refresh_publishing "$dir" "$slug" 2>/dev/null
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
  if ledger_has_ctl "$by" || [[ "$by" == *.* || "$by" == *" · "* ]]; then echo "--by must be a plain name" >&2; return 2; fi
  ledger_has_decision "$dir/DECISIONS.md" "$id" || { echo "$id is not in $dir/DECISIONS.md" >&2; return 2; }
  ledger_decisions "$dir/DECISIONS.md" unratified | grep -qE "^- \\*\\*$id\\*\\* " ||
    { echo "$id is not an unratified lead decision (already ratified, superseded, or not Accountable: lead)" >&2; return 2; }
  ledger_require_lead "$dir" || return $?
  ledger_lock "$dir/.decide.lock" || return 1
  if ! ledger_decisions "$dir/DECISIONS.md" unratified | grep -qE "^- \\*\\*$id\\*\\* "; then
    ledger_unlock "$dir/.decide.lock"; echo "$id was ratified meanwhile" >&2; return 2
  fi
  printf -- '- Ratified · %s · %s · Accountable: %s.\n' "$(date +%F)" "$id" "$by" >>"$dir/DECISIONS.md"
  ledger_unlock "$dir/.decide.lock"
  echo "ratified $id"
}

# Args: <slug> <session> [repo] [ticket] [branch] [pr] [model] [state]; empty or "-" keeps the old value.
ledger_child_upsert() {
  local slug="$1" sid="$2" dir tsv tmp f
  dir="$(ledger_root)/$slug"; tsv="$dir/children.tsv"
  [ -n "$sid" ] && [ -d "$dir" ] || return 1
  for f in "$@"; do ledger_has_ctl "$f" && { echo "children.tsv fields must be one line with no tabs" >&2; return 2; }; done
  ledger_lock "$dir/.children.lock" || return 1
  [ -s "$tsv" ] || printf '%s\n' "$LEDGER_CHILD_COLUMNS" >"$tsv"
  tmp="$tsv.tmp.$$"
  awk -F'\t' -v OFS='\t' -v s="$sid" -v r="${3:-}" -v t="${4:-}" -v b="${5:-}" -v p="${6:-}" -v m="${7:-}" -v st="${8:-}" '
    function pick(new, old) { return (new == "" || new == "-") ? old : new }
    $1 == s && !/^#/ { $2 = pick(r, $2); $3 = pick(t, $3); $4 = pick(b, $4); $5 = pick(p, $5); $6 = pick(m, $6); $7 = pick(st, $7); found = 1 }
    { print }
    END { if (!found) print s, pick(r, ""), pick(t, ""), pick(b, ""), pick(p, ""), pick(m, ""), pick(st, "running") }
  ' "$tsv" >"$tmp" && mv "$tmp" "$tsv"
  ledger_unlock "$dir/.children.lock"
}

# Writes STATUS.md from children.tsv and, for GitHub repositories when `gh` is installed, one
# `gh pr list` per repository. Other code hosts get empty PR columns and a note. Generated, never edited.
ledger_status() {
  local slug="$1" dir tsv out tmp repos r i=0 now warn="" note="" share len ctx have_gh=
  dir="$(ledger_root)/$slug"; tsv="$dir/children.tsv"; out="$dir/STATUS.md"
  [ -d "$dir" ] || { echo "no ledger named $slug under $(ledger_root)" >&2; return 1; }
  tmp=$(mktemp -d) || return 1
  : >"$tmp/index"
  now=$(date '+%F %H:%M')
  repos=$(awk -F'\t' '!/^#/ && $2 != "" && $2 != "-" { print $2 }' "$tsv" 2>/dev/null | sort -u)
  command -v gh >/dev/null 2>&1 && have_gh=1
  for r in $repos; do
    # owner/name is a GitHub repository; host/path is another code host the CLI cannot read.
    if [[ ! "$r" =~ ^[^/]+/[^/]+$ ]]; then
      note="$note- $r: PR state is not read for this code host; ask \`lead-runner\` to check it."$'\n'
      continue
    fi
    if [ -z "$have_gh" ]; then
      note="$note- $r: PR state needs \`gh\`, which is not installed."$'\n'
      continue
    fi
    i=$((i + 1))
    printf '%s\t%s\n' "$r" "$i" >>"$tmp/index"
    if ! gh pr list --repo "$r" --state all --limit 200 \
      --json number,headRefName,state,isDraft,url,reviewDecision,statusCheckRollup >"$tmp/$i.json" 2>"$tmp/$i.err"; then
      warn="$warn- \`gh pr list --repo $r\` failed: $(head -1 "$tmp/$i.err")"$'\n'
      echo '[]' >"$tmp/$i.json"
    fi
  done
  share=$(ledger_share); len=$(wc -m <"$dir/LEDGER.md" 2>/dev/null | tr -d ' ')
  [ "${len:-0}" -gt "$share" ] && warn="$warn- LEDGER.md is $len characters, over its $share-character injection share: trim it."$'\n'
  local rows="" merged="" sid repo ticket branch pr model state idx pr_line link state_pr
  if [ -f "$tsv" ]; then
    # Tab is IFS whitespace, so empty fields would collapse; a unit separator keeps them.
    while IFS=$'\x1f' read -r sid repo ticket branch pr model state; do
      case "$sid" in ''|'#'*) continue ;; esac
      pr_line=$'—\t—\t—\t—'
      idx=$(awk -F'\t' -v r="$repo" '$1 == r { print $2 }' "$tmp/index")
      if [ -n "$idx" ]; then
        pr_line=$(jq -r --arg b "$branch" --arg n "${pr#\#}" '
          def v: ((.conclusion // .state // "") | ascii_upcase);
          def checks: (.statusCheckRollup // []) as $c
            | if ($c | length) == 0 then "none"
              elif any($c[]; v | IN("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE")) then "failing"
              elif any($c[]; ((.status // "COMPLETED") | ascii_upcase) != "COMPLETED" or (v | IN("", "PENDING", "EXPECTED"))) then "pending"
              else "passing" end;
          [ .[] | select((($n | test("^[0-9]+$")) and (.number | tostring) == $n) or (($n | test("^[0-9]+$") | not) and $b != "" and .headRefName == $b)) ][0]
          | if . == null then "—\t—\t—\t—"
            else "[#\(.number)](\(.url))\t\(.state | ascii_downcase)\(if .isDraft then " (draft)" else "" end)\t\(checks)\t\(.reviewDecision // "" | if . == "" then "—" else ascii_downcase end)" end
        ' "$tmp/$idx.json" 2>/dev/null) || pr_line=""
        [ -n "$pr_line" ] || { pr_line=$'—\t—\t—\t—'; warn="$warn- could not read PRs for $repo with jq"$'\n'; }
      fi
      link=$(cut -f1 <<<"$pr_line"); state_pr=$(cut -f2 <<<"$pr_line")
      rows="$rows| \`$sid\` | ${ticket:-—} | ${model:-—} | ${branch:-—} | ${pr_line//$'\t'/ | } | ${state:-—} |"$'\n'
      [ "$state_pr" = "merged" ] && merged="$merged- \`$sid\` ${ticket:+($ticket) }$link"$'\n'
    done < <(tr '\t' '\037' <"$tsv")
  fi
  local unrat unpub="" target
  target=$(ledger_config_value publishTarget 2>/dev/null)
  if [ -n "$target" ] && [ "$target" != disk ]; then
    unpub=$(ledger_publish_line "$dir" "$slug" "$target")
  fi
  unrat=$(ledger_decisions "$dir/DECISIONS.md" unratified | cut -c1-200)
  ctx=$(awk -F'\t' '$3 == "lead" { print $1 }' "$dir/leads" 2>/dev/null | while read -r lsid; do
    [ -f "$dir/CONTEXT.$lsid" ] || continue
    awk -F'\t' -v s="${lsid:0:8}" 'NR == 1 && $1 ~ /^[0-9]+$/ { printf "- lead %s: %d tokens%s, measured %s\n", s, $1, ($2 != "" ? " (" $2 "% of window)" : ""), $3 }' "$dir/CONTEXT.$lsid"
  done)
  {
    # shellcheck disable=SC2016 # literal backticks
    printf '# Status: %s\n\nGenerated %s by `ledger.sh status`. Do not edit; run it again instead.\n\n## Children\n\n' "$slug" "$now"
    if [ -n "$rows" ]; then
      printf '| Session | Ticket | Model | Branch | PR | PR state | Checks | Review | Session state |\n|---|---|---|---|---|---|---|---|---|\n%s' "$rows"
    else
      printf '_none in children.tsv_\n'
    fi
    printf '\n## Lead context\n\n%s\n' "${ctx:-_not measured (needs the statusline mod)_}"
    printf "\n## Merged: archive on the user's yes\n\n%s\n" "${merged:-_none_$'\n'}"
    printf '## Unratified decisions\n\n%s\n' "${unrat:-_none_}"
    [ -n "$unpub" ] && printf '\n## Publishing\n\n%s\n' "$unpub"
    [ -n "$note" ] && printf '\n## Not checked\n\n%s' "$note"
    [ -n "$warn" ] && printf '\n## Warnings\n\n%s' "$warn"
  } >"$out"
  rm -rf "$tmp"
  [ -n "$warn" ] && printf '%s' "$warn" >&2
  cat "$out"
}

# Dependencies, printed once by `doctor`. Read-only; a missing dependency is a line, never a failure.
ledger_doctor_deps() {
  local f found=""
  echo "dependencies"
  if command -v jq >/dev/null 2>&1; then
    echo "  jq: ok"
  else
    echo "  jq: missing. Every hook silently does nothing without it (no guard, no re-injection). Fix: brew install jq"
  fi
  if ! command -v gh >/dev/null 2>&1; then
    echo "  gh: missing (optional). status reads GitHub PR state with it; without it the PR columns stay empty. Fix, for GitHub repositories: brew install gh, then gh auth login"
  elif gh auth status >/dev/null 2>&1; then
    echo "  gh: ok (authenticated)"
  else
    echo "  gh: not authenticated (optional, GitHub only). Fix: gh auth login"
  fi
  if [ -d "$HOME/Library/Application Support/Claude/side-session-notes" ]; then
    echo "  desktop app: ok (shared-notes folder found)"
  else
    echo "  desktop app: unknown (no shared-notes folder found). Delegation needs the Claude desktop app"
  fi
  for f in "$(ledger_root)"/*/CONTEXT.*; do
    [ -f "$f" ] || continue
    [ -n "$(find "$f" -mtime -1 2>/dev/null)" ] && { found=1; break; }
  done
  if [ -n "$found" ]; then
    echo "  statusline mod: ok (a CONTEXT file was written in the last day)"
  else
    echo "  statusline mod: unknown (no fresh CONTEXT file). Fix: enable the plugin's mods and join a lead"
  fi
  if [ "${COMPACT_HANDOFF_GATE_AUTO:-}" = 1 ] && [ "${COMPACT_HANDOFF_GATE_MANUAL:-}" = 1 ]; then
    echo "  handoff gate: ok (auto and manual compactions are captured to INBOX.md)"
  else
    echo "  handoff gate: unknown (not visible in this shell: auto=${COMPACT_HANDOFF_GATE_AUTO:-unset}, manual=${COMPACT_HANDOFF_GATE_MANUAL:-unset}). Fix: set both to 1 in settings env to capture compactions into INBOX.md"
  fi
}

# Read-only health check for one ledger: guard, LEDGER.md size, INBOX, children.tsv, lead context.
ledger_doctor() {
  local slug="$1" dir share len ctx newest="" f age rules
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
  share=$(ledger_rules_max)
  if rules=$(ledger_rules_text); then
    printf '  standing rules: %s of %s characters%s\n' "${#rules}" "$share" "$([ "${#rules}" -gt "$share" ] && echo ', OVER its cap: truncated on injection')"
  else
    echo "  standing rules: missing (hooks/lead-rules.md)"
  fi
  if [ -s "$dir/INBOX.md" ] && grep -q '[^[:space:]]' "$dir/INBOX.md"; then
    echo "  INBOX.md: has captures; run /project:sync"
  else
    echo "  INBOX.md: empty"
  fi
  if [ -f "$dir/children.tsv" ]; then echo "  children.tsv: present"; else echo "  children.tsv: missing"; fi
  while read -r f; do
    f="$dir/CONTEXT.$f"
    [ -f "$f" ] || continue
    if [ -z "$newest" ] || [ "$f" -nt "$newest" ]; then newest="$f"; fi
  done < <(awk -F'\t' '$3 == "lead" && $1 ~ /^[A-Za-z0-9-]+$/ { print $1 }' "$dir/leads" 2>/dev/null)
  if [ -n "$newest" ]; then
    age=$(( $(date +%s) - $(date -r "$newest" +%s) ))
    [ "$age" -ge 0 ] || age=0
    if [ "$age" -ge 86400 ]; then age="$((age / 86400))d"; elif [ "$age" -ge 3600 ]; then age="$((age / 3600))h"; else age="$((age / 60))m"; fi
    ctx=$(awk -F'\t' 'NR == 1 && $1 ~ /^[0-9]+$/ { printf "%d tokens%s, measured %s", $1, ($2 != "" ? " (" $2 "% of window)" : ""), $3 }' "$newest")
    printf '  context: %s (%s, %s ago)\n' "${ctx:-unreadable}" "${newest##*/}" "$age"
  else
    echo "  context: not measured (needs the statusline mod)"
  fi
}

# --- publishing ---

LEDGER_PUBLISH_USAGE='usage: ledger.sh publish <slug> [--pending|--stale|--mark D<n>...|--mark-superseded D<n>...|--url|--set-url <url>]  (no flag renders PUBLISHED.md)'

ledger_config_value() {
  [ -f "$(ledger_root)/config" ] || return 1
  awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; f = 1 } END { exit !f }' "$(ledger_root)/config"
}

# One tab-separated line per decision: id, date, kind, decision, why, accountable, consulted, status.
# Status is "Superseded by D<n>", Ratified, Unratified (a lead call) or Decided. Superseded rows stay.
ledger_decision_fields() {
  local file="$1"
  awk '
    function clean(s) { gsub(/\t/, " ", s); sub(/[ .]+$/, "", s); return s }
    FNR == NR {
      if (match($0, /^- \*\*D[0-9]+\*\*/)) {
        id = substr($0, 5, RLENGTH - 6); live[id] = 1
        if ($0 ~ / Ratified by [^.]* on [0-9-]+\.$/) rat[id] = 1
      }
      next
    }
    /^- \*\*D[0-9]+\*\* / {
      # Length-free matching: awk may count the middle dot as one or two bytes.
      line = $0; match(line, /^- \*\*D[0-9]+\*\*/); id = substr(line, 5, RLENGTH - 6)
      rest = substr(line, RLENGTH + 1)
      match(rest, /^ · /); rest = substr(rest, RLENGTH + 1)
      match(rest, / · /); date = substr(rest, 1, RSTART - 1); rest = substr(rest, RSTART + RLENGTH)
      kind = ""
      if (match(rest, /^(product|architecture|process) · /)) { kind = rest; sub(/ · .*/, "", kind); rest = substr(rest, RLENGTH + 1) }
      if (match(rest, / Supersedes D[0-9]+(( *, *| and | *; *)D[0-9]+)*\.? *$/)) {
        s = substr(rest, RSTART, RLENGTH); rest = substr(rest, 1, RSTART - 1)
        while (match(s, /D[0-9]+/)) { d = substr(s, RSTART, RLENGTH); by[d] = (d in by) ? by[d] ", " id : id; s = substr(s, RSTART + RLENGTH) }
      }
      cons = ""; acct = ""
      # decide forbids "Accountable:" in free text, so Consulted and Settled in are metadata only after it.
      if ((p = index(rest, " Accountable: ")) > 0) {
        acct = substr(rest, p + 14); rest = substr(rest, 1, p - 1)
        if ((p = index(acct, " Settled in: ")) > 0) acct = substr(acct, 1, p - 1)
        if ((p = index(acct, " Consulted: ")) > 0) { cons = substr(acct, p + 12); acct = substr(acct, 1, p - 1) }
      }
      why = ""; if ((p = index(rest, " Why: ")) > 0) { why = substr(rest, p + 6); rest = substr(rest, 1, p - 1) }
      order[++cnt] = id
      rec[id] = date "\t" kind "\t" clean(rest) "\t" clean(why) "\t" clean(acct) "\t" clean(cons)
      accts[id] = clean(acct)
    }
    END {
      for (i = 1; i <= cnt; i++) {
        id = order[i]
        if (id in live) st = (id in rat) ? "Ratified" : (accts[id] ~ /^lead([ (,]|$)/ ? "Unratified" : "Decided")
        else st = "Superseded" ((id in by) ? " by " by[id] : "")
        print id "\t" rec[id] "\t" st
      }
    }
  ' <(ledger_decisions "$file" current) "$file"
}

# Every decision (any kind, untyped legacy rows included) whose D-number is not in <dir>/published, as the full fields line.
# The published ledger is a durable record of the whole project, so nothing is filtered by kind.
ledger_pending() {
  local dir="$1"
  ledger_decision_fields "$dir/DECISIONS.md" |
    awk -F'\t' -v pub="$dir/published" '
      BEGIN { while ((getline l < pub) > 0) done[l] = 1 }
      !($1 in done)'
}

# The one source for the unpublished count: STATUS.md and refreshes after decide/mark use it.
ledger_publish_line() {
  printf '%s decisions unpublished to %s (`ledger.sh publish %s --pending`)' "$(ledger_pending "$1" | grep -c .)" "$3" "$2"
}

# Rewrites STATUS.md's Publishing line in place so it never lags the published file.
ledger_refresh_publishing() {
  local dir="$1" slug="$2" target line tmp
  [ -f "$dir/STATUS.md" ] && grep -qx '## Publishing' "$dir/STATUS.md" || return 0
  target=$(ledger_config_value publishTarget 2>/dev/null)
  [ -n "$target" ] && [ "$target" != disk ] || return 0
  line=$(ledger_publish_line "$dir" "$slug" "$target")
  tmp=$(mktemp "$dir/.status.XXXXXX") || return 0
  awk -v l="$line" '$0 == "## Publishing" { print; p = 1; next } p && $0 != "" { print l; p = 0; next } { print }' "$dir/STATUS.md" >"$tmp" &&
    mv "$tmp" "$dir/STATUS.md" || rm -f "$tmp"
}

# Published rows that are now superseded and whose published status has not been updated yet.
ledger_stale() {
  local dir="$1"
  ledger_decision_fields "$dir/DECISIONS.md" |
    awk -F'\t' -v pub="$dir/published" '
      BEGIN { while ((getline l < pub) > 0) done[l] = 1 }
      $8 ~ /^Superseded/ && ($1 in done) && !(($1 " superseded") in done)'
}

# A markdown table cell: no pipes or newlines.
ledger_cell() { printf '%s' "$1" | tr '\n' ' ' | sed 's/|/\\|/g'; }

ledger_section() { awk -v h="$2" '$0 == "## " h { p = 1; next } /^## / { p = 0 } p' "$1"; }

# Renders <dir>/PUBLISHED.md: goal, open questions, decisions table, status. Generated, never edited.
ledger_publish_disk() {
  local dir="$1" slug="$2" out="$1/PUBLISHED.md" tmp title id date kind dec why acct cons st
  tmp="$out.tmp.$$"
  title=$(sed -n '1s/^# Ledger: //p' "$dir/LEDGER.md" 2>/dev/null)
  {
    printf '# %s\n\nGenerated %s by `ledger.sh publish`. Do not edit; settled decisions live in DECISIONS.md.\n\n' "${title:-$slug}" "$(date '+%F %H:%M')"
    printf '## Goal and bar for done\n\n%s\n\n## Scope and non-goals\n\n%s\n\n' \
      "$(ledger_section "$dir/LEDGER.md" "Goal and bar for done")" "$(ledger_section "$dir/LEDGER.md" "Scope and non-goals")"
    printf '## Open questions\n\n%s\n\n' "$(ledger_section "$dir/LEDGER.md" "Open questions")"
    printf '## Decisions\n\n| ID | Date | Kind | Decision | Why | Accountable | Consulted | Status |\n|---|---|---|---|---|---|---|---|\n'
    # Tab is IFS whitespace, so empty fields would collapse; a unit separator keeps them.
    while IFS=$'\x1f' read -r id date kind dec why acct cons st; do
      printf '| %s | %s | %s | %s | %s | %s | %s | %s |\n' "$id" "$date" "${kind:-—}" "$(ledger_cell "$dec")" "$(ledger_cell "$why")" \
        "$(ledger_cell "${acct:-—}")" "$(ledger_cell "${cons:-—}")" "$st"
    done < <(ledger_decision_fields "$dir/DECISIONS.md" | tr '\t' '\037')
    printf '\n## Status\n\n'
    if [ -f "$dir/STATUS.md" ]; then sed -n '/^## Children/,$p' "$dir/STATUS.md"; else printf '_Run `ledger.sh status %s` to generate it._\n' "$slug"; fi
  } >"$tmp" && mv "$tmp" "$out" || { rm -f "$tmp"; echo "could not write $out" >&2; return 1; }
  echo "$out"
}

# Args: <slug> <date> <id-or-name>...  Drops matching rows from LEDGER.md's "## Sessions" table (when it has one),
# adds one "Archived <date>: names" line for the rows dropped, and marks known children.tsv ids archived.
ledger_archived() {
  local slug="$1" date="$2" dir f tmp n dropped=0 hassec=0 ids="" bad=0
  shift 2
  dir="$(ledger_root)/$slug"; f="$dir/LEDGER.md"
  [ -f "$f" ] || { echo "no LEDGER.md for $slug" >&2; return 1; }
  [[ "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "--date takes YYYY-MM-DD" >&2; return 2; }
  for n in "$@"; do
    [ -n "$n" ] || { echo "names must not be empty" >&2; return 2; }
    [[ "$n" != --* ]] || { echo "unexpected option $n (--date goes first)" >&2; return 2; }
    ledger_has_ctl "$n" && { echo "names must be one line with no tabs" >&2; return 2; }
    # Never the lead's own roster entry.
    if awk -F'\t' -v s="$n" '$1 == s { f = 1 } END { exit !f }' "$dir/leads" 2>/dev/null; then
      echo "refused: $n is a lead of $slug" >&2; return 2
    fi
  done
  if grep -qE '^## Sessions[[:space:]]*$' "$f"; then
    hassec=1
    ledger_lock "$dir/.ledger.lock" || return 1
    tmp="$f.tmp.$$"
    ARCH_LIST="$(printf '%s\n' "$@")" ARCH_LEADS="$(cut -f1 "$dir/leads" 2>/dev/null)" ARCH_IDS="$tmp.ids" awk -v date="$date" '
      BEGIN { n = split(ENVIRON["ARCH_LIST"], want, "\n"); m = split(ENVIRON["ARCH_LEADS"], leadid, "\n") }
      function is_lead(line,   j, c) { c = cell(line, 2); for (j = 1; j <= m; j++) if (leadid[j] != "" && c == leadid[j]) return 1; return 0 }
      function cell(line, i,   a, c) { split(line, a, "|"); c = a[i + 1]; gsub(/^[ \t`]+|[ \t`]+$/, "", c); return c }
      function hit(line,   i, j, c) {
        for (i = 1; i <= 2; i++) {
          c = cell(line, i)
          for (j = 1; j <= n; j++) if (c == want[j] || index(c, want[j] " (") == 1) { matched[j] = 1; return 1 }
        }
        return 0
      }
      function flush(   j, names, sep) {
        if (!insec || done) return
        done = 1
        for (j = 1; j <= n; j++) if (matched[j]) { names = names sep want[j]; sep = ", " }
        if (names == "") return
        if (last ~ /^\|/) print ""
        print "Archived " date ": " names
      }
      /^## / { flush(); insec = ($0 ~ /^## Sessions[ \t]*$/); intable = 0 }
      # The first table row is the header; never drop it.
      insec && /^\|/ && !intable { intable = 1; last = $0; print; next }
      insec && !/^\|/ { intable = 0 }
      insec && /^\|/ && $0 !~ /^\|[-| ]+\|?$/ && !is_lead($0) && hit($0) { dropped++; print cell($0, 2) >> ENVIRON["ARCH_IDS"]; next }
      { print; last = $0 }
      END { flush(); print dropped + 0 > "/dev/stderr" }
    ' "$f" >"$tmp" 2>"$tmp.n" && mv "$tmp" "$f"
    local rc=$?
    dropped=$(cat "$tmp.n" 2>/dev/null); ids=$(cat "$tmp.ids" 2>/dev/null); rm -f "$tmp" "$tmp.n" "$tmp.ids"
    ledger_unlock "$dir/.ledger.lock"
    [ "$rc" -eq 0 ] || return "$rc"
  fi
  # Ids from the arguments and from the dropped roster rows (so a name also marks its child). Only ids
  # already in children.tsv; upsert would add a row for a bare name.
  for n in "$@" $ids; do
    awk -F'\t' -v s="$n" '$1 == s && !/^#/ { f = 1 } END { exit !f }' "$dir/children.tsv" 2>/dev/null || continue
    ( ledger_child_upsert "$slug" "$n" "" "" "" "" "" archived ) >/dev/null 2>&1 || { echo "could not mark $n archived in children.tsv" >&2; bad=1; }
  done
  [ "$bad" -eq 0 ] || { echo "LEDGER.md was updated but children.tsv was not fully marked; rerun with the failing ids" >&2; return 1; }
  if [ "$hassec" -eq 1 ]; then echo "dropped ${dropped:-0} of $# roster rows"; else echo "LEDGER.md has no '## Sessions' section; marked children.tsv only"; fi
}

ledger_publish() {
  local slug="${1:-}" dir id
  ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; echo "$LEDGER_PUBLISH_USAGE" >&2; return 2; }
  shift
  dir="$(ledger_root)/$slug"
  [ -f "$dir/DECISIONS.md" ] || { echo "no ledger named $slug under $(ledger_root)" >&2; return 1; }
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
        [[ "$id" =~ ^D[0-9]+$ ]] && ledger_has_decision "$dir/DECISIONS.md" "$id" || { echo "$id is not in $dir/DECISIONS.md" >&2; return 2; }
      done
      ledger_require_lead "$dir" || return $?
      ledger_lock "$dir/.published.lock" || return 1
      for id in "$@"; do
        grep -qxF "$id$suffix" "$dir/published" 2>/dev/null || echo "$id$suffix" >>"$dir/published" || { ledger_unlock "$dir/.published.lock"; echo "could not write $dir/published" >&2; return 1; }
      done
      ledger_unlock "$dir/.published.lock"
      ledger_refresh_publishing "$dir" "$slug" 2>/dev/null
      echo "marked $# published" ;;
    *) echo "$LEDGER_PUBLISH_USAGE" >&2; return 2 ;;
  esac
}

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
      [ -f "$dir/DECISIONS.md" ] || printf '# Decisions: %s\n\nAppend-only. A superseded decision stays; the newer one names it.\n\n' "${*:-$slug}" >"$dir/DECISIONS.md"
      [ -f "$dir/children.tsv" ] || printf '%s\n' "$LEDGER_CHILD_COLUMNS" >"$dir/children.tsv"
      touch "$dir/INBOX.md" "$dir/leads"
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
        echo "joined ${host:-$sid} to $slug as child"
        return 0
      fi
      local current
      current=$(ledger_slug_for_session "$sid")
      if [ -n "$current" ] && [ "$current" != "$slug" ]; then
        echo "this session already leads $current; run leave first" >&2; return 1
      fi
      if [ "$current" != "$slug" ]; then
        printf '%s\t%s\t%s\t%s\t%s\n' "$sid" "${host:--}" "$role" "${*:-}" "${parent:--}" >>"$dir/leads"
      elif [ -n "$host" ] || [ -n "$parent" ]; then # keep the desktop id and parent current; the guard's shared-notes allowance reads the id
        awk -F'\t' -v OFS='\t' -v s="$sid" -v h="$host" -v p="$parent" '$1 == s { if (h != "") $2 = h; if (p != "") { while (NF < 4) $(NF + 1) = ""; $5 = p } } 1' "$dir/leads" >"$dir/leads.tmp" && mv "$dir/leads.tmp" "$dir/leads"
      fi
      # The lead-purity guard enforces only while this marker exists.
      [ "$role" = "lead" ] && touch "$dir/purity-guard"
      echo "joined $sid (${host:-no desktop id}) to $slug as $role"
      ;;
    leave)
      if ! slug=$(ledger_slug_for_session "$sid"); then
        local row="${host:-$sid}" cdir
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
      ledger_valid_slug "$slug" && [ -n "${2:-}" ] || { echo "usage: ledger.sh delegate <slug> <child session> [repo] [ticket] [branch] [model]" >&2; return 2; }
      [ -d "$root/$slug" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      ( ledger_child_upsert "$slug" "$2" "${3:-}" "${4:-}" "${5:-}" "" "${6:-}" "" ) || return $?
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
      ledger_decisions "$root/$slug/DECISIONS.md" "$mode"
      ;;
    child)
      local sub="${1:-}"; slug="${2:-}"
      local usage='usage: ledger.sh child add <slug> <session> [repo] [ticket] [branch] [pr] [model] | child done <slug> <session>'
      ledger_valid_slug "$slug" && [ -n "${3:-}" ] || { echo "$usage" >&2; return 2; }
      dir="$root/$slug"
      [ -d "$dir" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      ledger_require_lead "$dir" || return $?
      case "$sub" in
        add) ( ledger_child_upsert "$slug" "$3" "${4:-}" "${5:-}" "${6:-}" "${7:-}" "${8:-}" ) ;;
        done) ( ledger_child_upsert "$slug" "$3" "" "" "" "" "" "done" ) ;;
        *) echo "$usage" >&2; return 2 ;;
      esac
      ;;
    archived)
      slug="${1:-}"; shift || true
      local adate
      adate=$(date +%F)
      if [ "${1:-}" = "--date" ]; then adate="${2:-}"; shift 2 2>/dev/null || shift $#; fi
      ledger_valid_slug "$slug" && [ $# -gt 0 ] || { echo "usage: ledger.sh archived <slug> [--date YYYY-MM-DD] <session id or name>..." >&2; return 2; }
      dir="$root/$slug"
      [ -d "$dir" ] || { echo "no ledger named $slug under $root" >&2; return 1; }
      ledger_require_lead "$dir" || return $?
      ledger_archived "$slug" "$adate" "$@"
      ;;
    status)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      [ -n "$slug" ] || { echo "no ledger given and this session is not bound" >&2; return 1; }
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      ledger_status "$slug"
      ;;
    doctor)
      if [ -n "${1:-}" ]; then
        ledger_valid_slug "$1" || { ledger_slug_error "$1"; return 2; }
        [ -d "$root/$1" ] || { echo "no ledger named $1 under $root" >&2; return 1; }
        ledger_doctor_deps; echo
        ledger_doctor "$1"
      else
        local d any=0
        ledger_doctor_deps; echo
        for d in "$root"/*/; do
          [ -f "$d/LEDGER.md" ] || [ -f "$d/leads" ] || continue
          ledger_valid_slug "$(basename "$d")" || continue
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
    path)
      slug="${1:-$(ledger_slug_for_session "$sid")}"
      ledger_valid_slug "$slug" || { ledger_slug_error "$slug"; return 2; }
      printf '%s/%s\n' "$root" "$slug"
      ;;
    config)
      # Written by write-config.sh at session start from the plugin's options.
      [ -f "$root/config" ] || { echo "no $root/config yet; it is written at the next session start" >&2; return 1; }
      if [ -n "${1:-}" ]; then
        awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; found = 1 } END { exit !found }' "$root/config"
      else
        cat "$root/config"
      fi
      ;;
    list)
      for f in "$root"/*/leads; do [ -f "$f" ] && printf '%s\t%s lead(s)\n' "$(basename "$(dirname "$f")")" "$(grep -c . "$f")"; done
      ;;
    *)
      echo "usage: ledger.sh init|join|leave|delegate|which|decide|ratify|decisions|child|archived|publish|status|doctor|context|path|config|list" >&2
      return 2
      ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -uo pipefail
  ledger_cli "$@"
fi
