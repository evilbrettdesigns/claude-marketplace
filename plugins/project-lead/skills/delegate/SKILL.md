---
name: delegate
description: Start a child session for a project ledger with the brief template filled from the
  ledger, and record it in children.tsv. Use when the user or a lead hands a piece of the project
  to a new child session.
argument-hint: "<slug> <what the child builds>"
allowed-tools: Read, Glob, Bash(bash *ledger.sh*), mcp__ccd_session__start_session
---

# Project lead: delegate

Usable from the lead or from any session the user types it in. Invoking it is the approval to
propose one child session, as a chip the user starts, for the work described in `$ARGUMENTS`.

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

1. Find the ledger: the slug in `$ARGUMENTS`, else `ledger.sh which`. Its directory is
   `ledger.sh path <slug>`. Read `MEMORY.md`, `LEDGER.md`, the memory files that bear on this scope, the decisions that bind it
   (`ledger.sh decisions <slug>`), and `leads` for the lead's desktop id (second column of the
   first `lead` row).
2. Fill every line of [`brief-template.md`](../../references/brief-template.md) from the ledger
   and the request: `Stop at:` from the ledger's stop point unless the request narrows it; model
   and effort by [`model-routing.md`](../../references/model-routing.md); the ledger path; the
   binding D-numbers; the lead's id for "Ask the lead first"; the chip's title in the
   record-yourself line, so `children.tsv` and the ledger pane show it. When a line cannot be filled from
   the ledger or the request, ask the user rather than guess.
3. **Always propose a chip, never start the session outright.** Call `start_session` with
   `initiation: "own_initiative"`, `context: "fresh"`, the filled brief as `prompt`, a `title`,
   and `model` and `effort` set. The user sees a chip where they change model, effort and
   permission mode before starting it; do not ask them to confirm those in text.
   - **Honor what the request names.** "on fable", "use opus", "high effort" in `$ARGUMENTS` set
     the chip's `model` and `effort` and the brief's `Model:`/`Effort:` lines, and count as the
     human approval `model-routing.md` requires for fable. Otherwise route by `model-routing.md`.
   - `start_session` ignores a `model` above this session's own, so a lead on a lower model
     cannot preselect fable or opus. Still write the requested model on the brief's `Model:` line
     and say in the report line that the user must pick it on the chip.
   - The chip is not a started session, so there is no child id yet. The brief's first bullet
     tells the child to record itself (see the template).
4. Report one line: the chip's title and its `Stop at:`, and the model the chip is set to.
