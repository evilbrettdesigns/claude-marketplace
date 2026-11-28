---
name: sync
description: Reconcile a project ledger's INBOX.md (captures from compactions) into LEDGER.md and
  DECISIONS.md, then empty it. Use when a lead's ledger reports unreconciled captures.
allowed-tools: Read, Write, Edit, Bash(bash *ledger.sh*)
---

# Project lead: sync

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

The slug comes from `ledger.sh which`; the files are under `ledger.sh path <slug>`.

For each line captured in `INBOX.md`: if it is already in `DECISIONS.md`, drop it; if it is a
new settled decision, `decide` it; if it is state, update `LEDGER.md`; if it is unclear whether
the user settled it, list it in Open questions. Then truncate `INBOX.md`. Report one line per
change.
