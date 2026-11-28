# Ledger files

Compaction summarizes the previous summary, so older decisions erode each time. The ledger is
cumulative and lives outside every worktree, so the lead, its child sessions and the user all read
the same files by absolute path. The plugin's hooks tell the summarizer the ledger holds settled
facts, re-inject `LEDGER.md` and the latest decisions after each compaction, and inject the lead's
standing rules on startup, resume and compaction.

| File | Rule |
|---|---|
| `LEDGER.md` | Living state, rewritten in place, under ~150 lines: goal, scope, status by workstream, session roster, open questions, glossary, links |
| `DECISIONS.md` | Append-only, one line each: `- **D<n>** · date · decision Why: reason [Supersedes D<m>.]`. Add lines only with `ledger.sh decide`, which takes a lock so two leads never reuse a number |
| `INBOX.md` | Captures from compactions. Reconcile it with `/project:sync`, then empty it |
| `leads` | Joined sessions: CLI session id, desktop id, role, name. Several leads may share one ledger |
| `children.tsv` | Child sessions: session, repo, ticket, branch, PR, model, state. A listed session cannot join as a lead without `--force` |
