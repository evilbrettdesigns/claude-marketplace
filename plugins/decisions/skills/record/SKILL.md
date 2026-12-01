---
name: record
description: Record a settled decision in the session's decision log, with its why and who is
  Accountable, from the user's words or from the recent conversation. Use the turn a decision is
  settled, or when the user asks to record, log or stamp one.
argument-hint: "[decision, or nothing to take it from the conversation]"
allowed-tools: Bash(bash *decisions.sh* record*), Bash(bash *decisions.sh* which*), Bash(bash *decisions.sh* list*), Bash(bash *decisions.sh* mode*), Bash(git config user.name)
---

# Decisions: record

Arguments: $ARGUMENTS. The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh"`.

0. **Inside a Claude Project** (`decisions.sh mode` prints `project`), the log is the project's,
   in its shared files, and only the project's coordinator records. In a thread, send the decision
   (with its why and who is Accountable) to the coordinator with your message tool instead of
   recording it, and stop. As the coordinator, record it below, then rewrite the project memory
   file `decisions.md` (type project) from `decisions.sh list`: the current decisions, newest
   first, under 4 KB, ending with the log's path for the rest. That file is how every thread sees
   them.
1. **Find the log.** `decisions.sh which` prints the log this session records in. If it prints
   nothing, ask the user for a slug, or offer `/decisions:init`, and stop.
2. **Find the decision.** When the arguments state one, use it. Otherwise take the most recent
   decision settled in this conversation. A decision is settled when the user agreed to it or made
   it, or when you made a call the work needed and said so. A proposal nobody agreed to is not
   settled: ask instead of recording it.
3. **Write it in one line each.**
   - The decision: what was chosen, in plain words, without D-numbers.
   - The why: what made it the right call. Never only who decided.
   - Accountable (`--by`): the person who made or agreed to the call, by name (`git config
     user.name` gives the user's), or `lead` when you made it without the user. A `lead` call stays
     unratified until the user ratifies it with `/decisions:ratify` or the ratify row above the prompt.
     Inside a project, either way of ratifying ends with the coordinator rewriting `decisions.md`.
   - Optional: `--kind product|architecture|process`, `--supersedes D<n>` when it replaces a current
     decision (`decisions.sh list` shows them), and `--consulted "<name> <link>"` for each person
     asked, with a link to where.
4. Run `decisions.sh record --by <who> [options] "<decision>" "<why>"`. It prints the new D-number.
   If it refuses because this session is not a writer, send the decision to the session that leads
   the log instead.
5. Reply in one line: the D-number and the decision. If the CLI printed a publish note, follow it.
