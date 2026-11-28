---
name: init
description: Start a new project ledger in ~/.claude/ledgers/SLUG/ and make this session its
  lead. Typed by the user as /project:init SLUG TITLE.
disable-model-invocation: true
argument-hint: "<slug> <title>"
allowed-tools: Read, Write, Edit, Glob, Grep, Bash(bash *ledger.sh*), mcp__ccd_directory__request_directory, mcp__ccd_view__show_pane, mcp__ccd_session_mgmt__list_sessions, Agent
---

# Project lead: init

Invoking this skill is the approval to create the ledger named in `$ARGUMENTS`.

The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" <command>`. It identifies the session by
`CLAUDE_CODE_SESSION_ID`, so run it from this session's Bash tool, never from a subagent. What each file holds: [`ledger-files.md`](../../references/ledger-files.md).

1. `ledger.sh init <slug> <title>`. The slug is kebab-case and names the project, not a ticket.
2. Seed it from sources already in context or named by the user: decision logs (keep their
   original D-numbers so existing references stay valid), plan files, PRDs, recent handoffs in
   `.claude/handoffs/`, and the desktop session list for the roster. Copy decisions verbatim as
   `- **D<n>** · <original date or "pre-ledger"> · …` lines; do not paraphrase settled wording.
3. Fill every `LEDGER.md` section, writing `_none_` where something is unknown, never a guess.
4. Join as the lead: `ledger.sh join <slug> lead "<session title>"`, then open the ledger beside the chat as in the `join` skill's step 2.
5. **Publishing.** Read `ledger.sh config publishTarget`. When it is not `disk`, offer to publish
   the decisions through that target's adapter skill (`publish-ledger-to-<target>`, run by a
   subagent (model per [`model-routing.md`](../../references/model-routing.md)), never by the lead).
   Record the user's answer, yes or no, as the ledger's first new decision: `decide <slug> --by
   <user> --kind process "Publish this ledger's decisions to <target> under <parent>" "<why the
   user chose it>"` (or "Keep this ledger on disk only"). Never change who can see a published page.
6. **First plan.** Unless a plan already exists, run the `project-planner` agent with the goal,
   the ledger path and the sources from step 2. Put its workstreams in `LEDGER.md` and its
   decisions-needed in Open questions, and relay those to the user instead of settling them.
7. Tell the user, in one line, to set this session's effort to low: the lead coordinates, and
   `project-planner` carries the high-effort turns (effort: [`model-routing.md`](../../references/model-routing.md)).
