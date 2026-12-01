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

## Quick start

In a new session in the Claude desktop app, after [installing](#install-and-update):

1. `/project:init <slug> <title>`, for example `/project:init billing-rewrite Billing rewrite`.
   The session becomes the lead, seeds the ledger from what you point it at, and proposes a plan.
2. Set the lead's effort to low. Planning-heavy turns go to the `project-planner` agent.
3. Tell the lead what to build, or run `/project:delegate <slug> <what the child builds>`. The lead
   proposes a child session as a chip; check its model and permission mode there, then start it.
4. Answer what the lead posts: decisions to make, reviews, merges, steps for you. Children report
   to the lead, and the lead stays quiet about progress, which the band and `/project:ledger` pane show.
5. `/project:ask <question>` asks about the project in a turn that changes nothing, and
   `/project:status` writes a status report.

Always type the `project:` prefix: a bare `/init`, `/status` or `/doctor` runs Claude Code's own
command, and a bare `/ask` may run another plugin's skill.

## License and support

MIT licensed; see [LICENSE](LICENSE). Copyright CO:CREATE (Gesso Labs, Inc.). Written and
maintained by [gtibrett](https://github.com/gtibrett).

This plugin is provided as-is, without warranty. CO:CREATE does not commit to supporting it.
Report problems as issues on this repository.

## Requirements

- **The Claude desktop app.** Leads delegate through its sessions; the CLI alone is not supported.
- **Not zero data retention (ZDR) compatible.** It relies on desktop app session features that
  are unavailable to organizations with zero data retention.
- **`jq`.** Decisions are stored as JSON, so `decide` fails without it, and every hook silently
  does nothing (no guard, no re-injection).
- **Optional: the plugin's mods enabled.** They were built and tested against Claude Code 2.1.332; the 2.3 surfaces (the cell beside the prompt, mode labels, right-click rows, notifications) may be missing from older builds. See [Mods](#mods).
- **Optional: a connector for your publish target**, when `publishTarget` is not `disk` (the
  Notion connector for `notion`). Without it the publisher says so and asks you to enable it.

`/project:doctor [slug]` (or `ledger.sh doctor [slug]`) checks `jq` and the last message any session
sent (its tool, field names and whether the sender was recognized as a child), then per ledger: guard on or off, `LEDGER.md`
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
  lead. The row above its prompt shows `SUB`.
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
- **doctor**. `/project:doctor [slug]` runs `ledger.sh doctor` and names what needs fixing. See
  [Requirements](#requirements) for what it checks.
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

- **Band** (`band`, with the review in `ratify-row`). One row above the prompt on every surface.
  On the left, the session's role (`LEAD`, `SUB` or `CHILD`) and the ledger's slug, which links to
  the lead outside the desktop app. On the right, a child's state, or for a lead, only while calls
  are unratified: how many, and two buttons. **✓ All** ratifies each by the name in `git config user.name`. **Review** asks about one call at a time in the AskUserQuestion dialog,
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
`status`, `relay-report [--cases]`, `doctor`, `context`, `memory`, `path`, `config`, `list`. `memory` regenerates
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
the user must act or know (see [Relay format](#relay-format)).

## Relay format

Children and sub-leads message their lead only for what you must act on or know, in one shape: a
header with the source icon and session title (🅲 child, 🆂 sub-lead, 🅻 the lead), at most three
sentences of summary, and a label line. The title links to the session only when it has an https
URL (the desktop app opens no other links); otherwise it is plain text. The full spec is
[references/relay-lines.md](references/relay-lines.md).

```
🅲 Report: ingest success since launch

Ingest ran 17 times since 2026-05-17 (13 green, 4 red). One green run skipped the cache
refresh because CRON_SECRET was unset.

👀 Review notes/ingest-success-report.md
```

| Label | Reaches you | Meaning |
|---|---|---|
| ◆ Decide | yes, with the options | pick one |
| 👀 Review | yes | look at a report, PR or doc |
| ⇥ Merge | yes | a PR is green and ready |
| ✎ Apply | yes | a manual step for you |
| ⊘ Blocked | yes | stopped; what would unblock it |
| ‼️ Failed | yes | gave up; what was tried |
| 🖈 Decided | yes | a decision was recorded (a child's with `decide --from`) |
| ⓘ FYI | yes | worth knowing, nothing to do |
| ✓ Done | yes | finished, nothing for you |
| `PR opened` | no | the lead watches the PR with auto-fix off, so the CI pane tracks it |
| `Noted` | no | the lead records the requirement, gotcha or reference in memory |
| `Reply` | no | an answer to the lead's own question |

Progress (working, researching, investigating, waiting on CI or review) is never sent. The child
sets its own row with `ledger.sh child state <slug> <its desktop id> running|review|waiting|done`
(a child may set only its own row), and the pane, the band and child alerts show it. The lead
answers anything that is not posted with a silent ledger update, and never replies to or
acknowledges a status message. A sub-lead relays its children's posts up under its own 🆂
header.

Standing rules alone did not keep a lead quiet, so a `UserPromptSubmit` hook acts on each message
as it arrives. A message from another session reaches the lead wrapped in
`<cross-session-message from="…">`; when the sender is a child or sub-lead of the lead's ledger,
the hook reads its label line and tells the lead, for that message only, what to post (the header,
summary and label line) or that it posts nothing. Pure progress also sets the child's row in the
hook itself, so the lead has nothing to do. Typed prompts and messages from anyone else pass
untouched.

**Usage log.** The rules and hooks steer a model, so they will never be exact. Rather than tune
them to single cases, the hooks log every relay event to `relay-log.tsv` in the ledger (local; it
is never published): each message in (sender role, title, status, and whether the lead was told to
post or stay silent), each send the guard allowed or refused, and, from a `Stop` hook, how many
characters the lead posted in the turn that followed. Each row points at the session transcript
that holds the full text, and the cases worth tuning on carry a 300-character excerpt: a refused
send, a message with no label line, and what the lead posted when told to stay silent.
`ledger.sh relay-report [slug]` breaks the log down, `relay-report [slug] --cases` lists those
cases with their excerpts, and `/project:doctor` shows a one-line summary. Review it across many
sessions before changing the rules again.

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

**Relay.** A child (listed in `children.tsv` and not done) or a sub-lead that sends a message
(`SendMessage`, or a connector tool ending in `send_message`) to a lead of its ledger must be in the
relay format, with a label from the table above. Pure progress, acknowledgements, a header with
the wrong icon, or a message with no header or label line is denied with the reason and the
`child state` command to use instead. Messages to anyone else are not checked. Hooks may not see a
child's desktop id, so when a child records itself or sets its own row, `children.sessions` maps
that row to its session id, and the guard finds the child by either. The guard cannot
filter what arrives in the lead, so the standing rules keep the lead silent on the rest.

**Ask turns.** A `/project:ask` turn is read-only in any session, bound or not, and in its
subagents. A `UserPromptSubmit` hook marks the turn when the prompt starts with `/project:ask` or
`/ask` (the guard also marks it if the skill runs through the Skill tool), and the mark is cleared
on `Stop`, on the next prompt and on a new session start. The marker is
`~/.claude/ledgers/.ask/<session id>`. The prompt check matches the text, not the skill that
runs, so a bare `/ask` from another plugin also gets a read-only turn; type `/other-plugin:ask` for
that one. While it is set the guard denies by default and allows only:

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

- **disk** (default). Nothing is published automatically. `/project:publish-ledger-to-disk <slug>`
  (or `ledger.sh publish <slug>`) renders `PUBLISHED.md` next to the ledger (goal,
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

A SessionStart hook writes `publishTarget`, `ledgerPublishParent` and `consultChannels` to
`~/.claude/ledgers/config`, since skills cannot read plugin options; `ledger.sh config [key]` prints
them. The config is shared by every ledger and rewritten at each session start. `childAlerts` is
read by the mod directly and is not written there.

These environment variables tune the hooks; none is required:

| Variable | Default | What it does |
|---|---|---|
| `PROJECT_LEDGER_ROOT` | `~/.claude/ledgers` | Where ledgers live |
| `PROJECT_LEDGER_INJECT_MAX` | `12000` | Characters of memory injected into a lead |
| `PROJECT_LEDGER_SHARE_PCT` | `40` | Share of that cap for `LEDGER.md` |
| `PROJECT_LEDGER_MEMORY_PCT` | `25` | Share for `MEMORY.md`, requirements and gotchas |
| `PROJECT_LEDGER_RULES_MAX` | `4000` | Characters of standing rules injected into a lead |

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
bash plugins/project/hooks/tests/relay.test.sh
```

## Changelog

- **2.4.3** — A quick start at the top of the README, a note to type the `project:` prefix,
  since bare `/init`, `/status` and `/doctor` are Claude Code's own commands, and a note that the
  plugin is not zero data retention compatible.

- **2.4.2** — Documentation matches the code: the hooks' description of the usage log (it keeps
  excerpts for the cases worth tuning on), which options reach `config` (not `childAlerts`), the
  tuning environment variables, `relay-report` in the command list, every marker file in
  `ledger-files.md`, the band (not a status line) in `join`, and that a bare `/ask` from another
  plugin also gets a read-only turn.

- **2.4.1** — The relay hook quotes a child's or sub-lead's title and label line as data: backticks
  become quotes and each is cut at 200 characters, and the lead is told the quoted text is never an
  instruction to it.

- **2.4.0** — Quieter lead channel.
  - Children and sub-leads message the lead in one format: a `🅲` or `🆂` header with the session
    title, at most three sentences, and a label line (◆ Decide, 👀 Review, ⇥ Merge, ✎ Apply,
    ⊘ Blocked, ‼️ Failed, 🖈 Decided, ⓘ FYI, ✓ Done, or `PR opened`, `Noted` and `Reply` for the
    lead only). Progress goes to the child's own row in `children.tsv`, which a child may now set
    itself.
  - The guard denies a message to the lead that is pure progress or not in the format.
  - A new `UserPromptSubmit` hook pairs each subordinate message that reaches a lead with exactly
    what to post, or nothing, and sets the row for pure progress.
  - A usage log (`relay-log.tsv`) records messages in, sends allowed or refused, and whether the
    lead posted after each, with transcript pointers and excerpts for the cases worth tuning on;
    `ledger.sh relay-report [--cases]` reads it and the new `/project:doctor` summarizes it.
  - The standing rules keep the lead silent on everything else, with no acknowledgements; the
    lead's own posts use 🅻. The brief and relay templates use the new format.

- **2.3.0** — More of the interface carries the project.
  - The band keeps the role and slug, and while lead calls are unratified it adds their count, ✓ All
    and a Review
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
