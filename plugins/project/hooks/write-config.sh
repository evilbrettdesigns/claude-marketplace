#!/usr/bin/env bash
# SessionStart: write the plugin's options to <ledger root>/config, since skills cannot read them.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"

cat >/dev/null

# Claude Code exports each option as CLAUDE_PLUGIN_OPTION_<KEY>, the key uppercased.
option() {
  local var
  var="CLAUDE_PLUGIN_OPTION_$(tr '[:lower:]' '[:upper:]' <<<"$1")"
  printf '%s' "${!var:-$2}"
}

root="$(ledger_root)"
mkdir -p "$root" 2>/dev/null || exit 0
tmp="$root/.config.$$"
{
  printf 'publishTarget=%s\n' "$(option publishTarget disk | tr -d '\n')"
  printf 'ledgerPublishParent=%s\n' "$(option ledgerPublishParent "" | tr -d '\n')"
  printf 'consultChannels=%s\n' "$(option consultChannels "" | tr -d '\n')"
  printf 'leadCompactTokens=%s\n' "$(option leadCompactTokens 300000 | tr -d '\n')"
} >"$tmp" && mv "$tmp" "$root/config"
exit 0
