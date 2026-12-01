#!/usr/bin/env bash
# SessionStart: write the plugin's options and the CLI's path to the decision root (skills and other plugins
# cannot read them otherwise), clear a stale ask mark, and inject the newest current decisions into a session
# bound to a log.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../bin/decisions.sh"
. "$here/ask-policy.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
source=$(jq -r '.source // empty' <<<"$input")

# Claude Code exports each option as CLAUDE_PLUGIN_OPTION_<KEY>, the key uppercased.
option() {
  local var
  var="CLAUDE_PLUGIN_OPTION_$(tr '[:lower:]' '[:upper:]' <<<"$1")"
  printf '%s' "${!var:-$2}" | tr -d '\n\r'
}

root="$(decisions_root)"
if mkdir -p "$root" 2>/dev/null; then
  tmp="$root/.config.$$"
  { printf 'publishTarget=%s\n' "$(option publishTarget disk)"; printf 'publishParent=%s\n' "$(option publishParent "")"; } >"$tmp" &&
    mv "$tmp" "$root/config"
  # Other plugins (project-lead) find the CLI here rather than guessing where this plugin is installed.
  printf '%s\n' "$(cd "$here/../bin" && pwd)/decisions.sh" >"$root/.cli.$$" && mv "$root/.cli.$$" "$root/cli"
fi

[[ "$session_id" =~ ^[A-Za-z0-9-]+$ ]] || exit 0
case "$source" in startup | resume | clear) ask_unmark "$session_id" ;; esac
case "$source" in startup | resume | compact | "") ;; *) exit 0 ;; esac

slug=$(decisions_slug_for_session "$session_id") || exit 0
context=$(decisions_context "$slug") || exit 0
[ -n "$context" ] || exit 0
jq -n --arg body "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $body}}'
exit 0
