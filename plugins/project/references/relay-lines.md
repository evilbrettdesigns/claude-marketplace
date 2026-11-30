# Relay lines

What a child or sub-lead sends its lead, and what the lead shows the user. The lead's channel
carries only what the user must act on or know. Everything else lands in the ledger, where the
pane and the band already show it.

## The line

Every message to the lead, and every line the lead posts about a session, opens with:

```
<icon> <session title>: <status>
```

- `🅲` a child, `🆂` a sub-lead, `🅻` the lead itself.
- The title is a Markdown link to the session only when the session has an https URL (a cloud
  session's `claude.ai/code` link). The desktop app opens only https links, so otherwise the
  title is plain text. Never invent a link.
- Detail, when the status needs it, goes on the lines after the line, never before it.

## Statuses that are sent

| Status | When | Below the line | The lead |
|---|---|---|---|
| `Needs you` | The user must decide or act | The question in [relay-template.md](relay-template.md) shape | Relays the ask to the user |
| `Decided: D<n> <short>` | A sub-lead recorded a decision, or a child reports one the user settled with it directly (no D# yet) | nothing | Child: runs `decide --from <child id>`. Posts the line once, with the D# |
| `PR opened: <PR link>` | A PR was opened | nothing | Binds it (`set_monitor`, `auto_fix: false`) and records it in `children.tsv`. No post |
| `Done: <PR link>` | At the brief's stop point | `no PR` and what was delivered, when there is no PR | Sets the row to done, posts the line |
| `Blocked: <why>` | Stopped on something outside the session's control | What would unblock it | Sets the row to waiting, posts the line |
| `Failed: <why>` | Gave up, or the approach does not work | What was tried | Sets the row to waiting, posts the line |
| `Noted: <requirement\|gotcha\|reference> <fact>` | A fact the project memory needs | nothing | Records it in memory. No post |
| `Reply: <answer>` | Answers a question the lead asked | The rest of the answer | Uses it. No post |

`Noted` and `Reply` keep memory facts and answers to the lead's own questions flowing without
reaching the user. `PR opened` reaches the lead, not the user: the CI pane shows the PR once the
lead binds it.

## Not sent

Pure "I am doing things" status: working, researching, investigating, waiting on CI, waiting for
PR review, started, still going, acknowledgements and thanks. The session sets its own row
instead, and the pane, the band and child alerts show it:

```bash
bash "<plugin root>/hooks/ledger.sh" child state <slug> "$CLAUDE_CODE_HOST_SESSION_ID" running|review|waiting|done
```

`running` covers working, researching and investigating; `review` covers waiting on CI or PR
review; `waiting` is set with `Needs you`, `Blocked` and `Failed`; `done` with `Done`.

Also not sent: CI results the child is fixing (auto-fix is the child's; a red it cannot fix is
`Blocked`), review comments, merges and closes (the lead's PR binding sees those), and progress
reports (they go on the PR and the ticket).

The guard refuses a message to the lead that does not open with the line or that is pure
progress, and says why.

## The lead

- A hook on the lead's incoming prompt names, for each subordinate message, what to post: the
  exact line, the ask, or nothing. Follow it.
- A status that is not posted gets a silent ledger update: no text in the lead's channel, no
  reply to the sender. Never acknowledge a message.
- A status that is posted is posted as the sender's line, once. Mergeable PRs share one line.
- The lead's own items use `🅻 <lead title>: <status>` with the same statuses.
- A sub-lead relays its children's `Needs you`, `Blocked`, `Failed` and `Done` to its parent as
  its own `🆂` line, and keeps the rest.
