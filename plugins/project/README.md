# project

Run a whole project by talking to one lead session. A ledger on disk (`~/.claude/ledgers/<slug>/`)
holds every settled decision and the project state. The lead plans, decides and coordinates;
child sessions build. Hooks re-inject the ledger and the lead's standing rules after every
compaction, so the lead keeps its session id and never needs `/clear`.

It does not assume an issue tracker, docs tool or code host. Tickets, pages and PRs are read
through whatever connectors or CLIs your sessions already have (Linear, Jira, Notion, Confluence,
GitHub, GitLab and so on). The few built-in integrations are optional and named below.

## License and support

MIT licensed; see [LICENSE](LICENSE). Copyright CO:CREATE (Gesso Labs, Inc.). Written and
maintained by [gtibrett](https://github.com/gtibrett).

This plugin is provided as-is, without warranty. CO:CREATE does not commit to supporting it.
Report problems as issues on this repository.

## Requirements

- **The Claude desktop app.** Leads delegate through its sessions; the CLI alone is not supported.
- **`jq`.** Every hook silently does nothing without it: no guard, no re-injection.
- **Optional: `gh`, authenticated** (`gh auth login`), for GitHub repositories. `status` uses it
  to fill PR state, checks and review in `STATUS.md`. Without it, or for repositories on another
  code host, those columns stay empty and `STATUS.md` lists the repos under "Not checked";
  `lead-runner` can look them up with whatever tool reaches that host.
- **The plugin's mods enabled.** The `statusline` mod measures a lead and draws the status line;
  the `ledger-pane` mod docks the ledger beside the chat. Both need Claude Code 2.1.287 or later.
- **Optional: a connector for your publish target**, when `publishTarget` is not `disk` (the
  Notion connector for `notion`). Without it the publisher says so and asks you to enable it.
- **Handoff capture** (recommended). Set `COMPACT_HANDOFF_GATE_AUTO=1` and
  `COMPACT_HANDOFF_GATE_MANUAL=1` in your settings `env` so each compaction's handoff is captured
  into the ledger's `INBOX.md`. Without them nothing is captured there; the ledger still
  re-injects.

`ledger.sh doctor [slug]` checks all of this except the ledger pane. It prints a dependencies block (`jq`, `gh` as optional, desktop
app, statusline mod, handoff gate), each line marked ok, missing or unknown with a one-line
fix, then per ledger: guard on or off, `LEDGER.md` size against its injection share, standing
rules size, `INBOX.md` captures, `children.tsv`, the newest context reading and the last
compaction attempt. It is read-only and never fails on a missing dependency.

## Install and update

```bash
claude plugin install project@evilbrettdesigns
```

To update, run all of these. The marketplace refresh is the step people miss; without it the
update finds nothing new.

```bash
claude plugin marketplace update evilbrettdesigns
claude plugin update project@evilbrettdesigns
```

Then restart Claude Code. A running session keeps the hooks and mods it started with.

## Modes

Each mode is a skill, run as `/project:<mode>`. The CLI behind them is `hooks/ledger.sh`; it
identifies the session by `CLAUDE_CODE_SESSION_ID`, so run it from the session's own Bash tool.

### init (typed by the user)

`/project:init <slug> <title>` creates the ledger, seeds it from decision logs, plans and
handoffs you point it at, joins the session as lead, offers publishing if `publishTarget` is not
`disk`, and runs `project-planner` for the first plan. The model never invokes it. Afterward set
the lead's effort to low; `project-planner` carries the high-effort turns.

### join

`/project:join <slug> [lead|child] [name] [--parent <lead session id>] [--force]` adds the current session to an existing
ledger, as `lead` by default; `child` records it in `children.tsv` without making it a lead, and you nest it under the lead with the sidebar's **Move under**. A lead gets the standing rules, the ledger re-injection and the
guard. It refuses a session listed in the ledger's `children.tsv`, since a child that became a
lead would write decisions and the guard would stop its build work; `--force` overrides. A session
leads one ledger at a time. In the desktop app it also grants the ledger root and opens
`LEDGER.md` in the Files pane.

### leave (typed by the user)

`/project:leave` removes the session from its ledger, as a lead or as a child. A child (or any session another session started) is also detached to top level in the sidebar. When the last lead leaves, the guard
turns off. The ledger stays on disk.

### delegate

`/project:delegate <slug> <what the child builds>` proposes a child session as a chip (change model, effort and permission mode there, then start it; a model named in the request is preselected) with the
[brief template](references/brief-template.md) filled from the ledger (stop point, model by
[model routing](references/model-routing.md), binding decisions, the lead's id) and records it in
`children.tsv`. The user or a lead can run it.

### status

`/project:status [slug]` runs `ledger.sh status`, which writes `STATUS.md` from
`children.tsv` (PR state, checks, review, merged children to archive, unratified decisions, lead
context size, unpublished decisions). PR columns come from one `gh pr list` per GitHub repository
when `gh` is installed; other repositories are listed under "Not checked" for `lead-runner` to look
up, then adds model, effort
and state from the session list, the model mix and relay gaps. `STATUS.md` is generated and never
injected.

### sync

`/project:sync` reconciles `INBOX.md` (captures from compactions) into `LEDGER.md` and
`DECISIONS.md`, then empties it. `doctor` flags when captures are waiting.

### archive (lead only)

`/project:archive [--dry-run]` archives children whose PRs are all merged or closed, skipping
running children, children waiting on the user, and children with a stacked PR based on their
branch. `--dry-run` lists what it would archive and skip. `ledger.sh archived` then updates the
roster and marks the `children.tsv` rows.

### ledger (typed by the user)

`/project:ledger` opens or closes the ledger pane beside the chat. The pane shows
`STATUS.md`, unratified lead calls, the ten newest current decisions, the published-page link and
`LEDGER.md`, refreshed every two seconds. Without the mod, the skill opens `LEDGER.md` in the Files
pane instead.

## Ledger files

See [ledger-files.md](references/ledger-files.md). In short: `LEDGER.md` is living state (under
about 150 lines), `DECISIONS.md` is append-only (`ledger.sh decide` takes a lock so two leads
never reuse a number), `INBOX.md` holds compaction captures, `leads` and `children.tsv` are the
rosters. `PROJECT_LEDGER_ROOT` moves the ledger root.

`ledger.sh` commands: `init`, `join`, `leave`, `delegate`, `which`, `decide`, `ratify`,
`decisions [--current|--unratified|--all]`, `child`, `archived`, `publish`, `status`, `doctor`,
`context`, `path`, `config`, `list`. `decide` and `ratify` refuse sessions not listed as leads;
`ratify` appends a line and never edits the original row.

## Standing rules

For a bound lead, a SessionStart hook injects `hooks/lead-rules.md` on startup, resume and
compaction, as its own context so it never competes with the ledger for space (cap
`PROJECT_LEDGER_RULES_MAX`, default 3000 characters). The rules: stay pure and delegate building (a lead may bind, arm auto-fix on and track a PR, but its fixes go to a child);
send lookups to `lead-runner`; run `project-planner` for planning-heavy turns; delegates never
record decisions; every question to the user follows the
[relay template](references/relay-template.md); record settled decisions the same turn; never
suggest `/clear`; answer automated events with a silent ledger update, and post one line only when
the user must act.

## Guard and lead-runner

When a ledger has a `purity-guard` file (created when a lead joins, removed when the last lead
leaves), two `PreToolUse` checks apply:

- **Purity.** The lead and its subagents (which share its session id) may not Edit, MultiEdit,
  Write or NotebookEdit outside the ledger root, `.claude/plans/`, `.claude/handoffs/`, the session
  scratchpad and the memory directory, and may not run `git commit`, `git push` or
  open a PR from the command line (`gh pr create`, `glab mr create`).
- **Lead calls.** A bound lead's own calls are restricted to coordination: this plugin's
  `ledger.sh` (no chaining, substitution or redirects), session start, stop, archive, title and
  sidebar tools, PR `get_status`, `bind_pr`, `set_monitor` and `unbind_pr` (not `set_auto_merge`), `Agent`, messaging, `AskUserQuestion`, the task list, plan mode, `Skill`,
  `ToolSearch`, and reads inside the ledger root, `.claude/plans/`, `.claude/handoffs/`, the session
  scratchpad, the memory directory and its own session's shared notes folder. Everything else is denied with "send this to `lead-runner`". A call from a
  subagent (it carries an `agent_id`) keeps its lookups.

`lead-runner` (Haiku, no file-edit tools) does the lookups the guard denies a lead (grep, git,
the code host's CLI, and whatever tracker, docs or code-host connectors the session has, such as
Linear, Jira, Notion or GitHub) and returns a short answer. It makes a connector write (a comment, status or
label change) only when the lead asks for that exact write. This keeps the lead's context small. The guard does
not catch writes through other Bash routes (`bash -c`, `make`, scripts) or symlinks out of the
allowed directories, and without `jq` it allows everything. `ledger.sh leave`, or deleting
`purity-guard`, turns it off.

## Compaction

- **PreCompact** tells the summarizer the ledger holds settled facts, so the summary keeps only
  the live thread.
- **SessionStart (compact)** moves the handoff for this compaction (if captured) into `INBOX.md`,
  then re-injects `LEDGER.md` and the newest current decisions, capped at
  `PROJECT_LEDGER_INJECT_MAX` characters (default 9000). `LEDGER.md` gets
  `PROJECT_LEDGER_SHARE_PCT` of that (default 50%).
- **The `statusline` mod** draws one row above the prompt (role and slug on the left, a metric on
  the right) and measures a bound lead's context after each turn, writing it to
  `<ledger>/CONTEXT.<session id>` (shown by `status` and `doctor`). It never calls
  `session.compact()`, which desktop sessions reject.
  - A lead shows `LEAD`, the slug and its token count. A **sub-lead** (a lead joined with
    `--parent`, which records the parent lead's session id in the fifth column of `leads`; older
    four-column rows are plain leads) shows `SUB`, the slug as a link (↗) to the parent lead's
    session, and its count. At or above `leadCompactTokens` the count turns red (`0` turns that off). A `Compact`
    button always follows the count. Pressing it runs `/compact` through `$.command.run` (if the
    app refuses that it leaves `/compact` in the prompt box to send). A `session.compact` hook shows `Compacting...` on the right
    for any compaction (button, typed or automatic) and, when it ends, redraws from the engine's post-compaction size.
  - A child (a `children.tsv` row that is not a lead) shows `CHILD`, the slug as a link (↗) to
    the ledger's first lead, and its state from `children.tsv`, dim.
  - Any other session draws nothing, and so does any session with a survey up.
- **The `ledger-pane` mod** refreshes when the session loads, when a turn ends and after a tool
  call that may write the ledger (Bash, Write, Edit); it does not poll.

## Publishing

`publishTarget` chooses where decisions go. `disk` is built in; every other target is an adapter
skill named `publish-ledger-to-<target>`, and `notion` is the one that ships. Adapters never change
who can see a page.

- **disk** (default). `ledger.sh publish <slug>` renders `PUBLISHED.md` next to the ledger (goal,
  open questions, decisions table, children). Copy or symlink it into a repository to keep it in
  git; the plugin never commits it.
- **notion.** With `ledgerPublishParent` set to a Notion page URL, the `publish-ledger-to-notion`
  skill creates a page with a Decisions database and writes one row per decision of every kind
  (product, architecture, process, untyped), so the page is the project's durable record; marks superseded rows and refreshes the page's Status
  section. Modes: `init`, `push`, and `backfill` (an existing ledger's decisions, once).
  **Auto-push:** when a lead records any decision, a hook tells it to
  dispatch the `ledger-publisher` agent (Haiku), which runs `push`, so no lead turn is spent on
  the call. It uses the Notion connector only, and needs `publishTarget` set to `notion` and `ledgerPublishParent` non-empty. `status` reports
  "N decisions unpublished" when anything is pending.

To add a target (Confluence, Google Docs, a wiki in a repository), write a
`publish-ledger-to-<target>` skill with the same `init`, `push` and `backfill` modes, built on
`ledger.sh publish --pending`, `--stale`, `--mark`, `--mark-superseded` and `--url`, and add the
value to `publishTarget`'s options. The auto-push hook and `ledger-publisher` pick it up by name.

## Options

Set under the `project@evilbrettdesigns` key in plugin options:

| Option | Default | What it does |
|---|---|---|
| `publishTarget` | `disk` | `disk`, or an adapter such as `notion` |
| `ledgerPublishParent` | empty | Page or folder the published ledger goes under (a Notion page URL for `notion`); empty publishes nowhere but disk |
| `consultChannels` | empty | Comma-separated channels to consult people in, in order (for example `comment,#project,dm`) |
| `leadCompactTokens` | `300000` | Turn a lead's token count red at this context size; `0` turns it off (the `Compact` button is always shown) |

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
bash plugins/project/hooks/tests/plugin-split.test.sh
bash plugins/project/hooks/tests/ledger.test.sh
bash plugins/project/hooks/tests/lead-guard.test.sh
```

## Changelog

- **1.18.0** — Tool agnostic. `lead-runner` uses whatever tracker, docs and code-host connectors or CLIs the session has (Linear, Jira, Notion, GitHub and GitLab are examples, not requirements). `gh` is optional: `status` reads PR state only for GitHub repositories when it is installed and lists other repositories under "Not checked"; `doctor` marks it optional. Child repos on other code hosts are recorded as `host/path`. `ledger-publisher` and the auto-push hook work for any non-disk `publishTarget` through its `publish-ledger-to-<target>` skill. The guard also denies `glab mr create` to leads.
  Published in the `evilbrettdesigns` marketplace as `project`: skills, agents and install paths are `project:*` and `project@evilbrettdesigns` (formerly `project-lead`).
- **1.17.3** — The init skill's description drops angle brackets, which claude.ai's marketplace sync flagged as XML tags and stripped.
- **1.17.2** — Quieter event replies. Leads and children stay silent on stale bot posts, pending checks and PRs still awaiting review or merge; newly mergeable PRs share one line; PRs are written as `repo[PR n]` links, not `owner/repo#n` with a title.
- **1.17.1** — The statusline redraws after a compaction from a `session.compact` hook: `Compacting...` shows for any compaction (button, typed or automatic) and the count and red cue update from the engine's post-compaction size. Before, the button cleared its flag when `command.run` returned and re-read a stale `session.usage()`, so the old count stayed.
- **1.17.0** — The `Compact` button is always shown on a lead's row, shows `Compacting...` while it runs and re-reads the context size when it ends. `delegate` always proposes a chip so you can change model, effort and permission mode, preselects a model named in the request, and has the child record itself in `children.tsv` when started. The published ledger now carries every decision, whatever its kind (process and untyped included); the auto-push hook fires for any decision. `join <slug> child` and `leave` work for child sessions, and `leave` detaches a child to top level via `detach_session`.
- **1.16.0** — A bound lead may bind a PR, arm auto-fix on it and track it (for example the feature → trunk integration PR): the guard allows `bind_pr` and `set_monitor`; `set_auto_merge` stays denied. Standing rule 1 now says CI, conflict and review fixes on a lead-owned PR still go to a child or the PR's author.
- **1.15.2** — The `statusline` row no longer shows `…` for a lead with no measurement yet (a resumed session before its first turn ends): it shows the last count written to `CONTEXT.<sid>`, or none. Row items are vertically centred.
- **1.15.1** — The statusline `Compact` button runs `/compact` through `$.command.run`; a submitted `/compact` was dropped in desktop sessions, so the button only ever filled the prompt box.
- **1.15.0** — The `statusline` row is redesigned: role label and slug on the left (the slug of a sub-lead or child is a link to its lead's session), the metric on the right (tokens for leads, state for children). Over `leadCompactTokens` the count turns red and a `Compact` button appears that submits `/compact`, falling back to putting `/compact` in the prompt box.
- **1.14.1** — New standing lead rule: text for the user never uses a ledger short code (D#, R#, A#, W#, N#) on its own; it says in plain English what the code is and links the source where one exists. Added to the relay and brief templates; wording of the other standing rules tightened to stay under the 3000-character cap.
- **1.14.0** — The `lead-compact` mod becomes the `statusline` mod: it no longer calls compact (every attempt failed in desktop sessions) and writes no `COMPACT.<sid>` log; `leadCompactTokens` now turns the status line's count into a red `COMPACT`. Leads show `[slug] [lead|sub-lead] <tokens>` (`join --parent` marks a sub-lead), children `[slug] [state]`. The ledger pane refreshes on load, turn end and ledger-writing tool calls instead of every 2 seconds. `join` no longer sends the lead to read `hooks/lead-rules.md` (the SessionStart hook injects the rules) and carries on when the app refuses the directory grant. `doctor` drops the compaction-attempt line.
- **1.13.0** — Notion publishing runs by itself: a PostToolUse hook on `ledger.sh decide` has the lead dispatch the new Haiku `ledger-publisher` agent, which inits the page on the first push. The publish skill now uses `notion:notion-api` (connector only as fallback). STATUS.md's unpublished count shares one helper with `publish --pending` and is refreshed after `decide` and `--mark`, so it no longer lags.
- **1.12.0** — One skill per mode: `/project:init`, `join`, `leave`, `delegate`, `sync`, `status`, `archive`, `ledger`; `/project <mode>` is gone. `bind` is now `join` and `unbind` is now `leave`, in the skills and `ledger.sh`, with no aliases. `join` refuses a session listed in `children.tsv` unless `--force`. New `delegate` starts a child with the brief template filled from the ledger and records it with the new `ledger.sh delegate`, which any session may run. `join`, `delegate`, `sync`, `status` and `archive` are model-invocable; `init`, `leave` and `ledger` are typed by the user. Standing rules now live only in `hooks/lead-rules.md`; references move to `references/`.
- **1.11.0** — Standing rules injected for a bound lead on startup, resume and compaction (`hooks/lead-rules.md`, own 3000-character cap); `doctor` reports their size.
- **1.10.0** — Lead compaction moves to its own mod, `mods/lead-compact/`, and now works: it used to call compact from inside `session.measure`, where the call never took effect, and the error was swallowed. It now compacts from `turn.complete` of the turn that crosses `leadCompactTokens`, once per crossing, retries a rejected call, and logs each attempt to `<ledger>/COMPACT.<sid>`, which `ledger.sh doctor` shows. The ledger pane mod only draws the pane.
- **1.9.5** — Lead guard: a bound lead may rename sessions (`set_session_title`) and set sidebar state (`mark_completed`, `set_unread`, `set_pinned`, `move_sessions`).
- **1.9.4** — `ledger.sh doctor` prints a dependencies block (jq, gh, desktop app, lead-compaction mod, handoff gate); README gains a Requirements section.
- **1.9.3** — License and cleanup: MIT `LICENSE`, `license` in `plugin.json`; private names and decision citations removed from shipped text. README 1.9.0 and 1.7.0 entries lose their D-number references.
- **1.9.2** — Model choice lives in one file, `skills/project/references/model-routing.md`; the brief template, planner agent and skill point to it instead of restating it.
- **1.9.1** — Lead guard: `ledger.sh` from the plugin's installed paths (`~/.claude/plugins/cache/<marketplace>/project/<version>/hooks/`, the marketplace checkout, pinned to this plugin's marketplace, and the expanded `$CLAUDE_PLUGIN_ROOT`) is allowed, so `doctor` and `decide` work in a lead whose hook was loaded from an older install. Chaining, substitutions and redirects stay denied.
- **1.9.0** — Lead guard gaps: a bound lead may Read its own desktop session's shared notes
  folder (resolved through symlinks) and call `stop_session`. Skill rule 2 delegates with
  `start_session` and the brief template only. New read-only `ledger.sh doctor [slug]`.
- **1.8.0** — `archive` mode (`/project archive [--dry-run]`) archives children whose PRs are all
  merged or closed, skipping running, waiting and stacked-on children. New `ledger.sh archived`
  edits the roster; the lead guard allows `archive_session`.
- **1.7.0** — Wider lead guard: a bound lead's own calls are limited to `ledger.sh`,
  sessions, agents, messaging, asking the user, the task list and reads in the ledger root and
  `.claude/plans/`; other calls are denied with "send this to `lead-runner`". Subagents
  (`agent_id` set) and non-lead roles keep their lookups. The guard's matcher is now every tool, with a one-`grep` exit for unbound sessions.

- **1.5.0** — Publishing adapters: `ledger.sh publish` (disk render, `--pending`, `--stale`,
  `--mark`, `--mark-superseded`, `--url`), a `published` file, `status` reports unpublished decisions, and the
  `publish-ledger-to-disk` and `publish-ledger-to-notion` skills.
- **1.4.0** — Skill v2: standing rules for a pure coordinating lead (never owns a PR, lifted in 1.16.0; delegates
  through `/fan-out sessions` or `start_session` with the brief template, delegates never `decide`, every
  question to the user uses the relay template, consults follow `consultChannels`, every decision
  names Accountable and Consulted). New `project-planner` agent for planning turns; `init` runs it
  for the first plan, offers publishing and records the answer as the first decision, and tells
  the user to set the lead's effort to low. `status` adds model, effort and state from the session
  list, the model mix, unratified calls, unpublished decisions and relay gaps. The ledger template
  gains a Relay gaps section.
- **1.3.0** — Ledger pane mod moved in from a dev mod: renders `STATUS.md`, current and unratified
  decisions, the published-page link and `LEDGER.md`; `/project ledger` toggles it.
- **1.2.0** — Ledger core: `decide` records Accountable, Consulted, kind, the child it was settled
  in and what it supersedes, and refuses non-lead sessions; `ratify` confirms a lead's call;
  `decisions --current` and re-injection hide superseded rows, with `LEDGER.md` held to a fixed
  share; `status` generates `STATUS.md` from GitHub; started children land in `children.tsv` by
  hook; INBOX captures skip recorded decisions. Old decision rows parse unchanged. The template
  drops the Sessions table and PR columns. `decide` now requires `--by`. Binding a lead writes
  `purity-guard`, which the purity hook checks; unbinding the last lead removes it.
- **1.1.0** — Lead-purity guard: a `PreToolUse` hook that denies source edits, commits, pushes
  and `gh pr create` to bound leads and their subagents, enabled per ledger by a `purity-guard` file.
- **1.0.0** — Moved out of the utilities plugin (utilities 0.12.0) with no change to the ledger or
  the skill. Adds its own compaction hooks, the options file and `ledger.sh config`. A lead no
  longer gets a handoff on every compaction by default: set `COMPACT_HANDOFF_GATE_AUTO=1` and
  `COMPACT_HANDOFF_GATE_MANUAL=1` for lead sessions so each compaction feeds `INBOX.md`.
