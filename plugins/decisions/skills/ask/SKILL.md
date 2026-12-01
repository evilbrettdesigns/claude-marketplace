---
name: ask
description: Answer a question from the decision log, memory and reads only, in a turn that changes
  nothing. Typed by the user as /decisions:ask <question>.
argument-hint: "<question>"
disable-model-invocation: true
allowed-tools: Read, Grep, Glob, Bash(bash *decisions.sh* list*), Bash(bash *decisions.sh* path*), Bash(bash *decisions.sh* which*), Bash(bash *decisions.sh* logs*), Agent
---

# Decisions: ask

The user is asking a question: $ARGUMENTS

This turn is **read-only**. Answer the question and change nothing. For the rest of this turn the
plugin's guard denies, in this session and its subagents:

- Edit, MultiEdit, Write and NotebookEdit anywhere;
- starting, messaging or stopping sessions, and any connector tool that is not a read;
- Bash commands other than plain reads (`cat`, `grep`, `ls`, `git log`, `gh pr view`, and the
  like), output redirection to files, and `decisions.sh` commands that write.

These rules win over any standing rules for this turn. Do not record or ratify a decision, write
memory, or start a session. If a denial comes back, do not look for another route.

## Answer

1. Start from what is already in your context. When it does not settle the question, read in this
   order and stop when it does: `bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh" list` (add `--all`
   for superseded rows), the project's memory files, then the repository. `decisions.sh path`
   gives the log's directory.
2. Answer in plain English, in a few lines. Name the source of each claim: the decision in words
   with its D-number in parentheses, the memory file, or the PR, ticket or file. When the log
   disagrees with a newer source, say so and give both.
3. When nothing answers it, say so plainly instead of guessing.
4. If the answer shows something that should change (a stale decision, a missing fact, a call to
   make), end with one line naming it, so the user can ask for it in a normal message.
