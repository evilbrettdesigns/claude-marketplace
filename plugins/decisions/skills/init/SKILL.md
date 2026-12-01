---
name: init
description: Start a decision log, or bind this session to an existing one, so decisions can be recorded
  and are injected at every start. Use when the user asks to start or keep a decision log.
argument-hint: "<slug> [title]"
allowed-tools: Bash(bash *decisions.sh* init*), Bash(bash *decisions.sh* use*), Bash(bash *decisions.sh* logs*), Bash(bash *decisions.sh* which*), Bash(bash *decisions.sh* mode*)
---

# Decisions: init

Arguments: $ARGUMENTS. The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh"`.

1. Run `decisions.sh which`. If it prints a slug, this session already records there: say so and stop,
   unless the user named a different log.
2. Run `decisions.sh logs` to list existing logs (slug and title). If the user's slug, or a log
   that plainly means the same work, is listed, run `decisions.sh use <slug>` instead of creating one.
3. Otherwise pick a kebab-case slug of 2 to 49 characters from the arguments or the work at hand,
   and run `decisions.sh init <slug> "<title>"`. It prints the log's directory.
4. Inside a Claude Project (`decisions.sh mode` prints `project`) the log lives in the project's
   shared files, so every thread sees it; only the coordinator records there (see
   `/decisions:record`).
5. Reply in one or two lines: the log's slug and directory, and that `/decisions:record` adds a
   decision. Every session bound to the log (init, use or record bind it) gets its newest current
   decisions at each start and compaction.
