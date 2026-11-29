---
name: publish-ledger-to-notion
description: Publish a project ledger's decisions (every kind) to a Notion page
  under ledgerPublishParent, one database row per decision. Used by project when
  publishTarget is notion; modes are init, push and backfill, followed by the ledger slug.
argument-hint: "<init|push|backfill> <slug>"
---

# Publish a ledger to Notion

This is the Notion adapter for publishing. Other targets follow the same contract in their own
`publish-ledger-to-<target>` skill (init, push, backfill; `ledger.sh publish` for pending,
stale and marks); see the README's Publishing section.

Invoking this skill is the approval for the mode in `$ARGUMENTS`. The CLI is
`bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh"`.

**The lead makes no Notion calls itself.** It dispatches the `ledger-publisher` agent (Haiku) with
the mode and slug, and relays only the result.
The subagent never runs `decide`.

**Sharing is never touched.** The page inherits the parent's permissions. Do not share it,
change its access, or add guests. Tell the user the URL and leave sharing to them.

## Tools

Use the Notion connector only: `notion-fetch`, `notion-create-pages`, `notion-create-database`
and `notion-update-page`, matched on the tool-name suffix because prefixes differ per environment
(load a deferred tool's schema first). No token, no REST calls, no other skill. If none of these
tools is found, stop and tell the user to enable the Notion connector.

## init `<slug>`

1. `ledger.sh publish <slug> --url`. If it prints a URL, the page exists: report it and stop.
2. `ledger.sh config ledgerPublishParent` gives the parent page URL. If empty or the command
   fails, stop and report that `ledgerPublishParent` is unset. The page ID is the last 32 hex
   characters of the URL.
3. `notion-fetch` the parent page to confirm it is reachable; if it is not, report that and stop.
4. `notion-create-pages` under the parent page, titled with the ledger title, with this content, from `ledger.sh path <slug>` files (heading and paragraph/bullet blocks):
   - **Goal and scope**: `LEDGER.md` sections "Goal and bar for done" and "Scope and non-goals".
   - **Open questions**: the table from "Open questions" (owner, ask whom, where, by when).
   - **Status**: the Children and Merged sections of `STATUS.md` (run `ledger.sh status <slug>`).
   - **Decisions**: a heading only; the database goes under it next.
5. `notion-create-database` under the new page, titled "Decisions", with properties: Decision (title), ID, Date, Why, Accountable, Consulted,
   Superseded by (rich_text), Kind (select: product, architecture, process; blank for an untyped decision), Status (select: Decided,
   Ratified, Unratified, Superseded).
6. `ledger.sh publish <slug> --set-url <page URL>`. Report the URL.

## push `<slug>`

Runs automatically after `ledger.sh decide` records any decision (the
PostToolUse hook tells the lead to dispatch the `ledger-publisher` agent), and on each `status`.

0. If `ledger.sh publish <slug> --url` fails (no page yet), run **init** first, then continue.

1. `ledger.sh publish <slug> --pending` prints one tab-separated line per unpublished decision, of every kind: ID, date, kind, decision, why, Accountable, Consulted, status. If empty,
   report "nothing pending" and stop.
2. `ledger.sh publish <slug> --url` for the page; `notion-fetch` the page to find the Decisions database and its data source.
3. One `notion-create-pages` call for the pending rows, in the Decisions data source, in
   D-number order. Do not rewrite the page body per decision. A blank field stays empty; never
   invent Consulted. Wording is "the user", never a name, and no D-numbers in shipped text.
4. `ledger.sh publish <slug> --mark D<n> …` for the rows created, only after the call succeeded.
5. Superseded rows: `ledger.sh publish <slug> --stale` prints published rows now superseded
   (same fields; the status names the superseding D-number). For each, find its
   row in the Decisions data source and `notion-update-page` it, setting Status to
   Superseded and "Superseded by", then `ledger.sh publish <slug> --mark-superseded D<n> …`.
   Never delete a row.
6. Refresh the page's Status section from `STATUS.md` with `notion-update-page`, replacing the section's content.
7. Report the count pushed.

## backfill `<slug>`

One time per ledger, only on the user's yes for that ledger. Run **init** if there is no page,
then **push**: pending already covers every unpublished decision, process and untyped legacy rows included.
The published ledger is the project's durable record for Claude and the team, so nothing is filtered by kind.
