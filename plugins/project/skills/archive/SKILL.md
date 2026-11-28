---
name: archive
description: Archive a lead's finished child sessions in one pass - every owned PR merged or
  closed, not running, not waiting on the user, no stacked PR depending on it. Lead only. Use
  when the user asks a lead to clean up finished children.
argument-hint: "[--dry-run]"
allowed-tools: Read, Bash(bash *ledger.sh*), mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__get_session, mcp__ccd_session_mgmt__archive_session, mcp__ccd_pr__get_status, Agent
---

# Project lead: archive

Lead only: stop with one line when `ledger.sh which` prints nothing or this session's row in the
ledger's `leads` is not a `lead` (`ledger.sh archived` refuses anyway). Invoking this skill without `--dry-run` is the approval to
archive.

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent.

Archives finished children in one pass. The app's `auto_archive_on_pr_close` is not enough: it
watches one bound PR per session, while a child can own several PRs (or none) and a stacked PR
can still depend on its branch.

1. `list_sessions` with `linked: true` for the children, and `get_session` where state is unclear.
2. Each child's PRs: its bound PR (the `pr` column of `children.tsv`, usually empty), every PR
   named in its `LEDGER.md` row, and every PR on its `branch` column. Some own several, some none.
3. One request to `lead-runner` (code-host lookups are calls the guard denies the lead), per
   child with a repo and branch: every PR (or merge request) whose head is that branch, in any
   state, plus each named PR, returning number, state and base. For each archive candidate, also
   the open PRs whose base is that branch: any hit is a stacked dependent. `lead-runner` uses
   whatever reaches the repo's code host, for example `gh pr list --repo <repo> --head <branch>
   --state all` on GitHub or `glab mr list --source-branch <branch>` on GitLab.
4. **Archive** a child only when all hold: every owned PR is merged or closed; it is not
   running; it is not waiting on the user; and no open PR is based on its branch. A child that
   owns no PR is archived only when it has no branch to look up (nothing could be open) and its
   row says done; with a branch but no PR found, skip it as unknown.
5. List every other child as **skipped** with the reason: open PR, running, waiting on the user,
   a stacked PR depends on it, unknown PR state, row not done. A child you cannot classify is skipped.
6. `--dry-run` stops here and prints the archive and skip lists. Otherwise call `archive_session`
   for each archive child, then run `ledger.sh archived <slug> <session id>...` with only the ids
   whose call succeeded (pass ids; names alone leave `children.tsv` unmarked). It drops those rows
   from `LEDGER.md`'s Sessions table when there is one, adds one `Archived <date>: names` line,
   and marks `children.tsv` rows archived. It refuses a session that is not a lead and the lead's
   own id. The guard lets the lead archive any session; archiving is undoable by the user.
7. Report one line each: archived, skipped (with reasons), still open.

