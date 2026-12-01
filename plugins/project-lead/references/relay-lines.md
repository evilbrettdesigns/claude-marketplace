# Relay format

What a child or sub-lead sends its lead, and what the lead shows the user. The lead's channel
carries only what the user must act on or know. Everything else lands in the ledger, where the
pane and the band already show it.

## Shape

```
🅲 Report: ingest success since launch

Ingest ran 17 times since 2026-05-17 (13 green, 4 red). One green run skipped the cache
refresh because CRON_SECRET was unset.

👀 Review notes/ingest-success-report.md
```

1. **Header**: the source icon and the session title. `🅲` a child, `🆂` a sub-lead, `🅻` the lead
   itself. The title is a Markdown link to the session only when it has an https URL (a cloud
   session's `claude.ai/code` link); the desktop app opens no other links, so otherwise it is
   plain text. Never invent a link.
2. **Summary**: at most three sentences, or none. No background, history or progress.
3. **Label line**: the label's icon, the label, and what it applies to. For `Decide`, the options
   follow as a numbered list, one per line, in [relay-template.md](relay-template.md) shape.

## Labels the user sees

| Icon | Label | Use | The lead |
|---|---|---|---|
| ◆ | `Decide <question>` | The user picks an option | Posts it with the options |
| 👀 | `Review <what>` | A report, PR or doc to look at, no decision | Posts it; row done |
| ⇥ | `Merge <PR link>` | A PR is green and ready to merge | Posts it; row review |
| ✎ | `Apply <step>` | A manual step: set a secret, run a command | Posts it; row waiting |
| ⊘ | `Blocked <why>` | Stopped on something outside the session; what would unblock it | Posts it; row waiting |
| ‼️ | `Failed <why>` | Gave up, or the approach does not work; what was tried | Posts it; row waiting |
| 🖈 | `Decided D<n> <short>` | A sub-lead recorded a decision, or a child reports one the user settled with it directly (no D# yet) | Child: records it with /decisions:record (`--from <child id>`). Posts it with the D# |
| ⓘ | `FYI <fact>` | Worth knowing, nothing to do | Posts it |
| ✓ | `Done <what>` | Finished with nothing for the user (use 👀 or ⇥ when there is) | Posts it; row done |

## Labels only the lead reads

Written bare on the last line, with no icon:

| Label | Use | The lead |
|---|---|---|
| `PR opened <PR link>` | A PR was opened | Binds it (`set_monitor`, `auto_fix: false`) and records it in `children.tsv` |
| `Noted <requirement\|gotcha\|reference> <fact>` | A fact the project memory needs | Records it in memory |
| `Reply <answer>` | Answers a question the lead asked | Uses it |

A session's last reply also reaches the lead (the app delivers it as a message from a nested
session), so after sending a relay message the session ends its turn with no text, never a recap.

## Not sent

Pure "I am doing things" status: working, researching, investigating, waiting on CI, waiting for
PR review, started, still going, acknowledgements and thanks. The session sets its own row
instead, and the pane, the band and child alerts show it:

```bash
bash "<plugin root>/hooks/ledger.sh" child state <slug> "$CLAUDE_CODE_HOST_SESSION_ID" running|review|waiting|done
```

Also not sent: CI results the child is fixing (auto-fix is the child's; a red it cannot fix is
`Blocked`), review comments, merges and closes (the lead's PR binding sees those), and progress
reports (they go on the PR and the ticket).

The guard refuses a message to the lead with no header or label line, or that is pure progress,
and says why.

## The lead

- A hook on the lead's incoming prompt names, for each subordinate message, what to post, or that
  it posts nothing. Follow it.
- A message with no label line (a recap, a closing reply, chatter) is never relayed, summarized
  or commented on.
- A lead-only label or progress gets a silent ledger update: no text in the lead's channel, no
  reply to the sender. Never acknowledge a message.
- The lead's own items use the `🅻 <lead title>` header with the same labels. Mergeable PRs share
  one post.
- A sub-lead relays its children's posts up under its own `🆂` header, and keeps the rest.
