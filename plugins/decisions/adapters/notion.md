# Publish adapter: Notion

Publishes a decision log to a Notion page under `publishParent`, one database row per decision.
Every adapter follows this contract: modes `init`, `push` and `backfill`, followed by the slug, and
`decisions.sh publish <slug> --pending|--stale|--mark|--mark-superseded|--url|--set-url` for state.
An adapter for another tool can ship as a skill named `publish-decisions-to-<target>` in any plugin
or in the user's own skills; see the README's Publishing section.

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh"`.

**Sharing is never touched.** The page inherits the parent's permissions. Do not share it, change
its access, or add guests. Report the URL and leave sharing to the user.

## Tools

Use the Notion connector only: `notion-fetch`, `notion-create-pages`, `notion-create-database` and
`notion-update-page`, matched on the tool-name suffix because prefixes differ per environment (load
a deferred tool's schema first). No token, no REST calls. If none of these tools is found, stop and
report that the Notion connector is not enabled.

## init `<slug>`

1. `decisions.sh publish <slug> --url`. If it prints a URL, the page exists: report it and stop.
2. `decisions.sh config publishParent` gives the parent page URL. If it is empty, stop and report
   that `publishParent` is unset. The page ID is the last 32 hex characters of the URL.
3. `notion-fetch` the parent page to confirm it is reachable; if it is not, report that and stop.
4. `notion-create-pages` under the parent page, titled "Decisions: <title>" (the `title` file in the
   directory `decisions.sh path <slug>` prints), with one short paragraph saying the database below is
   generated from the decision log.
5. `notion-create-database` under the new page, titled "Decisions", with properties: Decision
   (title), ID, Date, Why, Accountable, Consulted, Superseded by (rich_text), Kind (select: product,
   architecture, process; blank for an untyped decision), Status (select: Decided, Ratified,
   Unratified, Superseded).
6. `decisions.sh publish <slug> --set-url <page URL>`. Report the URL.

## push `<slug>`

0. If `decisions.sh publish <slug> --url` fails (no page yet), run **init** first, then continue.
1. `decisions.sh publish <slug> --pending` prints one tab-separated line per unpublished decision:
   ID, date, kind, decision, why, Accountable, Consulted, status. If empty, skip to step 5: an
   earlier push may have created a replacement but failed to update the row it superseded.
2. `notion-fetch` the page to find the Decisions database and its data source.
3. One `notion-create-pages` call for the pending rows, in the Decisions data source, in D-number
   order. A blank field stays empty; never invent Consulted.
4. `decisions.sh publish <slug> --mark D<n> …` for the rows created, only after the call succeeded.
5. `decisions.sh publish <slug> --stale` prints published rows now superseded (same fields; the
   status names the superseding D-number). For each, `notion-update-page` its row, setting Status
   to Superseded and "Superseded by", then `decisions.sh publish <slug> --mark-superseded D<n> …`.
   Never delete a row.
6. Report the counts pushed and updated, or "nothing pending" when both lists were empty.

## backfill `<slug>`

One time per log, only on the user's yes for that log. Run **init** if there is no page, then
**push**: pending already covers every unpublished decision.
