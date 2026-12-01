# project-lead

Run a whole project by talking to one lead session on your own machine. A ledger on disk
(`~/.claude/ledgers/<slug>/`) is the project's memory: one durable, shared record of requirements,
gotchas and state, indexed by a `MEMORY.md` the way Claude indexes its own memory. Its decisions
live in the [decisions](../decisions/README.md) plugin's log of the same name. The lead plans, decides and
coordinates; child sessions build. Hooks inject the memory and the lead's standing rules on every
start and compaction, so the lead keeps its session id and never needs `/clear`.

It does not assume an issue tracker, docs tool or code host. Tickets, pages and PRs are read
through whatever connectors or CLIs your sessions already have (Linear, Jira, Notion, Confluence,
GitHub, GitLab and so on). The few built-in integrations are optional and named below.

It depends on one plugin, `decisions` from the same marketplace, which Claude Code installs with
it. Its hooks and CLI use only `bash`, standard Unix tools and `jq`.

**With Claude Projects.** Projects runs this kind of work in the cloud: a coordinator, threads,
project memory and PR watching. This plugin is for the work Projects does not cover: lead and
child sessions on your machine, in your checkout, with your local tools. It supplements Projects
and does not replace it, so inside a project it turns itself off: its hooks and mods do nothing,
and `init`, `own`, `delegate` and `child` say why and stop. It detects a project session by
`CLAUDE_CODE_PROJECTS_SESSION=1`, which Claude Code sets in project threads but does not document
(seen in cloud threads; a "Work locally" thread is unverified). `PROJECT_LEAD_IN_PROJECTS=1` keeps
the plugin on in a project, and `=0` turns it off everywhere.

## Quick start

In a new session in the Claude desktop app, after [installing](#install-and-update):

1. `/project-lead:init <slug> <title>`, for example `/project-lead:init billing-rewrite Billing rewrite`.
   The session becomes the lead, seeds the ledger from what you point it at, and proposes a plan.
2. Set the lead's effort to low. Planning-heavy turns go to the `project-planner` agent.
3. Tell the lead what to build, or run `/project-lead:delegate <slug> <what the child builds>`. The lead
   proposes a child session as a chip; check its model and permission mode there, then start it.
4. Answer what the lead posts: decisions to make, reviews, merges, steps for you. Children report
   to the lead, and the lead stays quiet about progress, which the band and the
   `/project-lead:status` pane show.
5. Decisions go to the decision log: `/decisions:ask <question>` asks about them in a turn that
   changes nothing, and the ratify row above the prompt confirms calls the lead made.

Always type the `project-lead:` prefix: a bare `/init` or `/status` runs Claude Code's own command.

## License and support

MIT licensed; see [LICENSE](LICENSE). Copyright CO:CREATE (Gesso Labs, Inc.). Written and
maintained by [gtibrett](https://github.com/gtibrett).

This plugin is provided as-is, without warranty. CO:CREATE does not commit to supporting it.
Report problems as issues on this repository.

## Requirements

- **The Claude desktop app.** Leads delegate through its sessions; the CLI alone is not supported.
- **Not zero data retention (ZDR) compatible.** It is not supported for organizations with zero
  data retention.
- **The `decisions` plugin.** Installed with this one. It must have started once (any new session)
  before `init`, so this plugin can find its CLI.
- **`jq`.** Without it every hook does nothing (no guard, no re-injection); a session start says so.
- **Optional: the plugin's mods enabled.** They were built and tested against Claude Code 2.1.332; the 2.3 surfaces (the cell beside the prompt, mode labels, right-click rows, notifications) may be missing from older builds. See [Mods](#mods).


## Network calls

None by the hooks or the CLI. Publishing decisions is the decisions plugin's; see its README.

## Install and update

```bash
claude plugin install project-lead@gtibrett
```

To update, refresh the marketplace first; without it the update finds nothing new.

```bash
claude plugin marketplace update gtibrett
claude plugin update project-lead@gtibrett
```

Then restart Claude Code. A running session keeps the hooks and mods it started with.

**From the `project` plugin (2.x).** Uninstall `project@gtibrett` and install `project-lead@gtibrett`.
Ledgers stay where they are. On a lead's first start, each ledger's decisions move to the
decision log of the same slug (`~/.claude/decisions/<slug>/`), with their publish state, and the
old files are kept as `.pre-split.*` in the ledger. A ledger whose slug already has a decision log
with decisions is left alone for you to reconcile.

## Roles

- **Lead.** Owns a ledger: records decisions in its log, delegates work, relays questions to the
  user. Gets the standing rules, the ledger re-injection and the guard, and is the only kind of
  session that may record or ratify in the ledger's decision log.
- **Sub-lead.** A lead that owns one phase, with `--parent <lead session id>`, for multi-phase projects whose
  phases run in parallel. Each sub-lead manages its own phase with a context local to that
  phase, shares the ledger so it stays aware of the whole project, and reports to the primary
  lead. The row above its prompt shows `SUB`.
- **Child.** A session that builds one piece and reports back. Listed in `children.tsv`, never
  writes decisions.

## Skills

Each is run as `/project-lead:<name>`. The CLI behind them is `hooks/ledger.sh`; it identifies the
session by `CLAUDE_CODE_SESSION_ID`, so run it from the session's own Bash tool.

- **init** (typed by the user). `/project-lead:init <slug> <title>` creates the ledger and the
  decision log of the same slug, seeds them from decision logs, plans and the session list you
  point it at, makes the session the lead, and runs `project-planner` for the first plan.
  Afterward set the lead's effort to low; `project-planner` carries the high-effort turns.
- **own**. `/project-lead:own <slug> [lead|child] [name] [--parent <lead session id>] [--force]`
  makes the current session own part of an existing ledger: its lead (the default), a sub-lead
  for one phase (`--parent`), or a child. `child` records it in `children.tsv`; nest it under the
  lead with the sidebar's **Move under**. It refuses a session listed in `children.tsv` as a lead
  unless `--force`. A session leads one ledger at a time.
- **leave** (typed by the user). Removes the session from its ledger, as a lead or as a child,
  and detaches a child to top level in the sidebar. When the last lead leaves, the guard turns
  off and the decision log takes records from any session again. The ledger stays on disk.
- **delegate**. `/project-lead:delegate <slug> <what the child builds>` proposes a child session as
  a chip (change model, effort and permission mode there, then start it) with the
  [brief template](references/brief-template.md) filled from the ledger.
- **status** (typed by the user). Opens or closes the ledger pane beside the chat; the pane is the
  project's status. It has two tabs, like the Threads and Context panes of Claude Projects, each
  made of collapsible groups with counts. **Children**: Waiting on you, Working, Ready for review
  and Done (collapsed), then sub-leads. Each row has a state icon, the child's title and a line
  with its ticket, model and state; outside the desktop app the title links to the child's
  session. **Context**: Memory (each file with its type and age), Open questions (from
  `LEDGER.md`, each with a stable ID such as Q3 that you can refer to), Current decisions as a
  table with unratified lead calls flagged ⚑, and the ledger (its path, the guard and the
  published page). Ratifying happens in the decisions plugin's row above the prompt. A memory
  file opens inside the pane, since the desktop app will not open files outside a session's
  folders and the ledger lives under `~/.claude`. PR state is not shown: the app's CI pane tracks
  the PRs the lead watches. Without the mod, it opens `MEMORY.md` in the Files pane.
- **archive** (lead only). `/project-lead:archive [--dry-run]` archives children whose PRs are all
  merged or closed, skipping running children, children waiting on the user, and children with a
  stacked PR based on their branch.

## Mods

The plugin's hooks module draws these. Each one shows only in a session bound to a ledger.

- **Band** (`band`). One row above the prompt on every surface. On the left, the session's role
  (`LEAD`, `SUB` or `CHILD`) and the ledger's slug, which links to the lead outside the desktop
  app. On the right, a child's state. Unratified lead calls get their own row from the decisions
  plugin, with **✓ All** and **Review**.
- **Right-click to memory** (`memory-menu`). In the desktop app, right-click selected text in a
  lead session for **Record as decision**, **Save as gotcha** or **Save as requirement**. The pick
  hands the quote to the lead, which records it with `/decisions:record` or adds a bullet to
  `memory/gotchas.md` or `memory/requirements.md`, and asks you when the why or the owner is
  unclear.
- **Child alerts** (`child-alerts`). When a child turns blocked (waiting on you) or done, the
  primary lead raises a native notification through your notification settings. It comes from the
  lead session, so clicking it opens the lead. Sub-leads raise none. The lead looks at
  `children.tsv` after each of its own Bash calls and every 20 seconds while idle (a file stat; it
  reads the file only when it changed). The `childAlerts` option turns them off. A surface that
  cannot raise a notification shows a toast instead.
- **Ledger pane** (`ledger-pane`). See the `status` skill above. Minimized in the desktop app, the
  pane is a widget with a two-line glance: the slug, then children done, children waiting on you,
  unratified calls and open questions.

## Ledger files

See [ledger-files.md](references/ledger-files.md). In short: `MEMORY.md` indexes the memory;
`LEDGER.md` is the state file; `memory/` holds requirements, gotchas, reference (glossary and
links) and any subject the lead adds, each with `name`, `description` and `type` frontmatter;
`leads` and `children.tsv` are the rosters. Decisions are in the decision log of the same slug,
which `MEMORY.md` links. Only leads write memory; children send facts to the lead.
`PROJECT_LEDGER_ROOT` moves the ledger root.

`ledger.sh` commands: `init`, `own`, `leave`, `delegate`, `which`, `decisions <command>` (the
decisions plugin's CLI for this ledger's log, for example `decisions list demo --unratified`),
`child add|done|state`, `archived`, `relay-report [--cases]`, `context`, `memory`, `path`, `list`.
`memory` regenerates `MEMORY.md`, re-seeds a missing typed file, and gives each open question in
`LEDGER.md` without an ID the next `Q<n>` (IDs are never reused; `questions-seq` keeps the last).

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
| 🖈 Decided | yes | a decision was recorded (a child's with `/decisions:record --from`) |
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
cases with their excerpts. Review it across many sessions before changing the rules again.

## Guard

When a ledger has a `purity-guard` file (created when a lead takes it with `own`, removed when the last lead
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

**Ask turns** moved to the decisions plugin: `/decisions:ask` answers from the decision log,
memory and reads in a turn its own guard holds to reads.

## Compaction

- **PreCompact** tells the summarizer the ledger holds settled facts, so the summary keeps only
  the live thread.
- **SessionStart (startup, resume, compact)** injects a lead's memory: `MEMORY.md`, `LEDGER.md`,
  `memory/requirements.md` and `memory/gotchas.md`, capped at `PROJECT_LEDGER_INJECT_MAX`
  characters (default 12000). `LEDGER.md` gets `PROJECT_LEDGER_SHARE_PCT` of that (default 40%),
  the index and memory files `PROJECT_LEDGER_MEMORY_PCT` (default 25%). The decisions plugin
  injects the newest current decisions on its own, since the lead is bound to the log. A child listed in
  `children.tsv` (matched by `CLAUDE_CODE_HOST_SESSION_ID`) gets the index and where to send
  new facts.

## Publishing

Decisions publish through the decisions plugin: `/decisions:publish [disk|notion|<adapter>]`, with
its `publishTarget` and `publishParent` options. See its README.

## Options

Set under the `project-lead@gtibrett` key in plugin options:

| Option | Default | What it does |
|---|---|---|
| `childAlerts` | on | Notify the primary lead when a child turns blocked or done |

These environment variables tune the hooks; none is required:

| Variable | Default | What it does |
|---|---|---|
| `PROJECT_LEDGER_ROOT` | `~/.claude/ledgers` | Where ledgers live |
| `PROJECT_LEDGER_INJECT_MAX` | `12000` | Characters of memory injected into a lead |
| `PROJECT_LEDGER_SHARE_PCT` | `40` | Share of that cap for `LEDGER.md` |
| `PROJECT_LEDGER_MEMORY_PCT` | `25` | Share for `MEMORY.md`, requirements and gotchas |
| `PROJECT_LEDGER_RULES_MAX` | `4000` | Characters of standing rules injected into a lead |
| `PROJECT_LEAD_IN_PROJECTS` | unset | `1` keeps the plugin on inside a Claude Project; `0` turns it off everywhere |
| `DECISIONS_ROOT` | `~/.claude/decisions` | Where the decisions plugin keeps its logs; set it the same for both plugins |

## Agents

| Agent | What it does |
|---|---|
| `project-planner` | Read-only Opus planner for a lead's planning-heavy turns |
| `lead-runner` | Haiku lookups for a bound lead |

## Tests

```bash
claude plugin test plugins/project-lead
bash plugins/project-lead/hooks/tests/ledger.test.sh
bash plugins/project-lead/hooks/tests/lead-guard.test.sh
bash plugins/project-lead/hooks/tests/relay.test.sh
```

The shell tests use the decisions plugin's CLI from `plugins/decisions`.

## Changelog

Versions stop here: `plugin.json` has no `version`, so updates follow the commit SHA. Entries are
headed by the date they merged.

- **2026-12-01** — `project` becomes `project-lead`, split from a new `decisions` plugin.
  - Decisions (record, ratify, publish, the read-only ask turn and the ratify row) moved to
    `decisions`, which this plugin depends on. A lead is bound to the decision log of its ledger's
    slug and is its only writer. A 2.x ledger's decisions move there on the first lead start.
  - `/project-lead:own` replaces `join`; `/project-lead:status` opens the pane, replacing both the
    old status report and `/project:ledger`. `STATUS.md` is gone.
  - Removed: `doctor` (a session start now warns when `jq` is missing), the send probe,
    `consultChannels` (the lead comments on the subject unless you name another place), and the
    publish options.
  - Inside a Claude Project the plugin turns itself off, since the project's coordinator and
    threads do this job.
  - The ledger pane reads decisions from the decision log and links its `DECISIONS.md`.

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
