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
2. Seed it from sources already in context or named by the user: decision logs (including a
   1.x ledger's `DECISIONS.md`), plan files, PRDs and the desktop session list for the roster.
   Record each existing decision with `ledger.sh decide <slug> --id D<n> --date <original date or
   pre-ledger> --by <who> "<decision>" "<why>"`, keeping its original D-number so existing
   references stay valid. Copy the wording verbatim; do not paraphrase settled decisions.
3. Fill every `LEDGER.md` section, writing `_none_` where something is unknown, never a guess.
   Put what the sources say the project must do in `memory/requirements.md`, known traps in
   `memory/gotchas.md`, and the glossary and links in `memory/reference.md`, then run
   `ledger.sh memory <slug>` to refresh the `MEMORY.md` index.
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
