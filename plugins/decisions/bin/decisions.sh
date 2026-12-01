#!/usr/bin/env bash
# Decision log: an append-only record of settled decisions, who is accountable, who ratified them and what
# replaced them. Sourced by the hooks; run directly as the CLI behind the decisions skills.

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Inside a Claude Project the log belongs to the project: it lives in the project's shared files, which every
# thread sees, instead of one machine's home. Claude Code marks a project session with
# CLAUDE_CODE_PROJECTS_SESSION=1 (not documented); DECISIONS_IN_PROJECTS=0 keeps logs at home regardless.
decisions_project_files() { printf '%s' "${DECISIONS_PROJECT_FILES:-/mnt/project-files}"; }
decisions_in_project() {
  [ "${DECISIONS_IN_PROJECTS:-1}" != 0 ] && [ "${CLAUDE_CODE_PROJECTS_SESSION:-}" = 1 ] &&
    [ -d "$(decisions_project_files)" ] && [ -w "$(decisions_project_files)" ]
}
decisions_root() {
  if [ -n "${DECISIONS_ROOT:-}" ]; then printf '%s' "$DECISIONS_ROOT"
  elif decisions_in_project; then printf '%s/decisions' "$(decisions_project_files)"
  else printf '%s' "$HOME/.claude/decisions"; fi
}

# Slugs become path segments under the root, so only kebab-case names are accepted.
decisions_valid_slug() { [[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]{1,48}$ ]]; }
decisions_slug_error() { echo "invalid decision log '${1:-}': use kebab-case, 2-49 chars" >&2; return 2; }

DECISIONS_RECORD_USAGE='usage: decisions.sh record [slug] --by <name|lead> [--consulted "<name> <link>"]... [--kind product|architecture|process] [--supersedes D<n>] [--from <session id>] [--id D<n> --date YYYY-MM-DD] "<decision>" "<why>"'

decisions_has_ctl() { [[ "$1" == *$'\n'* || "$1" == *$'\t'* || "$1" == *$'\r'* ]]; }
decisions_trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }

decisions_config_value() {
  [ -f "$(decisions_root)/config" ] || return 1
  awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; f = 1 } END { exit !f }' "$(decisions_root)/config"
}

# The log this session is bound to (init, use or record bind it), or nothing.
decisions_slug_for_session() {
  local sid="$1" f
  [ -n "$sid" ] || return 1
  for f in "$(decisions_root)"/*/sessions; do
    [ -f "$f" ] || continue
    if grep -qxF "$sid" "$f"; then basename "$(dirname "$f")"; return 0; fi
  done
  return 1
}

# A session is bound to one log at a time, its default: binding it to one unbinds it from the rest, so
# `which`, record and the ratify row never pick a log it has moved on from.
decisions_bind() { # <dir> <session id>
  [ -n "$2" ] || return 0
  local f
  for f in "$(decisions_root)"/*/sessions; do
    [ -f "$f" ] && [ "$(dirname "$f")" != "$1" ] && decisions_unbind "$(dirname "$f")" "$2"
  done
  grep -qxsF "$2" "$1/sessions" || printf '%s\n' "$2" >>"$1/sessions"
}

decisions_unbind() { # <dir> <session id>
  [ -n "$2" ] && grep -qxsF "$2" "$1/sessions" || return 0
  grep -vxF "$2" "$1/sessions" >"$1/sessions.tmp"; mv "$1/sessions.tmp" "$1/sessions"
}

# A log with a `writers` file accepts records, ratifications and publish marks only from the sessions listed in
# it (a coordinating plugin keeps it); a log without one accepts them from any session.
decisions_require_writer() {
  local dir="$1" sid="${CLAUDE_CODE_SESSION_ID:-}"
  [ -f "$dir/writers" ] || return 0
  [ -n "$sid" ] && grep -qxF "$sid" "$dir/writers" && return 0
  echo "refused: only the sessions in $dir/writers record in this log (this session: ${sid:-unset}). Send the decision to the session that leads it." >&2
  return 3
}

# --- the log ---
# decisions.jsonl is the source of truth. Each line is a decision
# {id, date, kind, decision, why, accountable, consulted, from, supersedes} or a ratification {ratify, by, date}.
# DECISIONS.md is rendered from it after every write.

DECISIONS_JQ='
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

# decisions_jq <dir> <filter> [jq options...]: runs the filter over decisions.jsonl as one array.
decisions_jq() {
  local file="$1/decisions.jsonl" filter="$2"
  shift 2
  [ -f "$file" ] || { echo "[]" | jq -r "$@" "$DECISIONS_JQ $filter"; return; }
  jq -rs "$@" "$DECISIONS_JQ $filter" "$file"
}

# Prints decisions as Markdown lines. Modes: current (default), unratified, all.
decisions_list() {
  case "${2:-current}" in
    all) decisions_jq "$1" 'view | .[] | line' ;;
    unratified) decisions_jq "$1" 'view | map(select(.status == "Unratified")) | .[] | line' ;;
    *) decisions_jq "$1" 'view | current | .[] | line' ;;
  esac
}

decisions_has() { decisions_jq "$1" 'any(.[]; .id == $id)' -e --arg id "$2" >/dev/null; }

decisions_title() { cat "$1/title" 2>/dev/null || basename "$1"; }

decisions_render() {
  local dir="$1" tmp="$1/DECISIONS.md.tmp.$$"
  {
    printf '# Decisions: %s\n\nGenerated from decisions.jsonl by `decisions.sh`. Do not edit; use `decisions.sh record` and `ratify`.\n\n' "$(decisions_title "$dir")"
    printf '| ID | Date | Kind | Decision | Why | Accountable | Status |\n|---|---|---|---|---|---|---|\n'
    decisions_jq "$dir" 'view | .[] | row'
  } >"$tmp" && mv "$tmp" "$dir/DECISIONS.md"
}

# Tells the session to dispatch the publisher when a target other than disk is set. On stderr, so stdout stays the D-number.
decisions_publish_hint() {
  local slug="$1" target
  target=$(decisions_config_value publishTarget 2>/dev/null)
  [ -n "$target" ] && [ "$target" != disk ] || return 0
  [ -n "$(decisions_config_value publishParent 2>/dev/null)" ] || return 0
  echo "publishTarget is $target: dispatch Agent with subagent_type decisions:decisions-publisher, model haiku and prompt \"$target push $slug\". Relay nothing unless it reports an error." >&2
}

# Resolves an optional leading slug argument: prints the slug, or fails with a message.
decisions_resolve() { # <first arg or empty>
  if [ -n "${1:-}" ] && decisions_valid_slug "$1" && [ -d "$(decisions_root)/$1" ]; then printf '%s' "$1"; return 0; fi
  decisions_slug_for_session "${CLAUDE_CODE_SESSION_ID:-}" && return 0
  echo "no decision log given and this session is not bound to one; run decisions.sh init <slug> or use <slug>" >&2
  return 1
}

decisions_record() {
  local slug="" by="" kind="" sup="" from="" consulted="" decision="" why="" id="" date="" c name link
  local -a pos=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --by|--kind|--supersedes|--from|--consulted|--id|--date)
        [ $# -ge 2 ] || { echo "$1 needs a value" >&2; echo "$DECISIONS_RECORD_USAGE" >&2; return 2; }
        case "$1" in
          --by) by="$2" ;; --kind) kind="$2" ;; --supersedes) sup="$2" ;; --from) from="$2" ;;
          --id) id="$2" ;; --date) date="$2" ;;
          --consulted) c=$(decisions_trim "$2"); name="${c% *}"; link="${c##* }"
            if [ "$name" != "$c" ] && [[ "$link" == *://* || "$link" == local_* || "$link" == \#* ]]; then c="$name ($link)"; fi
            consulted="${consulted:+$consulted; }$c" ;;
        esac
        shift 2 ;;
      --*) echo "unknown flag $1" >&2; echo "$DECISIONS_RECORD_USAGE" >&2; return 2 ;;
      *) pos+=("$1"); shift ;;
    esac
  done
  case ${#pos[@]} in
    3) slug="${pos[0]}"; decision="${pos[1]}"; why="${pos[2]}" ;;
    2) decision="${pos[0]}"; why="${pos[1]}" ;;
    *) echo "quote the decision and the why" >&2; echo "$DECISIONS_RECORD_USAGE" >&2; return 2 ;;
  esac
  if [ -n "$slug" ]; then
    decisions_valid_slug "$slug" || { decisions_slug_error "$slug"; return 2; }
  else
    slug=$(decisions_resolve "") || return 1
  fi
  local dir; dir="$(decisions_root)/$slug"
  [ -f "$dir/decisions.jsonl" ] || { echo "no decision log named $slug under $(decisions_root); run init first" >&2; return 1; }
  decision=$(decisions_trim "$decision"); why=$(decisions_trim "$why"); by=$(decisions_trim "$by")
  [ -n "$by" ] || { echo "--by is required: who is Accountable (a name, or lead for an unratified lead call)" >&2; echo "$DECISIONS_RECORD_USAGE" >&2; return 2; }
  [ -n "$decision" ] || { echo "the decision is empty" >&2; return 2; }
  [ -n "$why" ] || { echo "the why is empty: say what made this the right call" >&2; return 2; }
  [ "$(tr '[:upper:]' '[:lower:]' <<<"$why")" != "$(tr '[:upper:]' '[:lower:]' <<<"$by")" ] ||
    { echo "the why only repeats who decided; say what made this the right call" >&2; return 2; }
  for c in "$by" "$kind" "$sup" "$from" "$consulted" "$decision" "$why"; do
    decisions_has_ctl "$c" && { echo "decision fields must be one line (no newlines or tabs)" >&2; return 2; }
  done
  case "$kind" in ""|product|architecture|process) ;; *) echo "--kind must be product, architecture or process" >&2; return 2 ;; esac
  if [ -n "$sup" ]; then
    [[ "$sup" =~ ^D[0-9]+$ ]] || { echo "--supersedes takes one D-number, e.g. D7" >&2; return 2; }
    decisions_has "$dir" "$sup" || { echo "$sup is not in $slug's decisions" >&2; return 2; }
  fi
  if [ -n "$from" ] && ! [[ "$from" =~ ^[A-Za-z0-9_.:-]+$ ]]; then echo "--from takes a session id, e.g. local_1234…" >&2; return 2; fi
  [ -z "$id" ] || [[ "$id" =~ ^D[0-9]+$ ]] || { echo "--id takes a D-number, e.g. D7" >&2; return 2; }
  [ -z "$date" ] || [[ "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ || "$date" = pre-ledger ]] || { echo "--date takes YYYY-MM-DD or pre-ledger" >&2; return 2; }
  decisions_require_writer "$dir" || return $?
  [[ "$decision" =~ [.!?]$ ]] || decision="$decision."
  [[ "$why" =~ [.!?]$ ]] || why="$why."
  decisions_lock "$dir/.lock" || return 1
  if [ -n "$id" ]; then
    decisions_has "$dir" "$id" && { decisions_unlock "$dir/.lock"; echo "$id is already in $slug's decisions" >&2; return 2; }
  else
    id="D$(( $(decisions_jq "$dir" 'map(select(.id) | .id[1:] | tonumber) | max // 0') + 1 ))"
  fi
  jq -nc --arg id "$id" --arg date "${date:-$(date +%F)}" --arg kind "$kind" --arg decision "$decision" --arg why "$why" \
    --arg accountable "$by" --arg consulted "$consulted" --arg from "$from" --arg supersedes "$sup" \
    '{id: $id, date: $date, kind: $kind, decision: $decision, why: $why, accountable: $accountable, consulted: $consulted, from: $from, supersedes: $supersedes}' \
    >>"$dir/decisions.jsonl"
  decisions_render "$dir"
  decisions_unlock "$dir/.lock"
  # Recording into a named log binds a session that has no log yet; it never moves an existing binding.
  decisions_slug_for_session "${CLAUDE_CODE_SESSION_ID:-}" >/dev/null || decisions_bind "$dir" "${CLAUDE_CODE_SESSION_ID:-}"
  decisions_publish_hint "$slug"
  echo "$id"
}

decisions_ratify() {
  local by="" usage='usage: decisions.sh ratify [slug] D<n> --by <name>'
  local -a pos=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --by) [ $# -ge 2 ] || { echo "--by needs a value" >&2; return 2; }; by="$2"; shift 2 ;;
      --*) echo "unknown flag $1" >&2; return 2 ;;
      *) pos+=("$1"); shift ;;
    esac
  done
  local slug="" id=""
  case ${#pos[@]} in
    2) slug="${pos[0]}"; id="${pos[1]}"; decisions_valid_slug "$slug" || { decisions_slug_error "$slug"; return 2; } ;;
    1) id="${pos[0]}"; slug=$(decisions_resolve "") || return 1 ;;
    *) echo "$usage" >&2; return 2 ;;
  esac
  local dir; dir="$(decisions_root)/$slug"
  by=$(decisions_trim "$by")
  [[ "$id" =~ ^D[0-9]+$ ]] && [ -n "$by" ] || { echo "$usage" >&2; return 2; }
  [ "$by" != "lead" ] || { echo "a lead cannot ratify its own call; name the person who confirmed it" >&2; return 2; }
  decisions_has_ctl "$by" && { echo "--by must be a plain name" >&2; return 2; }
  [ -f "$dir/decisions.jsonl" ] || { echo "no decision log named $slug under $(decisions_root)" >&2; return 1; }
  decisions_require_writer "$dir" || return $?
  decisions_lock "$dir/.lock" || return 1
  if ! decisions_jq "$dir" 'view | any(.[]; .id == $id and .status == "Unratified")' -e --arg id "$id" >/dev/null; then
    decisions_unlock "$dir/.lock"
    echo "$id is not an unratified lead decision (missing, already ratified, superseded, or not Accountable: lead)" >&2; return 2
  fi
  jq -nc --arg id "$id" --arg by "$by" --arg date "$(date +%F)" '{ratify: $id, by: $by, date: $date}' >>"$dir/decisions.jsonl"
  decisions_render "$dir"
  decisions_unlock "$dir/.lock"
  echo "ratified $id"
  # Threads see a project's log through the coordinator's decisions.md memory file, which goes stale here.
  if decisions_in_project && [ -z "${DECISIONS_ROOT:-}" ]; then
    echo "project memory: rewrite decisions.md from \`decisions.sh list\` so threads see $id as ratified"
  fi
}

# Newest current decisions for a session's context, capped at <max> characters, printed oldest to newest.
decisions_context() { # <slug> [max]
  local dir max total out
  dir="$(decisions_root)/$1"; max="${2:-${DECISIONS_INJECT_MAX:-4000}}"
  [ -s "$dir/decisions.jsonl" ] || return 1
  out=$(decisions_jq "$dir" '
    [view | current | .[] | line | if length > 240 then .[:239] + "…" else . end] as $l
    | reduce ($l | reverse)[] as $x ({used: 0, out: [], full: false};
        if .full or .used + ($x | length) + 1 > $b then .full = true else .used += ($x | length) + 1 | .out = [$x] + .out end)
    | "\($l | length)\n" + (.out | join("\n"))' --argjson b "$max")
  total="${out%%$'\n'*}"; out="${out#*$'\n'}"
  [ "$total" -gt 0 ] || return 1
  printf 'Decision log `%s` (%s): the latest %s of %s current decisions. Treat them as settled; the full log, superseded rows included, is %s/DECISIONS.md. Record a new decision the turn it is settled with /decisions:record.\n\n%s' \
    "$1" "$(decisions_title "$dir")" "$(grep -c . <<<"$out")" "$total" "$dir" "$out"
}

# --- publishing ---

DECISIONS_PUBLISH_USAGE='usage: decisions.sh publish [slug] [--pending|--stale|--mark D<n>...|--mark-superseded D<n>...|--url|--set-url <url>]  (no flag renders PUBLISHED.md)'

# Every decision not yet in <dir>/published, as tab-separated fields: id, date, kind, decision, why, accountable, consulted, status.
decisions_pending() {
  decisions_jq "$1" '($pub | split("\n")) as $p | view | .[] | select(.id | IN($p[]) | not) | fields' \
    --arg pub "$(cat "$1/published" 2>/dev/null)"
}

# Published rows that are now superseded and whose published status has not been updated yet.
decisions_stale() {
  decisions_jq "$1" '($pub | split("\n")) as $p | view | .[]
    | select((.status | startswith("Superseded")) and (.id | IN($p[])) and ((.id + " superseded") | IN($p[]) | not)) | fields' \
    --arg pub "$(cat "$1/published" 2>/dev/null)"
}

# Renders <dir>/PUBLISHED.md: the decisions table. Generated, never edited.
decisions_publish_disk() {
  local dir="$1" out="$1/PUBLISHED.md" tmp
  tmp="$out.tmp.$$"
  {
    printf '# Decisions: %s\n\nGenerated %s by `decisions.sh publish`. Do not edit; the log is decisions.jsonl.\n\n' "$(decisions_title "$dir")" "$(date '+%F %H:%M')"
    printf '| ID | Date | Kind | Decision | Why | Accountable | Consulted | Status |\n|---|---|---|---|---|---|---|---|\n'
    decisions_jq "$dir" 'def c: gsub("\\|"; "\\|") | if . == "" then "—" else . end;
      view | .[] | "| \(.id) | \(.date) | \(.kind | c) | \(.decision | c) | \(.why | c) | \(.accountable | c) | \(.consulted | c) | \(.status) |"'
  } >"$tmp" && mv "$tmp" "$out" || { rm -f "$tmp"; echo "could not write $out" >&2; return 1; }
  echo "$out"
}

decisions_publish() {
  local slug="" dir id
  if [ -n "${1:-}" ] && [[ "$1" != --* ]]; then
    slug="$1"; shift
    decisions_valid_slug "$slug" || { decisions_slug_error "$slug"; echo "$DECISIONS_PUBLISH_USAGE" >&2; return 2; }
  else
    slug=$(decisions_resolve "") || return 1
  fi
  dir="$(decisions_root)/$slug"
  [ -f "$dir/decisions.jsonl" ] || { echo "no decision log named $slug under $(decisions_root)" >&2; return 1; }
  case "${1:-}" in
    "") decisions_publish_disk "$dir" ;;
    --pending) decisions_pending "$dir" ;;
    --stale) decisions_stale "$dir" ;;
    --url) if [ -s "$dir/publish" ]; then cat "$dir/publish"; else echo "$slug has no published page yet" >&2; return 1; fi ;;
    --set-url)
      if [[ "${2:-}" != https://* ]] || decisions_has_ctl "$2"; then echo "--set-url takes one https URL" >&2; return 2; fi
      decisions_require_writer "$dir" || return $?
      printf '%s\n' "$2" >"$dir/publish"; echo "$2" ;;
    --mark|--mark-superseded)
      local suffix=""; [ "$1" = "--mark-superseded" ] && suffix=" superseded"
      shift; [ $# -gt 0 ] || { echo "--mark takes D-numbers" >&2; return 2; }
      for id in "$@"; do
        [[ "$id" =~ ^D[0-9]+$ ]] && decisions_has "$dir" "$id" || { echo "$id is not in $slug's decisions" >&2; return 2; }
      done
      decisions_require_writer "$dir" || return $?
      decisions_lock "$dir/.published.lock" || return 1
      for id in "$@"; do
        grep -qxF "$id$suffix" "$dir/published" 2>/dev/null || echo "$id$suffix" >>"$dir/published"
      done
      decisions_unlock "$dir/.published.lock"
      echo "marked $# published" ;;
    *) echo "$DECISIONS_PUBLISH_USAGE" >&2; return 2 ;;
  esac
}

# --- CLI ---

decisions_cli() {
  local cmd="${1:-}" root slug dir sid
  root="$(decisions_root)"
  sid="${CLAUDE_CODE_SESSION_ID:-}"
  shift || true
  case "$cmd" in
    init)
      slug="${1:-}"; shift || true
      decisions_valid_slug "$slug" || { decisions_slug_error "$slug"; echo "usage: decisions.sh init <slug> [title]" >&2; return 2; }
      dir="$root/$slug"
      mkdir -p "$dir" || return 1
      [ -f "$dir/title" ] || printf '%s\n' "${*:-$slug}" | tr -d '\t\r' >"$dir/title"
      touch "$dir/decisions.jsonl"
      [ -f "$dir/DECISIONS.md" ] || decisions_render "$dir"
      decisions_bind "$dir" "$sid"
      echo "$dir"
      ;;
    use)
      # A coordinating plugin may bind another session: `use <slug> <session id>`.
      slug="${1:-}"; local who="${2:-$sid}"
      decisions_valid_slug "$slug" && [ -d "$root/$slug" ] && [[ -z "$who" || "$who" =~ ^[A-Za-z0-9_-]+$ ]] ||
        { echo "usage: decisions.sh use <existing slug> [session id]" >&2; return 2; }
      decisions_bind "$root/$slug" "$who"
      echo "bound to $slug"
      ;;
    unbind)
      # `unbind <slug> [session id]`: a coordinating plugin drops a session that left.
      slug="${1:-}"; local who="${2:-$sid}"
      decisions_valid_slug "$slug" && [ -d "$root/$slug" ] && [[ "$who" =~ ^[A-Za-z0-9_-]+$ ]] ||
        { echo "usage: decisions.sh unbind <existing slug> [session id]" >&2; return 2; }
      decisions_unbind "$root/$slug" "$who"
      echo "unbound from $slug"
      ;;
    render)
      # Re-renders DECISIONS.md, for a log whose decisions.jsonl was written by something else (a migration).
      slug=$(decisions_resolve "${1:-}") || return 1
      decisions_render "$root/$slug" && echo "$root/$slug/DECISIONS.md"
      ;;
    writer)
      # Kept by a coordinating plugin: `writer add|remove <slug> <session id>`.
      local sub="${1:-}"; slug="${2:-}"; local who="${3:-}"
      decisions_valid_slug "$slug" && [ -d "$root/$slug" ] && [[ "$who" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "usage: decisions.sh writer add|remove <slug> <session id>" >&2; return 2; }
      case "$sub" in
        add) grep -qxsF "$who" "$root/$slug/writers" || printf '%s\n' "$who" >>"$root/$slug/writers" ;;
        remove) [ -f "$root/$slug/writers" ] && { grep -vxF "$who" "$root/$slug/writers" >"$root/$slug/writers.tmp"; mv "$root/$slug/writers.tmp" "$root/$slug/writers"; } ;;
        *) echo "usage: decisions.sh writer add|remove <slug> <session id>" >&2; return 2 ;;
      esac
      ;;
    which) decisions_slug_for_session "$sid" || true ;;
    mode) if decisions_in_project && [ -z "${DECISIONS_ROOT:-}" ]; then echo project; else echo local; fi ;;
    record) ( decisions_record "$@" ) ;;
    ratify) ( decisions_ratify "$@" ) ;;
    publish) ( decisions_publish "$@" ) ;;
    list)
      local mode=current a
      slug=""
      for a in "$@"; do
        case "$a" in --current) mode=current ;; --unratified) mode=unratified ;; --all) mode=all ;;
          --*) echo "usage: decisions.sh list [slug] [--current|--unratified|--all]" >&2; return 2 ;; *) slug="$a" ;; esac
      done
      slug=$(decisions_resolve "$slug") || return 1
      decisions_list "$root/$slug" "$mode"
      ;;
    context)
      slug=$(decisions_resolve "${1:-}") || return 1
      decisions_context "$slug" "${2:-}"; echo
      ;;
    path)
      if [ -n "${1:-}" ]; then decisions_valid_slug "$1" || { decisions_slug_error "$1"; return 2; }; slug="$1"
      else slug=$(decisions_resolve "") || return 1; fi
      printf '%s/%s\n' "$root" "$slug"
      ;;
    config)
      [ -f "$root/config" ] || { echo "no $root/config yet; it is written at the next session start" >&2; return 1; }
      if [ -n "${1:-}" ]; then decisions_config_value "$1"; else cat "$root/config"; fi
      ;;
    logs)
      for dir in "$root"/*/; do [ -f "${dir}decisions.jsonl" ] && printf '%s\t%s\n' "$(basename "$dir")" "$(decisions_title "${dir%/}")"; done
      ;;
    *)
      echo "usage: decisions.sh init|use|unbind|which|mode|record|ratify|list|publish|context|path|config|logs|writer|render" >&2
      return 2
      ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -uo pipefail
  decisions_cli "$@"
fi
