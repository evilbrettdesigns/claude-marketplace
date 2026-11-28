---
name: status
description: Report a project ledger's state from disk and the session list - workstreams,
  children, model mix, open questions and what needs the user. Use when the user asks a lead
  for project status.
argument-hint: "[slug]"
allowed-tools: Read, Bash(bash *ledger.sh*), mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__get_session, Agent
---

# Project lead: status

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

Answer from disk and the session list, not from memory. Under 25 lines.

1. `ledger.sh status <slug>`, then read the `STATUS.md` it writes.
2. `list_sessions` with `linked: true` for each child's model, effort and state; prefer it over
   `children.tsv` where they differ.
3. Show: the lead's context size (`STATUS.md`'s Lead context section; the `statusline` mod
   turns the count red and shows a `Compact` button once it reaches the `leadCompactTokens`
   option; the user presses it or runs `/compact`); status by workstream; children with model,
   effort, state, PR and checks (`STATUS.md` fills PR columns for GitHub repositories when `gh`
   is installed; for repos under its "Not checked" section, ask `lead-runner` once for their PR
   state); the **model mix** (children per model, and the Opus share); open
   questions with owners; children waiting on the user.
4. Then list what needs the user:
   - **unratified lead calls** (`ledger.sh decisions <slug> --unratified`), to ratify or reverse;
   - **unpublished decisions**: `STATUS.md`'s Publishing line, when `publishTarget` is not
     `disk`. Have the adapter subagent `push` them now, and before posting a merge request to
     the user;
   - **relay gaps**: the `Relay gaps` rows in `LEDGER.md`.
