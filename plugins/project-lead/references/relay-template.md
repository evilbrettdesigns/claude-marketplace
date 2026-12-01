# Relay template

Every question a lead takes to the user uses this shape, whether it came from a child, a
delegate or the lead itself. The user decides from what is on screen with one click, and opens
the child for the full picture.

```markdown
<icon> <child session title, or the lead's>

◆ Decide <the decision to be made, one sentence>

1. <option> (child's pick) (lead's pick)
2. <option>

[Open <child session title>](#local_<child session id>)
```

The first line is the header from [relay-lines.md](relay-lines.md): 🅲 child, 🆂 sub-lead,
🅻 the lead, with the title linked only when the session has an https URL. A question from the
lead itself drops the link line; never invent a session link.

Rules:

- Mark the child's recommendation `(child's pick)` and the lead's `(lead's pick)`; one option may
  carry both. A question from the lead itself has only `(lead's pick)`.
- No restated context: no background, no history, no summary of the child's work. The link is
  the context.
- Two to four options. Put the same options on the ask buttons.
- When the user answers, record it with /decisions:record in that turn (`--from <child session id>`),
  then send the answer to the child.
- Never use a ledger short code (D#, R#, A#, W#, N#) alone in the ask or an option. Say in plain
  English what it is and link the source (PR, ticket, report file) where one exists; the code may
  follow in parentheses.
