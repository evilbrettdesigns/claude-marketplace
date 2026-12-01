---
name: leave
description: Remove this session from its project ledger, as a lead or as a child, and detach a
  child from its parent in the sidebar. Leaving as the last lead turns the lead-purity guard off.
  Typed by the user as /project-lead:leave.
disable-model-invocation: true
allowed-tools: Bash(bash *ledger.sh*), mcp__ccd_session_mgmt__detach_session
---

# Project lead: leave

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

1. Run `ledger.sh leave` and report its line. It removes a lead from `leads`, or a child from
   `children.tsv`. The ledger stays on disk; `/project-lead:own` adds the session back.
2. When the line says `as a child`, or this session was started by another session (it is nested
   under a parent in the sidebar), call `mcp__ccd_session_mgmt__detach_session` with
   `session_id: "self"`: the app's "Detach to top level", so the parent stops being told about
   this session's turns and archiving the parent no longer archives it. If the app refuses (the
   session is not a side session, or the user placed it), say so in one line; the user can use
   the sidebar's right-click "Detach to top level".
3. A lead that leaves does not detach its children. To release one, run this skill in the child.
