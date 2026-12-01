#!/usr/bin/env bash
# PreCompact: for a bound lead, steer the summary, since settled facts are on disk.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"
# Inside a Claude Project the coordinator and its threads do this job.
ledger_deferred && exit 0

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
ledger_compact_instructions "$slug"
exit 0
