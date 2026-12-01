---
name: status
description: Open or close this session's ledger pane beside the chat, which is the project's status.
  Typed by the user as /project-lead:status.
disable-model-invocation: true
allowed-tools: Bash(bash *ledger.sh*), mcp__ccd_directory__request_directory, mcp__ccd_view__show_pane
---

# Project lead: status

When the `ledger-pane` mod is loaded it answers this command itself and the skill never runs.
Without it: grant the ledger root (the parent of `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh"
path <slug>`, slug from `ledger.sh which`) with `mcp__ccd_directory__request_directory`, then open
`<dir>/MEMORY.md` with `mcp__ccd_view__show_pane` (`pane: "file"`).
