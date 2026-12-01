---
name: publish
description: Publish the session's decision log to disk (PUBLISHED.md) or through an adapter such as
  Notion, under the configured parent. Use when the user asks to publish, export or refresh a
  decision log; with no target, the publishTarget option decides.
argument-hint: "[disk|notion|<adapter>] [slug]"
allowed-tools: Read, Bash(bash *decisions.sh* publish*), Bash(bash *decisions.sh* config*), Bash(bash *decisions.sh* which*), Agent
---

# Decisions: publish

Arguments: $ARGUMENTS. The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh"`.

1. The target is the first argument when it is not a slug; otherwise `decisions.sh config
   publishTarget` (default `disk`). The slug is the remaining argument, or the session's log
   (`decisions.sh which`).
2. **disk:** run `decisions.sh publish <slug>`. It writes `PUBLISHED.md` next to the log and prints
   its path: a decisions table (ID, date, kind, decision, why, Accountable, Consulted, status),
   superseded rows included. It is generated: never edit it. To keep it in git, copy or symlink
   it into the repository; this skill never commits, pushes or changes who can read the file.
3. **Any other target:** dispatch Agent with `subagent_type` `decisions:decisions-publisher`, model
   haiku, and the prompt `<target> push <slug>` (or `<target> backfill <slug>` when the user asked
   to publish everything for the first time). Relay its result in one or two lines.
