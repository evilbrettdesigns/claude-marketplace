# project

Run a whole project by talking to one lead session. A ledger on disk (`~/.claude/ledgers/<slug>/`)
is the project's memory: one durable, shared record of requirements, decisions, gotchas and state,
indexed by a `MEMORY.md` the way Claude indexes its own memory. The lead plans, decides and
coordinates; child sessions build. Hooks inject the memory and the lead's standing rules on every
start and compaction, so the lead keeps its session id and never needs `/clear`.

It does not assume an issue tracker, docs tool or code host. Tickets, pages and PRs are read
through whatever connectors or CLIs your sessions already have (Linear, Jira, Notion, Confluence,
GitHub, GitLab and so on). The few built-in integrations are optional and named below.

The plugin is self-contained: it needs no other plugin, and its hooks and CLI use only `bash`,
standard Unix tools and `jq`.

## License and support

MIT licensed; see [LICENSE](LICENSE). Copyright CO:CREATE (Gesso Labs, Inc.). Written and
maintained by [gtibrett](https://github.com/gtibrett).

This plugin is provided as-is, without warranty. CO:CREATE does not commit to supporting it.
Report problems as issues on this repository.

## Requirements

- **The Claude desktop app.** Leads delegate through its sessions; the CLI alone is not supported.
- **`jq`.** Decisions are stored as JSON, so `decide` fails without it, and every hook silently
  does nothing (no guard, no re-injection).
- **Optional: the plugin's mods enabled.** They were built and tested against Claude Code 2.1.332; the 2.3 surfaces (the cell beside the prompt, mode labels, right-click rows, notifications) may be missing from older builds. See [Mods](#mods).
- **Optional: a connector for your publish target**, when `publishTarget` is not `disk` (the
  Notion connector for `notion`). Without it the publisher says so and asks you to enable it.

`ledger.sh doctor [slug]` checks `jq`, then per ledger: guard on or off, `LEDGER.md`
size against its injection share, the decision count, standing rules size and `children.tsv`.
It is read-only and never fails on a missing dependency.

## Network calls

None by the hooks or the CLI. Publishing to a target other than `disk`
goes through that target's connector (Notion for `notion`), only when you configure it.

## Install and update

```bash
claude plugin install project@gtibrett
```

To update, refresh the marketplace first; without it the update finds nothing new.

```bash
claude plugin marketplace update gtibrett
claude plugin update project@gtibrett
```

Then restart Claude Code. A running session keeps the hooks and mods it started with.

## Roles

- **Lead.** Owns a ledger: records decisions, delegates work, relays questions to the user. Gets
  the standing rules, the ledger re-injection and the guard.
- **Sub-lead.** A lead joined with `--parent <lead session id>`, for multi-phase projects whose
  phases run in parallel. Each sub-lead manages its own phase with a context local to that
  phase, shares the ledger so it stays aware of the whole project, and reports to the primary
  lead. Its status line shows `SUB` and links to the parent.
- **Child.** A session that builds one piece and reports back. Listed in `children.tsv`, never
  writes decisions.

## Skills

Each is run as `/project:<name>`. The CLI behind them is `hooks/ledger.sh`; it identifies the
session by `CLAUDE_CODE_SESSION_ID`, so run it from the session's own Bash tool.

- **init** (typed by the user). `/project:init <slug> <title>` creates the ledger, seeds it from
  decision logs, plans and the session list you point it at, joins the session as lead, offers
  publishing if `publishTarget` is not `disk`, and runs `project-planner` for the first plan.
  Afterward set the lead's effort to low; `project-planner` carries the high-effort turns.
- **join**. `/project:join <slug> [lead|child] [name] [--parent <lead session id>] [--force]` adds
  the current session to an existing ledger, as `lead` by default. `child` records it in
  `children.tsv`; nest it under the lead with the sidebar's **Move under**. It refuses a session
  listed in `children.tsv` as a lead unless `--force`. A session leads one ledger at a time.
- **leave** (typed by the user). Removes the session from its ledger, as a lead or as a child,
  and detaches a child to top level in the sidebar. When the last lead leaves, the guard turns
  off. The ledger stays on disk.
- **delegate**. `/project:delegate <slug> <what the child builds>` proposes a child session as a
  chip (change model, effort and permission mode there, then start it) with the
  [brief template](references/brief-template.md) filled from the ledger.
- **status**. Writes `STATUS.md` from `children.tsv` (children with title and state, done
  children to archive, unratified decisions, unpublished decisions) and adds model, effort and
  state from the session list. `STATUS.md` is generated and never injected. It reads no PR state:
  the lead watches each child's PR with auto-fix off, so the app's CI pane tracks it, and
  auto-fix stays with the child that opened the PR.
- **archive** (lead only). `/project:archive [--dry-run]` archives children whose PRs are all
  merged or closed, skipping running children, children waiting on the user, and children with a
  stacked PR based on their branch.
- **ask** (typed by the user). `/project:ask <question>` answers a question about the project
  from the ledger, its memory and reads, in a turn that changes nothing: no edits or writes (the
  ledger and memory included), no child sessions, no messages to other sessions, no state
  changes. The guard enforces it for the rest of the turn; see [Guard](#guard). If the answer
  shows something that should change, the lead names it so you can ask in a normal message.
- **ledger** (typed by the user). Opens or closes the ledger pane beside the chat. It has two
  tabs, like the Threads and Context panes of Claude Projects, each made of collapsible groups
  with counts. **Children**: Waiting on you, Working, Ready for review and Done (collapsed), then
  sub-leads. Each row has a state icon, the child's title and a line with its ticket, model and
  state; outside the desktop app the title links to the child's session.
  **Context**: Memory (each file with its type and age), Unratified lead calls, Open questions
  (from `LEDGER.md`, each with a stable ID such as Q3 that you can refer to), Current decisions as a table, and the ledger (its path, the guard and the
  published page). Each unratified lead call has two buttons on the right: **✓** ratifies it
  (`ledger.sh ratify`, by the name in `git config user.name`), and **⨉** challenges it by
  sending the call and its recorded reason to the lead, which lays out the context and asks
  what you would change. A memory file opens inside the pane, since the desktop app will not open files outside a
  session's folders and the ledger lives under `~/.claude`. PR state is not shown: the app's CI pane tracks the PRs the lead watches. Without
  the mod, it opens `MEMORY.md` in the Files pane.

## Mods

The plugin's hooks module draws these. Each one shows only in a session bound to a ledger.

- **Role label** (`statusline`). The session's role in its ledger: `LEAD`, `SUB` or `CHILD`. The
  `roleLabel` option picks where it shows on the terminal and the desktop Code tab: `beside` (the
  default) is a small cell to the right of the prompt holding the role alone; `mode` adds it to the
  footer's mode labels, as in `auto | LEAD`; `band` is the row above the prompt with the slug, a
  link to the lead outside the desktop app, and a child's state. Mobile and VS Code have neither
  the cell nor the mode labels, so there the band row shows whatever the option says.
- **Ratify row** (`ratify-row`). A row above the prompt that shows only while a lead call is
  unratified: how many, their IDs, and two buttons. **Ratify all** ratifies each by the name in
  `git config user.name`. **Review** asks about one call at a time in the AskUserQuestion dialog,
  with the decision, its recorded reason, its kind, who is accountable, its date and the decision it
  replaces. **Ratify** ratifies it; **Challenge** sends it to the lead, as the pane's ⨉ does, and
  ends the review; an answer typed under Other goes to the lead as your note on that call. The
  dialog's own **Skip** button (or closing it) leaves the call unratified for you to come back to
  and moves to the next one. A skip is never consent: nothing is sent to the lead, the question
  says so, and a standing rule tells the lead not to decide a call you skipped.
- **Right-click to memory** (`memory-menu`). In the desktop app, right-click selected text in a
  lead session for **Record as decision**, **Save as gotcha** or **Save as requirement**. The pick
  hands the quote to the lead, which records it with `ledger.sh decide` or adds a bullet to
  `memory/gotchas.md` or `memory/requirements.md`, and asks you when the why or the owner is
  unclear.
- **Child alerts** (`child-alerts`). When a child turns blocked (waiting on you) or done, the
  primary lead raises a native notification through your notification settings. It comes from the
  lead session, so clicking it opens the lead. Sub-leads raise none. The lead looks at
  `children.tsv` after each of its own Bash calls and every 20 seconds while idle (a file stat; it
  reads the file only when it changed). The `childAlerts` option turns them off. A surface that
  cannot raise a notification shows a toast instead.
- **Ledger pane** (`ledger-pane`). See the `ledger` skill above. Minimized in the desktop app, the
  pane is a widget with a two-line glance: the slug, then children done, children waiting on you,
  unratified calls and open questions.

## Ledger files

See [ledger-files.md](references/ledger-files.md). In short: `MEMORY.md` indexes the memory;
`LEDGER.md` is the state file; `memory/` holds requirements, gotchas, reference (glossary and
links) and any subject the lead adds, each with `name`, `description` and `type` frontmatter;
`decisions.jsonl` is the append-only decision log and `DECISIONS.md` is rendered from it; `leads`
and `children.tsv` are the rosters. Only leads write memory; children send facts to the lead. `PROJECT_LEDGER_ROOT` moves the
ledger root.

`ledger.sh` commands: `init`, `join`, `leave`, `delegate`, `which`, `decide`, `ratify`,
`decisions [--current|--unratified|--all]`, `child add|done|state`, `archived`, `publish`,
`status`, `doctor`, `context`, `memory`, `path`, `config`, `list`. `memory` regenerates
`MEMORY.md` and `DECISIONS.md`, re-seeds a missing typed file, and gives each open question in
`LEDGER.md` without an ID the next `Q<n>` (IDs are never reused; `questions-seq` keeps the last). `decide` and `ratify` refuse sessions not listed as leads;
`ratify` appends a line and never edits the original decision. `decide --id D<n> --date <date>`
imports a decision from an older log under its original number.

## Standing rules

For a bound lead, a SessionStart hook injects `hooks/lead-rules.md` on startup, resume and
compaction, as its own context so it never competes with the ledger for space (cap
`PROJECT_LEDGER_RULES_MAX`, default 4000 characters). The rules: stay pure and delegate building;
send lookups to `lead-runner`; run `project-planner` for planning-heavy turns; delegates never
record decisions; record requirements, gotchas and references in memory the turn they are learned;
watch each child's PR with auto-fix off and leave auto-fix to the child; every question to the user follows the
[relay template](references/relay-template.md); record settled decisions the same turn; never
suggest `/clear`; answer automated events with a silent ledger update, and post one line only when
the user must act.

## Guard

When a ledger has a `purity-guard` file (created when a lead joins, removed when the last lead
leaves), a `PreToolUse` hook stops the lead and its subagents (which share its session id) from
building: no Edit, MultiEdit, Write or NotebookEdit outside the ledger root, `.claude/plans/`, the
session scratchpad and the memory directory, and no `git commit`, `git push`, `gh pr create` or
`glab mr create`. The denial tells the lead to delegate to a child.

It is a guard rail, not a sandbox: writes through other Bash routes (`bash -c`, `make`, scripts)
are not caught, and without `jq` it allows everything. Lookups are not blocked; the standing
rules send them to `lead-runner` (Haiku, no file-edit tools) to keep the lead's context small.
`ledger.sh leave`, or deleting `purity-guard`, turns the guard off.

**Ask turns.** A `/project:ask` turn is read-only in any session, bound or not, and in its
subagents. A `UserPromptSubmit` hook marks the turn when the prompt starts with `/project:ask` or
`/ask` (the guard also marks it if the skill runs through the Skill tool), and the mark is cleared
on `Stop`, on the next prompt and on a new session start. The marker is
`~/.claude/ledgers/.ask/<session id>`. While it is set the guard denies by default and allows only:

- `Read`, `Grep`, `Glob`, `LS`, `NotebookRead`, `WebFetch`, `WebSearch`, `ToolSearch`, `Skill`,
  and `Agent` without a worktree (its subagents meet the same policy);
- connector tools whose name has a read word (get, list, read, search, fetch, query, view, …)
  and no write word (create, update, delete, start, send, merge, …), so `list_sessions` passes and
  `start_session` does not;
- Bash commands built only from plain reads (`cat`, `grep`, `rg`, `ls`, `find` without
  `-delete` or `-exec`, `jq`, `git log|show|diff|status|blame|…`, `gh pr|issue|repo|run view|list|…`,
  `gh api` as a GET, and `ledger.sh which|decisions|path|config|list|doctor`), with no output
  redirection except to `/dev/null`. Commands inside `$( )` and backticks are checked too.

Like the purity guard it is a guard rail: a read-only command list cannot see everything a
program might do, so it refuses anything it does not recognize rather than trying to.

## Compaction

- **PreCompact** tells the summarizer the ledger holds settled facts, so the summary keeps only
  the live thread.
- **SessionStart (startup, resume, compact)** injects a lead's memory: `MEMORY.md`, `LEDGER.md`,
  `memory/requirements.md`, `memory/gotchas.md` and the newest current decisions, capped at
  `PROJECT_LEDGER_INJECT_MAX` characters (default 12000). `LEDGER.md` gets
  `PROJECT_LEDGER_SHARE_PCT` of that (default 40%), the index and memory files
  `PROJECT_LEDGER_MEMORY_PCT` (default 25%), and decisions the rest. A child listed in
  `children.tsv` (matched by `CLAUDE_CODE_HOST_SESSION_ID`) gets the index and where to send
  new facts.

## Publishing

`publishTarget` chooses where decisions go. `disk` is built in; every other target is an adapter
skill named `publish-ledger-to-<target>`, and `notion` is the one that ships. Adapters never change
who can see a page.

- **disk** (default). `ledger.sh publish <slug>` renders `PUBLISHED.md` next to the ledger (goal,
  open questions, decisions table, children). Copy or symlink it into a repository to keep it in
  git; the plugin never commits it.
- **notion.** With `ledgerPublishParent` set to a Notion page URL, the `publish-ledger-to-notion`
  skill creates a page with a Decisions database and writes one row per decision, marks
  superseded rows and refreshes the page's Status section. Modes: `init`, `push`, and `backfill`.
  After each decision, `ledger.sh decide` tells the lead to dispatch the `ledger-publisher` agent
  (Haiku), which runs `push`, so no lead turn is spent on it.

To add a target (Confluence, Google Docs, a wiki in a repository), write a
`publish-ledger-to-<target>` skill with the same `init`, `push` and `backfill` modes, built on
`ledger.sh publish --pending`, `--stale`, `--mark`, `--mark-superseded` and `--url`, and add the
value to `publishTarget`'s options. `ledger-publisher` picks it up by name.

## Options

Set under the `project@gtibrett` key in plugin options:

| Option | Default | What it does |
|---|---|---|
| `publishTarget` | `disk` | `disk`, or an adapter such as `notion` |
| `ledgerPublishParent` | empty | Page or folder the published ledger goes under (a Notion page URL for `notion`); empty publishes nowhere but disk |
| `consultChannels` | empty | Comma-separated channels to consult people in, in order (for example `comment,#project,dm`) |
| `childAlerts` | on | Notify the primary lead when a child turns blocked or done |
| `roleLabel` | `beside` | Where the role shows on the terminal and desktop: `beside`, `mode` or `band` |

A SessionStart hook writes them to `~/.claude/ledgers/config`; `ledger.sh config [key]` prints them.

## Agents

| Agent | What it does |
|---|---|
| `project-planner` | Read-only Opus planner for a lead's planning-heavy turns |
| `lead-runner` | Haiku lookups for a bound lead |
| `ledger-publisher` | Haiku publisher for the configured `publishTarget` |

## Tests

```bash
claude plugin test plugins/project
bash plugins/project/hooks/tests/ledger.test.sh
bash plugins/project/hooks/tests/lead-guard.test.sh
bash plugins/project/hooks/tests/ask-mode.test.sh
```

## Changelog

- **2.3.0** — More of the interface carries the project.
  - The role moves out of the band: by default a cell beside the prompt shows `LEAD`, `SUB` or
    `CHILD`, and `roleLabel: mode` shows it in the footer as `auto | LEAD` instead. `band` keeps
    the 2.2 row. Mobile and VS Code keep the row.
  - A ratify row above the prompt while lead calls are unratified, with Ratify all and a Review
    that asks one AskUserQuestion per call. Skipping one (the dialog's Skip button) leaves it
    unratified; a new standing rule says a skip is never consent, and the rules cap is now 4000.
  - Right-click rows in the desktop app record selected text as a decision, gotcha or requirement.
  - Child alerts: a native notification in the primary lead when a child turns blocked or done,
    with a `childAlerts` option to turn them off.
  - The minimized pane (a desktop widget) shows a glance instead of the full pane.

- **2.2.0** — `/project:ask`, a read-only turn.
  - The new `ask` skill answers a question about the project from the ledger, its memory and
    reads, and never starts a child, writes code, edits the ledger or changes any state.
  - The guard enforces it: `ask-mode.sh` marks the turn from the prompt and clears it on `Stop`,
    and while it is marked `pretooluse-lead-guard.sh` allows only the reads listed under Guard.

- **2.1.0** — The ledger becomes the project's memory, and the pane matches Claude Projects.
  - `MEMORY.md` indexes the ledger the way Claude indexes its own memory, over `LEDGER.md` (state),
    `DECISIONS.md` and typed files in `memory/`: `requirements.md`, `gotchas.md` and
    `reference.md` (the glossary and links, moved out of `LEDGER.md`), plus any subject the lead
    adds. `ledger.sh memory` regenerates the index and seeds the typed files, so a 2.0 ledger
    upgrades on its first start.
  - Leads get the memory on startup and resume as well as compaction (default cap 12000
    characters). Children listed in `children.tsv` get the index and send new facts to the lead.
  - The ledger pane has Children and Context tabs with collapsible groups and counts, row icons,
    an in-pane reader for memory files, and Ratify and Challenge buttons on unratified calls.
  - `DECISIONS.md` is a table; `ledger.sh decisions` still prints one decision per line.
  - PR state is gone from `status`, `doctor` and the pane, and `gh` is no longer used. The lead
    watches each child's PR with auto-fix off so the app's CI pane tracks it; auto-fix stays with
    the child that opened it.
  - `children.tsv` gains a title column; `ledger.sh child state` sets running, waiting, review or
    done.
- **2.0.0** — First release in the `gtibrett` marketplace, slimmed and self-contained.
  - Decisions are stored in `decisions.jsonl`; `DECISIONS.md` is generated from it. `decide --id
    --date` imports decisions from an older log, so a 1.x ledger is brought over by having the
    lead re-record its `DECISIONS.md` rows (`doctor` flags a ledger that needs it).
  - The guard only stops a lead from building (edits, commits, pushes, new PRs). The allowlist
    of a lead's own calls is gone; the standing rules send lookups to `lead-runner`.
  - Removed: compaction handoff capture, `INBOX.md` and `/project:sync`, which relied on another
    plugin; the statusline token count, `Compact` button, `CONTEXT.<sid>` files and the
    `leadCompactTokens` option; the PostToolUse publish hook (`decide` prints the note itself,
    and python3 is no longer used).
  - The ledger pane reads the published page's URL from `publish`.
