---
name: doctor
description: Check the project plugin's health - jq, the last message any session sent, and per
  ledger the guard, sizes, decisions, memory, children and whether the relay hook and guard have
  fired. Use when the user asks what is wrong with a ledger, or to verify the plugin after an update.
argument-hint: "[slug]"
allowed-tools: Bash(bash *ledger.sh* doctor*)
---

# Project: doctor

Run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" doctor $ARGUMENTS` (every ledger when no slug is
given). It is read-only.

Show its output as is, in a code block. Then, in at most three lines, name only what needs fixing
and the fix it prints. Read the relay lines this way:

- `relay hook: no subordinate message seen yet` after a child has messaged the lead: the app did
  not run prompt hooks for that message.
- Few children with a recorded session id is normal while the last send shows a desktop id; it
  is not a problem to report.
- `last send by any session` with sender `unrecognized` from a child: the child is not in
  `children.tsv` or has no recorded session id. Have it run
  `ledger.sh child state <slug> "$CLAUDE_CODE_HOST_SESSION_ID" running` once.
- a send tool other than `SendMessage` or one ending in `send_message`: the guard does not check
  that tool yet.
