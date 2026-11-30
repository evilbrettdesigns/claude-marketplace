# Child brief template

Every brief a lead sends to a child session, subagent, workflow agent or teammate fills every
line below. A line that does not apply says `none`; no line is dropped. Keep the brief short:
name files and decisions, don't paste them.

```markdown
<one or two sentences: what this child builds and why, in the lead's own words>

Stop at: <where the work stops, e.g. "open PR against main with green CI, not merged">
Model: <haiku|sonnet|opus|fable>. <For opus, required: why this needs opus. For fable, required: who approved it.> (see model-routing.md)
Effort: <low|medium|high>
Permission mode: auto
Shared notes folder: <absolute path, or none>
Project memory: <absolute ledger path>. Read MEMORY.md first, then the files it lists that bear on your scope. Never write to it: send new facts (requirement, gotcha, decision) to the lead.
Binding decisions: <D-numbers that bind this scope, e.g. D3, D7>
Scope: <files or area this child owns>. Out of scope: <what to leave alone, and who owns it>.
Done: <the bar, e.g. tests green, review run with real findings fixed>

- First, record yourself: `bash "<plugin root>/hooks/ledger.sh" delegate <slug> "$CLAUDE_CODE_HOST_SESSION_ID" [repo] [ticket] [branch] [model] "<title>"`
  (the lead fills the slug, plugin root and the chip's title). A chip the user starts is not recorded by the lead's hooks.
- Message the lead (`<lead session id>`) only in relay-lines.md shape: a `🅲 <title>` header, at
  most three sentences, then one label line (`◆ Decide`, `👀 Review`, `⇥ Merge`, `✎ Apply`,
  `⊘ Blocked`, `‼️ Failed`, `🖈 Decided`, `ⓘ FYI`, `✓ Done`, or a bare `PR opened`, `Noted`,
  `Reply` for the lead only). Your last reply also reaches the lead, so after a relay message end
  the turn with no text, never a recap. Never send progress (working, researching, waiting on CI or
  review): set your row with
  `bash "<plugin root>/hooks/ledger.sh" child state <slug> "$CLAUDE_CODE_HOST_SESSION_ID" running|review|waiting|done`.
- Arm auto-fix right after opening the PR (`mcp__ccd_pr__set_monitor`, `auto_fix: true`), then send
  `PR opened <link>`. Auto-fix is yours: the lead only watches the PR, with auto-fix off.
- Ask the lead first (`◆ Decide`). You may ask the user directly when compression would
  lose what matters; then report it as `🖈 Decided <short>`. Never record decisions yourself.
- Progress goes on the PR, the ticket and your row, not in messages to the lead.
- On automated events (CI, bot comments), end silently when nothing needs the lead or user: no
  "nothing changed", no notes on stale bot posts, no "still waiting for review/merge". Write PRs as
  `repo[PR n]` linked to the URL, never `owner/repo#n` or its title.
- Write any report longer than a few lines to a file in the shared notes folder
  (`<shared notes folder>`), then send the lead `👀 Review <path>` with three sentences: result, what is not
  done or verified, and what needs the lead. Never paste the report into a message.
```

Rules for the lead filling it in:

- Permission mode is `auto` unless the user said otherwise: permission prompts inside children stall work.
- Pick the model and effort by [`model-routing.md`](model-routing.md).
- When you write to the user, never use a ledger short code (D#, R#, A#, W#, N#) alone: say in
  plain English what it is and link the source (PR, ticket, report file) where one exists; the
  code may follow in parentheses.
