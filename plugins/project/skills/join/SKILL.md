---
name: join
description: Join this session to an existing project ledger as a lead (or another role), so its
  hooks re-inject the ledger and standing rules and the lead-purity guard applies. Use when the
  user asks this session to lead, rejoin or restore a project ledger.
argument-hint: "<slug> [lead|child] [name] [--parent <lead session id>] [--force]"
allowed-tools: Read, Bash(bash *ledger.sh*), mcp__ccd_directory__request_directory, mcp__ccd_view__show_pane
---

# Project lead: join

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

0. **A child joins with role `child`** (`ledger.sh join <slug> child`): it adds a row to
   `children.tsv`, keyed by this session's desktop id, so the band above the prompt shows `CHILD`, the
   slug and its state, and the lead sees it. It never becomes a lead and the guard does not apply. Then ask the user
   to nest it under the lead in the sidebar: right-click this session, **Move under**, pick the
   lead's session. The app has no tool for that move, so it is the user's click; say which lead
   to pick. Skip steps 1 and 2 for a child.
1. `ledger.sh join <slug> lead "<session title>"` (another role in place of `lead` when asked).
   A lead started by another lead of the same ledger adds `--parent <that lead's CLAUDE_CODE_SESSION_ID>`;
   the band then labels it `SUB`. Tell the user to nest it under that parent with
   **Move under** in the sidebar menu (no tool does it for them).
   It refuses a session listed in the ledger's `children.tsv`: a child that joins as a lead would
   write decisions and the guard would stop its build work. Pass `--force` only when the user
   says this child should become a lead.
2. **Open the ledger beside the chat** (desktop app only; skip silently where these tools are
   absent). Grant the ledger root, the parent of `ledger.sh path <slug>`, with
   `mcp__ccd_directory__request_directory` so its files open by a click in this session, then
   open `<dir>/LEDGER.md` with `mcp__ccd_view__show_pane` (`pane: "file"`). If the app refuses the
   grant ("could not be resolved"), skip this step and carry on: the ledger pane and the band do
   not need it. The grant lasts for the session, so a restarted lead runs **join** again.
3. Report the path. The standing rules already arrive from the plugin's SessionStart hook, on
   startup, resume and compaction; a lead that joins mid-session gets them at the next one. To
   apply them now, read `hooks/lead-rules.md` in the plugin root once.
