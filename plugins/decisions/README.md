# decisions

A decision log for long-running work. Record each settled decision with its why and who is
Accountable, ratify the calls Claude made on its own, publish the log to disk or a docs tool, and ask
read-only questions about it. Every session bound to a log gets its newest current decisions at
each start and compaction, so settled questions stay settled.

Works on its own, and is the decision log behind the `project-lead` plugin.

## Quick start

1. Install the plugin (see [Install and update](#install-and-update)).
2. `/decisions:init checkout-revamp "Checkout revamp"` starts a log and binds this session to it.
3. When something is settled, `/decisions:record` writes it down, from your words or from the
   conversation: `/decisions:record we ship behind a flag, because the API is not final`.
4. Calls Claude made without you show a ratify row above the prompt (Desktop). **✓ All** ratifies
   them; **Review** walks them one at a time. `/decisions:ratify D7` does the same by hand.
5. `/decisions:publish` writes `PUBLISHED.md`, or publishes to the configured docs tool.
6. `/decisions:ask why did we drop the queue?` answers from the log in a turn that changes nothing.

Skills are namespaced by the plugin: type `/decisions:record`, or `/record` when no other plugin
or skill uses the name.

## License and support

MIT. Copyright CO:CREATE (Gesso Labs, Inc.); see [LICENSE](LICENSE). Provided as-is: CO:CREATE does
not offer support for it.

## Requirements

- **`jq`.** Decisions are stored as JSON; without `jq` the CLI fails and the hooks do nothing.
- **Not zero data retention (ZDR) compatible.** It is not supported for organizations with zero
  data retention.
- **Optional: the plugin's mods enabled** for the ratify row. Built and tested against Claude Code
  2.1.332.
- **Optional: a connector for your publish target**, when it is not `disk` (the Notion connector
  for `notion`).

No environment variables are required. `DECISIONS_ROOT` moves the logs (default
`~/.claude/decisions`, or the project's shared files inside a Claude Project);
`DECISIONS_INJECT_MAX` caps the characters injected at start (default 4000);
`DECISIONS_IN_PROJECTS=0` keeps logs at home inside a project (see [In a Claude Project](#in-a-claude-project)).

## In a Claude Project

Inside a [Claude Project](https://claude.com/resources/articles/claude-projects-beta-on-team-and-enterprise)
the log belongs to the project instead of one machine. The plugin keeps its logs in the project's
shared files (`/mnt/project-files/decisions/`), which every thread sees, and only the project's
coordinator records: a thread sends its decision to the coordinator, which records it and keeps a
project memory file, `decisions.md`, with the current decisions, so every thread starts with them.
Ratifying a call, with `/decisions:ratify` or the ratify row, ends with the coordinator rewriting
that file too; the row asks Claude to do it in one turn. The project log needs a writable shared
files folder: when it is read-only, the CLI and the row both keep using the home log.
`decisions.sh mode` prints `project` or `local`.

Claude Code marks a project session with `CLAUDE_CODE_PROJECTS_SESSION=1`, which is not documented
and has only been seen in cloud threads, so a "Work locally" thread may keep its logs at home.
`DECISIONS_IN_PROJECTS=0` keeps logs at home everywhere, and `DECISIONS_ROOT` always wins.

## Network calls

None from the hooks or the CLI. Publishing to a target other than `disk` goes through that tool's
connector in your session, and only when you, or a record with that target configured, ask for it.

## Install and update

```sh
claude plugin marketplace add gtibrett/claude-marketplace
claude plugin install decisions@gtibrett
```

Update with `claude plugin marketplace update gtibrett`.

## Skills

| Skill | What it does |
|---|---|
| `/decisions:init <slug> [title]` | Starts a log, or binds this session to an existing one. |
| `/decisions:record [decision]` | Records a decision from your words, or the latest one settled in the conversation. |
| `/decisions:ratify <D#> [name]` | Ratifies a call Claude made. You type it; Claude never runs it on its own. |
| `/decisions:publish [target] [slug]` | Writes `PUBLISHED.md` (`disk`) or publishes through an adapter. Bare, it uses `publishTarget`. |
| `/decisions:ask <question>` | Answers from the log, memory and reads only, in a turn the guard holds to reads. |

### Accountable and ratification

Every decision names who is Accountable: the person who made or agreed to it, or `lead` when
Claude made the call without you. A `lead` call is **unratified** until you ratify it, and
ratifying needs a person's name. A decision is replaced, never edited: record the new one with
`--supersedes D<n>` and the old row stays in the log, marked superseded.

### The ask turn

From the moment you send `/decisions:ask` until the turn stops, the session and its subagents may
only read: no edits or writes anywhere, no sessions, no messages, no connector tool whose name is
not a read, and only plain read commands in Bash. Any other prompt, a new start or the turn
ending lifts it. It is a guard rail, not a sandbox.

## Mods

`mods/ratify` draws one row above the prompt while the session's log has unratified calls: the
log's name, the count, **✓ All** and **Review**. Review asks about each call in turn (Ratify,
Challenge, or a typed note); Skip leaves it for later, and Challenge or a note hands it to Claude
and ends the review. The row only appears for a session allowed to write the log.

## Files

Each log is a directory under `~/.claude/decisions/<slug>/`:

| File | What it holds |
|---|---|
| `decisions.jsonl` | The source of truth: one decision or ratification per line. |
| `DECISIONS.md` | Rendered from it after every write. Do not edit. |
| `title` | The log's title. |
| `sessions` | Session ids bound to the log (init, use and record bind). |
| `writers` | Optional. When present, only these sessions record, ratify or mark publishes. `project-lead` keeps it for its leads. |
| `published`, `publish` | Rows already published, and the published page's URL. |
| `PUBLISHED.md` | Written by a disk publish. Do not edit. |

`~/.claude/decisions/config` holds the plugin's options and `~/.claude/decisions/cli` the CLI's
path, both rewritten at every session start for skills and other plugins to read.

The CLI is `bin/decisions.sh`: `init`, `use`, `unbind`, `which`, `mode`, `record`, `ratify`, `list`, `publish`,
`context`, `path`, `config`, `logs`, `writer` and `render`. Run it with no arguments for usage.
A session is bound to one log at a time: `init` and `use` move it, and `record` into a named log
binds it only when it has none.

## Publishing

`disk` writes `PUBLISHED.md` next to the log: a table of every decision, superseded rows included.
Copy or symlink it into a repository to keep it in git; the plugin never commits or pushes.

Any other target goes through the `decisions-publisher` agent (Haiku), which finds an adapter and
follows it: `adapters/<target>.md` in this plugin (`notion` ships today), or a skill named
`publish-decisions-to-<target>` from any plugin or your own skills. An adapter implements `init`,
`push` and `backfill` for a slug, and uses `decisions.sh publish <slug> --pending`, `--stale`,
`--mark`, `--mark-superseded`, `--url` and `--set-url` for state, so a team on Confluence, Jira or a
wiki can add its own without changing this plugin. Publishing never changes who can read the page.

When `publishTarget` is not `disk` and `publishParent` is set, `record` reminds the session to
dispatch the publisher, so the published log follows the local one.

## Options

| Option | Default | What it does |
|---|---|---|
| `publishTarget` | `disk` | The target a bare `/decisions:publish` uses: `disk`, `notion` or another adapter's name. |
| `publishParent` | empty | The page or folder a published log goes under, for example a Notion page URL. |

## Tests

```sh
bash plugins/decisions/tests/decisions.test.sh
bash plugins/decisions/tests/ask.test.sh
claude plugin test plugins/decisions   # the ratify mod
```

## Changelog

`plugin.json` has no `version`, so updates follow the commit SHA. Entries are headed by the date
they merged.

- **2026-12-01** — First release, split from the `project` plugin: `init`, `record`, `ratify`,
  `publish` and `ask`, the ratify row, the publisher with a Notion adapter, the `writers` file for a
  coordinating plugin, and a project home for the log inside a Claude Project.
