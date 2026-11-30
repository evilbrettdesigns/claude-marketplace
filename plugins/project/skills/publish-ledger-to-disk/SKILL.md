---
name: publish-ledger-to-disk
description: Render a project ledger's goal, open questions, decisions table and status to
  PUBLISHED.md next to the ledger, for teams that keep docs in git. Use when the user asks to
  publish, export or refresh a ledger on disk; nothing runs it automatically.
argument-hint: "<slug>"
allowed-tools: Read, Bash(bash *ledger.sh*)
---

# Publish a ledger to disk

Run from the lead's Bash tool: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" publish <slug>`.

It writes `<ledger>/PUBLISHED.md` and prints its path. The file holds the goal and scope, open
questions, a decisions table (ID, date, kind, decision, why, Accountable, Consulted, status) and
the children table from `STATUS.md`. Superseded rows stay, marked `Superseded by D<n>`. It is
generated: never edit it, and run `ledger.sh status <slug>` first for fresh status.

To keep it in git, copy or symlink the file into the repository. This skill never commits or
pushes, and never changes who can read the file.
