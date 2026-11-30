---
name: doctor
description: Check the project plugin's health - jq, the last message any session sent, and per
  ledger the guard, sizes, decisions, memory, children and whether the relay hook and guard have
  fired. Use when the user asks what is wrong with a ledger, or to verify the plugin after an update.
argument-hint: "[slug]"
allowed-tools: Bash(bash *ledger.sh* doctor*), Bash(bash *ledger.sh* relay-report*)
---

# Project: doctor

Run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" doctor $ARGUMENTS` (every ledger when no slug is
given). It is read-only.

Show its output as is, in a code block. Then, in at most three lines, name only what needs fixing
and the fix it prints. Read the relay lines this way:

- `relay: nothing logged yet` after a child has messaged the lead: the app did not run prompt
  hooks for that message.
- The relay summary is usage data, not a fault list. Mention it only when asked; for the full
  breakdown run `ledger.sh relay-report <slug>`.
- Few children with a recorded session id is normal; it is a fallback and not a problem to report.
- `last send by any session` with sender `unrecognized` from a child: the child is not in
  `children.tsv` or has no recorded session id. Have it run
  `ledger.sh child state <slug> "$CLAUDE_CODE_HOST_SESSION_ID" running` once.
- a send tool other than `SendMessage` or one ending in `send_message`: the guard does not check
  that tool yet.
