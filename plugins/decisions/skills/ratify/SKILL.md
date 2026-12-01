---
name: ratify
description: Ratify an unratified call Claude made in the decision log, on the user's say-so. Typed by
  the user as /decisions:ratify <D#> [name].
argument-hint: "<D#> [name]"
disable-model-invocation: true
allowed-tools: Bash(bash *decisions.sh* ratify*), Bash(bash *decisions.sh* list*), Bash(bash *decisions.sh* mode*), Bash(git config user.name)
---

# Decisions: ratify

Arguments: $ARGUMENTS. The CLI is `bash "${CLAUDE_PLUGIN_ROOT}/bin/decisions.sh"`.

The user typed this command, which is their confirmation. Ratify only the D-numbers they named.

1. With no D-number, run `decisions.sh list --unratified`, show the calls in a few lines, and ask
   which to ratify. Stop.
2. The ratifier is the name in the arguments, or `git config user.name`, or ask. Never `lead`.
3. Run `decisions.sh ratify D<n> --by "<name>"` for each D-number. Report each result in one line.
   A refusal means the row is missing, already ratified, superseded, or was not a `lead` call.
4. **Inside a Claude Project** (`decisions.sh mode` prints `project`, and the CLI prints a
   `project memory:` note), rewrite the project memory file `decisions.md` from `decisions.sh list`
   once after the last ratification, the same way `/decisions:record` does, so threads stop seeing
   the calls as unratified.
