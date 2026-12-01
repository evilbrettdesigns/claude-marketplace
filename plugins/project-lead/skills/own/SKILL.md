---
name: own
description: Make this session own part of a project ledger, as its lead, a sub-lead for one phase,
  or a child, so the hooks re-inject the ledger and standing rules and the lead-purity guard
  applies. Use when the user asks this session to lead, pick up, take over or restore a project or
  one of its phases.
argument-hint: "<slug> [lead|child] [name] [--parent <lead session id>] [--force]"
allowed-tools: Read, Bash(bash *ledger.sh*), mcp__ccd_directory__request_directory, mcp__ccd_view__show_pane
---

# Project lead: own

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

0. **A child** (`ledger.sh own <slug> child`) adds a row to `children.tsv`, keyed by this session's
   desktop id, so the band above the prompt shows `CHILD`, the slug and its state, and the lead
   sees it. It never becomes a lead and the guard does not apply. Then ask the user to nest it
   under the lead in the sidebar: right-click this session, **Move under**, pick the lead's
   session. The app has no tool for that move, so it is the user's click; say which lead to pick.
   Skip steps 1 and 2 for a child.
1. **A lead** runs `ledger.sh own <slug> lead "<session title>"`. **A sub-lead** owns one phase
   that runs in parallel: it adds `--parent <the primary lead's CLAUDE_CODE_SESSION_ID>`, and the
   band labels it `SUB`. Tell the user to nest a sub-lead under its parent with **Move under** in
   the sidebar menu (no tool does it for them). Either way the session is bound to the ledger's
   decision log and may record and ratify there.
   It refuses a session listed in the ledger's `children.tsv`: a child that becomes a lead would
   write decisions and the guard would stop its build work. Pass `--force` only when the user
   says this child should become a lead.
2. **Open the ledger beside the chat** (desktop app only; skip silently where these tools are
   absent). Grant the ledger root, the parent of `ledger.sh path <slug>`, with
   `mcp__ccd_directory__request_directory` so its files open by a click in this session, then
   open `<dir>/LEDGER.md` with `mcp__ccd_view__show_pane` (`pane: "file"`). If the app refuses the
   grant ("could not be resolved"), skip this step and carry on: the ledger pane and the band do
   not need it. The grant lasts for the session, so a restarted lead runs **own** again.
3. Report the path. The standing rules already arrive from the plugin's SessionStart hook, on
   startup, resume and compaction; a lead that takes over mid-session gets them at the next one.
   To apply them now, read `hooks/lead-rules.md` in the plugin root once.
