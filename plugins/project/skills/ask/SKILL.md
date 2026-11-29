---
name: ask
description: Answer a question about the project from the ledger, its memory and reads only, in a
  turn that changes nothing. Typed by the user as /project:ask <question>.
argument-hint: "<question>"
disable-model-invocation: true
allowed-tools: Read, Grep, Glob, Bash(bash *ledger.sh* decisions*), Bash(bash *ledger.sh* path*), Bash(bash *ledger.sh* which*), mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__get_session, Agent
---

# Project lead: ask

The user is asking a question: $ARGUMENTS

This turn is **read-only**. Answer the question and change nothing. For the rest of this turn
the plugin's guard denies, in this session and its subagents:

- Edit, MultiEdit, Write and NotebookEdit anywhere, the ledger and memory included;
- starting, messaging or stopping sessions, and any connector tool that is not a read;
- Bash commands other than plain reads (`cat`, `grep`, `ls`, `git log`, `gh pr view`, and the
  like), output redirection to files, and `ledger.sh` commands that write.

These rules win over the standing rules for this turn. Do not record a decision, a fact, an open
question or a relay gap; do not run `decide`, `ratify`, `memory`, `status`, `context` or `child`;
do not delegate or start a child. If a denial comes back, do not look for another route.

## Answer

1. Start from the ledger already in your context. When it does not settle the question, read in
   this order and stop when it does: `MEMORY.md` and the files under `memory/`, then
   `ledger.sh decisions` (add `--all` for superseded ones), then `LEDGER.md`, then
   `children.tsv`. `ledger.sh path` gives the ledger directory. For a child's live state, use
   `list_sessions`. For a fact outside the ledger, read the repository yourself or send
   `lead-runner` a lookup; it is held to reads here too.
2. Answer in plain English, in a few lines. Name the source of each claim: the decision in words
   with its code in parentheses, the memory file, or the PR, ticket or file. When the ledger
   disagrees with a newer source, say so and give both.
3. When the ledger has no answer, say so plainly instead of guessing.
4. If the answer shows something that should change (a stale row, a missing fact, a decision to
   make, work to delegate), end with one line naming it, so the user can ask for it in a normal
   message. Do not make the change.
