#!/usr/bin/env bash
# Shared helpers for the project hooks. Sourced, not executed.

# Where utilities' compact-with-handoff writes LATEST.md for this checkout.
handoff_dir() {
  local cwd="$1" root
  root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || root="$cwd"
  printf '%s/.claude/handoffs' "$root"
}

# GNU first: on Linux `stat -f` succeeds with filesystem info, not an mtime.
file_mtime() {
  local m
  m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || return 1
  [[ "$m" =~ ^[0-9]+$ ]] && printf '%s' "$m"
}

# True when the file exists and was written within COMPACT_HANDOFF_MAX_AGE_MIN minutes.
is_fresh() {
  local file="$1" max_age_min="${COMPACT_HANDOFF_MAX_AGE_MIN:-10}" mtime now
  [ -f "$file" ] || return 1
  mtime=$(file_mtime "$file") || return 1
  now=$(date +%s)
  [ $((now - mtime)) -le $((max_age_min * 60)) ]
}

# mkdir is atomic; a lock older than 30s belongs to a killed writer (SIGKILL skips the trap).
ledger_lock() {
  local lock="$1" tries=0 mtime
  until mkdir "$lock" 2>/dev/null; do
    if [ $((tries % 50)) -eq 0 ]; then
      mtime=$(file_mtime "$lock")
      [ -n "$mtime" ] && [ $(( $(date +%s) - mtime )) -gt 30 ] && rmdir "$lock" 2>/dev/null
    fi
    tries=$((tries + 1)); [ "$tries" -gt 450 ] && { echo "could not take $lock" >&2; return 1; }
    sleep 0.1
  done
  # A variable, not the path, goes into the trap text, so no path can break or inject into it.
  LEDGER_HELD_LOCK="$lock"
  trap 'rmdir "$LEDGER_HELD_LOCK" 2>/dev/null' EXIT
  trap 'rmdir "$LEDGER_HELD_LOCK" 2>/dev/null; exit 130' INT
  trap 'rmdir "$LEDGER_HELD_LOCK" 2>/dev/null; exit 143' TERM
}

ledger_unlock() { rmdir "$1" 2>/dev/null; trap - EXIT INT TERM; }
