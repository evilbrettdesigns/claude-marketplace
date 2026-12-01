#!/usr/bin/env bash
# Read-only policy for a /decisions:ask turn. Sourced by the hooks, not executed.
# Deny by default: a tool or command not named here as a read is refused for the rest of the turn.

# The marker that puts a session in an ask turn. ask-mode.sh sets it on the prompt and clears it
# when the turn stops; pretooluse-ask.sh also sets it when the skill is invoked through the Skill tool.
ask_marker() { printf '%s/.ask/%s' "$(decisions_root)" "$1"; }
ask_mark() { mkdir -p "$(decisions_root)/.ask" 2>/dev/null && : >"$(ask_marker "$1")"; }
ask_unmark() { rm -f "$(ask_marker "$1")" 2>/dev/null; return 0; }

# A prompt that runs the skill, typed as /decisions:ask or /ask, or expanded by the app.
ask_prompt() {
  [[ "$1" =~ ^[[:space:]]*/(decisions:)?ask([[:space:]]|$) || "$1" =~ \<command-name\>/?(decisions:)?ask\</command-name\> ]]
}

ASK_MSG="This is a read-only /decisions:ask turn: answer from the decision log, memory and reads only. Nothing may change in it: no edits, writes or deletes, no sessions, no messages to other sessions and no command that alters state. Answer what you can, then say what would need to change so the user can ask for it in a normal message."
ASK_BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/../bin" && pwd)"

ASK_SAFE_ENV='^(CLAUDE_CODE_SESSION_ID|DECISIONS_[A-Z_]+|LANG|LC_[A-Z]+|TZ|NO_COLOR|COLUMNS)='

# Splits one command segment into SEG_W and sets SEG_I to its command word, past redirections,
# assignments, keywords and wrappers. Globals, because bash 3.2 has no namerefs.
segment_words() {
  SEG_W=()
  SEG_ENV=0
  local word
  # xargs does shell quote removal, so a quoted argument stays one word.
  while IFS= read -r word; do SEG_W+=("$word"); done < <(xargs printf '%s\n' <<<"$1" 2>/dev/null)
  [ "${#SEG_W[@]}" -gt 0 ] || read -r -a SEG_W <<<"${1//[\"\'\\]/}" || true
  local i=0 n=${#SEG_W[@]}
  while [ "$i" -lt "$n" ]; do
    if [[ "${SEG_W[$i]}" =~ ^[0-9]*[\<\>]+$ ]]; then
      i=$((i + 2))
    elif [[ "${SEG_W[$i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
      # BASH_ENV, PATH, GIT_*, PAGER, LD_PRELOAD and the like make a read run other code, so only
      # variables that cannot are allowed in front of a command.
      [[ "${SEG_W[$i]}" =~ $ASK_SAFE_ENV ]] || SEG_ENV=1
      i=$((i + 1))
    elif [[ "${SEG_W[$i]}" =~ ^[0-9]*[\<\>] || "${SEG_W[$i]}" =~ ^(if|then|else|elif|do|while|until|!|time|nohup|exec)$ ]]; then
      i=$((i + 1))
    elif [[ "${SEG_W[$i]}" =~ ^(env|command|sudo)$ ]]; then
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ "${SEG_W[$i]}" == -* ]]; do
        [[ "${SEG_W[$i]}" =~ ^(-u|-C|-g)$ ]] && i=$((i + 1))
        i=$((i + 1))
      done
    else
      break
    fi
  done
  SEG_I=$i
}

# Built-in tools that only read. Bash, Agent and connector tools are checked further.
ask_builtin_read() {
  [[ "$1" =~ ^(Read|Grep|Glob|LS|NotebookRead|WebFetch|WebSearch|ToolSearch|Skill|TaskOutput|BashOutput)$ ]]
}

ASK_READ_WORDS='^(get|list|read|search|fetch|query|view|find|describe|show|status|lookup|count|inspect)$'
ASK_WRITE_WORDS='^(create|update|delete|remove|write|edit|set|add|send|post|start|stop|archive|unarchive|merge|push|move|rename|upload|run|execute|trigger|cancel|close|reopen|assign|submit|resolve|unresolve|apply|patch|put|insert|drop|kill|fork|comment|reply|react|unreact|label|mark|approve|request|enable|disable|install|uninstall|publish|save|import|export|invite|grant|revoke|transfer|restore|rollback|promote|buy|purchase|pay|share|subscribe|unsubscribe|watch|unwatch|switch|interrupt|clear|reset|sync|commit|lock|unlock|pin|unpin)$'

# A connector tool reads when its name (after the last __) has a read word and no write word:
# list_sessions and notion-fetch read; start_session and get_or_create_drive do not.
ask_mcp_read() {
  local name="${1##*__}" word read=1
  name=$(sed -E 's/([a-z0-9])([A-Z])/\1_\2/g' <<<"$name" | tr 'A-Z-' 'a-z_')
  local IFS=_
  for word in $name; do
    [[ "$word" =~ $ASK_WRITE_WORDS ]] && return 1
    [[ "$word" =~ $ASK_READ_WORDS ]] && read=0
  done
  return "$read"
}

# Output redirection to anything but /dev/null or another descriptor writes a file.
ask_redirects() {
  local bare
  bare=$(sed -E "s/'[^']*'//g; s/\"([^\"\\\\]|\\\\.)*\"//g" <<<"$1")
  bare=$(sed -E 's#[0-9]*>&[0-9-]+##g; s#(&|[0-9]*)>>?[[:space:]]*/dev/null##g' <<<"$bare")
  [[ "$bare" == *">"* ]]
}

ask_any_arg() { # <regex> <words...>
  local re="$1" a
  shift
  for a in "$@"; do [[ "$a" =~ $re ]] && return 0; done
  return 1
}

# True when one segment's command reads only. Uses SEG_W and SEG_I from segment_words.
ask_segment_read() {
  local n=${#SEG_W[@]} i=$SEG_I
  [ "$SEG_ENV" = 0 ] || return 1
  [ "$i" -lt "$n" ] || return 0
  local cmd="${SEG_W[$i]##*/}"
  cmd="${cmd//\\/}"
  # Arguments go through "$@" slices: bash 3.2 calls an empty array unbound under set -u.
  set -- "${SEG_W[@]:$((i + 1))}"
  case "$cmd" in
    for | select | case | in | do | done | fi | esac | then | else | '{' | '}' | true | false) return 0 ;;
    cat | head | tail | grep | egrep | fgrep | wc | jq | cut | tr | diff | cmp | comm | stat | file | du | df | pwd | \
      echo | printf | test | '[' | basename | dirname | realpath | readlink | which | type | column | nl | fold | \
      od | strings | md5sum | shasum | sha256sum | cksum | id | whoami | uname | ls | cd) return 0 ;;
    rg) ! ask_any_arg '^--pre' "$@" ;;
    sort) ! ask_any_arg '^(-[^-]*o|--o)' "$@" ;; # also -uo clusters and --out abbreviations
    tree) ! ask_any_arg '^-[^-]*o' "$@" ;;
    date) ! ask_any_arg '^(-[^-]*s|--s)' "$@" ;;
    uniq) ! ask_any_arg '^[^-]' "$@" ;; # `uniq in out` writes out
    find) ! ask_any_arg '^-(delete|exec|execdir|ok|okdir|fprint|fprint0|fprintf|fls)$' "$@" ;;
    git) ask_git_read "$@" ;;
    gh) ask_gh_read "$@" ;;
    glab) [[ "${1:-} ${2:-}" =~ ^(mr|issue|repo|ci)\ (view|list|diff|status)$ ]] ;;
    bash | sh)
      # Only this plugin's own CLI, and only its commands that write nothing.
      [[ "${1:-}" == '${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh' || "${1:-}" == "$ASK_BIN/decisions.sh" ]] &&
        [[ "${2:-}" =~ ^(which|list|path|config|logs|context)$ ]]
      ;;
    *) return 1 ;;
  esac
}

ask_git_read() {
  while [[ "${1:-}" == -* ]]; do
    case "$1" in
      -C | --git-dir | --work-tree) shift 2 || return 1 ;;
      --git-dir=* | --work-tree=* | --no-pager | -P) shift ;;
      *) return 1 ;; # -c and the rest can run configured commands
    esac
  done
  [[ "${1:-}" =~ ^(log|show|diff|status|blame|rev-parse|ls-files|ls-tree|grep|shortlog|describe|cat-file)$ ]] || return 1
  shift
  ! ask_any_arg '^(--ou|--op|-[^-]*O)' "$@" # git takes abbreviated long options
}

ask_gh_read() {
  while [[ "${1:-}" == -* ]]; do
    if [[ "$1" =~ ^(-R|--repo|--hostname)$ ]]; then shift 2 || return 1; else shift; fi
  done
  local group="${1:-}" verb="${2:-}"
  if [ "$group" = api ]; then
    shift
    local method="" a fields=1
    while [ $# -gt 0 ]; do
      a="$1"
      shift
      case "$a" in
        -X | --method) method="${1:-}" ;;
        -X*) method="${a#-X}" ;;
        --method=*) method="${a#--method=}" ;;
        --input | --input=*) return 1 ;;
        -f | -F | --field | --raw-field | -f* | -F* | --field=* | --raw-field=*) fields=0 ;;
      esac
    done
    [ -z "$method" ] || [[ "$method" =~ ^(GET|get)$ ]] || return 1
    # Fields turn a bare `gh api` into a POST.
    [ -n "$method" ] || [ "$fields" = 1 ]
    return
  fi
  [ "$group $verb" = "auth status" ] && return 0
  [ "$group" = search ] && return 0
  [[ "$group" =~ ^(pr|issue|repo|run|release|workflow|label|gist)$ && "$verb" =~ ^(view|list|diff|checks|status)$ ]]
}

ask_bash_read() {
  local seg
  ask_redirects "$1" && return 1
  # Backticks and $( ) split like the other separators, so a command inside them is checked too.
  while IFS= read -r seg; do
    seg="${seg#"${seg%%[![:space:]({]*}"}"
    [[ "$seg" =~ [^[:space:]] ]] || continue
    segment_words "$seg"
    ask_segment_read || return 1
  done < <(tr ';&|()`\n' '\n\n\n\n\n\n\n' <<<"$1")
  return 0
}

# Prints nothing and returns 0 when the call may run in an ask turn.
ask_allowed() { # <payload>
  local tool
  tool=$(jq -r '.tool_name // empty' <<<"$1")
  case "$tool" in
    Bash) ask_bash_read "$(jq -r '.tool_input.command // empty' <<<"$1")" ;;
    # Subagents share the session id, so their calls meet this same policy. A worktree is a write.
    Agent | Task) [ "$(jq -r '.tool_input.isolation // empty' <<<"$1")" = "" ] ;;
    mcp__*) ask_mcp_read "$tool" ;;
    *) ask_builtin_read "$tool" ;;
  esac
}
